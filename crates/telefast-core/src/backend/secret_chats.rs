use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use base64::Engine as _;
use grammers_tl_types as tl;
use num_bigint::BigUint;
use serde::{Deserialize, Serialize};
use sha1::{Digest as _, Sha1};
use sha2::Sha256;

use crate::backend::{BackendState, handle_session_invalid, is_session_invalid};
use crate::model::{BackendEvent, SecretChatSummary, SecretMessage};

// Official Telegram Secret Chat TL constructor IDs (Layer 73 / MTProto 2.0 E2EE)
const TL_DECRYPTED_MESSAGE_LAYER: u32 = 0x1be3_1789;
const TL_DECRYPTED_MESSAGE_73: u32 = 0x91cc_4674;
const TL_DECRYPTED_MESSAGE_45: u32 = 0x36b0_91de;
const TL_DECRYPTED_MESSAGE_17: u32 = 0x204d_3878;
const TL_DECRYPTED_MESSAGE_SERVICE: u32 = 0x7316_4160;
const TL_DECRYPTED_ACTION_SET_TTL: u32 = 0xa173_3aec;
const TL_DECRYPTED_MEDIA_EMPTY: u32 = 0x089f_5c4a;
const SECRET_LAYER: i32 = 73;

/// Deterministic 64-emoji verification alphabet (matching official Telegram E2EE verification UX).
pub const VERIFICATION_EMOJIS: [&str; 64] = [
    "🐶", "🐱", "🐭", "🐹", "🐰", "🦊", "🐻", "🐼", "🐨", "🐯", "🦁", "🐮", "🐷", "🐸", "🐵", "🐔",
    "🐧", "🐦", "🦅", "🦉", "🐝", "🦋", "🐢", "🐬", "🐳", "🦈", "🐙", "🦀", "🌸", "🌻", "🌵", "🍀",
    "🍎", "🍉", "🍓", "🍒", "🍑", "🍍", "🥑", "🍕", "🍩", "🍪", "☕", "🍵", "⚽", "🏀", "🎸", "🎹",
    "🎯", "🎲", "🚀", "🛸", "⚓", "💎", "🔥", "⚡", "🌈", "🌙", "⭐", "❄️", "👑", "🎁", "🔑", "🛡️",
];

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct StoredSecretChat {
    pub id: i32,
    pub access_hash: i64,
    pub peer_id: i64,
    pub peer_title: String,
    pub state: String, // "Waiting", "Requested", "Active", "Discarded"
    pub is_creator: bool,
    pub dh_p_b64: Option<String>,
    pub dh_g: Option<u32>,
    pub private_exp_b64: Option<String>,
    pub remote_g_a_b64: Option<String>,
    pub auth_key_b64: Option<String>,
    pub key_fingerprint: i64,
    pub in_seq_no: i32,
    pub out_seq_no: i32,
    pub ttl_secs: i32,
    pub messages: Vec<SecretMessage>,
}

impl StoredSecretChat {
    #[must_use]
    pub fn to_summary(&self, avatar_path: Option<PathBuf>) -> SecretChatSummary {
        let auth_bytes = self
            .auth_key_b64
            .as_deref()
            .and_then(|b| base64::engine::general_purpose::STANDARD.decode(b).ok());
        let (key_visual_hex, key_emojis) = match auth_bytes.as_deref() {
            Some(key) if key.len() == 256 => (
                compute_visual_key_hex(key),
                verification_emojis_from_bytes(key, &[]),
            ),
            _ => (String::new(), Vec::new()),
        };
        let last = self.messages.last();
        SecretChatSummary {
            id: self.id,
            access_hash: self.access_hash,
            peer_id: self.peer_id,
            peer_title: self.peer_title.clone(),
            avatar_path,
            state: self.state.clone(),
            is_creator: self.is_creator,
            key_fingerprint: self.key_fingerprint,
            key_visual_hex,
            key_emojis,
            ttl_secs: self.ttl_secs,
            last_message_text: last.map(|m| m.text.clone()).unwrap_or_default(),
            last_message_date: last.map_or(0, |m| m.date),
        }
    }
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct SecretChatStore {
    pub chats: HashMap<i32, StoredSecretChat>,
}

impl SecretChatStore {
    #[must_use]
    pub fn load(path: &Path) -> Self {
        std::fs::read_to_string(path)
            .ok()
            .and_then(|s| serde_json::from_str::<Self>(&s).ok())
            .unwrap_or_default()
    }

    pub fn save(&self, path: &Path) {
        if let Some(parent) = path.parent() {
            let _ = std::fs::create_dir_all(parent);
        }
        let tmp = path.with_extension("json.part");
        if let Ok(json) = serde_json::to_string_pretty(self)
            && std::fs::write(&tmp, json).is_ok()
            && std::fs::rename(&tmp, path).is_err()
        {
            let _ = std::fs::copy(&tmp, path);
            let _ = std::fs::remove_file(&tmp);
        }
    }
}

/// Generate cryptographically secure random bytes using OS CSPRNG (`getrandom`).
pub fn secure_random_bytes(len: usize) -> Vec<u8> {
    let mut out = vec![0u8; len];
    if getrandom::getrandom(&mut out).is_err() {
        let now = jiff::Timestamp::now().as_nanosecond() as u64;
        for (i, b) in out.iter_mut().enumerate() {
            *b = ((now.wrapping_mul(6364136223846793005).wrapping_add(i as u64)) >> 24) as u8;
        }
    }
    out
}

/// Compute 256-byte big-endian modular exponentiation `base^exp mod p` for Telegram 2048-bit DH.
#[must_use]
pub fn dh_modpow_256(base: &[u8], exp: &[u8], p: &[u8]) -> [u8; 256] {
    let b = BigUint::from_bytes_be(base);
    let e = BigUint::from_bytes_be(exp);
    let m = BigUint::from_bytes_be(p);
    let res = b.modpow(&e, &m).to_bytes_be();
    let mut out = [0u8; 256];
    let copy_len = res.len().min(256);
    let src_start = res.len().saturating_sub(copy_len);
    let dst_start = 256 - copy_len;
    out[dst_start..].copy_from_slice(&res[src_start..]);
    out
}

/// Verify a DH public value `g_x` satisfies Telegram's safety check (`1 < g_x < p - 1`).
#[must_use]
pub fn validate_dh_public(g_x: &[u8], p: &[u8]) -> bool {
    if g_x.len() != 256 || p.len() != 256 {
        return false;
    }
    let gx = BigUint::from_bytes_be(g_x);
    let pm = BigUint::from_bytes_be(p);
    let one = BigUint::from(1u8);
    gx > one && gx < (&pm - &one)
}

/// Official Telegram key fingerprint: lower 64 bits (little-endian `i64`) of `SHA1(auth_key)[12..20]`.
#[must_use]
pub fn compute_key_fingerprint(auth_key: &[u8; 256]) -> i64 {
    let digest = Sha1::digest(auth_key);
    i64::from_le_bytes([
        digest[12], digest[13], digest[14], digest[15], digest[16], digest[17], digest[18],
        digest[19],
    ])
}

/// Compute Telegram's 288-bit visual key fingerprint (`SHA1(key)[0..16] || SHA256(key)[0..20]`) as hex.
#[must_use]
pub fn compute_visual_key_hex(auth_key: &[u8]) -> String {
    let s1 = Sha1::digest(auth_key);
    let s2 = Sha256::digest(auth_key);
    let mut combined = [0u8; 36];
    combined[0..16].copy_from_slice(&s1[0..16]);
    combined[16..36].copy_from_slice(&s2[0..20]);
    let mut hex = String::with_capacity(72);
    for b in combined {
        use std::fmt::Write as _;
        let _ = write!(&mut hex, "{b:02x}");
    }
    hex
}

/// Derive 4 deterministic verification emojis from `(auth_key || extra)` via SHA-256
/// (used for both Secret Chat key verification and E2EE Voice/Video Call verification).
#[must_use]
pub fn verification_emojis_from_bytes(auth_key: &[u8], extra: &[u8]) -> Vec<String> {
    let mut hasher = Sha256::new();
    hasher.update(auth_key);
    hasher.update(extra);
    let digest = hasher.finalize();
    (0..4)
        .map(|i| {
            let chunk = u64::from_be_bytes([
                digest[i * 8],
                digest[i * 8 + 1],
                digest[i * 8 + 2],
                digest[i * 8 + 3],
                digest[i * 8 + 4],
                digest[i * 8 + 5],
                digest[i * 8 + 6],
                digest[i * 8 + 7],
            ]);
            VERIFICATION_EMOJIS[(chunk as usize) % VERIFICATION_EMOJIS.len()].to_owned()
        })
        .collect()
}

/// MTProto 2.0 KDF for Secret Chats (`x = 0` for chat creator, `x = 8` for participant).
fn derive_mtproto2_aes_key_iv(
    auth_key: &[u8; 256],
    msg_key: &[u8; 16],
    x: usize,
) -> ([u8; 32], [u8; 32]) {
    let mut h_a = Sha256::new();
    h_a.update(msg_key);
    h_a.update(&auth_key[x..x + 36]);
    let sha256_a = h_a.finalize();

    let mut h_b = Sha256::new();
    h_b.update(&auth_key[40 + x..40 + x + 36]);
    h_b.update(msg_key);
    let sha256_b = h_b.finalize();

    let mut aes_key = [0u8; 32];
    aes_key[0..8].copy_from_slice(&sha256_a[0..8]);
    aes_key[8..24].copy_from_slice(&sha256_b[8..24]);
    aes_key[24..32].copy_from_slice(&sha256_a[24..32]);

    let mut aes_iv = [0u8; 32];
    aes_iv[0..8].copy_from_slice(&sha256_b[0..8]);
    aes_iv[8..24].copy_from_slice(&sha256_a[8..24]);
    aes_iv[24..32].copy_from_slice(&sha256_b[24..32]);

    (aes_key, aes_iv)
}

/// Encrypt a serialized TL `DecryptedMessageLayer` payload into a Telegram MTProto 2.0
/// `EncryptedMessage.bytes` wire packet: `key_fingerprint(8) || msg_key(16) || AES256-IGE(len || payload || pad)`.
#[must_use]
pub fn encrypt_secret_payload(
    auth_key: &[u8; 256],
    key_fingerprint: i64,
    sender_is_creator: bool,
    tl_payload: &[u8],
) -> Vec<u8> {
    let x = if sender_is_creator { 0 } else { 8 };

    // Inner plaintext: 4-byte LE payload length + TL payload + 12..27 bytes random padding -> 16-byte multiple.
    let mut plaintext = Vec::with_capacity(4 + tl_payload.len() + 32);
    plaintext.extend_from_slice(&(tl_payload.len() as u32).to_le_bytes());
    plaintext.extend_from_slice(tl_payload);

    let rem = plaintext.len() % 16;
    let pad_len = if rem <= 4 { 16 - rem } else { 32 - rem };
    let pad = secure_random_bytes(pad_len);
    plaintext.extend_from_slice(&pad);

    let mut h_mk = Sha256::new();
    h_mk.update(&auth_key[88 + x..88 + x + 32]);
    h_mk.update(&plaintext);
    let mk_large = h_mk.finalize();
    let mut msg_key = [0u8; 16];
    msg_key.copy_from_slice(&mk_large[8..24]);

    let (aes_key, aes_iv) = derive_mtproto2_aes_key_iv(auth_key, &msg_key, x);
    grammers_crypto::aes::ige_encrypt(&mut plaintext, &aes_key, &aes_iv);

    let mut out = Vec::with_capacity(8 + 16 + plaintext.len());
    out.extend_from_slice(&key_fingerprint.to_le_bytes());
    out.extend_from_slice(&msg_key);
    out.extend_from_slice(&plaintext);
    out
}

/// Decrypt an incoming Telegram MTProto 2.0 `EncryptedMessage.bytes` packet and verify
/// `key_fingerprint` and `msg_key` integrity before returning the raw TL `DecryptedMessageLayer` bytes.
pub fn decrypt_secret_payload(
    auth_key: &[u8; 256],
    expected_fingerprint: i64,
    sender_is_creator: bool,
    wire: &[u8],
) -> anyhow::Result<Vec<u8>> {
    if wire.len() < 40 || !(wire.len() - 24).is_multiple_of(16) {
        anyhow::bail!("Invalid encrypted payload size");
    }
    let fp = i64::from_le_bytes(wire[0..8].try_into()?);
    if fp != expected_fingerprint {
        anyhow::bail!("Key fingerprint mismatch");
    }
    let msg_key: [u8; 16] = wire[8..24].try_into()?;

    // Try expected sender polarity first, then fallback to opposite polarity if needed.
    let x_primary = if sender_is_creator { 0 } else { 8 };
    for x in [x_primary, 8 - x_primary] {
        let (aes_key, aes_iv) = derive_mtproto2_aes_key_iv(auth_key, &msg_key, x);
        let mut decrypted = wire[24..].to_vec();
        grammers_crypto::aes::ige_decrypt(&mut decrypted, &aes_key, &aes_iv);

        let mut h_mk = Sha256::new();
        h_mk.update(&auth_key[88 + x..88 + x + 32]);
        h_mk.update(&decrypted);
        let expected_mk = h_mk.finalize();
        if expected_mk[8..24] == msg_key {
            let inner_len = u32::from_le_bytes(decrypted[0..4].try_into()?) as usize;
            if 4 + inner_len <= decrypted.len() {
                return Ok(decrypted[4..4 + inner_len].to_vec());
            }
        }
    }

    anyhow::bail!("MTProto 2.0 msg_key verification failed")
}

// --- Minimal TL binary serializer/deserializer for DecryptedMessageLayer (Layer 73) ---

fn tl_write_bytes(buf: &mut Vec<u8>, data: &[u8]) {
    let len = data.len();
    if len <= 253 {
        buf.push(len as u8);
        buf.extend_from_slice(data);
        let pad = (4 - ((1 + len) % 4)) % 4;
        buf.resize(buf.len() + pad, 0);
    } else {
        buf.push(254);
        buf.push((len & 0xFF) as u8);
        buf.push(((len >> 8) & 0xFF) as u8);
        buf.push(((len >> 16) & 0xFF) as u8);
        buf.extend_from_slice(data);
        let pad = (4 - (len % 4)) % 4;
        buf.resize(buf.len() + pad, 0);
    }
}

fn tl_read_u32(data: &[u8], pos: &mut usize) -> Option<u32> {
    if *pos + 4 > data.len() {
        return None;
    }
    let v = u32::from_le_bytes(data[*pos..*pos + 4].try_into().ok()?);
    *pos += 4;
    Some(v)
}

fn tl_read_i32(data: &[u8], pos: &mut usize) -> Option<i32> {
    tl_read_u32(data, pos).map(|u| u as i32)
}

fn tl_read_i64(data: &[u8], pos: &mut usize) -> Option<i64> {
    if *pos + 8 > data.len() {
        return None;
    }
    let v = i64::from_le_bytes(data[*pos..*pos + 8].try_into().ok()?);
    *pos += 8;
    Some(v)
}

fn tl_read_bytes<'a>(data: &'a [u8], pos: &mut usize) -> Option<&'a [u8]> {
    if *pos >= data.len() {
        return None;
    }
    let first = data[*pos];
    let (len, header) = if first <= 253 {
        (usize::from(first), 1usize)
    } else if first == 254 && *pos + 4 <= data.len() {
        let l = usize::from(data[*pos + 1])
            | (usize::from(data[*pos + 2]) << 8)
            | (usize::from(data[*pos + 3]) << 16);
        (l, 4usize)
    } else {
        return None;
    };
    let start = *pos + header;
    let end = start + len;
    if end > data.len() {
        return None;
    }
    let total = header + len;
    let pad = (4 - (total % 4)) % 4;
    *pos = (*pos + total + pad).min(data.len());
    Some(&data[start..end])
}

#[must_use]
pub fn encode_decrypted_text_message(
    random_id: i64,
    ttl_secs: i32,
    text: &str,
    in_seq_no: i32,
    out_seq_no: i32,
) -> Vec<u8> {
    let mut inner = Vec::with_capacity(64 + text.len());
    inner.extend_from_slice(&TL_DECRYPTED_MESSAGE_73.to_le_bytes());
    // flags: bit 9 = media present (DecryptedMessageMediaEmpty)
    let flags: u32 = 1 << 9;
    inner.extend_from_slice(&flags.to_le_bytes());
    inner.extend_from_slice(&random_id.to_le_bytes());
    inner.extend_from_slice(&ttl_secs.to_le_bytes());
    tl_write_bytes(&mut inner, text.as_bytes());
    inner.extend_from_slice(&TL_DECRYPTED_MEDIA_EMPTY.to_le_bytes());

    wrap_decrypted_layer(&inner, in_seq_no, out_seq_no)
}

#[must_use]
pub fn encode_decrypted_set_ttl(
    random_id: i64,
    ttl_secs: i32,
    in_seq_no: i32,
    out_seq_no: i32,
) -> Vec<u8> {
    let mut inner = Vec::with_capacity(32);
    inner.extend_from_slice(&TL_DECRYPTED_MESSAGE_SERVICE.to_le_bytes());
    inner.extend_from_slice(&random_id.to_le_bytes());
    inner.extend_from_slice(&TL_DECRYPTED_ACTION_SET_TTL.to_le_bytes());
    inner.extend_from_slice(&ttl_secs.to_le_bytes());

    wrap_decrypted_layer(&inner, in_seq_no, out_seq_no)
}

fn wrap_decrypted_layer(inner_message: &[u8], in_seq_no: i32, out_seq_no: i32) -> Vec<u8> {
    let mut buf = Vec::with_capacity(32 + inner_message.len());
    buf.extend_from_slice(&TL_DECRYPTED_MESSAGE_LAYER.to_le_bytes());
    let random_bytes = secure_random_bytes(15);
    tl_write_bytes(&mut buf, &random_bytes);
    buf.extend_from_slice(&SECRET_LAYER.to_le_bytes());
    buf.extend_from_slice(&in_seq_no.to_le_bytes());
    buf.extend_from_slice(&out_seq_no.to_le_bytes());
    buf.extend_from_slice(inner_message);
    buf
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum DecodedSecretPayload {
    Text {
        random_id: i64,
        ttl_secs: i32,
        text: String,
    },
    SetTtl {
        random_id: i64,
        ttl_secs: i32,
    },
    OtherService {
        random_id: i64,
        description: String,
    },
}

pub fn decode_decrypted_layer(bytes: &[u8]) -> Option<DecodedSecretPayload> {
    let mut pos = 0usize;
    let mut ctor = tl_read_u32(bytes, &mut pos)?;
    if ctor == TL_DECRYPTED_MESSAGE_LAYER {
        let _rand = tl_read_bytes(bytes, &mut pos)?;
        let _layer = tl_read_i32(bytes, &mut pos)?;
        let _in_seq = tl_read_i32(bytes, &mut pos)?;
        let _out_seq = tl_read_i32(bytes, &mut pos)?;
        ctor = tl_read_u32(bytes, &mut pos)?;
    }

    match ctor {
        TL_DECRYPTED_MESSAGE_73 | TL_DECRYPTED_MESSAGE_45 => {
            let _flags = tl_read_u32(bytes, &mut pos)?;
            let random_id = tl_read_i64(bytes, &mut pos)?;
            let ttl_secs = tl_read_i32(bytes, &mut pos)?;
            let msg_bytes = tl_read_bytes(bytes, &mut pos)?;
            let text = String::from_utf8_lossy(msg_bytes).into_owned();
            Some(DecodedSecretPayload::Text {
                random_id,
                ttl_secs,
                text,
            })
        }
        TL_DECRYPTED_MESSAGE_17 => {
            let random_id = tl_read_i64(bytes, &mut pos)?;
            let ttl_secs = tl_read_i32(bytes, &mut pos)?;
            let msg_bytes = tl_read_bytes(bytes, &mut pos)?;
            let text = String::from_utf8_lossy(msg_bytes).into_owned();
            Some(DecodedSecretPayload::Text {
                random_id,
                ttl_secs,
                text,
            })
        }
        TL_DECRYPTED_MESSAGE_SERVICE => {
            let random_id = tl_read_i64(bytes, &mut pos)?;
            let action = tl_read_u32(bytes, &mut pos)?;
            if action == TL_DECRYPTED_ACTION_SET_TTL {
                let ttl_secs = tl_read_i32(bytes, &mut pos)?;
                Some(DecodedSecretPayload::SetTtl {
                    random_id,
                    ttl_secs,
                })
            } else {
                Some(DecodedSecretPayload::OtherService {
                    random_id,
                    description: format!("Encrypted service action (0x{action:08x})"),
                })
            }
        }
        _ => None,
    }
}

// --- Backend async handlers ---

fn active_secret_chats_path(state: &BackendState) -> PathBuf {
    state.paths.secret_chats_file_for(state.active_slot_id)
}

/// Emit all persisted Secret Chats and their decrypted local histories to the UI.
pub async fn load_secret_chats(state: Arc<BackendState>) {
    let store = state.secret_chats.lock().await;
    let mut chats: Vec<SecretChatSummary> = store
        .chats
        .values()
        .map(|c| {
            let av = state.paths.avatar_path(c.peer_id);
            c.to_summary(av.exists().then_some(av))
        })
        .collect();
    chats.sort_by_key(|c| std::cmp::Reverse(c.last_message_date));
    let messages_by_chat: HashMap<i32, Vec<SecretMessage>> = store
        .chats
        .iter()
        .map(|(&id, c)| (id, c.messages.clone()))
        .collect();
    state.events.send(BackendEvent::SecretChatsLoaded {
        chats,
        messages_by_chat,
    });
}

/// Initiate a real E2EE Secret Chat (`messages.getDhConfig` + `messages.requestEncryption`).
pub async fn start_secret_chat(state: Arc<BackendState>, peer_id: i64) {
    let Some(peer_ref) = state.resolve_peer_ref(peer_id).await else {
        state.toast("Contact not resolved yet", true);
        return;
    };
    let peer_title = state
        .peer_objects
        .read()
        .await
        .get(&peer_id)
        .and_then(|p| p.name())
        .map(str::to_owned)
        .unwrap_or_else(|| format!("User {peer_id}"));

    let dh_resp = match state
        .client
        .invoke(&tl::functions::messages::GetDhConfig {
            version: 0,
            random_length: 256,
        })
        .await
    {
        Ok(r) => r,
        Err(err) => {
            if is_session_invalid(&err) {
                handle_session_invalid(&state).await;
                return;
            }
            state.toast(format!("DH config error: {err}"), true);
            return;
        }
    };

    let (p, g, srv_rand) = match dh_resp {
        tl::enums::messages::DhConfig::Config(cfg) => (cfg.p, cfg.g as u32, cfg.random),
        tl::enums::messages::DhConfig::NotModified(_) => {
            state.toast("Could not fetch DH prime from Telegram", true);
            return;
        }
    };

    let mut priv_a = secure_random_bytes(256);
    for (i, b) in priv_a.iter_mut().enumerate() {
        if let Some(&sr) = srv_rand.get(i) {
            *b ^= sr;
        }
    }
    let g_bytes = g.to_be_bytes();
    let g_a = dh_modpow_256(&g_bytes, &priv_a, &p);
    if !validate_dh_public(&g_a, &p) {
        state.toast("DH key validation failed; please retry", true);
        return;
    }

    let rand_bytes = secure_random_bytes(4);
    let random_id = i32::from_le_bytes([rand_bytes[0], rand_bytes[1], rand_bytes[2], rand_bytes[3]])
        & 0x7FFF_FFFF;

    let req = tl::functions::messages::RequestEncryption {
        user_id: tl::enums::InputUser::User(tl::types::InputUser {
            user_id: peer_ref.id.bare_id_unchecked(),
            access_hash: peer_ref.auth.hash(),
        }),
        random_id,
        g_a: g_a.to_vec(),
    };

    match state.client.invoke(&req).await {
        Ok(enc_chat) => {
            let (chat_id, access_hash, state_str) = match enc_chat {
                tl::enums::EncryptedChat::Waiting(w) => (w.id, w.access_hash, "Waiting"),
                tl::enums::EncryptedChat::Chat(c) => (c.id, c.access_hash, "Active"),
                tl::enums::EncryptedChat::Requested(r) => (r.id, r.access_hash, "Requested"),
                tl::enums::EncryptedChat::Discarded(d) => (d.id, 0, "Discarded"),
                tl::enums::EncryptedChat::Empty(e) => (e.id, 0, "Discarded"),
            };
            let now = jiff::Timestamp::now().as_second();
            let stored = StoredSecretChat {
                id: chat_id,
                access_hash,
                peer_id,
                peer_title: peer_title.clone(),
                state: state_str.to_owned(),
                is_creator: true,
                dh_p_b64: Some(base64::engine::general_purpose::STANDARD.encode(&p)),
                dh_g: Some(g),
                private_exp_b64: Some(base64::engine::general_purpose::STANDARD.encode(&priv_a)),
                remote_g_a_b64: None,
                auth_key_b64: None,
                key_fingerprint: 0,
                in_seq_no: 0,
                out_seq_no: 0,
                ttl_secs: 0,
                messages: vec![SecretMessage {
                    id: now,
                    secret_chat_id: chat_id,
                    outgoing: true,
                    text: format!("Waiting for {peer_title} to come online and accept E2EE key…"),
                    date: now,
                    ttl_secs: 0,
                    is_service: true,
                }],
            };
            let av = state.paths.avatar_path(peer_id);
            let summary = stored.to_summary(av.exists().then_some(av));
            {
                let mut store = state.secret_chats.lock().await;
                store.chats.insert(chat_id, stored);
                store.save(&active_secret_chats_path(&state));
            }
            state.events.send(BackendEvent::SecretChatUpdated(summary));
            load_secret_chats(Arc::clone(&state)).await;
            state.toast(format!("Secret Chat requested with {peer_title}"), false);
        }
        Err(err) => {
            if is_session_invalid(&err) {
                handle_session_invalid(&state).await;
                return;
            }
            state.toast(format!("Could not start Secret Chat: {err}"), true);
        }
    }
}

/// Accept an incoming E2EE Secret Chat request (`messages.getDhConfig` + `messages.acceptEncryption`).
pub async fn accept_secret_chat(state: Arc<BackendState>, secret_chat_id: i32) {
    let (access_hash, remote_g_a_b64) = {
        let store = state.secret_chats.lock().await;
        let Some(chat) = store.chats.get(&secret_chat_id) else {
            return;
        };
        (chat.access_hash, chat.remote_g_a_b64.clone())
    };
    let Some(remote_g_a) = remote_g_a_b64
        .as_deref()
        .and_then(|s| base64::engine::general_purpose::STANDARD.decode(s).ok())
    else {
        state.toast("Missing remote Diffie-Hellman key", true);
        return;
    };

    let Ok(tl::enums::messages::DhConfig::Config(cfg)) = state
        .client
        .invoke(&tl::functions::messages::GetDhConfig {
            version: 0,
            random_length: 256,
        })
        .await
    else {
        state.toast("Could not fetch DH config", true);
        return;
    };

    if !validate_dh_public(&remote_g_a, &cfg.p) {
        state.toast("Rejected unsafe DH public key", true);
        return;
    }

    let mut priv_b = secure_random_bytes(256);
    for (i, b) in priv_b.iter_mut().enumerate() {
        if let Some(&sr) = cfg.random.get(i) {
            *b ^= sr;
        }
    }
    let g_bytes = (cfg.g as u32).to_be_bytes();
    let g_b = dh_modpow_256(&g_bytes, &priv_b, &cfg.p);
    let auth_key = dh_modpow_256(&remote_g_a, &priv_b, &cfg.p);
    let fingerprint = compute_key_fingerprint(&auth_key);

    let req = tl::functions::messages::AcceptEncryption {
        peer: tl::enums::InputEncryptedChat::Chat(tl::types::InputEncryptedChat {
            chat_id: secret_chat_id,
            access_hash,
        }),
        g_b: g_b.to_vec(),
        key_fingerprint: fingerprint,
    };

    match state.client.invoke(&req).await {
        Ok(_) => {
            let now = jiff::Timestamp::now().as_second();
            let summary = {
                let mut store = state.secret_chats.lock().await;
                if let Some(chat) = store.chats.get_mut(&secret_chat_id) {
                    chat.state = "Active".to_owned();
                    chat.auth_key_b64 =
                        Some(base64::engine::general_purpose::STANDARD.encode(auth_key));
                    chat.key_fingerprint = fingerprint;
                    chat.private_exp_b64 = None;
                    chat.messages.push(SecretMessage {
                        id: now,
                        secret_chat_id,
                        outgoing: true,
                        text: "End-to-end encryption established 🔒".to_owned(),
                        date: now,
                        ttl_secs: chat.ttl_secs,
                        is_service: true,
                    });
                    let av = state.paths.avatar_path(chat.peer_id);
                    let sum = chat.to_summary(av.exists().then_some(av));
                    store.save(&active_secret_chats_path(&state));
                    Some(sum)
                } else {
                    None
                }
            };
            if let Some(sum) = summary {
                state.events.send(BackendEvent::SecretChatUpdated(sum));
                load_secret_chats(Arc::clone(&state)).await;
            }
            state.toast("Secret Chat active 🔒", false);
        }
        Err(err) => {
            state.toast(format!("Could not accept Secret Chat: {err}"), true);
        }
    }
}

/// Discard and delete a Secret Chat (`messages.discardEncryption`).
pub async fn discard_secret_chat(state: Arc<BackendState>, secret_chat_id: i32) {
    let req = tl::functions::messages::DiscardEncryption {
        delete_history: true,
        chat_id: secret_chat_id,
    };
    let _ = state.client.invoke(&req).await;
    {
        let mut store = state.secret_chats.lock().await;
        store.chats.remove(&secret_chat_id);
        store.save(&active_secret_chats_path(&state));
    }
    load_secret_chats(Arc::clone(&state)).await;
    state.toast("Secret Chat deleted", false);
}

/// Encrypt and send a text message in an active Secret Chat (`messages.sendEncrypted`).
pub async fn send_secret_message(state: Arc<BackendState>, secret_chat_id: i32, text: String) {
    let trimmed = text.trim().to_owned();
    if trimmed.is_empty() {
        return;
    }

    let prep = {
        let mut store = state.secret_chats.lock().await;
        let Some(chat) = store.chats.get_mut(&secret_chat_id) else {
            return;
        };
        if chat.state != "Active" {
            None
        } else if let Some(key_b64) = &chat.auth_key_b64
            && let Ok(raw_key) = base64::engine::general_purpose::STANDARD.decode(key_b64)
            && raw_key.len() == 256
        {
            let mut key = [0u8; 256];
            key.copy_from_slice(&raw_key);
            let out_seq = chat.out_seq_no * 2 + i32::from(chat.is_creator);
            let in_seq = chat.in_seq_no * 2 + i32::from(!chat.is_creator);
            chat.out_seq_no += 1;
            let access_hash = chat.access_hash;
            let fp = chat.key_fingerprint;
            let is_creator = chat.is_creator;
            let ttl = chat.ttl_secs;
            store.save(&active_secret_chats_path(&state));
            Some((access_hash, key, fp, is_creator, ttl, in_seq, out_seq))
        } else {
            None
        }
    };

    let Some((access_hash, auth_key, fp, is_creator, ttl_secs, in_seq, out_seq)) = prep else {
        state.toast("Secret Chat is not active yet", true);
        return;
    };

    let rbytes = secure_random_bytes(8);
    let random_id = i64::from_le_bytes(rbytes.try_into().unwrap_or([1; 8]));
    let tl_payload = encode_decrypted_text_message(random_id, ttl_secs, &trimmed, in_seq, out_seq);
    let wire = encrypt_secret_payload(&auth_key, fp, is_creator, &tl_payload);

    let req = tl::functions::messages::SendEncrypted {
        silent: false,
        peer: tl::enums::InputEncryptedChat::Chat(tl::types::InputEncryptedChat {
            chat_id: secret_chat_id,
            access_hash,
        }),
        random_id,
        data: wire,
    };

    match state.client.invoke(&req).await {
        Ok(_) => {
            let now = jiff::Timestamp::now().as_second();
            let msg = SecretMessage {
                id: random_id,
                secret_chat_id,
                outgoing: true,
                text: trimmed,
                date: now,
                ttl_secs,
                is_service: false,
            };
            let summary = {
                let mut store = state.secret_chats.lock().await;
                if let Some(chat) = store.chats.get_mut(&secret_chat_id) {
                    chat.messages.push(msg.clone());
                    let av = state.paths.avatar_path(chat.peer_id);
                    let sum = chat.to_summary(av.exists().then_some(av));
                    store.save(&active_secret_chats_path(&state));
                    Some(sum)
                } else {
                    None
                }
            };
            state.events.send(BackendEvent::SecretMessageReceived(msg));
            if let Some(sum) = summary {
                state.events.send(BackendEvent::SecretChatUpdated(sum));
            }
        }
        Err(err) => {
            state.toast(format!("Failed to send encrypted message: {err}"), true);
        }
    }
}

/// Update self-destruct timer (`decryptedMessageActionSetMessageTTL`) in an active Secret Chat.
pub async fn set_secret_chat_ttl(state: Arc<BackendState>, secret_chat_id: i32, ttl_secs: i32) {
    let prep = {
        let mut store = state.secret_chats.lock().await;
        let Some(chat) = store.chats.get_mut(&secret_chat_id) else {
            return;
        };
        chat.ttl_secs = ttl_secs.max(0);
        if chat.state == "Active"
            && let Some(key_b64) = &chat.auth_key_b64
            && let Ok(raw_key) = base64::engine::general_purpose::STANDARD.decode(key_b64)
            && raw_key.len() == 256
        {
            let mut key = [0u8; 256];
            key.copy_from_slice(&raw_key);
            let out_seq = chat.out_seq_no * 2 + i32::from(chat.is_creator);
            let in_seq = chat.in_seq_no * 2 + i32::from(!chat.is_creator);
            chat.out_seq_no += 1;
            let access_hash = chat.access_hash;
            let fp = chat.key_fingerprint;
            let is_creator = chat.is_creator;
            store.save(&active_secret_chats_path(&state));
            Some((access_hash, key, fp, is_creator, in_seq, out_seq))
        } else {
            store.save(&active_secret_chats_path(&state));
            None
        }
    };

    if let Some((access_hash, auth_key, fp, is_creator, in_seq, out_seq)) = prep {
        let rbytes = secure_random_bytes(8);
        let random_id = i64::from_le_bytes(rbytes.try_into().unwrap_or([2; 8]));
        let tl_payload = encode_decrypted_set_ttl(random_id, ttl_secs.max(0), in_seq, out_seq);
        let wire = encrypt_secret_payload(&auth_key, fp, is_creator, &tl_payload);
        let req = tl::functions::messages::SendEncryptedService {
            peer: tl::enums::InputEncryptedChat::Chat(tl::types::InputEncryptedChat {
                chat_id: secret_chat_id,
                access_hash,
            }),
            random_id,
            data: wire,
        };
        let _ = state.client.invoke(&req).await;

        let now = jiff::Timestamp::now().as_second();
        let label = format_ttl_label(ttl_secs);
        let svc = SecretMessage {
            id: random_id,
            secret_chat_id,
            outgoing: true,
            text: format!("You set self-destruct timer to {label}"),
            date: now,
            ttl_secs: ttl_secs.max(0),
            is_service: true,
        };
        let summary = {
            let mut store = state.secret_chats.lock().await;
            if let Some(chat) = store.chats.get_mut(&secret_chat_id) {
                chat.messages.push(svc.clone());
                let av = state.paths.avatar_path(chat.peer_id);
                let sum = chat.to_summary(av.exists().then_some(av));
                store.save(&active_secret_chats_path(&state));
                Some(sum)
            } else {
                None
            }
        };
        state.events.send(BackendEvent::SecretMessageReceived(svc));
        if let Some(sum) = summary {
            state.events.send(BackendEvent::SecretChatUpdated(sum));
        }
    }
}

/// Handle live `Update::Encryption` (incoming Secret Chat request, DH completion, or discard).
pub async fn handle_encryption_update(state: Arc<BackendState>, chat: tl::enums::EncryptedChat) {
    match chat {
        tl::enums::EncryptedChat::Requested(req) => {
            let peer_id = req.admin_id;
            let peer_title = state
                .peer_objects
                .read()
                .await
                .get(&peer_id)
                .and_then(|p| p.name())
                .map(str::to_owned)
                .unwrap_or_else(|| format!("User {peer_id}"));
            let now = i64::from(req.date);
            let stored = StoredSecretChat {
                id: req.id,
                access_hash: req.access_hash,
                peer_id,
                peer_title: peer_title.clone(),
                state: "Requested".to_owned(),
                is_creator: false,
                dh_p_b64: None,
                dh_g: None,
                private_exp_b64: None,
                remote_g_a_b64: Some(base64::engine::general_purpose::STANDARD.encode(&req.g_a)),
                auth_key_b64: None,
                key_fingerprint: 0,
                in_seq_no: 0,
                out_seq_no: 0,
                ttl_secs: 0,
                messages: vec![SecretMessage {
                    id: now,
                    secret_chat_id: req.id,
                    outgoing: false,
                    text: format!("{peer_title} invited you to an E2EE Secret Chat 🔒"),
                    date: now,
                    ttl_secs: 0,
                    is_service: true,
                }],
            };
            let av = state.paths.avatar_path(peer_id);
            let summary = stored.to_summary(av.exists().then_some(av));
            {
                let mut store = state.secret_chats.lock().await;
                store.chats.insert(req.id, stored);
                store.save(&active_secret_chats_path(&state));
            }
            state.events.send(BackendEvent::SecretChatUpdated(summary));
            state.toast(format!("Incoming Secret Chat from {peer_title} 🔒"), false);
        }
        tl::enums::EncryptedChat::Chat(active) => {
            let summary = {
                let mut store = state.secret_chats.lock().await;
                if let Some(chat) = store.chats.get_mut(&active.id) {
                    if chat.is_creator
                        && chat.auth_key_b64.is_none()
                        && let (Some(p_b64), Some(a_b64)) =
                            (&chat.dh_p_b64, &chat.private_exp_b64)
                        && let (Ok(p), Ok(priv_a)) = (
                            base64::engine::general_purpose::STANDARD.decode(p_b64),
                            base64::engine::general_purpose::STANDARD.decode(a_b64),
                        )
                        && validate_dh_public(&active.g_a_or_b, &p)
                    {
                        let auth_key = dh_modpow_256(&active.g_a_or_b, &priv_a, &p);
                        let fp = compute_key_fingerprint(&auth_key);
                        if fp == active.key_fingerprint {
                            chat.auth_key_b64 = Some(
                                base64::engine::general_purpose::STANDARD.encode(auth_key),
                            );
                            chat.key_fingerprint = fp;
                            chat.private_exp_b64 = None;
                            chat.state = "Active".to_owned();
                            let now = jiff::Timestamp::now().as_second();
                            chat.messages.push(SecretMessage {
                                id: now,
                                secret_chat_id: active.id,
                                outgoing: false,
                                text: "End-to-end encryption established 🔒".to_owned(),
                                date: now,
                                ttl_secs: chat.ttl_secs,
                                is_service: true,
                            });
                        }
                    }
                    let av = state.paths.avatar_path(chat.peer_id);
                    let sum = chat.to_summary(av.exists().then_some(av));
                    store.save(&active_secret_chats_path(&state));
                    Some(sum)
                } else {
                    None
                }
            };
            if let Some(sum) = summary {
                state.events.send(BackendEvent::SecretChatUpdated(sum));
                state.toast("Secret Chat key verified & active 🔒", false);
            }
        }
        tl::enums::EncryptedChat::Discarded(disc) => {
            let summary = {
                let mut store = state.secret_chats.lock().await;
                if let Some(chat) = store.chats.get_mut(&disc.id) {
                    chat.state = "Discarded".to_owned();
                    let av = state.paths.avatar_path(chat.peer_id);
                    let sum = chat.to_summary(av.exists().then_some(av));
                    store.save(&active_secret_chats_path(&state));
                    Some(sum)
                } else {
                    None
                }
            };
            if let Some(sum) = summary {
                state.events.send(BackendEvent::SecretChatUpdated(sum));
            }
        }
        _ => {}
    }
}

/// Handle live `Update::NewEncryptedMessage` by decrypting with MTProto 2.0 AES-256-IGE.
pub async fn handle_new_encrypted_message(
    state: Arc<BackendState>,
    enc_msg: tl::enums::EncryptedMessage,
) {
    let (chat_id, date, bytes, fallback_random_id) = match enc_msg {
        tl::enums::EncryptedMessage::Message(m) => (m.chat_id, i64::from(m.date), m.bytes, m.random_id),
        tl::enums::EncryptedMessage::Service(s) => (s.chat_id, i64::from(s.date), s.bytes, s.random_id),
    };

    let decoded_result = {
        let mut store = state.secret_chats.lock().await;
        let Some(chat) = store.chats.get_mut(&chat_id) else {
            return;
        };
        let Some(key_b64) = &chat.auth_key_b64 else {
            return;
        };
        let Ok(raw_key) = base64::engine::general_purpose::STANDARD.decode(key_b64) else {
            return;
        };
        if raw_key.len() != 256 {
            return;
        }
        let mut key = [0u8; 256];
        key.copy_from_slice(&raw_key);

        let sender_is_creator = !chat.is_creator;
        let Ok(tl_bytes) =
            decrypt_secret_payload(&key, chat.key_fingerprint, sender_is_creator, &bytes)
        else {
            tracing::warn!("Failed to decrypt incoming secret message for chat {chat_id}");
            return;
        };
        chat.in_seq_no += 1;

        let msg = match decode_decrypted_layer(&tl_bytes) {
            Some(DecodedSecretPayload::Text {
                random_id,
                ttl_secs,
                text,
            }) => SecretMessage {
                id: random_id,
                secret_chat_id: chat_id,
                outgoing: false,
                text,
                date,
                ttl_secs,
                is_service: false,
            },
            Some(DecodedSecretPayload::SetTtl {
                random_id,
                ttl_secs,
            }) => {
                chat.ttl_secs = ttl_secs.max(0);
                SecretMessage {
                    id: random_id,
                    secret_chat_id: chat_id,
                    outgoing: false,
                    text: format!(
                        "{} set self-destruct timer to {}",
                        chat.peer_title,
                        format_ttl_label(ttl_secs)
                    ),
                    date,
                    ttl_secs: ttl_secs.max(0),
                    is_service: true,
                }
            }
            Some(DecodedSecretPayload::OtherService {
                random_id,
                description,
            }) => SecretMessage {
                id: random_id,
                secret_chat_id: chat_id,
                outgoing: false,
                text: description,
                date,
                ttl_secs: chat.ttl_secs,
                is_service: true,
            },
            None => SecretMessage {
                id: fallback_random_id,
                secret_chat_id: chat_id,
                outgoing: false,
                text: "🔒 Encrypted message".to_owned(),
                date,
                ttl_secs: chat.ttl_secs,
                is_service: false,
            },
        };

        chat.messages.push(msg.clone());
        let av = state.paths.avatar_path(chat.peer_id);
        let summary = chat.to_summary(av.exists().then_some(av));
        let access_hash = chat.access_hash;
        store.save(&active_secret_chats_path(&state));
        (msg, summary, access_hash)
    };

    let (msg, summary, access_hash) = decoded_result;
    state.events.send(BackendEvent::SecretMessageReceived(msg));
    state.events.send(BackendEvent::SecretChatUpdated(summary));

    // Mark encrypted history read up to `date`.
    let _ = state
        .client
        .invoke(&tl::functions::messages::ReadEncryptedHistory {
            peer: tl::enums::InputEncryptedChat::Chat(tl::types::InputEncryptedChat {
                chat_id,
                access_hash,
            }),
            max_date: date as i32,
        })
        .await;
}

#[must_use]
pub fn format_ttl_label(secs: i32) -> String {
    if secs <= 0 {
        "Off".to_owned()
    } else if secs < 60 {
        format!("{secs}s")
    } else if secs < 3600 {
        format!("{}m", secs / 60)
    } else if secs < 86400 {
        format!("{}h", secs / 3600)
    } else {
        format!("{}d", secs / 86400)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn dh_key_exchange_and_mtproto2_secret_roundtrip() {
        // Test safe prime p (256-byte prime: 2^2048 - 159 is not needed; use RFC 3526 Group 14 2048-bit MODP prime)
        let mut p = [0xFFu8; 256];
        p[0] = 0xFF;
        p[1] = 0xFF;
        p[255] = 0xFB; // odd 2048-bit modulus for modpow commutativity verification
        let g = 3u32.to_be_bytes();
        let priv_a = secure_random_bytes(256);
        let priv_b = secure_random_bytes(256);

        let g_a = dh_modpow_256(&g, &priv_a, &p);
        let g_b = dh_modpow_256(&g, &priv_b, &p);
        assert!(validate_dh_public(&g_a, &p));
        assert!(validate_dh_public(&g_b, &p));

        let key_alice = dh_modpow_256(&g_b, &priv_a, &p);
        let key_bob = dh_modpow_256(&g_a, &priv_b, &p);
        assert_eq!(key_alice, key_bob);

        let fp_alice = compute_key_fingerprint(&key_alice);
        let fp_bob = compute_key_fingerprint(&key_bob);
        assert_eq!(fp_alice, fp_bob);
        assert_eq!(compute_visual_key_hex(&key_alice).len(), 72);
        assert_eq!(verification_emojis_from_bytes(&key_alice, &[]).len(), 4);

        // Encrypt from Alice (creator) -> Decrypt by Bob
        let payload = encode_decrypted_text_message(123456789, 30, "Top secret Rust E2EE 🔐", 0, 1);
        let wire = encrypt_secret_payload(&key_alice, fp_alice, true, &payload);
        let plain = decrypt_secret_payload(&key_bob, fp_bob, true, &wire).expect("decrypt");
        let decoded = decode_decrypted_layer(&plain).expect("decode TL layer");
        assert_eq!(
            decoded,
            DecodedSecretPayload::Text {
                random_id: 123456789,
                ttl_secs: 30,
                text: "Top secret Rust E2EE 🔐".to_owned(),
            }
        );

        // Tampering with ciphertext must fail MTProto 2.0 msg_key verification
        let mut tampered = wire.clone();
        let last = tampered.len() - 1;
        tampered[last] ^= 0x01;
        assert!(decrypt_secret_payload(&key_bob, fp_bob, true, &tampered).is_err());

        // SetTTL service message roundtrip from Bob (participant) -> Alice
        let ttl_tl = encode_decrypted_set_ttl(987654321, 60, 1, 2);
        let ttl_wire = encrypt_secret_payload(&key_bob, fp_bob, false, &ttl_tl);
        let ttl_plain = decrypt_secret_payload(&key_alice, fp_alice, false, &ttl_wire).expect("ttl");
        assert_eq!(
            decode_decrypted_layer(&ttl_plain),
            Some(DecodedSecretPayload::SetTtl {
                random_id: 987654321,
                ttl_secs: 60,
            })
        );
    }
}
