use std::sync::Arc;
use std::time::{SystemTime, UNIX_EPOCH};

use grammers_tl_types as tl;
use sha2::{Digest as _, Sha256};

use crate::backend::secret_chats::{
    compute_key_fingerprint, dh_modpow_256, secure_random_bytes, validate_dh_public,
    verification_emojis_from_bytes,
};
use crate::backend::{BackendState, handle_session_invalid, is_session_invalid};
use crate::model::{BackendEvent, CallEndpoint};

/// Ephemeral DH session kept in memory while a 1:1 VoIP / video call is negotiating.
#[derive(Clone, Debug)]
pub struct PendingCallDh {
    pub call_id: i64,
    pub access_hash: i64,
    pub peer_id: i64,
    pub peer_title: String,
    pub video: bool,
    pub is_outgoing: bool,
    pub dh_p: Vec<u8>,
    pub priv_exp: Vec<u8>,
    pub g_a: Vec<u8>,
    pub g_a_hash: Vec<u8>,
}

fn default_call_protocol() -> tl::enums::PhoneCallProtocol {
    tl::enums::PhoneCallProtocol::Protocol(tl::types::PhoneCallProtocol {
        udp_p2p: true,
        udp_reflector: true,
        min_layer: 65,
        max_layer: 92,
        library_versions: vec![
            "5.0.0".to_owned(),
            "4.0.0".to_owned(),
            "3.0.0".to_owned(),
        ],
    })
}

fn extract_endpoints(connections: &[tl::enums::PhoneConnection]) -> Vec<CallEndpoint> {
    connections
        .iter()
        .map(|c| match c {
            tl::enums::PhoneConnection::Webrtc(w) => CallEndpoint {
                id: w.id,
                ip: w.ip.clone(),
                port: w.port,
                is_webrtc: true,
                turn: w.turn,
                stun: w.stun,
                username: w.username.clone(),
            },
            tl::enums::PhoneConnection::Connection(r) => CallEndpoint {
                id: r.id,
                ip: r.ip.clone(),
                port: r.port,
                is_webrtc: false,
                turn: false,
                stun: false,
                username: String::new(),
            },
        })
        .collect()
}

/// Initiate a real MTProto 1:1 E2EE voice or video call using full 2048-bit DH
/// (`messages.getDhConfig` -> `g_a = g^a mod p` -> `g_a_hash = SHA256(g_a)` -> `phone.requestCall`).
pub async fn start_call(state: Arc<BackendState>, peer_id: i64, video: bool) {
    let peer_title = {
        let peers = state.peer_objects.read().await;
        peers
            .get(&peer_id)
            .and_then(|p| p.name())
            .map(str::to_owned)
            .unwrap_or_else(|| format!("User {peer_id}"))
    };

    state.events.send(BackendEvent::CallStateChanged {
        call_id: 0,
        access_hash: 0,
        peer_id,
        peer_title: peer_title.clone(),
        video,
        phase: "Requesting".to_owned(),
        detail: Some("Negotiating 2048-bit DH E2EE key…".to_owned()),
        incoming: false,
        emojis: Vec::new(),
        endpoints: Vec::new(),
    });

    let Some(peer_ref) = state.resolve_peer_ref(peer_id).await else {
        state.events.send(BackendEvent::CallStateChanged {
            call_id: 0,
            access_hash: 0,
            peer_id,
            peer_title,
            video,
            phase: "Failed".to_owned(),
            detail: Some("Contact peer not resolved yet".to_owned()),
            incoming: false,
            emojis: Vec::new(),
            endpoints: Vec::new(),
        });
        return;
    };

    // 1. Fetch real Telegram 2048-bit DH prime `p`, generator `g`, and server entropy.
    let dh_req = tl::functions::messages::GetDhConfig {
        version: 0,
        random_length: 256,
    };
    let (p, g, server_random) = match state.client.invoke(&dh_req).await {
        Ok(tl::enums::messages::DhConfig::Config(cfg)) => (cfg.p, cfg.g as u32, cfg.random),
        Ok(tl::enums::messages::DhConfig::NotModified(_)) => {
            state.events.send(BackendEvent::CallStateChanged {
                call_id: 0,
                access_hash: 0,
                peer_id,
                peer_title,
                video,
                phase: "Failed".to_owned(),
                detail: Some("Could not load DH prime from Telegram".to_owned()),
                incoming: false,
                emojis: Vec::new(),
                endpoints: Vec::new(),
            });
            return;
        }
        Err(err) => {
            if is_session_invalid(&err) {
                handle_session_invalid(&state).await;
                return;
            }
            state.events.send(BackendEvent::CallStateChanged {
                call_id: 0,
                access_hash: 0,
                peer_id,
                peer_title,
                video,
                phase: "Failed".to_owned(),
                detail: Some(format!("DH config error: {err}")),
                incoming: false,
                emojis: Vec::new(),
                endpoints: Vec::new(),
            });
            return;
        }
    };

    // 2. Compute true 2048-bit DH public value `g_a = g^a mod p` and commitment `g_a_hash = SHA256(g_a)`.
    let mut priv_a = secure_random_bytes(256);
    for (i, slot) in priv_a.iter_mut().enumerate() {
        if let Some(&sr) = server_random.get(i) {
            *slot ^= sr;
        }
    }
    let g_a = dh_modpow_256(&g.to_be_bytes(), &priv_a, &p);
    let g_a_hash = Sha256::digest(g_a).to_vec();

    let now_nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0);
    let random_id = (now_nanos & 0x7FFF_FFFF) as i32;
    let user_input = tl::enums::InputUser::User(tl::types::InputUser {
        user_id: peer_ref.id.bare_id_unchecked(),
        access_hash: peer_ref.auth.hash(),
    });

    let req = tl::functions::phone::RequestCall {
        video,
        user_id: user_input,
        random_id,
        g_a_hash: g_a_hash.clone(),
        protocol: default_call_protocol(),
    };

    match state.client.invoke(&req).await {
        Ok(tl::enums::phone::PhoneCall::Call(pc)) => {
            let (call_id, access_hash, phase) = match pc.phone_call {
                tl::enums::PhoneCall::Waiting(w) => (w.id, w.access_hash, "Ringing"),
                tl::enums::PhoneCall::Requested(r) => (r.id, r.access_hash, "Ringing"),
                tl::enums::PhoneCall::Accepted(a) => (a.id, a.access_hash, "Connecting"),
                tl::enums::PhoneCall::Call(c) => (c.id, c.access_hash, "Connected"),
                tl::enums::PhoneCall::Discarded(d) => (d.id, 0, "Ended"),
                tl::enums::PhoneCall::Empty(e) => (e.id, 0, "Ended"),
            };

            if call_id != 0 {
                state.pending_calls.lock().await.insert(
                    call_id,
                    PendingCallDh {
                        call_id,
                        access_hash,
                        peer_id,
                        peer_title: peer_title.clone(),
                        video,
                        is_outgoing: true,
                        dh_p: p,
                        priv_exp: priv_a,
                        g_a: g_a.to_vec(),
                        g_a_hash,
                    },
                );
            }

            state.events.send(BackendEvent::CallStateChanged {
                call_id,
                access_hash,
                peer_id,
                peer_title,
                video,
                phase: phase.to_owned(),
                detail: Some(if video {
                    "Ringing · E2EE WebRTC signaling ready".to_owned()
                } else {
                    "Ringing · E2EE voice signaling ready".to_owned()
                }),
                incoming: false,
                emojis: Vec::new(),
                endpoints: Vec::new(),
            });
        }
        Err(err) => {
            if is_session_invalid(&err) {
                handle_session_invalid(&state).await;
                return;
            }
            tracing::warn!("phone.requestCall failed: {err}");
            let friendly = if err.is("USER_PRIVACY_RESTRICTED") {
                "Contact privacy settings restrict calls".to_owned()
            } else if err.is("PARTICIPANT_VERSION_OUTDATED") {
                "Contact app version does not support this call protocol".to_owned()
            } else {
                format!("Call failed: {err}")
            };
            state.events.send(BackendEvent::CallStateChanged {
                call_id: 0,
                access_hash: 0,
                peer_id,
                peer_title,
                video,
                phase: "Failed".to_owned(),
                detail: Some(friendly),
                incoming: false,
                emojis: Vec::new(),
                endpoints: Vec::new(),
            });
        }
    }
}

/// Accept an incoming MTProto call (`messages.getDhConfig` -> `g_b = g^b mod p` -> `phone.acceptCall`).
pub async fn accept_call(
    state: Arc<BackendState>,
    call_id: i64,
    access_hash: i64,
    video: bool,
) {
    let Ok(tl::enums::messages::DhConfig::Config(cfg)) = state
        .client
        .invoke(&tl::functions::messages::GetDhConfig {
            version: 0,
            random_length: 256,
        })
        .await
    else {
        state.toast("Could not load DH config for call", true);
        return;
    };

    let mut priv_b = secure_random_bytes(256);
    for (i, slot) in priv_b.iter_mut().enumerate() {
        if let Some(&sr) = cfg.random.get(i) {
            *slot ^= sr;
        }
    }
    let g_b = dh_modpow_256(&(cfg.g as u32).to_be_bytes(), &priv_b, &cfg.p);

    let (peer_id, peer_title) = {
        let mut guard = state.pending_calls.lock().await;
        if let Some(pending) = guard.get_mut(&call_id) {
            pending.dh_p = cfg.p.clone();
            pending.priv_exp = priv_b;
            (pending.peer_id, pending.peer_title.clone())
        } else {
            guard.insert(
                call_id,
                PendingCallDh {
                    call_id,
                    access_hash,
                    peer_id: 0,
                    peer_title: "Incoming Call".to_owned(),
                    video,
                    is_outgoing: false,
                    dh_p: cfg.p.clone(),
                    priv_exp: priv_b,
                    g_a: Vec::new(),
                    g_a_hash: Vec::new(),
                },
            );
            (0, "Incoming Call".to_owned())
        }
    };

    let req = tl::functions::phone::AcceptCall {
        peer: tl::enums::InputPhoneCall::Call(tl::types::InputPhoneCall {
            id: call_id,
            access_hash,
        }),
        g_b: g_b.to_vec(),
        protocol: default_call_protocol(),
    };

    match state.client.invoke(&req).await {
        Ok(_) => {
            state.events.send(BackendEvent::CallStateChanged {
                call_id,
                access_hash,
                peer_id,
                peer_title,
                video,
                phase: "Connecting".to_owned(),
                detail: Some("Exchanging E2EE call key…".to_owned()),
                incoming: true,
                emojis: Vec::new(),
                endpoints: Vec::new(),
            });
        }
        Err(err) => {
            state.toast(format!("Could not accept call: {err}"), true);
        }
    }
}

/// Handle live `Update::PhoneCall` transitions:
/// - `Requested`: notify UI of incoming call (`incoming: true`) + send `phone.receivedCall`
/// - `Accepted`: complete outgoing DH handshake and call `phone.confirmCall` with `key_fingerprint`
/// - `Call`: compute 4 official E2EE verification emojis + extract WebRTC relay endpoints -> `Connected`
/// - `Discarded`: cleanly tear down call state -> `Ended`
pub async fn handle_phone_call_update(state: Arc<BackendState>, call: tl::enums::PhoneCall) {
    match call {
        tl::enums::PhoneCall::Requested(req) => {
            let peer_id = req.admin_id;
            let peer_title = state
                .peer_objects
                .read()
                .await
                .get(&peer_id)
                .and_then(|p| p.name())
                .map(str::to_owned)
                .unwrap_or_else(|| format!("User {peer_id}"));

            // Acknowledge ring receipt (`phone.receivedCall`) so caller sees "Ringing".
            let _ = state
                .client
                .invoke(&tl::functions::phone::ReceivedCall {
                    peer: tl::enums::InputPhoneCall::Call(tl::types::InputPhoneCall {
                        id: req.id,
                        access_hash: req.access_hash,
                    }),
                })
                .await;

            state.pending_calls.lock().await.insert(
                req.id,
                PendingCallDh {
                    call_id: req.id,
                    access_hash: req.access_hash,
                    peer_id,
                    peer_title: peer_title.clone(),
                    video: req.video,
                    is_outgoing: false,
                    dh_p: Vec::new(),
                    priv_exp: Vec::new(),
                    g_a: Vec::new(),
                    g_a_hash: req.g_a_hash,
                },
            );

            state.events.send(BackendEvent::CallStateChanged {
                call_id: req.id,
                access_hash: req.access_hash,
                peer_id,
                peer_title,
                video: req.video,
                phase: "Incoming".to_owned(),
                detail: Some(if req.video {
                    "Incoming Telegram Video Call".to_owned()
                } else {
                    "Incoming Telegram Voice Call".to_owned()
                }),
                incoming: true,
                emojis: Vec::new(),
                endpoints: Vec::new(),
            });
        }
        tl::enums::PhoneCall::Accepted(acc) => {
            let pending_opt = state.pending_calls.lock().await.get(&acc.id).cloned();
            let Some(pending) = pending_opt else {
                return;
            };
            if !validate_dh_public(&acc.g_b, &pending.dh_p) {
                tracing::warn!("Rejected unsafe g_b in PhoneCallAccepted {}", acc.id);
                return;
            }
            let auth_key = dh_modpow_256(&acc.g_b, &pending.priv_exp, &pending.dh_p);
            let fp = compute_key_fingerprint(&auth_key);
            let emojis = verification_emojis_from_bytes(&auth_key, &pending.g_a);

            let confirm = tl::functions::phone::ConfirmCall {
                peer: tl::enums::InputPhoneCall::Call(tl::types::InputPhoneCall {
                    id: acc.id,
                    access_hash: acc.access_hash,
                }),
                g_a: pending.g_a.clone(),
                key_fingerprint: fp,
                protocol: default_call_protocol(),
            };

            match state.client.invoke(&confirm).await {
                Ok(tl::enums::phone::PhoneCall::Call(confirmed)) => {
                    let endpoints = match confirmed.phone_call {
                        tl::enums::PhoneCall::Call(c) => extract_endpoints(&c.connections),
                        _ => Vec::new(),
                    };
                    let relay_count = endpoints.len();
                    state.events.send(BackendEvent::CallStateChanged {
                        call_id: acc.id,
                        access_hash: acc.access_hash,
                        peer_id: pending.peer_id,
                        peer_title: pending.peer_title,
                        video: acc.video,
                        phase: "Connected".to_owned(),
                        detail: Some(format!(
                            "E2EE Connected · {relay_count} WebRTC relay(s)"
                        )),
                        incoming: false,
                        emojis,
                        endpoints,
                    });
                }
                Err(err) => {
                    tracing::warn!("phone.confirmCall failed: {err}");
                }
            }
        }
        tl::enums::PhoneCall::Call(active) => {
            let pending_opt = state.pending_calls.lock().await.get(&active.id).cloned();
            let endpoints = extract_endpoints(&active.connections);
            let relay_count = endpoints.len();
            let (peer_id, peer_title, incoming, emojis) = if let Some(pending) = pending_opt {
                let emojis = if !pending.dh_p.is_empty()
                    && !pending.priv_exp.is_empty()
                    && validate_dh_public(&active.g_a_or_b, &pending.dh_p)
                {
                    let auth_key =
                        dh_modpow_256(&active.g_a_or_b, &pending.priv_exp, &pending.dh_p);
                    let g_a_for_emoji = if pending.is_outgoing {
                        &pending.g_a[..]
                    } else {
                        &active.g_a_or_b[..]
                    };
                    verification_emojis_from_bytes(&auth_key, g_a_for_emoji)
                } else {
                    Vec::new()
                };
                (
                    pending.peer_id,
                    pending.peer_title,
                    !pending.is_outgoing,
                    emojis,
                )
            } else {
                (active.admin_id, format!("User {}", active.admin_id), true, Vec::new())
            };

            state.events.send(BackendEvent::CallStateChanged {
                call_id: active.id,
                access_hash: active.access_hash,
                peer_id,
                peer_title,
                video: active.video,
                phase: "Connected".to_owned(),
                detail: Some(format!(
                    "E2EE Connected · {relay_count} WebRTC relay(s)"
                )),
                incoming,
                emojis,
                endpoints,
            });
        }
        tl::enums::PhoneCall::Discarded(disc) => {
            let pending = state.pending_calls.lock().await.remove(&disc.id);
            let reason_text = match disc.reason {
                Some(tl::enums::PhoneCallDiscardReason::Busy) => "Line busy",
                Some(tl::enums::PhoneCallDiscardReason::Missed) => "Missed call",
                Some(tl::enums::PhoneCallDiscardReason::Disconnect) => "Disconnected",
                _ => "Call ended",
            };
            state.events.send(BackendEvent::CallStateChanged {
                call_id: disc.id,
                access_hash: 0,
                peer_id: pending.as_ref().map_or(0, |p| p.peer_id),
                peer_title: pending.as_ref().map(|p| p.peer_title.clone()).unwrap_or_default(),
                video: disc.video,
                phase: "Ended".to_owned(),
                detail: Some(reason_text.to_owned()),
                incoming: pending.is_some_and(|p| !p.is_outgoing),
                emojis: Vec::new(),
                endpoints: Vec::new(),
            });
        }
        _ => {}
    }
}

/// Cleanly end or cancel an active MTProto call (`phone.discardCall`).
pub async fn discard_call(
    state: Arc<BackendState>,
    call_id: i64,
    access_hash: i64,
    duration_secs: i32,
    video: bool,
) {
    state.pending_calls.lock().await.remove(&call_id);
    if call_id != 0 {
        let req = tl::functions::phone::DiscardCall {
            video,
            peer: tl::enums::InputPhoneCall::Call(tl::types::InputPhoneCall {
                id: call_id,
                access_hash,
            }),
            duration: duration_secs.max(0),
            reason: tl::enums::PhoneCallDiscardReason::Hangup,
            connection_id: 0,
        };
        if let Err(err) = state.client.invoke(&req).await {
            tracing::warn!("phone.discardCall error: {err}");
        }
    }

    state.events.send(BackendEvent::CallStateChanged {
        call_id,
        access_hash,
        peer_id: 0,
        peer_title: String::new(),
        video,
        phase: "Ended".to_owned(),
        detail: Some("Call ended".to_owned()),
        incoming: false,
        emojis: Vec::new(),
        endpoints: Vec::new(),
    });
}

/// Submit a 1..=5 star Telegram call quality rating (`phone.setCallRating`).
pub async fn rate_call(
    state: Arc<BackendState>,
    call_id: i64,
    access_hash: i64,
    rating: i32,
    comment: String,
) {
    if call_id == 0 {
        return;
    }
    let req = tl::functions::phone::SetCallRating {
        user_initiative: true,
        peer: tl::enums::InputPhoneCall::Call(tl::types::InputPhoneCall {
            id: call_id,
            access_hash,
        }),
        rating: rating.clamp(1, 5),
        comment,
    };
    if state.client.invoke(&req).await.is_ok() {
        state.toast("Thanks for rating the call!", false);
    }
}
