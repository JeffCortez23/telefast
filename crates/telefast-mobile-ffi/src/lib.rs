//! Panic-safe C ABI bridge exposing `telefast-core` to Flutter (`dart:ffi`)
//! on Android (`libtelefast_mobile_ffi.so`), iOS (`libtelefast_mobile_ffi.a`),
//! and host integration tests.
//!
//! Architecture:
//! - Flutter calls [`telefast_init`] once with its sandboxed `AppPaths` roots.
//! - Flutter dispatches commands via [`telefast_send_command`] (JSON-encoded [`BackendCommand`]).
//! - A dedicated Dart background `Isolate` calls [`telefast_wait_event`] in a loop.
//!   Because [`telefast_wait_event`] blocks on `mpsc::Receiver::recv()`, idle CPU
//!   usage is 0% while event delivery is instant.

use std::ffi::{CStr, CString, c_char};
use std::path::PathBuf;
use std::ptr;
use std::sync::{Arc, Mutex, Once, OnceLock, mpsc};

use anyhow::{Context, Result};
use telefast_core::backend;
use telefast_core::config::AppConfig;
use telefast_core::model::{BackendCommand, BackendEvent, EventSender};
use telefast_core::paths::AppPaths;
use tokio::sync::mpsc::UnboundedSender;

struct BridgeRuntime {
    _rt: tokio::runtime::Runtime,
    cmd_tx: UnboundedSender<BackendCommand>,
    event_rx: Arc<Mutex<mpsc::Receiver<BackendEvent>>>,
}

static STATE: OnceLock<Mutex<Option<BridgeRuntime>>> = OnceLock::new();
static LAST_ERROR: OnceLock<Mutex<String>> = OnceLock::new();
static TRACING_INIT: Once = Once::new();

static CORE_VERSION_CSTR: &[u8] = concat!(env!("CARGO_PKG_VERSION"), "\0").as_bytes();

fn state_lock() -> &'static Mutex<Option<BridgeRuntime>> {
    STATE.get_or_init(|| Mutex::new(None))
}

fn set_last_error(msg: impl Into<String>) {
    let lock = LAST_ERROR.get_or_init(|| Mutex::new(String::new()));
    if let Ok(mut guard) = lock.lock() {
        *guard = msg.into();
    }
}

fn read_c_str(ptr: *const c_char, label: &str) -> Result<String> {
    if ptr.is_null() {
        anyhow::bail!("{label} pointer was null");
    }
    // SAFETY: Caller guarantees `ptr` is a valid NUL-terminated UTF-8 C string for the duration of the call.
    let cstr = unsafe { CStr::from_ptr(ptr) };
    let s = cstr
        .to_str()
        .with_context(|| format!("{label} was not valid UTF-8"))?;
    Ok(s.to_owned())
}

fn read_optional_c_str(ptr: *const c_char) -> Result<Option<String>> {
    if ptr.is_null() {
        return Ok(None);
    }
    // SAFETY: Caller guarantees `ptr` is a valid NUL-terminated UTF-8 C string for the duration of the call.
    let cstr = unsafe { CStr::from_ptr(ptr) };
    let s = cstr.to_str().context("optional string was not valid UTF-8")?;
    Ok((!s.trim().is_empty()).then(|| s.to_owned()))
}

fn init_inner(
    config_dir: String,
    data_dir: String,
    cache_dir: String,
    downloads_dir: String,
    api_id: i32,
    api_hash: Option<String>,
) -> Result<()> {
    TRACING_INIT.call_once(|| {
        let _ = tracing_subscriber::fmt()
            .with_max_level(tracing::Level::INFO)
            .with_ansi(false)
            .try_init();
    });

    // Shut down any previous instance cleanly (supports Flutter Hot Restart seamlessly).
    {
        let mut guard = state_lock()
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        if let Some(prev) = guard.take() {
            let _ = prev.cmd_tx.send(BackendCommand::Shutdown);
        }
    }

    let paths = AppPaths::from_roots(
        PathBuf::from(config_dir),
        PathBuf::from(data_dir),
        PathBuf::from(cache_dir),
        PathBuf::from(downloads_dir),
    );
    paths.ensure_dirs()?;

    let cfg = AppConfig::from_mobile_or_build(api_id, api_hash.as_deref())?;

    let rt = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(4)
        .enable_all()
        .build()
        .context("Failed to start Tokio runtime")?;

    let (event_tx, event_rx) = mpsc::channel();
    let event_sender = EventSender::new(event_tx);
    let cmd_tx = backend::spawn_backend(rt.handle(), cfg, paths, event_sender);

    let mut guard = state_lock()
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner());
    *guard = Some(BridgeRuntime {
        _rt: rt,
        cmd_tx,
        event_rx: Arc::new(Mutex::new(event_rx)),
    });
    Ok(())
}

/// Returns the static NUL-terminated crate version string. Do NOT free this pointer.
#[unsafe(no_mangle)]
pub extern "C" fn telefast_core_version() -> *const c_char {
    CORE_VERSION_CSTR.as_ptr().cast::<c_char>()
}

/// Returns the last error message as a newly allocated NUL-terminated UTF-8 string,
/// or null if no error has occurred. Caller MUST free with [`telefast_free_string`].
#[unsafe(no_mangle)]
pub extern "C" fn telefast_last_error() -> *mut c_char {
    let lock = LAST_ERROR.get_or_init(|| Mutex::new(String::new()));
    let msg = lock
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
        .clone();
    if msg.is_empty() {
        return ptr::null_mut();
    }
    CString::new(msg).map_or(ptr::null_mut(), CString::into_raw)
}

/// Initialize (or re-initialize on hot restart) the TeleFast Rust backend.
///
/// Returns `0` on success, `-1` on failure (check [`telefast_last_error`]).
#[unsafe(no_mangle)]
pub extern "C" fn telefast_init(
    config_dir: *const c_char,
    data_dir: *const c_char,
    cache_dir: *const c_char,
    downloads_dir: *const c_char,
    api_id: i32,
    api_hash: *const c_char,
) -> i32 {
    let res = std::panic::catch_unwind(|| -> Result<()> {
        let cfg_dir = read_c_str(config_dir, "config_dir")?;
        let dat_dir = read_c_str(data_dir, "data_dir")?;
        let cac_dir = read_c_str(cache_dir, "cache_dir")?;
        let dl_dir = read_c_str(downloads_dir, "downloads_dir")?;
        let hash = read_optional_c_str(api_hash)?;
        init_inner(cfg_dir, dat_dir, cac_dir, dl_dir, api_id, hash)
    });

    match res {
        Ok(Ok(())) => 0,
        Ok(Err(err)) => {
            set_last_error(format!("{err:#}"));
            -1
        }
        Err(_) => {
            set_last_error("Rust panic inside telefast_init");
            -1
        }
    }
}

/// Dispatch a JSON-encoded [`BackendCommand`] to the running Tokio backend.
///
/// Returns `0` on success, `-1` on error.
#[unsafe(no_mangle)]
pub extern "C" fn telefast_send_command(cmd_json: *const c_char) -> i32 {
    let res = std::panic::catch_unwind(|| -> Result<()> {
        let raw = read_c_str(cmd_json, "cmd_json")?;
        let cmd: BackendCommand =
            serde_json::from_str(&raw).context("Invalid BackendCommand JSON")?;
        let guard = state_lock()
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        let runtime = guard
            .as_ref()
            .context("TeleFast backend is not initialized")?;
        runtime
            .cmd_tx
            .send(cmd)
            .map_err(|_| anyhow::anyhow!("TeleFast backend channel is closed"))?;
        Ok(())
    });

    match res {
        Ok(Ok(())) => 0,
        Ok(Err(err)) => {
            set_last_error(format!("{err:#}"));
            -1
        }
        Err(_) => {
            set_last_error("Rust panic inside telefast_send_command");
            -1
        }
    }
}

/// Block until the next [`BackendEvent`] arrives (0% idle CPU) and return it as a
/// newly allocated NUL-terminated JSON string.
///
/// Returns null when the backend shuts down or is not initialized.
/// Caller MUST free non-null pointers with [`telefast_free_string`].
#[unsafe(no_mangle)]
pub extern "C" fn telefast_wait_event() -> *mut c_char {
    let res = std::panic::catch_unwind(|| -> Option<String> {
        let rx_arc = {
            let guard = state_lock()
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            guard.as_ref().map(|rt| Arc::clone(&rt.event_rx))
        }?;

        let rx = rx_arc
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        let event = rx.recv().ok()?;
        match serde_json::to_string(&event) {
            Ok(json) => Some(json),
            Err(err) => {
                set_last_error(format!("Failed to serialize BackendEvent: {err}"));
                None
            }
        }
    });

    match res {
        Ok(Some(json)) => CString::new(json).map_or(ptr::null_mut(), CString::into_raw),
        Ok(None) => ptr::null_mut(),
        Err(_) => {
            set_last_error("Rust panic inside telefast_wait_event");
            ptr::null_mut()
        }
    }
}

/// Gracefully shut down the active TeleFast backend and release its Tokio runtime.
#[unsafe(no_mangle)]
pub extern "C" fn telefast_shutdown() -> i32 {
    let res = std::panic::catch_unwind(|| {
        let mut guard = state_lock()
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        if let Some(rt) = guard.take() {
            let _ = rt.cmd_tx.send(BackendCommand::Shutdown);
        }
    });
    if res.is_ok() { 0 } else { -1 }
}

/// Free a string previously returned by [`telefast_wait_event`] or [`telefast_last_error`].
///
/// # Safety
/// `ptr` must either be null or a pointer previously returned by this library.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn telefast_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        // SAFETY: `ptr` was allocated via `CString::into_raw` in this library.
        let _ = unsafe { CString::from_raw(ptr) };
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use telefast_core::model::{AuthState, DialogSummary, PeerKindTag};

    #[test]
    fn core_version_is_valid_utf8() {
        let ptr = telefast_core_version();
        assert!(!ptr.is_null());
        // SAFETY: Static NUL-terminated ASCII version string.
        let version = unsafe { CStr::from_ptr(ptr) }.to_str().expect("utf8");
        assert!(!version.is_empty());
    }

    #[test]
    fn command_and_event_json_roundtrip() {
        let cmd = BackendCommand::SendText {
            chat_id: 42,
            topic_id: None,
            text: "Hola desde Flutter 🚀".to_owned(),
            reply_to: Some(7),
            silent: true,
            schedule_date: Some(1_800_000_000),
        };
        let encoded = serde_json::to_string(&cmd).expect("serialize cmd");
        assert!(encoded.contains(r#""type":"SendText""#));
        let decoded: BackendCommand = serde_json::from_str(&encoded).expect("deserialize cmd");
        match decoded {
            BackendCommand::SendText {
                chat_id,
                text,
                reply_to,
                silent,
                schedule_date,
                ..
            } => {
                assert_eq!(chat_id, 42);
                assert_eq!(text, "Hola desde Flutter 🚀");
                assert_eq!(reply_to, Some(7));
                assert!(silent);
                assert_eq!(schedule_date, Some(1_800_000_000));
            }
            other => panic!("unexpected command: {other:?}"),
        }

        // Verify Phase 3 & Phase 4 commands serialize cleanly for Flutter FFI
        let p34_cmds = [
            BackendCommand::LoadAllStories,
            BackendCommand::LoadAccounts,
            BackendCommand::AddAccount,
            BackendCommand::SwitchAccount { slot_id: 1 },
            BackendCommand::LoadScheduledMessages { chat_id: 42 },
            BackendCommand::LoadCustomEmojis {
                document_ids: vec![5368324170671202286],
            },
            BackendCommand::LoadSecretChats,
            BackendCommand::StartSecretChat { peer_id: 99 },
            BackendCommand::SendSecretMessage {
                secret_chat_id: 7,
                text: "E2EE".to_owned(),
            },
            BackendCommand::SetSecretChatTtl {
                secret_chat_id: 7,
                ttl_secs: 30,
            },
            BackendCommand::AcceptCall {
                call_id: 11,
                access_hash: 22,
                video: true,
            },
            BackendCommand::RateCall {
                call_id: 11,
                access_hash: 22,
                rating: 5,
                comment: "Crystal clear".to_owned(),
            },
            BackendCommand::OpenBotWebApp {
                bot_peer_id: 123,
                chat_peer_id: Some(123),
                url: Some("https://example.com".to_owned()),
                start_param: None,
                is_dark: true,
                bg_hex: "#1C1C1E".to_owned(),
                text_hex: "#FFFFFF".to_owned(),
                accent_hex: "#007AFF".to_owned(),
            },
            BackendCommand::LoadCloudThemes,
            BackendCommand::SetChatTheme {
                chat_id: 42,
                emoticon: Some("❤️".to_owned()),
            },
        ];
        for c in p34_cmds {
            let raw = serde_json::to_string(&c).expect("serialize phase 3/4 cmd");
            let _: BackendCommand = serde_json::from_str(&raw).expect("roundtrip phase 3/4 cmd");
        }

        let evt = BackendEvent::DialogsBatch {
            dialogs: vec![DialogSummary {
                peer_id: 1001,
                title: "TeleFast Mobile".to_owned(),
                peer_kind: PeerKindTag::Group,
                ..Default::default()
            }],
            complete: true,
        };
        let evt_json = serde_json::to_string(&evt).expect("serialize event");
        assert!(evt_json.contains(r#""type":"DialogsBatch""#));

        let auth_evt = BackendEvent::AuthStateChanged(AuthState::CodeInput {
            phone: "+51999888777".to_owned(),
        });
        let auth_json = serde_json::to_string(&auth_evt).expect("serialize auth event");
        assert!(auth_json.contains(r#""type":"AuthStateChanged""#));
        assert!(auth_json.contains(r#""type":"CodeInput""#));
    }

    #[test]
    fn null_pointers_are_handled_without_panicking() {
        assert_eq!(telefast_send_command(ptr::null()), -1);
        let err_ptr = telefast_last_error();
        assert!(!err_ptr.is_null());
        // SAFETY: Pointer came from `telefast_last_error`.
        unsafe { telefast_free_string(err_ptr) };
        // SAFETY: Null pointer is explicitly ignored.
        unsafe { telefast_free_string(ptr::null_mut()) };
    }
}
