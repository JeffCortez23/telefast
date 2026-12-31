use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

use grammers_client::peer::Peer;
use grammers_client::sender::UpdatesConfiguration;
use grammers_client::update::Update;
use grammers_session::types::PeerId;
use grammers_session::updates::UpdatesLike;
use grammers_tl_types as tl;
use tokio::sync::mpsc;

use crate::backend::{BackendState, calls, media, messages, secret_chats};
use crate::model::{BackendEvent, MediaKind};

/// Self-healing live MTProto update stream handling `NewMessage`, `MessageEdited`,
/// `MessageDeleted`, and cross-device read state updates (`ReadHistoryInbox` /
/// `ReadChannelInbox`), keeping SQLite and the UI synchronized in real time.
///
/// Uses `catch_up: false` because TeleFast already synchronizes the full dialog list
/// via `iter_dialogs()` on boot; loading hundreds of stale channel states into
/// `MessageBoxes` with `catch_up: true` would block live socket delivery behind
/// hundreds of sequential `updates.getChannelDifference` calls.
///
/// A dedicated proxy forwarder keeps `SenderPool`'s `updates_rx` alive across transient
/// RPC errors so a single broken channel or network blip can never kill live updates.
pub fn spawn_updates_loop(state: Arc<BackendState>, mut updates_rx: mpsc::Receiver<UpdatesLike>) {
    tokio::spawn(async move {
        let active_tx: Arc<std::sync::Mutex<Option<mpsc::Sender<UpdatesLike>>>> =
            Arc::new(std::sync::Mutex::new(None));
        let pool_closed = Arc::new(AtomicBool::new(false));

        let forward_tx = Arc::clone(&active_tx);
        let forward_closed = Arc::clone(&pool_closed);
        tokio::spawn(async move {
            while let Some(item) = updates_rx.recv().await {
                let maybe_tx = forward_tx.lock().ok().and_then(|guard| guard.clone());
                if let Some(tx) = maybe_tx {
                    let _ = tx.try_send(item);
                }
            }
            forward_closed.store(true, Ordering::SeqCst);
            if let Ok(mut guard) = forward_tx.lock() {
                *guard = None;
            }
        });

        loop {
            if pool_closed.load(Ordering::SeqCst) {
                break;
            }

            let (proxy_tx, proxy_rx) = mpsc::channel(1024);
            if let Ok(mut guard) = active_tx.lock() {
                *guard = Some(proxy_tx);
            }

            let config = UpdatesConfiguration { catch_up: false };
            let mut stream = match state.client.stream_updates(proxy_rx, config).await {
                Ok(s) => s,
                Err(err) => {
                    tracing::warn!(
                        "Failed to initialize MTProto update stream: {err}; retrying in 2s"
                    );
                    tokio::time::sleep(Duration::from_secs(2)).await;
                    continue;
                }
            };
            tracing::info!("MTProto live update stream active");

            loop {
                match stream.next().await {
                    Ok(Update::NewMessage(msg)) => {
                        handle_new_message(&state, msg).await;
                    }
                    Ok(Update::MessageEdited(msg)) => {
                        let chat_id = msg.peer_id().bot_api_dialog_id_unchecked();
                        if let Some(m) = msg.media() {
                            state.media_index.write().await.insert((chat_id, msg.id()), m);
                        }
                        let cm = messages::convert_message(&msg, chat_id, None, &state.paths);
                        let _ = state.archive.upsert_messages(std::slice::from_ref(&cm)).await;
                        state.events.send(BackendEvent::MessageEdited {
                            chat_id,
                            message: cm,
                        });
                    }
                    Ok(Update::MessageDeleted(del)) => {
                        let chat_id = del
                            .channel_id()
                            .and_then(PeerId::channel)
                            .map(|p| p.bot_api_dialog_id_unchecked());
                        let ids = del.into_messages();
                        let _ = state.archive.delete_messages(chat_id, &ids).await;
                        state.events.send(BackendEvent::MessagesDeleted {
                            chat_id,
                            message_ids: ids,
                        });
                    }
                    Ok(Update::Raw(raw)) => {
                        handle_raw_update(&state, raw.raw);
                    }
                    Ok(_) => {}
                    Err(err) => {
                        if pool_closed.load(Ordering::SeqCst) {
                            tracing::info!("MTProto updates stream closed on shutdown");
                            return;
                        }
                        tracing::warn!(
                            "MTProto updates stream interrupted ({err}); restarting cleanly"
                        );
                        break;
                    }
                }
            }

            tokio::time::sleep(Duration::from_millis(1500)).await;
        }
    });
}

async fn handle_new_message(state: &Arc<BackendState>, msg: grammers_client::update::Message) {
    let chat_id = msg.peer_id().bot_api_dialog_id_unchecked();
    if let Ok(Some(peer_ref)) = msg.peer_ref().await {
        state.cached_peers.write().await.insert(chat_id, peer_ref);
    }
    if let Some(m) = msg.media() {
        state.media_index.write().await.insert((chat_id, msg.id()), m);
    }
    let names = if msg.action().is_some() {
        messages::collect_cached_peer_names(state).await
    } else {
        std::collections::HashMap::new()
    };
    let mut cm = messages::convert_message_with_names(&msg, chat_id, None, &names, &state.paths);

    // Enrich sender name for shortened DM updates (`UpdateShortMessage`) where Telegram omits user objects.
    if !cm.outgoing
        && cm.sender_name == "User"
        && let Some(peer) = state.peer_objects.read().await.get(&chat_id).cloned()
    {
        let resolved = match peer {
            Peer::User(u) => {
                let full = u.full_name();
                if full.trim().is_empty() {
                    u.username().map(|un| format!("@{un}"))
                } else {
                    Some(full)
                }
            }
            other => other.name().map(str::to_owned),
        };
        if let Some(name) = resolved {
            cm.sender_name = name;
        }
    }

    tracing::info!(
        "Live message received in chat {chat_id} (msg_id={}, out={})",
        cm.id,
        cm.outgoing
    );

    let _ = state.archive.upsert_messages(std::slice::from_ref(&cm)).await;

    // Only auto-download live media for the currently open chat so
    // background channel traffic never starves active chat downloads.
    let is_active = state.active_chat_id.load(Ordering::Relaxed) == chat_id;
    let preview_kind = if is_active {
        match &cm.media {
            MediaKind::Photo { local_path: None, .. }
            | MediaKind::Sticker { local_path: None, .. } => Some(false),
            MediaKind::Video { thumb_path: None, .. } => Some(true),
            MediaKind::Document {
                mime_type,
                thumb_path: None,
                ..
            } if mime_type.starts_with("image/") => Some(true),
            _ => None,
        }
    } else {
        None
    };
    let mid = cm.id;
    state.events.send(BackendEvent::NewMessage {
        chat_id,
        message: cm,
    });

    if let Some(is_thumb) = preview_kind {
        let st = Arc::clone(state);
        tokio::spawn(async move {
            if is_thumb {
                media::download_message_thumb(st, chat_id, mid).await;
            } else {
                media::download_message_media(st, chat_id, mid, None).await;
            }
        });
    }
}

fn handle_raw_update(state: &Arc<BackendState>, raw: tl::enums::Update) {
    match raw {
        tl::enums::Update::ReadHistoryInbox(r) => {
            let chat_id = PeerId::from(r.peer).bot_api_dialog_id_unchecked();
            state.events.send(BackendEvent::DialogRead {
                chat_id,
                unread_count: r.still_unread_count.max(0),
            });
        }
        tl::enums::Update::ReadChannelInbox(r) => {
            if let Some(pid) = PeerId::channel(r.channel_id) {
                state.events.send(BackendEvent::DialogRead {
                    chat_id: pid.bot_api_dialog_id_unchecked(),
                    unread_count: r.still_unread_count.max(0),
                });
            }
        }
        tl::enums::Update::Encryption(enc) => {
            let st = Arc::clone(state);
            tokio::spawn(async move {
                secret_chats::handle_encryption_update(st, enc.chat).await;
            });
        }
        tl::enums::Update::NewEncryptedMessage(enc_msg) => {
            let st = Arc::clone(state);
            tokio::spawn(async move {
                secret_chats::handle_new_encrypted_message(st, enc_msg.message).await;
            });
        }
        tl::enums::Update::PhoneCall(pc) => {
            let st = Arc::clone(state);
            tokio::spawn(async move {
                calls::handle_phone_call_update(st, pc.phone_call).await;
            });
        }
        tl::enums::Update::PhoneCallSignalingData(sig) => {
            tracing::debug!(
                "Received WebRTC call signaling packet ({} bytes) for call {}",
                sig.data.len(),
                sig.phone_call_id
            );
        }
        _ => {}
    }
}
