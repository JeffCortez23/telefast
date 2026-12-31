use std::collections::HashSet;
use std::sync::Arc;
use std::sync::atomic::Ordering;

use grammers_client::peer::{Dialog, Peer};
use grammers_session::types::{PeerId, PeerRef};
use grammers_tl_types as tl;

use crate::backend::{BackendState, media, messages};
use crate::model::{BackendEvent, ChatFolder, DialogSummary, ForumTopic, PeerKindTag};

/// Progressively synchronize **all** Telegram dialogs (NO artificial 150 cap),
/// folders (`GetDialogFilters`), avatars, and top-8 chat prefetches.
///
/// Batch-updates `cached_peers` once per batch to avoid lock contention, and
/// launches sticker pack loading ONLY AFTER initial dialogs finish syncing so
/// startup never contends for the MTProto socket.
pub fn spawn_load_dialogs(state: Arc<BackendState>) {
    tokio::spawn(async move {
        // Fetch real Telegram folders concurrently with initial dialog sync.
        let st_folders = Arc::clone(&state);
        tokio::spawn(async move {
            load_folders(st_folders).await;
        });

        let mut all_dialogs: Vec<DialogSummary> = Vec::new();
        let mut seen_ids: HashSet<i64> = HashSet::new();
        let mut peer_batch: Vec<(i64, PeerRef, Peer)> = Vec::new();
        let mut avatars_spawned = 0usize;
        let mut last_emitted = 0usize;
        let mut saved_30 = false;
        let mut saved_80 = false;
        let mut early_prefetched = false;

        let mut iter = state.client.iter_dialogs();
        loop {
            match iter.next().await {
                Ok(Some(dialog)) => {
                    let (summary, peer_ref, peer_obj) = convert_dialog(&dialog, &state.paths);
                    if seen_ids.insert(summary.peer_id) {
                        // Spawn avatar downloads only for the top 12 dialogs during startup
                        // (viewport on-demand `FetchAvatar` handles any scrolled row) so
                        // `messages.getHistory` gets maximum socket throughput.
                        if avatars_spawned < 12 && summary.avatar_path.is_none() {
                            avatars_spawned += 1;
                            let st_av = Arc::clone(&state);
                            let pid = summary.peer_id;
                            let p_clone = peer_obj.clone();
                            tokio::spawn(async move {
                                media::download_peer_avatar(st_av, pid, p_clone).await;
                            });
                        }
                        peer_batch.push((summary.peer_id, peer_ref, peer_obj));
                        all_dialogs.push(summary);
                    }

                    let count = all_dialogs.len();
                    let should_emit = count == 20
                        || count == 50
                        || count == 100
                        || (count > 100 && count.saturating_sub(last_emitted) >= 150);

                    if should_emit {
                        flush_peer_batch(&state, &mut peer_batch).await;
                        last_emitted = count;
                        state.events.send(BackendEvent::DialogsBatch {
                            dialogs: all_dialogs.clone(),
                            complete: false,
                        });
                        // Prefetch top 8 recent chats early (right after the first 20 dialogs arrive)
                        // so opening any recent chat paints from SQLite WAL in <1ms immediately.
                        if !early_prefetched && count >= 20 {
                            early_prefetched = true;
                            let prefetch_ids: Vec<i64> = all_dialogs
                                .iter()
                                .filter(|d| !d.archived && !d.is_forum)
                                .take(8)
                                .map(|d| d.peer_id)
                                .collect();
                            let st_pre = Arc::clone(&state);
                            tokio::spawn(async move {
                                for chat_id in prefetch_ids {
                                    // Pause prefetch completely while the user is viewing a chat
                                    // so the active chat has 100% dedicated MTProto bandwidth.
                                    while st_pre.active_chat_id.load(Ordering::Relaxed) != 0 {
                                        tokio::time::sleep(std::time::Duration::from_millis(400))
                                            .await;
                                    }
                                    messages::prefetch_chat_messages(&st_pre, chat_id).await;
                                }
                            });
                        }
                    }

                    if !saved_30 && count >= 30 {
                        saved_30 = true;
                        let snap = all_dialogs.clone();
                        let arch = Arc::clone(&state.archive);
                        tokio::spawn(async move {
                            let _ = arch.upsert_dialogs(&snap).await;
                        });
                    } else if !saved_80 && count >= 80 {
                        saved_80 = true;
                        let snap = all_dialogs.clone();
                        let arch = Arc::clone(&state.archive);
                        tokio::spawn(async move {
                            let _ = arch.upsert_dialogs(&snap).await;
                        });
                    }
                }
                Ok(None) => break,
                Err(err) => {
                    tracing::warn!("Dialog iteration stopped early: {err}");
                    break;
                }
            }
        }

        // Also fetch Archived folder (folder_id = 1) so archived chats are always available.
        let archived = fetch_archived_dialogs(&state, &mut seen_ids, &mut peer_batch).await;
        all_dialogs.extend(archived);

        flush_peer_batch(&state, &mut peer_batch).await;

        // Sort: pinned first, then most recent message timestamp descending.
        sort_dialogs(&mut all_dialogs);

        state.events.send(BackendEvent::DialogsBatch {
            dialogs: all_dialogs.clone(),
            complete: true,
        });

        // Persist complete dialog list to SQLite archive.
        if let Err(err) = state.archive.upsert_dialogs(&all_dialogs).await {
            tracing::warn!("Failed to persist dialogs to SQLite: {err}");
        }

        // Launch sticker pack loading & active Telegram Stories ONLY AFTER initial dialogs
        // sync has completed so startup never contends for the MTProto socket!
        if !state.stickers_started.swap(true, Ordering::SeqCst) {
            media::spawn_load_stickers(Arc::clone(&state));
        }
        let st_stories = Arc::clone(&state);
        tokio::spawn(async move {
            crate::backend::stories::load_all_stories(st_stories).await;
        });
        let st_themes = Arc::clone(&state);
        tokio::spawn(async move {
            crate::backend::themes::load_cloud_themes(st_themes).await;
        });

        // Fallback prefetch if account had fewer than 20 dialogs.
        if !early_prefetched {
            let prefetch_ids: Vec<i64> = all_dialogs
                .iter()
                .filter(|d| !d.archived && !d.is_forum)
                .take(8)
                .map(|d| d.peer_id)
                .collect();
            let st_pre = Arc::clone(&state);
            tokio::spawn(async move {
                for chat_id in prefetch_ids {
                    messages::prefetch_chat_messages(&st_pre, chat_id).await;
                }
            });
        }
    });
}

async fn flush_peer_batch(state: &BackendState, batch: &mut Vec<(i64, PeerRef, Peer)>) {
    if batch.is_empty() {
        return;
    }
    let items = std::mem::take(batch);
    {
        let mut peers_guard = state.cached_peers.write().await;
        for (id, peer_ref, _) in &items {
            peers_guard.insert(*id, *peer_ref);
        }
    }
    {
        let mut obj_guard = state.peer_objects.write().await;
        for (id, _, peer) in items {
            obj_guard.insert(id, peer);
        }
    }
}

pub fn sort_dialogs(dialogs: &mut [DialogSummary]) {
    dialogs.sort_by(|a, b| {
        b.pinned
            .cmp(&a.pinned)
            .then_with(|| b.last_message_date.cmp(&a.last_message_date))
            .then_with(|| a.peer_id.cmp(&b.peer_id))
    });
}

async fn fetch_archived_dialogs(
    state: &BackendState,
    seen_ids: &mut HashSet<i64>,
    peer_batch: &mut Vec<(i64, PeerRef, Peer)>,
) -> Vec<DialogSummary> {
    let mut archived = Vec::new();
    let req = tl::functions::messages::GetDialogs {
        exclude_pinned: false,
        folder_id: Some(1),
        offset_date: 0,
        offset_id: 0,
        offset_peer: tl::enums::InputPeer::Empty,
        limit: 100,
        hash: 0,
    };
    let Ok(resp) = state.client.invoke(&req).await else {
        return archived;
    };
    let (raw_dialogs, raw_messages, raw_users, raw_chats) = match resp {
        tl::enums::messages::Dialogs::Dialogs(d) => (d.dialogs, d.messages, d.users, d.chats),
        tl::enums::messages::Dialogs::Slice(d) => (d.dialogs, d.messages, d.users, d.chats),
        tl::enums::messages::Dialogs::NotModified(_) => return archived,
    };

    let mut users_map = std::collections::HashMap::new();
    for u in raw_users {
        let peer = Peer::User(grammers_client::peer::User::from_raw(&state.client, u));
        users_map.insert(peer.id(), peer);
    }
    for c in raw_chats {
        let peer = Peer::from_raw(&state.client, c);
        users_map.insert(peer.id(), peer);
    }

    for dlg in raw_dialogs {
        let tl::enums::Dialog::Dialog(d) = dlg else {
            continue;
        };
        let pid = PeerId::from(d.peer.clone());
        let Some(peer) = users_map.get(&pid).cloned() else {
            continue;
        };
        let bot_id = peer.id().bot_api_dialog_id_unchecked();
        if !seen_ids.insert(bot_id) {
            continue;
        }
        let peer_ref = peer
            .to_ref()
            .await
            .ok()
            .flatten()
            .unwrap_or_else(|| peer.id().to_ambient_ref());
        let last_msg = raw_messages.iter().find(|m| m.id() == d.top_message);
        let mut summary = build_summary_from_peer(&peer, peer_ref, &state.paths);
        let (last_text, last_date) = match last_msg {
            Some(tl::enums::Message::Message(m)) => (
                summarize_raw_message_text(&m.message, m.media.as_ref()),
                i64::from(m.date),
            ),
            Some(tl::enums::Message::Service(m)) => (
                messages::format_service_action(
                    &m.action,
                    &summary.title,
                    m.from_id.as_ref().map(|p| match p {
                        tl::enums::Peer::User(u) => u.user_id,
                        tl::enums::Peer::Chat(c) => c.chat_id,
                        tl::enums::Peer::Channel(ch) => ch.channel_id,
                    }),
                    &std::collections::HashMap::new(),
                ),
                i64::from(m.date),
            ),
            _ => (String::new(), 0),
        };
        summary.archived = true;
        summary.pinned = d.pinned;
        summary.unread_count = d.unread_count;
        summary.muted = is_notify_muted(&d.notify_settings);
        summary.last_message_id = d.top_message;
        summary.last_message_text = last_text;
        summary.last_message_date = last_date;
        peer_batch.push((bot_id, peer_ref, peer));
        archived.push(summary);
    }

    archived
}

fn convert_dialog(
    dialog: &Dialog,
    paths: &crate::paths::AppPaths,
) -> (DialogSummary, PeerRef, Peer) {
    let peer = dialog.peer().clone();
    let peer_ref = dialog.peer_ref();
    let mut summary = build_summary_from_peer(&peer, peer_ref, paths);

    if let tl::enums::Dialog::Dialog(raw) = &dialog.raw {
        summary.pinned = raw.pinned;
        summary.unread_count = raw.unread_count;
        summary.archived = raw.folder_id == Some(1);
        summary.muted = is_notify_muted(&raw.notify_settings);
        summary.last_message_id = raw.top_message;
    }

    if let Some(msg) = &dialog.last_message {
        summary.last_message_id = msg.id();
        summary.last_message_date = msg.date().as_second();
        summary.last_message_text = summarize_message(msg, &summary.title);
    }

    (summary, peer_ref, peer)
}

fn build_summary_from_peer(
    peer: &Peer,
    peer_ref: PeerRef,
    paths: &crate::paths::AppPaths,
) -> DialogSummary {
    let bot_id = peer.id().bot_api_dialog_id_unchecked();
    let avatar = paths.avatar_path(bot_id);
    let avatar_path = avatar.exists().then_some(avatar);

    let (peer_kind, title, username, is_forum, is_contact, is_bot, is_verified, online, members) =
        match peer {
            Peer::User(u) => {
                let title = if u.is_self() {
                    "Saved Messages".to_owned()
                } else {
                    let full = u.full_name();
                    if full.trim().is_empty() {
                        u.username()
                            .map(|un| format!("@{un}"))
                            .unwrap_or_else(|| "Deleted Account".to_owned())
                    } else {
                        full
                    }
                };
                let online = matches!(u.status(), tl::enums::UserStatus::Online(_));
                (
                    PeerKindTag::User,
                    title,
                    u.username().map(str::to_owned),
                    false,
                    u.contact() || u.mutual_contact(),
                    u.is_bot(),
                    u.verified(),
                    online,
                    None,
                )
            }
            Peer::Group(g) => {
                let (is_forum, is_verified, members) = match &g.raw {
                    tl::enums::Chat::Channel(ch) => (ch.forum, ch.verified, ch.participants_count),
                    tl::enums::Chat::Chat(ch) => (false, false, Some(ch.participants_count)),
                    _ => (false, false, None),
                };
                (
                    PeerKindTag::Group,
                    g.title().unwrap_or("Group").to_owned(),
                    g.username().map(str::to_owned),
                    is_forum,
                    false,
                    false,
                    is_verified,
                    false,
                    members,
                )
            }
            Peer::Channel(c) => (
                PeerKindTag::Channel,
                c.title().to_owned(),
                c.username().map(str::to_owned),
                c.raw.forum,
                false,
                false,
                c.raw.verified,
                false,
                c.raw.participants_count,
            ),
            Peer::Community(c) => (
                PeerKindTag::Group,
                c.title().to_owned(),
                None,
                false,
                false,
                false,
                false,
                false,
                None,
            ),
        };

    DialogSummary {
        peer_id: bot_id,
        access_hash: peer_ref.auth.hash(),
        peer_kind,
        title,
        username,
        last_message_text: String::new(),
        last_message_id: 0,
        last_message_date: 0,
        unread_count: 0,
        pinned: false,
        archived: false,
        muted: false,
        is_forum,
        is_contact,
        is_bot,
        is_verified,
        online,
        members_count: members,
        avatar_path,
    }
}

fn is_notify_muted(settings: &tl::enums::PeerNotifySettings) -> bool {
    let tl::enums::PeerNotifySettings::Settings(s) = settings;
    if s.silent == Some(true) {
        return true;
    }
    if let Some(until) = s.mute_until {
        let now = jiff::Timestamp::now().as_second();
        return i64::from(until) > now;
    }
    false
}

fn summarize_message(msg: &grammers_client::message::Message, dialog_title: &str) -> String {
    if let Some(action) = msg.action() {
        let actor_id = msg.sender_id().and_then(|id| id.bare_id());
        let actor_name = msg
            .sender()
            .and_then(messages::peer_display_name)
            .unwrap_or_else(|| dialog_title.to_owned());
        return messages::format_service_action(
            action,
            &actor_name,
            actor_id,
            &std::collections::HashMap::new(),
        );
    }
    let text = msg.text().trim();
    if !text.is_empty() {
        return text.replace('\n', " ");
    }
    match msg.media() {
        Some(grammers_client::media::Media::Photo(_)) => "📷 Photo".to_owned(),
        Some(grammers_client::media::Media::Sticker(st)) => {
            let emoji = st.emoji();
            if emoji.is_empty() {
                "Sticker".to_owned()
            } else {
                format!("{emoji} Sticker")
            }
        }
        Some(grammers_client::media::Media::Document(doc)) => {
            let mime = doc.mime_type().unwrap_or_default();
            if mime.starts_with("video/") {
                "🎬 Video".to_owned()
            } else if mime.starts_with("audio/") {
                "🎵 Audio".to_owned()
            } else if let Some(name) = doc.name() {
                format!("📎 {name}")
            } else {
                "📎 File".to_owned()
            }
        }
        Some(grammers_client::media::Media::Contact(_)) => "👤 Contact".to_owned(),
        Some(grammers_client::media::Media::Poll(_)) => "📊 Poll".to_owned(),
        Some(grammers_client::media::Media::Geo(_) | grammers_client::media::Media::GeoLive(_)) => {
            "📍 Location".to_owned()
        }
        Some(grammers_client::media::Media::Dice(d)) => d.raw.emoticon,
        _ => String::new(),
    }
}

fn summarize_raw_message_text(text: &str, media: Option<&tl::enums::MessageMedia>) -> String {
    let trimmed = text.trim();
    if !trimmed.is_empty() {
        return trimmed.replace('\n', " ");
    }
    match media {
        Some(tl::enums::MessageMedia::Photo(_)) => "📷 Photo".to_owned(),
        Some(tl::enums::MessageMedia::Document(_)) => "📎 Media".to_owned(),
        _ => String::new(),
    }
}

/// Fetch real Telegram folders (`messages.getDialogFilters`).
pub async fn load_folders(state: Arc<BackendState>) {
    let Ok(tl::enums::messages::DialogFilters::Filters(res)) = state
        .client
        .invoke(&tl::functions::messages::GetDialogFilters {})
        .await
    else {
        return;
    };

    let mut folders = Vec::new();
    for filter in res.filters {
        match filter {
            tl::enums::DialogFilter::Filter(f) => {
                let tl::enums::TextWithEntities::Entities(title_ent) = f.title;
                folders.push(ChatFolder {
                    id: f.id,
                    title: title_ent.text,
                    emoticon: f.emoticon,
                    contacts: f.contacts,
                    non_contacts: f.non_contacts,
                    groups: f.groups,
                    broadcasts: f.broadcasts,
                    bots: f.bots,
                    exclude_muted: f.exclude_muted,
                    exclude_read: f.exclude_read,
                    exclude_archived: f.exclude_archived,
                    pinned_peers: input_peers_to_ids(&f.pinned_peers),
                    include_peers: input_peers_to_ids(&f.include_peers),
                    exclude_peers: input_peers_to_ids(&f.exclude_peers),
                });
            }
            tl::enums::DialogFilter::Chatlist(c) => {
                let tl::enums::TextWithEntities::Entities(title_ent) = c.title;
                folders.push(ChatFolder {
                    id: c.id,
                    title: title_ent.text,
                    emoticon: c.emoticon,
                    pinned_peers: input_peers_to_ids(&c.pinned_peers),
                    include_peers: input_peers_to_ids(&c.include_peers),
                    ..Default::default()
                });
            }
            tl::enums::DialogFilter::Default => {}
        }
    }

    let _ = state.archive.replace_folders(&folders).await;
    state.events.send(BackendEvent::FoldersLoaded(folders));
}

fn input_peers_to_ids(peers: &[tl::enums::InputPeer]) -> Vec<i64> {
    peers
        .iter()
        .filter_map(|p| match p {
            tl::enums::InputPeer::User(u) => {
                PeerId::user(u.user_id).map(|id| id.bot_api_dialog_id_unchecked())
            }
            tl::enums::InputPeer::Chat(c) => {
                PeerId::chat(c.chat_id).map(|id| id.bot_api_dialog_id_unchecked())
            }
            tl::enums::InputPeer::Channel(ch) => {
                PeerId::channel(ch.channel_id).map(|id| id.bot_api_dialog_id_unchecked())
            }
            tl::enums::InputPeer::UserFromMessage(u) => {
                PeerId::user(u.user_id).map(|id| id.bot_api_dialog_id_unchecked())
            }
            tl::enums::InputPeer::ChannelFromMessage(ch) => {
                PeerId::channel(ch.channel_id).map(|id| id.bot_api_dialog_id_unchecked())
            }
            _ => None,
        })
        .collect()
}

/// Fetch Forum Topics for a forum-enabled supergroup (`messages.getForumTopics`).
pub async fn load_forum_topics(state: Arc<BackendState>, chat_id: i64) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };

    let req = tl::functions::messages::GetForumTopics {
        peer: peer_ref.into(),
        q: None,
        offset_date: 0,
        offset_id: 0,
        offset_topic: 0,
        limit: 100,
    };

    match state.client.invoke(&req).await {
        Ok(tl::enums::messages::ForumTopics::Topics(res)) => {
            let mut msg_map = std::collections::HashMap::new();
            for m in &res.messages {
                if let tl::enums::Message::Message(mm) = m {
                    msg_map.insert(
                        mm.id,
                        (
                            summarize_raw_message_text(&mm.message, mm.media.as_ref()),
                            i64::from(mm.date),
                        ),
                    );
                }
            }

            let mut topics = Vec::new();
            for t in res.topics {
                if let tl::enums::ForumTopic::Topic(ft) = t {
                    let (last_text, last_date) = msg_map
                        .get(&ft.top_message)
                        .cloned()
                        .unwrap_or_else(|| (String::new(), i64::from(ft.date)));
                    topics.push(ForumTopic {
                        id: ft.id,
                        title: ft.title,
                        icon_color: ft.icon_color,
                        top_message: ft.top_message,
                        unread_count: ft.unread_count,
                        pinned: ft.pinned,
                        closed: ft.closed,
                        last_message_text: last_text,
                        last_message_date: last_date,
                    });
                }
            }
            topics.sort_by(|a, b| {
                b.pinned
                    .cmp(&a.pinned)
                    .then_with(|| b.last_message_date.cmp(&a.last_message_date))
            });
            state
                .events
                .send(BackendEvent::ForumTopicsLoaded { chat_id, topics });
        }
        Err(err) => {
            tracing::warn!("GetForumTopics failed for {chat_id}: {err}");
            state.toast(format!("Could not load topics: {err}"), true);
        }
    }
}

pub async fn toggle_pin_dialog(state: Arc<BackendState>, chat_id: i64, pinned: bool) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };
    let req = tl::functions::messages::ToggleDialogPin {
        pinned,
        peer: tl::enums::InputDialogPeer::Peer(tl::types::InputDialogPeer {
            peer: peer_ref.into(),
        }),
    };
    if let Err(err) = state.client.invoke(&req).await {
        state.toast(format!("Failed to update pin: {err}"), true);
    }
}

pub async fn toggle_archive_dialog(state: Arc<BackendState>, chat_id: i64, archived: bool) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };
    let req = tl::functions::folders::EditPeerFolders {
        folder_peers: vec![tl::enums::InputFolderPeer::Peer(
            tl::types::InputFolderPeer {
                peer: peer_ref.into(),
                folder_id: i32::from(archived),
            },
        )],
    };
    if let Err(err) = state.client.invoke(&req).await {
        state.toast(format!("Failed to update archive status: {err}"), true);
    }
}

pub async fn toggle_mute_dialog(state: Arc<BackendState>, chat_id: i64, muted: bool) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };
    let mute_until = if muted { Some(i32::MAX) } else { Some(0) };
    let req = tl::functions::account::UpdateNotifySettings {
        peer: tl::enums::InputNotifyPeer::Peer(tl::types::InputNotifyPeer {
            peer: peer_ref.into(),
        }),
        settings: tl::enums::InputPeerNotifySettings::Settings(
            tl::types::InputPeerNotifySettings {
                show_previews: None,
                silent: Some(muted),
                mute_until,
                sound: None,
                stories_muted: None,
                stories_hide_sender: None,
                stories_sound: None,
            },
        ),
    };
    if let Err(err) = state.client.invoke(&req).await {
        state.toast(format!("Failed to update mute settings: {err}"), true);
    }
}

/// Real MTProto Global Search combining:
/// 1. `contacts.search` for global public users, bots, groups & channels (`@username` / keywords).
/// 2. `messages.searchGlobal` with exact `MessagesFilter` across all 7 categories
///    (`all`, `channels`, `media`, `links`, `files`, `music`, `voice`).
pub async fn global_search(state: Arc<BackendState>, query: String, filter: String) {
    let trimmed = query.trim().to_owned();
    let filter_key = filter.trim().to_lowercase();

    let (tl_filter, broadcasts_only) = match filter_key.as_str() {
        "channels" => (tl::enums::MessagesFilter::InputMessagesFilterEmpty, true),
        "media" => (
            tl::enums::MessagesFilter::InputMessagesFilterPhotoVideo,
            false,
        ),
        "links" => (tl::enums::MessagesFilter::InputMessagesFilterUrl, false),
        "files" => (
            tl::enums::MessagesFilter::InputMessagesFilterDocument,
            false,
        ),
        "music" => (tl::enums::MessagesFilter::InputMessagesFilterMusic, false),
        "voice" => (
            tl::enums::MessagesFilter::InputMessagesFilterRoundVoice,
            false,
        ),
        _ => (tl::enums::MessagesFilter::InputMessagesFilterEmpty, false),
    };

    let wants_peers =
        (filter_key == "all" || filter_key == "channels") && trimmed.chars().count() >= 2;
    let wants_messages =
        !trimmed.is_empty() || matches!(filter_key.as_str(), "media" | "links" | "files" | "music" | "voice");

    let peers_fut = async {
        if !wants_peers {
            return (Vec::new(), Vec::new());
        }
        let req = tl::functions::contacts::Search {
            bots: false,
            broadcasts: filter_key == "channels",
            q: trimmed.clone(),
            limit: 25,
        };
        let Ok(tl::enums::contacts::Found::Found(found)) = state.client.invoke(&req).await else {
            return (Vec::new(), Vec::new());
        };
        let mut peer_map = std::collections::HashMap::new();
        for u in found.users {
            let p = Peer::User(grammers_client::peer::User::from_raw(&state.client, u));
            peer_map.insert(p.id(), p);
        }
        for c in found.chats {
            let p = Peer::from_raw(&state.client, c);
            peer_map.insert(p.id(), p);
        }
        let mut out = Vec::new();
        let mut to_cache = Vec::new();
        let mut seen = HashSet::new();
        for raw_peer in found.my_results.into_iter().chain(found.results) {
            let pid = PeerId::from(raw_peer);
            let Some(peer) = peer_map.get(&pid).cloned() else {
                continue;
            };
            let bot_id = peer.id().bot_api_dialog_id_unchecked();
            if !seen.insert(bot_id) {
                continue;
            }
            let peer_ref = peer
                .to_ref()
                .await
                .ok()
                .flatten()
                .unwrap_or_else(|| peer.id().to_ambient_ref());
            let summary = build_summary_from_peer(&peer, peer_ref, &state.paths);
            if filter_key == "channels" && summary.peer_kind != PeerKindTag::Channel {
                continue;
            }
            to_cache.push((bot_id, peer_ref, peer));
            out.push(summary);
        }
        (out, to_cache)
    };

    let msgs_fut = async {
        if !wants_messages {
            return (Vec::new(), Vec::new(), Vec::new());
        }
        let req = tl::functions::messages::SearchGlobal {
            broadcasts_only,
            groups_only: false,
            users_only: false,
            folder_id: None,
            community: None,
            q: trimmed.clone(),
            filter: tl_filter,
            min_date: 0,
            max_date: 0,
            offset_rate: 0,
            offset_peer: tl::enums::InputPeer::Empty,
            offset_id: 0,
            limit: 35,
        };
        let Ok(res) = state.client.invoke(&req).await else {
            return (Vec::new(), Vec::new(), Vec::new());
        };
        let (raw_msgs, raw_users, raw_chats) = messages::unpack_tl_messages(res);
        let mut names = messages::collect_cached_peer_names(&state).await;
        names.extend(messages::build_sender_name_map(&raw_users, &raw_chats));

        let mut to_cache = Vec::new();
        for u in raw_users {
            let p = Peer::User(grammers_client::peer::User::from_raw(&state.client, u));
            let bot_id = p.id().bot_api_dialog_id_unchecked();
            let pref = p
                .to_ref()
                .await
                .ok()
                .flatten()
                .unwrap_or_else(|| p.id().to_ambient_ref());
            to_cache.push((bot_id, pref, p));
        }
        for c in raw_chats {
            let p = Peer::from_raw(&state.client, c);
            let bot_id = p.id().bot_api_dialog_id_unchecked();
            let pref = p
                .to_ref()
                .await
                .ok()
                .flatten()
                .unwrap_or_else(|| p.id().to_ambient_ref());
            to_cache.push((bot_id, pref, p));
        }

        let mut out_msgs = Vec::with_capacity(raw_msgs.len());
        let mut media_entries = Vec::new();
        for raw_m in raw_msgs {
            let chat_id = match &raw_m {
                tl::enums::Message::Message(m) => {
                    PeerId::from(m.peer_id.clone()).bot_api_dialog_id_unchecked()
                }
                tl::enums::Message::Service(s) => {
                    PeerId::from(s.peer_id.clone()).bot_api_dialog_id_unchecked()
                }
                tl::enums::Message::Empty(_) => continue,
            };
            if let Some((mut cm, maybe_media)) =
                messages::convert_raw_tl_message(&raw_m, chat_id, None, &names, &state.paths)
            {
                if let Some(m) = maybe_media {
                    media_entries.push(((chat_id, cm.id), m));
                }
                if (cm.sender_name == "Member" || cm.sender_name.is_empty())
                    && let Some(chat_title) = names.get(&chat_id).cloned()
                {
                    cm.sender_name = chat_title;
                }
                out_msgs.push(cm);
            }
        }
        (out_msgs, to_cache, media_entries)
    };

    let ((peers, mut peer_cache), (found_msgs, msg_peer_cache, media_entries)) =
        tokio::join!(peers_fut, msgs_fut);
    peer_cache.extend(msg_peer_cache);
    flush_peer_batch(&state, &mut peer_cache).await;

    if !media_entries.is_empty() {
        let mut idx = state.media_index.write().await;
        for (k, m) in media_entries {
            idx.insert(k, m);
        }
    }

    state.events.send(BackendEvent::GlobalSearchResults {
        query: trimmed,
        filter: filter_key,
        peers,
        messages: found_msgs,
    });
}
