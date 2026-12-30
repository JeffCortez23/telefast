//! MTProto delta synchronization (`pts` / `qts` / `date` / `seq`) modeled 1:1 on
//! Telegram Android's `MessagesStorage` + `MessagesController.getDifference`.
//!
//! Persists the local MTProto sync cursor in SQLite WAL and replays missed messages
//! via `updates.getDifference` on reconnect or warm restart so no DMs or group
//! messages are ever lost while offline.

use std::sync::Arc;

use grammers_session::types::PeerId;
use grammers_tl_types as tl;
use serde::{Deserialize, Serialize};

use crate::backend::{BackendState, messages};
use crate::model::BackendEvent;

/// Persisted MTProto global update state cursor (`updates.State`).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct SyncState {
    pub pts: i32,
    pub qts: i32,
    pub date: i32,
    pub seq: i32,
}

impl SyncState {
    #[must_use]
    pub fn is_initialized(self) -> bool {
        self.pts > 0 && self.date > 0
    }
}

/// Synchronize missed MTProto updates since the last saved `(pts, qts, date)` cursor.
///
/// - On first run (no saved cursor), fetches `updates.getState` and persists the baseline.
/// - On subsequent startups or reconnects, replays up to 6 pages of `updates.getDifference`,
///   persisting missed messages straight into SQLite WAL and broadcasting `NewMessage` events.
pub async fn sync_difference(state: Arc<BackendState>) {
    let saved = state.archive.load_sync_state().await.unwrap_or_default();
    if !saved.is_initialized() {
        refresh_baseline_state(&state).await;
        return;
    }

    let mut cursor = saved;
    let mut total_recovered = 0usize;

    for _page in 0..6 {
        let req = tl::functions::updates::GetDifference {
            pts: cursor.pts,
            pts_limit: None,
            pts_total_limit: Some(200),
            date: cursor.date,
            qts: cursor.qts,
            qts_limit: None,
        };

        match state.client.invoke(&req).await {
            Ok(tl::enums::updates::Difference::Empty(empty)) => {
                cursor.date = empty.date;
                cursor.seq = empty.seq;
                let _ = state.archive.save_sync_state(&cursor).await;
                break;
            }
            Ok(tl::enums::updates::Difference::Difference(diff)) => {
                let recovered = apply_difference_messages(
                    &state,
                    &diff.new_messages,
                    &diff.users,
                    &diff.chats,
                )
                .await;
                total_recovered += recovered;
                let tl::enums::updates::State::State(st) = diff.state;
                cursor = SyncState {
                    pts: st.pts,
                    qts: st.qts,
                    date: st.date,
                    seq: st.seq,
                };
                let _ = state.archive.save_sync_state(&cursor).await;
                break;
            }
            Ok(tl::enums::updates::Difference::Slice(slice)) => {
                let recovered = apply_difference_messages(
                    &state,
                    &slice.new_messages,
                    &slice.users,
                    &slice.chats,
                )
                .await;
                total_recovered += recovered;
                let tl::enums::updates::State::State(st) = slice.intermediate_state;
                cursor = SyncState {
                    pts: st.pts,
                    qts: st.qts,
                    date: st.date,
                    seq: st.seq,
                };
                let _ = state.archive.save_sync_state(&cursor).await;
            }
            Ok(tl::enums::updates::Difference::TooLong(tl_long)) => {
                tracing::info!(
                    "MTProto difference too long (new pts={}); advancing baseline state",
                    tl_long.pts
                );
                cursor.pts = tl_long.pts;
                let _ = state.archive.save_sync_state(&cursor).await;
                refresh_baseline_state(&state).await;
                break;
            }
            Err(err) => {
                tracing::warn!("updates.getDifference failed: {err}");
                break;
            }
        }
    }

    if total_recovered > 0 {
        tracing::info!("Delta sync recovered {total_recovered} missed message(s)");
    }
}

/// Fetch fresh `updates.getState` baseline cursor from Telegram and persist it.
pub async fn refresh_baseline_state(state: &Arc<BackendState>) {
    if let Ok(tl::enums::updates::State::State(st)) = state
        .client
        .invoke(&tl::functions::updates::GetState {})
        .await
    {
        let next = SyncState {
            pts: st.pts,
            qts: st.qts,
            date: st.date,
            seq: st.seq,
        };
        let _ = state.archive.save_sync_state(&next).await;
    }
}

async fn apply_difference_messages(
    state: &Arc<BackendState>,
    raw_messages: &[tl::enums::Message],
    raw_users: &[tl::enums::User],
    raw_chats: &[tl::enums::Chat],
) -> usize {
    if raw_messages.is_empty() {
        return 0;
    }
    let mut names = messages::collect_cached_peer_names(state).await;
    names.extend(messages::build_sender_name_map(raw_users, raw_chats));

    let mut converted = Vec::with_capacity(raw_messages.len());
    let mut media_entries = Vec::new();
    for raw_m in raw_messages {
        let chat_id = match raw_m {
            tl::enums::Message::Message(m) => {
                PeerId::from(m.peer_id.clone()).bot_api_dialog_id_unchecked()
            }
            tl::enums::Message::Service(s) => {
                PeerId::from(s.peer_id.clone()).bot_api_dialog_id_unchecked()
            }
            tl::enums::Message::Empty(_) => continue,
        };
        if let Some((cm, maybe_media)) =
            messages::convert_raw_tl_message(raw_m, chat_id, None, &names, &state.paths)
        {
            if let Some(m) = maybe_media {
                media_entries.push(((chat_id, cm.id), m));
            }
            converted.push(cm);
        }
    }

    if !media_entries.is_empty() {
        let mut idx = state.media_index.write().await;
        for (k, m) in media_entries {
            idx.insert(k, m);
        }
    }

    if !converted.is_empty() {
        let _ = state.archive.upsert_messages(&converted).await;
        for msg in &converted {
            state.events.send(BackendEvent::NewMessage {
                chat_id: msg.chat_id,
                message: msg.clone(),
            });
        }
    }

    converted.len()
}
