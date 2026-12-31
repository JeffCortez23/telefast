use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::Arc;
use std::sync::atomic::{AtomicI64, Ordering};

use base64::Engine as _;
use grammers_client::media::Media;
use grammers_client::message::{InputMessage, InputReactions, Message};
use grammers_session::types::PeerRef;
use grammers_tl_types as tl;

use crate::backend::{BackendState, media};
use crate::model::{
    BackendEvent, ChatMessage, InlineButton, MediaKind, PollOption, ReactionItem, SharedLink,
    StickerItem, TextEntity,
};
use crate::paths::AppPaths;

static RANDOM_ID_SEQ: AtomicI64 = AtomicI64::new(1);

fn next_random_id() -> i64 {
    let now = jiff::Timestamp::now().as_nanosecond() as i64;
    now.wrapping_add(RANDOM_ID_SEQ.fetch_add(1, Ordering::Relaxed))
}

/// Minimum number of photo/sticker previews pre-downloaded per chat.
const AUTO_DOWNLOAD_PREVIEW_LIMIT: usize = 28;

/// SQLite-first chat opening (`<1ms` paint from cache) followed by MTProto refresh,
/// pinned message lookup, and automatic preview pre-downloading.
pub async fn select_chat(
    state: Arc<BackendState>,
    chat_id: i64,
    topic_id: Option<i32>,
    auto_download: bool,
) {
    // 1. Instant local cache load (<1ms), reconciling any cached local media paths on disk.
    if let Ok(mut cached) = state.archive.load_messages(chat_id, topic_id, 100).await
        && !cached.is_empty()
    {
        reconcile_cached_media_paths(&mut cached, &state.paths);
        state.events.send(BackendEvent::MessagesLoaded {
            chat_id,
            topic_id,
            messages: cached,
            prepend: false,
            from_cache: true,
            has_more: true,
        });
    }

    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };

    // 2. Fetch fresh messages FIRST in ONE single raw MTProto GetHistory RPC (60 msgs)
    //    and emit immediately BEFORE touching SQLite write lock!
    let fetched = fetch_messages_page(&state, chat_id, peer_ref, topic_id, 0, 0, 60).await;
    match fetched {
        Ok((msgs, media_entries, has_more)) => {
            if !media_entries.is_empty() {
                let mut idx = state.media_index.write().await;
                for (key, m) in media_entries {
                    idx.insert(key, m);
                }
            }
            // Emit to UI IMMEDIATELY before touching SQLite write lock!
            state.events.send(BackendEvent::MessagesLoaded {
                chat_id,
                topic_id,
                messages: msgs.clone(),
                prepend: false,
                from_cache: false,
                has_more,
            });
            let arch = Arc::clone(&state.archive);
            let msgs_for_db = msgs.clone();
            tokio::spawn(async move {
                let _ = arch.upsert_messages(&msgs_for_db).await;
            });
            // Load pinned banner AFTER main history has already rendered!
            let st_pin = Arc::clone(&state);
            tokio::spawn(async move {
                load_pinned_message(st_pin, chat_id, peer_ref).await;
            });
            if auto_download {
                trigger_preview_predownloads(&state, &msgs);
            }
        }
        Err(err) => {
            tracing::warn!("Failed to load messages for {chat_id}: {err}");
        }
    }
}

/// Paginate older messages backward from `offset_id` using Telegram's max single-RPC page (100 msgs).
pub async fn load_more_messages(
    state: Arc<BackendState>,
    chat_id: i64,
    topic_id: Option<i32>,
    offset_id: i32,
    auto_download: bool,
) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };
    match fetch_messages_page(&state, chat_id, peer_ref, topic_id, offset_id, 0, 100).await {
        Ok((msgs, media_entries, has_more)) => {
            if !media_entries.is_empty() {
                let mut idx = state.media_index.write().await;
                for (key, m) in media_entries {
                    idx.insert(key, m);
                }
            }
            state.events.send(BackendEvent::MessagesLoaded {
                chat_id,
                topic_id,
                messages: msgs.clone(),
                prepend: true,
                from_cache: false,
                has_more,
            });
            let arch = Arc::clone(&state.archive);
            let msgs_for_db = msgs.clone();
            tokio::spawn(async move {
                let _ = arch.upsert_messages(&msgs_for_db).await;
            });
            if auto_download {
                trigger_preview_predownloads(&state, &msgs);
            }
        }
        Err(err) => {
            tracing::warn!("Failed to load older messages for {chat_id}: {err}");
        }
    }
}

/// Fetch a 50-message window centered on `message_id` (used when jumping to a pinned message,
/// reply target, or global search message hit that isn't loaded in memory yet).
pub async fn load_around_message(
    state: Arc<BackendState>,
    chat_id: i64,
    topic_id: Option<i32>,
    message_id: i32,
    auto_download: bool,
) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };
    match fetch_messages_page(&state, chat_id, peer_ref, topic_id, message_id, -20, 50).await {
        Ok((msgs, media_entries, has_more)) => {
            if !media_entries.is_empty() {
                let mut idx = state.media_index.write().await;
                for (key, m) in media_entries {
                    idx.insert(key, m);
                }
            }
            state.events.send(BackendEvent::MessagesLoaded {
                chat_id,
                topic_id,
                messages: msgs.clone(),
                prepend: true,
                from_cache: false,
                has_more,
            });
            state.events.send(BackendEvent::JumpToMessageReady {
                chat_id,
                topic_id,
                message_id,
            });
            let arch = Arc::clone(&state.archive);
            let msgs_for_db = msgs.clone();
            tokio::spawn(async move {
                let _ = arch.upsert_messages(&msgs_for_db).await;
            });
            if auto_download {
                trigger_preview_predownloads(&state, &msgs);
            }
        }
        Err(err) => {
            tracing::warn!("Failed to jump to message {message_id} in {chat_id}: {err}");
            state.toast("Could not load that message", true);
        }
    }
}

/// Silently prefetch latest messages for top dialogs into SQLite archive.
pub async fn prefetch_chat_messages(state: &BackendState, chat_id: i64) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };
    if let Ok((msgs, _, _)) = fetch_messages_page(state, chat_id, peer_ref, None, 0, 0, 30).await {
        let _ = state.archive.upsert_messages(&msgs).await;
    }
}

async fn fetch_messages_page(
    state: &BackendState,
    chat_id: i64,
    peer_ref: PeerRef,
    topic_id: Option<i32>,
    offset_id: i32,
    add_offset: i32,
    limit: usize,
) -> Result<(Vec<ChatMessage>, Vec<((i64, i32), Media)>, bool), grammers_client::InvocationError> {
    let mut raw_messages = Vec::with_capacity(limit);

    let res = if let Some(tid) = topic_id {
        let req = tl::functions::messages::GetReplies {
            peer: peer_ref.into(),
            msg_id: tid,
            offset_id,
            offset_date: 0,
            add_offset,
            limit: limit as i32,
            max_id: 0,
            min_id: 0,
            hash: 0,
        };
        state.client.invoke(&req).await?
    } else {
        let req = tl::functions::messages::GetHistory {
            peer: peer_ref.into(),
            offset_id,
            offset_date: 0,
            add_offset,
            limit: limit as i32,
            max_id: 0,
            min_id: 0,
            hash: 0,
        };
        state.client.invoke(&req).await?
    };

    let (tl_msgs, tl_users, tl_chats) = unpack_tl_messages(res);
    let mut names = collect_cached_peer_names(state).await;
    names.extend(build_sender_name_map(&tl_users, &tl_chats));

    // Do not stop pagination just because Telegram filtered out 1-2 empty/service messages:
    // only mark `has_more = false` when the server genuinely returns zero older messages.
    let has_more = !tl_msgs.is_empty();
    let mut media_entries = Vec::with_capacity(tl_msgs.len() / 2);
    for raw_m in tl_msgs {
        if let Some((cm, maybe_media)) =
            convert_raw_tl_message(&raw_m, chat_id, topic_id, &names, &state.paths)
        {
            if let Some(m) = maybe_media {
                media_entries.push(((chat_id, cm.id), m));
            }
            raw_messages.push(cm);
        }
    }
    raw_messages.reverse();
    populate_reply_previews(&mut raw_messages);
    Ok((raw_messages, media_entries, has_more))
}

fn reconcile_cached_media_paths(messages: &mut [ChatMessage], paths: &AppPaths) {
    for msg in messages {
        match &mut msg.media {
            MediaKind::Photo {
                width,
                height,
                local_path,
            } if local_path.as_ref().is_none_or(|p| !p.exists()) => {
                let p = paths.media_path(msg.chat_id, msg.id, "jpg");
                if p.exists() {
                    if let Ok((rw, rh)) = image::image_dimensions(&p) {
                        *width = rw;
                        *height = rh;
                    }
                    *local_path = Some(p);
                } else {
                    *local_path = None;
                }
            }
            MediaKind::Sticker {
                doc_id,
                width,
                height,
                is_animated,
                is_video,
                local_path,
                anim_path,
                ..
            } => {
                if local_path.as_ref().is_none_or(|p| !p.exists()) {
                    let p = paths.sticker_png_path(*doc_id);
                    if p.exists() {
                        if let Ok((rw, rh)) = image::image_dimensions(&p) {
                            *width = rw;
                            *height = rh;
                        }
                        *local_path = Some(p);
                    } else {
                        *local_path = None;
                    }
                }
                if anim_path.as_ref().is_none_or(|p| !p.exists()) {
                    let candidate = if *is_animated {
                        Some(paths.sticker_lottie_path(*doc_id))
                    } else if *is_video {
                        Some(paths.sticker_video_path(*doc_id))
                    } else {
                        None
                    };
                    *anim_path = candidate.filter(|p| p.exists());
                }
            }
            MediaKind::Video { thumb_path, .. }
            | MediaKind::Document { thumb_path, .. }
                if thumb_path.as_ref().is_none_or(|p| !p.exists()) =>
            {
                let p = paths.media_thumb_path(msg.chat_id, msg.id);
                *thumb_path = p.exists().then_some(p);
            }
            _ => {}
        }
    }
}

pub(crate) fn unpack_tl_messages(
    res: tl::enums::messages::Messages,
) -> (
    Vec<tl::enums::Message>,
    Vec<tl::enums::User>,
    Vec<tl::enums::Chat>,
) {
    match res {
        tl::enums::messages::Messages::Messages(m) => (m.messages, m.users, m.chats),
        tl::enums::messages::Messages::Slice(m) => (m.messages, m.users, m.chats),
        tl::enums::messages::Messages::ChannelMessages(m) => (m.messages, m.users, m.chats),
        tl::enums::messages::Messages::NotModified(_) => (Vec::new(), Vec::new(), Vec::new()),
    }
}

pub(crate) fn build_sender_name_map(
    users: &[tl::enums::User],
    chats: &[tl::enums::Chat],
) -> HashMap<i64, String> {
    let mut map = HashMap::new();
    for u in users {
        if let tl::enums::User::User(u) = u {
            let full = format!(
                "{} {}",
                u.first_name.as_deref().unwrap_or(""),
                u.last_name.as_deref().unwrap_or("")
            )
            .trim()
            .to_owned();
            if !full.is_empty() {
                map.insert(u.id, full);
            }
        }
    }
    for c in chats {
        match c {
            tl::enums::Chat::Chat(ch) => {
                map.insert(ch.id, ch.title.clone());
            }
            tl::enums::Chat::Channel(ch) => {
                map.insert(ch.id, ch.title.clone());
            }
            _ => {}
        }
    }
    map
}

fn populate_reply_previews(messages: &mut [ChatMessage]) {
    let lookup: HashMap<i32, String> = messages
        .iter()
        .map(|m| {
            let snippet = if !m.text.trim().is_empty() {
                m.text.replace('\n', " ")
            } else {
                match &m.media {
                    MediaKind::Photo { .. } => "📷 Photo".to_owned(),
                    MediaKind::Sticker { emoji, .. } => format!("{emoji} Sticker"),
                    MediaKind::Video { .. } => "🎬 Video".to_owned(),
                    MediaKind::Audio { .. } => "🎵 Audio".to_owned(),
                    MediaKind::Document { file_name, .. } => format!("📎 {file_name}"),
                    _ => "Message".to_owned(),
                }
            };
            (m.id, format!("{}: {}", m.sender_name, snippet))
        })
        .collect();

    for msg in messages.iter_mut() {
        if let Some(rid) = msg.reply_to_id
            && msg.reply_preview.is_none()
            && let Some(preview) = lookup.get(&rid)
        {
            msg.reply_preview = Some(preview.clone());
        }
    }
}

/// Convert a high-level `grammers_client::message::Message` into our UI `ChatMessage`.
pub fn convert_message(
    msg: &Message,
    chat_id: i64,
    topic_override: Option<i32>,
    paths: &AppPaths,
) -> ChatMessage {
    convert_message_with_names(msg, chat_id, topic_override, &HashMap::new(), paths)
}

/// Convert a high-level `Message` with an optional peer-name lookup table so service
/// actions (`ChatAddUser`, `ChatDeleteUser`, etc.) resolve real display names.
pub fn convert_message_with_names(
    msg: &Message,
    chat_id: i64,
    topic_override: Option<i32>,
    names: &HashMap<i64, String>,
    paths: &AppPaths,
) -> ChatMessage {
    let sender_bare_id = msg.sender_id().and_then(|id| id.bare_id());
    let sender_bot_id = msg.sender_id().and_then(|id| id.bot_api_dialog_id());
    let sender_name = msg
        .sender()
        .and_then(peer_display_name)
        .or_else(|| sender_bare_id.and_then(|id| names.get(&id).cloned()))
        .or_else(|| sender_bot_id.and_then(|id| names.get(&id).cloned()))
        .unwrap_or_else(|| {
            if msg.outgoing() {
                "You".to_owned()
            } else {
                names
                    .get(&chat_id)
                    .cloned()
                    .unwrap_or_else(|| "User".to_owned())
            }
        });

    if let Some(action) = msg.action() {
        let text = format_service_action(action, &sender_name, sender_bare_id, names);
        return ChatMessage {
            id: msg.id(),
            chat_id,
            topic_id: topic_override,
            sender_id: sender_bot_id,
            sender_name,
            outgoing: msg.outgoing(),
            is_service: true,
            text,
            date: msg.date().as_second(),
            edited: false,
            pinned: false,
            reply_to_id: msg.reply_to_message_id(),
            reply_preview: None,
            forwarded_from: None,
            media: MediaKind::None,
            reactions: Vec::new(),
            views: None,
            entities: Vec::new(),
            inline_keyboard: Vec::new(),
            grouped_id: None,
            scheduled: false,
        };
    }

    let topic_id = topic_override.or_else(|| {
        msg.reply_header().and_then(|rh| {
            let tl::enums::MessageReplyHeader::Header(h) = rh else {
                return None;
            };
            if h.forum_topic {
                h.reply_to_top_id.or(h.reply_to_msg_id)
            } else {
                h.reply_to_top_id
            }
        })
    });

    let forwarded_from = msg.forward_header().and_then(|fwd| {
        let tl::enums::MessageFwdHeader::Header(h) = fwd;
        h.from_name
            .or(h.post_author)
            .or_else(|| h.from_id.map(|_| "Forwarded".to_owned()))
    });

    let reactions = extract_reactions(&msg.raw);
    let entities = extract_entities(&msg.raw);
    let inline_keyboard = extract_inline_keyboard(&msg.raw);
    let grouped_id = match &msg.raw {
        tl::enums::Message::Message(m) => m.grouped_id,
        _ => None,
    };
    let media_kind = convert_media(msg.media().as_ref(), chat_id, msg.id(), paths);

    ChatMessage {
        id: msg.id(),
        chat_id,
        topic_id,
        sender_id: sender_bot_id,
        sender_name,
        outgoing: msg.outgoing(),
        is_service: false,
        text: msg.text().to_owned(),
        date: msg.date().as_second(),
        edited: msg.edit_date().is_some(),
        pinned: msg.pinned(),
        reply_to_id: msg.reply_to_message_id(),
        reply_preview: None,
        forwarded_from,
        media: media_kind,
        reactions,
        views: msg.view_count(),
        entities,
        inline_keyboard,
        grouped_id,
        scheduled: false,
    }
}

/// Extract display name for any `grammers_client::peer::Peer`.
pub fn peer_display_name(peer: &grammers_client::peer::Peer) -> Option<String> {
    match peer {
        grammers_client::peer::Peer::User(u) => {
            let full = u.full_name();
            if full.trim().is_empty() {
                u.username().map(|un| format!("@{un}"))
            } else {
                Some(full)
            }
        }
        other => other.name().map(str::to_owned),
    }
}

/// Snapshot cached peer display names keyed by both bare ID and Bot API dialog ID.
pub async fn collect_cached_peer_names(state: &BackendState) -> HashMap<i64, String> {
    let guard = state.peer_objects.read().await;
    let mut names = HashMap::with_capacity(guard.len() * 2);
    for (&bot_id, peer) in guard.iter() {
        if let Some(label) = peer_display_name(peer) {
            names.insert(bot_id, label.clone());
            if let Some(bare) = peer.id().bare_id() {
                names.insert(bare, label);
            }
        }
    }
    names
}

/// Format any Telegram `MessageAction` (`ChatAddUser`, `ChatDeleteUser`, `ChatJoinedByLink`,
/// `ContactSignUp`, `PinMessage`, `PhoneCall`, etc.) into readable Telegram Desktop text.
#[must_use]
pub fn format_service_action(
    action: &tl::enums::MessageAction,
    actor_name: &str,
    actor_id: Option<i64>,
    names: &HashMap<i64, String>,
) -> String {
    let resolve_user = |uid: i64| -> String {
        names
            .get(&uid)
            .cloned()
            .unwrap_or_else(|| format!("User {uid}"))
    };
    let resolve_users = |uids: &[i64]| -> String {
        let list: Vec<String> = uids.iter().map(|&id| resolve_user(id)).collect();
        if list.is_empty() {
            "a member".to_owned()
        } else {
            list.join(", ")
        }
    };

    match action {
        tl::enums::MessageAction::ChatCreate(a) => {
            format!("{actor_name} created the group «{}»", a.title)
        }
        tl::enums::MessageAction::ChannelCreate(a) => {
            format!("Channel «{}» created", a.title)
        }
        tl::enums::MessageAction::ChatEditTitle(a) => {
            format!("{actor_name} changed the group name to «{}»", a.title)
        }
        tl::enums::MessageAction::ChatEditPhoto(_) => {
            format!("{actor_name} updated the group photo")
        }
        tl::enums::MessageAction::ChatDeletePhoto => {
            format!("{actor_name} removed the group photo")
        }
        tl::enums::MessageAction::ChatAddUser(a) => {
            if a.users.len() == 1 && actor_id == Some(a.users[0]) {
                format!("{actor_name} joined the group")
            } else {
                format!("{actor_name} added {}", resolve_users(&a.users))
            }
        }
        tl::enums::MessageAction::ChatDeleteUser(a) => {
            if actor_id == Some(a.user_id) {
                format!("{actor_name} left the group")
            } else {
                format!("{actor_name} removed {}", resolve_user(a.user_id))
            }
        }
        tl::enums::MessageAction::ChatJoinedByLink(_) => {
            format!("{actor_name} joined the group via invite link")
        }
        tl::enums::MessageAction::ChatJoinedByRequest => {
            format!("{actor_name} joined the group")
        }
        tl::enums::MessageAction::ContactSignUp => {
            format!("{actor_name} joined Telegram")
        }
        tl::enums::MessageAction::PinMessage => {
            format!("{actor_name} pinned a message")
        }
        tl::enums::MessageAction::HistoryClear => "History was cleared".to_owned(),
        tl::enums::MessageAction::ChatMigrateTo(_)
        | tl::enums::MessageAction::ChannelMigrateFrom(_) => {
            "Group upgraded to supergroup".to_owned()
        }
        tl::enums::MessageAction::PhoneCall(c) => {
            let kind = if c.video { "📹 Video call" } else { "📞 Voice call" };
            if let Some(dur) = c.duration
                && dur > 0
            {
                let mins = dur / 60;
                let secs = dur % 60;
                if mins > 0 {
                    format!("{kind} ({mins}m {secs:02}s)")
                } else {
                    format!("{kind} ({secs}s)")
                }
            } else {
                match c.reason {
                    Some(tl::enums::PhoneCallDiscardReason::Missed) => {
                        format!("{kind} — Missed")
                    }
                    Some(tl::enums::PhoneCallDiscardReason::Busy) => {
                        format!("{kind} — Declined")
                    }
                    _ => kind.to_owned(),
                }
            }
        }
        tl::enums::MessageAction::GroupCall(gc) => {
            if let Some(dur) = gc.duration {
                format!("🎙️ Voice chat ended ({}m)", (dur / 60).max(1))
            } else {
                format!("{actor_name} started a voice chat")
            }
        }
        tl::enums::MessageAction::InviteToGroupCall(inv) => {
            format!(
                "{actor_name} invited {} to the voice chat",
                resolve_users(&inv.users)
            )
        }
        tl::enums::MessageAction::TopicCreate(t) => {
            format!("{actor_name} created topic «{}»", t.title)
        }
        tl::enums::MessageAction::TopicEdit(t) => {
            if let Some(ref title) = t.title {
                format!("{actor_name} renamed topic to «{title}»")
            } else if t.closed == Some(true) {
                format!("{actor_name} closed this topic")
            } else if t.closed == Some(false) {
                format!("{actor_name} reopened this topic")
            } else {
                format!("{actor_name} edited this topic")
            }
        }
        tl::enums::MessageAction::ScreenshotTaken => {
            format!("{actor_name} took a screenshot")
        }
        tl::enums::MessageAction::SetMessagesTtl(ttl) => {
            if ttl.period <= 0 {
                format!("{actor_name} disabled auto-delete timer")
            } else if ttl.period >= 86400 {
                format!("{actor_name} set auto-delete to {} day(s)", ttl.period / 86400)
            } else {
                format!("{actor_name} set auto-delete timer")
            }
        }
        tl::enums::MessageAction::SetChatTheme(_) => {
            format!("{actor_name} changed the chat theme")
        }
        tl::enums::MessageAction::SetChatWallPaper(_) => {
            format!("{actor_name} changed the chat wallpaper")
        }
        tl::enums::MessageAction::BoostApply(b) => {
            format!("{actor_name} boosted the group ({}x)", b.boosts)
        }
        tl::enums::MessageAction::CustomAction(c) => c.message.clone(),
        _ => "Service message".to_owned(),
    }
}

pub(crate) fn convert_raw_tl_message(
    raw: &tl::enums::Message,
    chat_id: i64,
    topic_id: Option<i32>,
    names: &HashMap<i64, String>,
    paths: &AppPaths,
) -> Option<(ChatMessage, Option<Media>)> {
    if let tl::enums::Message::Service(svc) = raw {
        let actor_bare = svc.from_id.as_ref().map(|p| match p {
            tl::enums::Peer::User(u) => u.user_id,
            tl::enums::Peer::Chat(c) => c.chat_id,
            tl::enums::Peer::Channel(ch) => ch.channel_id,
        });
        let actor_name = actor_bare
            .and_then(|id| names.get(&id).cloned())
            .unwrap_or_else(|| {
                if svc.out {
                    "You".to_owned()
                } else {
                    "Member".to_owned()
                }
            });
        let text = format_service_action(&svc.action, &actor_name, actor_bare, names);
        return Some((
            ChatMessage {
                id: svc.id,
                chat_id,
                topic_id,
                sender_id: actor_bare,
                sender_name: actor_name,
                outgoing: svc.out,
                is_service: true,
                text,
                date: i64::from(svc.date),
                edited: false,
                pinned: false,
                reply_to_id: None,
                reply_preview: None,
                forwarded_from: None,
                media: MediaKind::None,
                reactions: Vec::new(),
                views: None,
                entities: Vec::new(),
                inline_keyboard: Vec::new(),
                grouped_id: None,
                scheduled: false,
            },
            None,
        ));
    }
    let tl::enums::Message::Message(m) = raw else {
        return None;
    };
    let sender_bare_id = m.from_id.as_ref().map(|p| match p {
        tl::enums::Peer::User(u) => u.user_id,
        tl::enums::Peer::Chat(c) => c.chat_id,
        tl::enums::Peer::Channel(ch) => ch.channel_id,
    });
    let sender_name = sender_bare_id
        .and_then(|id| names.get(&id).cloned())
        .unwrap_or_else(|| {
            if m.out {
                "You".to_owned()
            } else {
                "Member".to_owned()
            }
        });
    let reply_to_id = m.reply_to.as_ref().and_then(|r| match r {
        tl::enums::MessageReplyHeader::Header(h) => h.reply_to_msg_id,
        _ => None,
    });
    let forwarded_from = m.fwd_from.as_ref().and_then(|fwd| {
        let tl::enums::MessageFwdHeader::Header(h) = fwd;
        h.from_name.clone().or_else(|| h.post_author.clone())
    });
    let media_obj = m.media.clone().and_then(Media::from_raw);
    let media_kind = convert_media(media_obj.as_ref(), chat_id, m.id, paths);
    let reactions = extract_reactions(raw);
    let entities = extract_entities(raw);
    let inline_keyboard = extract_inline_keyboard(raw);

    Some((
        ChatMessage {
            id: m.id,
            chat_id,
            topic_id,
            sender_id: sender_bare_id,
            sender_name,
            outgoing: m.out,
            is_service: false,
            text: m.message.clone(),
            date: i64::from(m.date),
            edited: m.edit_date.is_some(),
            pinned: m.pinned,
            reply_to_id,
            reply_preview: None,
            forwarded_from,
            media: media_kind,
            reactions,
            views: m.views,
            entities,
            inline_keyboard,
            grouped_id: m.grouped_id,
            scheduled: false,
        },
        media_obj,
    ))
}

fn extract_entities(raw: &tl::enums::Message) -> Vec<TextEntity> {
    let tl::enums::Message::Message(m) = raw else {
        return Vec::new();
    };
    let Some(entities) = &m.entities else {
        return Vec::new();
    };
    entities
        .iter()
        .filter_map(|e| match e {
            tl::enums::MessageEntity::Bold(x) => Some(TextEntity {
                kind: "Bold".to_owned(),
                offset: x.offset.max(0) as usize,
                length: x.length.max(0) as usize,
                url: None,
                custom_emoji_id: None,
            }),
            tl::enums::MessageEntity::Italic(x) => Some(TextEntity {
                kind: "Italic".to_owned(),
                offset: x.offset.max(0) as usize,
                length: x.length.max(0) as usize,
                url: None,
                custom_emoji_id: None,
            }),
            tl::enums::MessageEntity::Underline(x) => Some(TextEntity {
                kind: "Underline".to_owned(),
                offset: x.offset.max(0) as usize,
                length: x.length.max(0) as usize,
                url: None,
                custom_emoji_id: None,
            }),
            tl::enums::MessageEntity::Strike(x) => Some(TextEntity {
                kind: "Strike".to_owned(),
                offset: x.offset.max(0) as usize,
                length: x.length.max(0) as usize,
                url: None,
                custom_emoji_id: None,
            }),
            tl::enums::MessageEntity::Code(x) => Some(TextEntity {
                kind: "Code".to_owned(),
                offset: x.offset.max(0) as usize,
                length: x.length.max(0) as usize,
                url: None,
                custom_emoji_id: None,
            }),
            tl::enums::MessageEntity::Pre(x) => Some(TextEntity {
                kind: "Pre".to_owned(),
                offset: x.offset.max(0) as usize,
                length: x.length.max(0) as usize,
                url: if x.language.is_empty() {
                    None
                } else {
                    Some(x.language.clone())
                },
                custom_emoji_id: None,
            }),
            tl::enums::MessageEntity::Spoiler(x) => Some(TextEntity {
                kind: "Spoiler".to_owned(),
                offset: x.offset.max(0) as usize,
                length: x.length.max(0) as usize,
                url: None,
                custom_emoji_id: None,
            }),
            tl::enums::MessageEntity::Url(x) => Some(TextEntity {
                kind: "Url".to_owned(),
                offset: x.offset.max(0) as usize,
                length: x.length.max(0) as usize,
                url: None,
                custom_emoji_id: None,
            }),
            tl::enums::MessageEntity::TextUrl(x) => Some(TextEntity {
                kind: "TextUrl".to_owned(),
                offset: x.offset.max(0) as usize,
                length: x.length.max(0) as usize,
                url: Some(x.url.clone()),
                custom_emoji_id: None,
            }),
            tl::enums::MessageEntity::Mention(x) => Some(TextEntity {
                kind: "Mention".to_owned(),
                offset: x.offset.max(0) as usize,
                length: x.length.max(0) as usize,
                url: None,
                custom_emoji_id: None,
            }),
            tl::enums::MessageEntity::Hashtag(x) => Some(TextEntity {
                kind: "Hashtag".to_owned(),
                offset: x.offset.max(0) as usize,
                length: x.length.max(0) as usize,
                url: None,
                custom_emoji_id: None,
            }),
            tl::enums::MessageEntity::BotCommand(x) => Some(TextEntity {
                kind: "BotCommand".to_owned(),
                offset: x.offset.max(0) as usize,
                length: x.length.max(0) as usize,
                url: None,
                custom_emoji_id: None,
            }),
            tl::enums::MessageEntity::Blockquote(x) => Some(TextEntity {
                kind: "Blockquote".to_owned(),
                offset: x.offset.max(0) as usize,
                length: x.length.max(0) as usize,
                url: None,
                custom_emoji_id: None,
            }),
            tl::enums::MessageEntity::CustomEmoji(x) => Some(TextEntity {
                kind: "CustomEmoji".to_owned(),
                offset: x.offset.max(0) as usize,
                length: x.length.max(0) as usize,
                url: None,
                custom_emoji_id: Some(x.document_id),
            }),
            _ => None,
        })
        .collect()
}

fn extract_inline_keyboard(raw: &tl::enums::Message) -> Vec<Vec<InlineButton>> {
    let tl::enums::Message::Message(m) = raw else {
        return Vec::new();
    };
    let Some(tl::enums::ReplyMarkup::ReplyInlineMarkup(markup)) = &m.reply_markup else {
        return Vec::new();
    };
    markup
        .rows
        .iter()
        .filter_map(|row| {
            let tl::enums::KeyboardInlineButtonRow::Row(r) = row;
            let btns: Vec<InlineButton> = r
                .buttons
                .iter()
                .filter_map(|b| {
                    let tl::enums::KeyboardInlineButton::Button(btn) = b;
                    match &btn.r#type {
                        tl::enums::InlineButtonType::Url(u) => Some(InlineButton {
                            text: btn.text.clone(),
                            url: Some(u.url.clone()),
                            callback_data_b64: None,
                            is_web_app: false,
                        }),
                        tl::enums::InlineButtonType::Callback(c) => Some(InlineButton {
                            text: btn.text.clone(),
                            url: None,
                            callback_data_b64: Some(
                                base64::engine::general_purpose::STANDARD.encode(&c.data),
                            ),
                            is_web_app: false,
                        }),
                        tl::enums::InlineButtonType::UrlAuth(u) => Some(InlineButton {
                            text: btn.text.clone(),
                            url: Some(u.url.clone()),
                            callback_data_b64: None,
                            is_web_app: false,
                        }),
                        tl::enums::InlineButtonType::WebView(w) => Some(InlineButton {
                            text: btn.text.clone(),
                            url: Some(w.url.clone()),
                            callback_data_b64: None,
                            is_web_app: true,
                        }),
                        _ => None,
                    }
                })
                .collect();
            if btns.is_empty() { None } else { Some(btns) }
        })
        .collect()
}

fn extract_reactions(raw: &tl::enums::Message) -> Vec<ReactionItem> {
    let tl::enums::Message::Message(m) = raw else {
        return Vec::new();
    };
    let Some(tl::enums::MessageReactions::Reactions(r)) = &m.reactions else {
        return Vec::new();
    };
    r.results
        .iter()
        .filter_map(|rc| {
            let tl::enums::ReactionCount::Count(c) = rc;
            match &c.reaction {
                tl::enums::Reaction::Emoji(e) => Some(ReactionItem {
                    emoji: e.emoticon.clone(),
                    count: c.count,
                    chosen: c.chosen_order.is_some(),
                }),
                _ => None,
            }
        })
        .collect()
}

fn convert_media(
    media_opt: Option<&Media>,
    chat_id: i64,
    msg_id: i32,
    paths: &AppPaths,
) -> MediaKind {
    let Some(media_obj) = media_opt else {
        return MediaKind::None;
    };
    match media_obj {
        Media::Photo(photo) => {
            let cached = paths.media_path(chat_id, msg_id, "jpg");
            let local_path = cached.exists().then_some(cached);
            let (mut w, mut h) = photo_dimensions(photo);
            if let Some(ref p) = local_path
                && let Ok((rw, rh)) = image::image_dimensions(p)
            {
                w = rw;
                h = rh;
            }
            MediaKind::Photo {
                width: w,
                height: h,
                local_path,
            }
        }
        Media::Sticker(st) => {
            let doc_id = st.document.id();
            let cached = paths.sticker_png_path(doc_id);
            let local_path = cached.exists().then_some(cached);
            let is_video = st
                .document
                .mime_type()
                .is_some_and(|m| m.starts_with("video/"));
            let (mut w, mut h) = st
                .document
                .resolution()
                .map(|(rw, rh)| (rw.max(1) as u32, rh.max(1) as u32))
                .unwrap_or((192, 192));
            if let Some(ref p) = local_path
                && let Ok((rw, rh)) = image::image_dimensions(p)
            {
                w = rw;
                h = rh;
            }
            let is_animated = st.is_animated();
            let anim_path = if is_animated {
                let p = paths.sticker_lottie_path(doc_id);
                p.exists().then_some(p)
            } else if is_video {
                let p = paths.sticker_video_path(doc_id);
                p.exists().then_some(p)
            } else {
                None
            };
            MediaKind::Sticker {
                doc_id,
                emoji: st.emoji().to_owned(),
                width: w,
                height: h,
                is_animated,
                is_video,
                local_path,
                anim_path,
            }
        }
        Media::Document(doc) => {
            let mime = doc
                .mime_type()
                .unwrap_or("application/octet-stream")
                .to_owned();
            let file_name = doc
                .name()
                .filter(|n| !n.is_empty())
                .unwrap_or("attachment")
                .to_owned();
            let size_bytes = doc.size().unwrap_or(0) as u64;
            let ext = file_name.rsplit('.').next().unwrap_or("bin");
            let cached = paths.media_path(chat_id, msg_id, ext);
            let local_path = cached.exists().then_some(cached);
            let thumb_candidate = paths.media_thumb_path(chat_id, msg_id);
            let thumb_path = thumb_candidate.exists().then_some(thumb_candidate);

            let (is_round_video, is_voice_audio) = match &doc.raw.document {
                Some(tl::enums::Document::Document(raw_doc)) => {
                    let mut round = false;
                    let mut voice = false;
                    for attr in &raw_doc.attributes {
                        match attr {
                            tl::enums::DocumentAttribute::Video(v) if v.round_message => {
                                round = true;
                            }
                            tl::enums::DocumentAttribute::Audio(a) if a.voice => {
                                voice = true;
                            }
                            _ => {}
                        }
                    }
                    (round, voice)
                }
                _ => (false, false),
            };

            if mime.starts_with("video/") || is_round_video {
                let (w, h) = doc
                    .resolution()
                    .map(|(rw, rh)| (rw.max(1) as u32, rh.max(1) as u32))
                    .unwrap_or((320, 240));
                MediaKind::Video {
                    file_name,
                    duration_secs: doc.duration().unwrap_or(0.0) as u32,
                    width: w,
                    height: h,
                    size_bytes,
                    local_path,
                    thumb_path,
                    round_message: is_round_video,
                }
            } else if mime.starts_with("audio/") || is_voice_audio {
                MediaKind::Audio {
                    file_name,
                    title: doc.audio_title().map(str::to_owned),
                    performer: doc.performer().map(str::to_owned),
                    duration_secs: doc.duration().unwrap_or(0.0) as u32,
                    size_bytes,
                    local_path,
                    is_voice: is_voice_audio,
                }
            } else {
                MediaKind::Document {
                    file_name,
                    mime_type: mime,
                    size_bytes,
                    local_path,
                    thumb_path,
                }
            }
        }
        Media::WebPage(wp) => match &wp.raw.webpage {
            tl::enums::WebPage::Page(p) => MediaKind::WebPage {
                title: p.title.clone().unwrap_or_else(|| p.display_url.clone()),
                site_name: p.site_name.clone().unwrap_or_default(),
                url: p.url.clone(),
            },
            _ => MediaKind::None,
        },
        Media::Poll(poll) => {
            let p = &poll.raw;
            let tl::enums::TextWithEntities::Entities(ref q_ent) = p.question;
            let res = &poll.raw_results;
            let result_map: HashMap<Vec<u8>, (i32, bool, bool)> = res
                .results
                .as_deref()
                .unwrap_or(&[])
                .iter()
                .map(|r| {
                    let tl::enums::PollAnswerVoters::Voters(v) = r;
                    (
                        v.option.clone(),
                        (v.voters.unwrap_or(0), v.chosen, v.correct),
                    )
                })
                .collect();
            let options = p
                .answers
                .iter()
                .filter_map(|ans| {
                    let tl::enums::PollAnswer::Answer(a) = ans else {
                        return None;
                    };
                    let tl::enums::TextWithEntities::Entities(ref a_ent) = a.text;
                    let (voters, chosen, correct) =
                        result_map.get(&a.option).copied().unwrap_or((0, false, false));
                    Some(PollOption {
                        text: a_ent.text.clone(),
                        option_b64: base64::engine::general_purpose::STANDARD.encode(&a.option),
                        voters,
                        chosen,
                        correct,
                    })
                })
                .collect();
            MediaKind::Poll {
                question: q_ent.text.clone(),
                options,
                total_voters: res.total_voters.unwrap_or(0),
                closed: p.closed,
                quiz: p.quiz,
                multiple_choice: p.multiple_choice,
                solution: res.solution.clone(),
            }
        }
        Media::Contact(c) => MediaKind::Contact {
            phone: c.raw.phone_number.clone(),
            first_name: c.raw.first_name.clone(),
            last_name: c.raw.last_name.clone(),
            user_id: c.raw.user_id,
        },
        Media::Geo(g) => MediaKind::Geo {
            lat_e6: (g.raw.lat * 1_000_000.0).round() as i64,
            lon_e6: (g.raw.long * 1_000_000.0).round() as i64,
            title: None,
            address: None,
        },
        Media::Venue(v) => {
            let (lat, lon) = v
                .geo
                .as_ref()
                .map(|g| (g.raw.lat, g.raw.long))
                .unwrap_or((0.0, 0.0));
            MediaKind::Geo {
                lat_e6: (lat * 1_000_000.0).round() as i64,
                lon_e6: (lon * 1_000_000.0).round() as i64,
                title: Some(v.raw_venue.title.clone()),
                address: Some(v.raw_venue.address.clone()),
            }
        }
        Media::Dice(d) => MediaKind::Dice {
            emoticon: d.raw.emoticon.clone(),
            value: d.raw.value,
        },
        _ => MediaKind::None,
    }
}

fn photo_dimensions(photo: &grammers_client::media::Photo) -> (u32, u32) {
    let mut best = (320u32, 240u32);
    let mut max_area = 0u64;
    if let Some(tl::enums::Photo::Photo(raw)) = &photo.raw.photo {
        for sz in &raw.sizes {
            let (w, h) = match sz {
                tl::enums::PhotoSize::Size(s) => (s.w.max(1) as u32, s.h.max(1) as u32),
                tl::enums::PhotoSize::PhotoCachedSize(s) => (s.w.max(1) as u32, s.h.max(1) as u32),
                tl::enums::PhotoSize::Progressive(s) => (s.w.max(1) as u32, s.h.max(1) as u32),
                _ => continue,
            };
            let area = u64::from(w) * u64::from(h);
            if area > max_area {
                max_area = area;
                best = (w, h);
            }
        }
    }
    best
}

/// Automatically pre-download photo/sticker previews per chat into
/// internal cache (`save_to = None` -> `explicit_save = false`, never shows a toast!).
fn trigger_preview_predownloads(state: &Arc<BackendState>, msgs: &[ChatMessage]) {
    let custom_emoji_ids: Vec<i64> = msgs
        .iter()
        .flat_map(|m| m.entities.iter())
        .filter_map(|e| e.custom_emoji_id)
        .collect();
    if !custom_emoji_ids.is_empty() {
        let st_ce = Arc::clone(state);
        tokio::spawn(async move {
            media::load_custom_emojis(st_ce, custom_emoji_ids).await;
        });
    }

    let limit = state
        .auto_download_limit
        .load(Ordering::Relaxed)
        .max(AUTO_DOWNLOAD_PREVIEW_LIMIT.min(10));
    let mut queued = 0usize;
    for msg in msgs.iter().rev() {
        if queued >= limit {
            break;
        }
        let action = match &msg.media {
            MediaKind::Photo { local_path, .. } if local_path.is_none() => Some(false),
            MediaKind::Sticker {
                local_path,
                anim_path,
                is_animated,
                is_video,
                ..
            } if local_path.is_none() || ((*is_animated || *is_video) && anim_path.is_none()) => {
                Some(false)
            }
            MediaKind::Video { thumb_path, .. } if thumb_path.is_none() => Some(true),
            MediaKind::Document {
                mime_type,
                thumb_path,
                ..
            } if mime_type.starts_with("image/") && thumb_path.is_none() => Some(true),
            _ => None,
        };
        if let Some(is_thumb) = action {
            queued += 1;
            let st = Arc::clone(state);
            let cid = msg.chat_id;
            let mid = msg.id;
            tokio::spawn(async move {
                if is_thumb {
                    media::download_message_thumb(st, cid, mid).await;
                } else {
                    media::download_message_media(st, cid, mid, None).await;
                }
            });
        }
    }
}

/// Fetch ALL pinned messages for a chat/group in a single RPC using `InputMessagesFilterPinned`.
pub async fn load_all_pinned_messages(state: Arc<BackendState>, chat_id: i64) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };
    load_pinned_message(state, chat_id, peer_ref).await;
}

/// Fetch all pinned messages (up to 100) using a single direct `messages.search` RPC
/// with `InputMessagesFilterPinned`, emitting both `PinnedMessageLoaded` (latest) and
/// `PinnedMessagesLoaded` (complete list, newest first).
async fn load_pinned_message(state: Arc<BackendState>, chat_id: i64, peer_ref: PeerRef) {
    let req = tl::functions::messages::Search {
        peer: peer_ref.into(),
        q: String::new(),
        from_id: None,
        saved_peer_id: None,
        saved_reaction: None,
        top_msg_id: None,
        filter: tl::enums::MessagesFilter::InputMessagesFilterPinned,
        min_date: 0,
        max_date: 0,
        offset_id: 0,
        add_offset: 0,
        limit: 100,
        max_id: 0,
        min_id: 0,
        hash: 0,
    };

    let mut pinned_list: Vec<ChatMessage> = Vec::new();
    let mut media_entries = Vec::new();

    if let Ok(res) = state.client.invoke(&req).await {
        let (tl_msgs, tl_users, tl_chats) = unpack_tl_messages(res);
        let mut names = collect_cached_peer_names(&state).await;
        names.extend(build_sender_name_map(&tl_users, &tl_chats));
        for raw_m in tl_msgs {
            if let Some((cm, maybe_media)) =
                convert_raw_tl_message(&raw_m, chat_id, None, &names, &state.paths)
            {
                if let Some(m) = maybe_media {
                    media_entries.push(((chat_id, cm.id), m));
                }
                pinned_list.push(cm);
            }
        }
    }

    if pinned_list.is_empty()
        && let Ok(Some(m)) = state.client.get_pinned_message(peer_ref).await
    {
        if let Some(media_obj) = m.media() {
            media_entries.push(((chat_id, m.id()), media_obj));
        }
        pinned_list.push(convert_message(&m, chat_id, None, &state.paths));
    }

    if !media_entries.is_empty() {
        let mut idx = state.media_index.write().await;
        for (k, m) in media_entries {
            idx.insert(k, m);
        }
    }

    let latest = pinned_list.first().cloned();
    state.events.send(BackendEvent::PinnedMessageLoaded {
        chat_id,
        message: latest,
    });
    state.events.send(BackendEvent::PinnedMessagesLoaded {
        chat_id,
        messages: pinned_list,
    });
}

/// Broadcast a standard MTProto typing indicator to the active conversation.
pub async fn send_typing(state: Arc<BackendState>, chat_id: i64) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };
    let req = tl::functions::messages::SetTyping {
        peer: peer_ref.into(),
        top_msg_id: None,
        action: tl::enums::SendMessageAction::SendMessageTypingAction,
    };
    let _ = state.client.invoke(&req).await;
}

pub async fn send_text(
    state: Arc<BackendState>,
    chat_id: i64,
    topic_id: Option<i32>,
    text: String,
    reply_to: Option<i32>,
    silent: bool,
    schedule_date: Option<i32>,
) {
    let trimmed = text.trim();
    if trimmed.is_empty() {
        return;
    }
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        state.toast("Chat not resolved yet", true);
        return;
    };

    if topic_id.is_some() || silent || schedule_date.is_some() {
        let reply_header = match (topic_id, reply_to) {
            (Some(tid), r) => Some(
                tl::types::InputReplyToMessage {
                    reply_to_msg_id: r.unwrap_or(tid),
                    top_msg_id: Some(tid),
                    reply_to_peer_id: None,
                    quote_text: None,
                    quote_entities: None,
                    quote_offset: None,
                    monoforum_peer_id: None,
                    todo_item_id: None,
                    poll_option: None,
                }
                .into(),
            ),
            (None, Some(rid)) => Some(
                tl::types::InputReplyToMessage {
                    reply_to_msg_id: rid,
                    top_msg_id: None,
                    reply_to_peer_id: None,
                    quote_text: None,
                    quote_entities: None,
                    quote_offset: None,
                    monoforum_peer_id: None,
                    todo_item_id: None,
                    poll_option: None,
                }
                .into(),
            ),
            (None, None) => None,
        };
        let req = tl::functions::messages::SendMessage {
            no_webpage: false,
            silent,
            background: false,
            clear_draft: true,
            noforwards: false,
            update_stickersets_order: false,
            invert_media: false,
            allow_paid_floodskip: false,
            peer: peer_ref.into(),
            reply_to: reply_header,
            message: trimmed.to_owned(),
            random_id: next_random_id(),
            reply_markup: None,
            entities: None,
            schedule_date,
            schedule_repeat_period: None,
            send_as: None,
            quick_reply_shortcut: None,
            effect: None,
            allow_paid_stars: None,
            suggested_post: None,
            rich_message: None,
        };
        match state.client.invoke(&req).await {
            Ok(_) => {
                if schedule_date.is_some() {
                    state.toast("Message scheduled", false);
                    load_scheduled_messages(state, chat_id).await;
                } else {
                    if silent {
                        state.toast("Sent silently", false);
                    }
                    select_chat(state, chat_id, topic_id, true).await;
                }
            }
            Err(err) => {
                state.toast(format!("Failed to send message: {err}"), true);
            }
        }
        return;
    }

    let input = InputMessage::new()
        .text(trimmed)
        .reply_to(reply_to)
        .clear_draft(true);

    match state.client.send_message(peer_ref, input).await {
        Ok(sent) => {
            let cm = convert_message(&sent, chat_id, None, &state.paths);
            let _ = state.archive.upsert_messages(std::slice::from_ref(&cm)).await;
            state.events.send(BackendEvent::NewMessage {
                chat_id,
                message: cm,
            });
        }
        Err(err) => {
            state.toast(format!("Failed to send message: {err}"), true);
        }
    }
}

#[allow(clippy::too_many_arguments)]
pub async fn send_attachment(
    state: Arc<BackendState>,
    chat_id: i64,
    topic_id: Option<i32>,
    path: PathBuf,
    caption: String,
    reply_to: Option<i32>,
    silent: bool,
    schedule_date: Option<i32>,
) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };

    state.toast(
        format!(
            "Uploading {}...",
            path.file_name()
                .map(|n| n.to_string_lossy().into_owned())
                .unwrap_or_else(|| "file".to_owned())
        ),
        false,
    );

    let uploaded = match state.client.upload_file(&path).await {
        Ok(u) => u,
        Err(err) => {
            state.toast(format!("Upload failed: {err}"), true);
            return;
        }
    };

    let is_image = path
        .extension()
        .and_then(|e| e.to_str())
        .is_some_and(|ext| {
            matches!(
                ext.to_ascii_lowercase().as_str(),
                "jpg" | "jpeg" | "png" | "webp"
            )
        });

    let schedule_time = schedule_date
        .filter(|&s| s > 0)
        .map(|s| std::time::UNIX_EPOCH + std::time::Duration::from_secs(s as u64));
    let effective_reply = reply_to.or(topic_id);
    let mut input = InputMessage::new()
        .text(caption.trim())
        .reply_to(effective_reply)
        .silent(silent)
        .schedule_date(schedule_time);
    input = if is_image {
        input.photo(uploaded)
    } else {
        input.file(uploaded)
    };

    match state.client.send_message(peer_ref, input).await {
        Ok(sent) => {
            if schedule_date.is_some() {
                state.toast("Attachment scheduled", false);
                load_scheduled_messages(state, chat_id).await;
                return;
            }
            if let Some(m) = sent.media() {
                state.media_index.write().await.insert((chat_id, sent.id()), m);
            }
            let cm = convert_message(&sent, chat_id, topic_id, &state.paths);
            let _ = state.archive.upsert_messages(std::slice::from_ref(&cm)).await;
            state.events.send(BackendEvent::NewMessage {
                chat_id,
                message: cm.clone(),
            });
            if matches!(cm.media, MediaKind::Photo { .. }) {
                media::download_message_media(state, chat_id, cm.id, None).await;
            }
        }
        Err(err) => {
            state.toast(format!("Failed to send attachment: {err}"), true);
        }
    }
}

/// Upload and send a native Telegram Voice Note (`DocumentAttributeAudio { voice: true }`).
pub async fn send_voice_note(
    state: Arc<BackendState>,
    chat_id: i64,
    topic_id: Option<i32>,
    path: PathBuf,
    duration_secs: u32,
    reply_to: Option<i32>,
) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };

    let uploaded = match state.client.upload_file(&path).await {
        Ok(u) => u,
        Err(err) => {
            state.toast(format!("Voice note upload failed: {err}"), true);
            return;
        }
    };

    let mime = match path
        .extension()
        .and_then(|e| e.to_str())
        .map(str::to_ascii_lowercase)
        .as_deref()
    {
        Some("ogg" | "opus") => "audio/ogg",
        Some("mp3") => "audio/mpeg",
        Some("wav") => "audio/wav",
        _ => "audio/mp4",
    };

    let audio_media = grammers_client::media::InputAudio::new(uploaded)
        .mime_type(mime)
        .voice(true)
        .duration(std::time::Duration::from_secs(u64::from(
            duration_secs.max(1),
        )));

    let effective_reply = reply_to.or(topic_id);
    let input = InputMessage::new()
        .media(audio_media)
        .reply_to(effective_reply);

    match state.client.send_message(peer_ref, input).await {
        Ok(sent) => {
            if let Some(m) = sent.media() {
                state.media_index.write().await.insert((chat_id, sent.id()), m);
            }
            let mut cm = convert_message(&sent, chat_id, topic_id, &state.paths);
            if let MediaKind::Audio {
                ref mut local_path,
                ref mut is_voice,
                ..
            } = cm.media
            {
                *is_voice = true;
                if local_path.is_none() && path.exists() {
                    *local_path = Some(path);
                }
            }
            let _ = state.archive.upsert_messages(std::slice::from_ref(&cm)).await;
            state.events.send(BackendEvent::NewMessage {
                chat_id,
                message: cm,
            });
        }
        Err(err) => {
            state.toast(format!("Failed to send voice note: {err}"), true);
        }
    }
}

/// Upload and send either a Telegram Circular Video Note (`round_message: true`)
/// or a standard streaming camera video (`round_message: false`).
#[allow(clippy::too_many_arguments)]
pub async fn send_video_note(
    state: Arc<BackendState>,
    chat_id: i64,
    topic_id: Option<i32>,
    path: PathBuf,
    duration_secs: u32,
    width: u32,
    height: u32,
    round_message: bool,
    caption: String,
    reply_to: Option<i32>,
) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };

    state.toast(
        if round_message {
            "Sending video note…"
        } else {
            "Uploading video…"
        },
        false,
    );

    let uploaded = match state.client.upload_file(&path).await {
        Ok(u) => u,
        Err(err) => {
            state.toast(format!("Video upload failed: {err}"), true);
            return;
        }
    };

    let (w, h) = if round_message {
        let side = width.min(height).clamp(240, 640) as i32;
        (side, side)
    } else {
        (width.max(320) as i32, height.max(240) as i32)
    };

    let video_media = grammers_client::media::InputVideo::new(uploaded)
        .mime_type("video/mp4")
        .round_message(round_message)
        .supports_streaming(true)
        .duration(std::time::Duration::from_secs(u64::from(
            duration_secs.max(1),
        )))
        .size(w, h);

    let effective_reply = reply_to.or(topic_id);
    let input = InputMessage::new()
        .text(if round_message { "" } else { caption.trim() })
        .media(video_media)
        .reply_to(effective_reply);

    match state.client.send_message(peer_ref, input).await {
        Ok(sent) => {
            if let Some(m) = sent.media() {
                state.media_index.write().await.insert((chat_id, sent.id()), m);
            }
            let mut cm = convert_message(&sent, chat_id, topic_id, &state.paths);
            if let MediaKind::Video {
                ref mut local_path,
                round_message: ref mut rm,
                ..
            } = cm.media
            {
                *rm = round_message;
                if local_path.is_none() && path.exists() {
                    *local_path = Some(path);
                }
            }
            let _ = state.archive.upsert_messages(std::slice::from_ref(&cm)).await;
            state.events.send(BackendEvent::NewMessage {
                chat_id,
                message: cm.clone(),
            });
            media::download_message_thumb(state, chat_id, cm.id).await;
        }
        Err(err) => {
            state.toast(format!("Failed to send video: {err}"), true);
        }
    }
}

pub async fn send_sticker(
    state: Arc<BackendState>,
    chat_id: i64,
    topic_id: Option<i32>,
    sticker: StickerItem,
    reply_to: Option<i32>,
    silent: bool,
    schedule_date: Option<i32>,
) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };

    let media_input = tl::enums::InputMedia::Document(tl::types::InputMediaDocument {
        spoiler: false,
        id: tl::enums::InputDocument::Document(tl::types::InputDocument {
            id: sticker.doc_id,
            access_hash: sticker.access_hash,
            file_reference: sticker.file_reference,
        }),
        video_cover: None,
        video_timestamp: None,
        ttl_seconds: None,
        query: None,
    });

    let schedule_time = schedule_date
        .filter(|&s| s > 0)
        .map(|s| std::time::UNIX_EPOCH + std::time::Duration::from_secs(s as u64));
    let effective_reply = reply_to.or(topic_id);
    let input = InputMessage::new()
        .media(media_input)
        .reply_to(effective_reply)
        .silent(silent)
        .schedule_date(schedule_time);

    match state.client.send_message(peer_ref, input).await {
        Ok(sent) => {
            if schedule_date.is_some() {
                state.toast("Sticker scheduled", false);
                load_scheduled_messages(state, chat_id).await;
                return;
            }
            if let Some(m) = sent.media() {
                state.media_index.write().await.insert((chat_id, sent.id()), m);
            }
            let cm = convert_message(&sent, chat_id, topic_id, &state.paths);
            let _ = state.archive.upsert_messages(std::slice::from_ref(&cm)).await;
            state.events.send(BackendEvent::NewMessage {
                chat_id,
                message: cm,
            });
        }
        Err(err) => {
            state.toast(format!("Failed to send sticker: {err}"), true);
        }
    }
}

/// Fetch all scheduled messages queued in `chat_id` (`messages.getScheduledHistory`).
pub async fn load_scheduled_messages(state: Arc<BackendState>, chat_id: i64) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };
    let req = tl::functions::messages::GetScheduledHistory {
        peer: peer_ref.into(),
        hash: 0,
    };
    match state.client.invoke(&req).await {
        Ok(res) => {
            let (tl_msgs, tl_users, tl_chats) = unpack_tl_messages(res);
            let mut names = collect_cached_peer_names(&state).await;
            names.extend(build_sender_name_map(&tl_users, &tl_chats));
            let mut list = Vec::new();
            for raw_m in tl_msgs {
                if let Some((mut cm, _)) =
                    convert_raw_tl_message(&raw_m, chat_id, None, &names, &state.paths)
                {
                    cm.scheduled = true;
                    list.push(cm);
                }
            }
            list.sort_by_key(|m| m.date);
            state.events.send(BackendEvent::ScheduledMessagesLoaded {
                chat_id,
                messages: list,
            });
        }
        Err(err) => {
            tracing::debug!("Failed to load scheduled messages for {chat_id}: {err}");
        }
    }
}

/// Delete one or more scheduled messages (`messages.deleteScheduledMessages`).
pub async fn delete_scheduled_messages(state: Arc<BackendState>, chat_id: i64, msg_ids: Vec<i32>) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };
    let req = tl::functions::messages::DeleteScheduledMessages {
        peer: peer_ref.into(),
        id: msg_ids,
    };
    match state.client.invoke(&req).await {
        Ok(_) => {
            state.toast("Scheduled message deleted", false);
            load_scheduled_messages(state, chat_id).await;
        }
        Err(err) => {
            state.toast(format!("Could not delete scheduled message: {err}"), true);
        }
    }
}

/// Immediately send one or more scheduled messages now (`messages.sendScheduledMessages`).
pub async fn send_scheduled_now(state: Arc<BackendState>, chat_id: i64, msg_ids: Vec<i32>) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };
    let req = tl::functions::messages::SendScheduledMessages {
        peer: peer_ref.into(),
        id: msg_ids,
    };
    match state.client.invoke(&req).await {
        Ok(_) => {
            state.toast("Scheduled message sent now", false);
            load_scheduled_messages(Arc::clone(&state), chat_id).await;
            select_chat(state, chat_id, None, true).await;
        }
        Err(err) => {
            state.toast(format!("Could not send scheduled message: {err}"), true);
        }
    }
}

pub async fn edit_message(
    state: Arc<BackendState>,
    chat_id: i64,
    msg_id: i32,
    new_text: String,
) {
    let trimmed = new_text.trim().to_owned();
    if trimmed.is_empty() {
        return;
    }
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };

    match state
        .client
        .edit_message(peer_ref, msg_id, trimmed.as_str())
        .await
    {
        Ok(()) => {
            if let Ok(mut msgs) = state.client.get_messages_by_id(peer_ref, &[msg_id]).await
                && let Some(Some(updated)) = msgs.pop()
            {
                let cm = convert_message(&updated, chat_id, None, &state.paths);
                let _ = state.archive.upsert_messages(std::slice::from_ref(&cm)).await;
                state.events.send(BackendEvent::MessageEdited {
                    chat_id,
                    message: cm,
                });
            }
        }
        Err(err) => {
            state.toast(format!("Could not edit message: {err}"), true);
        }
    }
}

pub async fn delete_message(state: Arc<BackendState>, chat_id: i64, msg_id: i32) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };
    match state.client.delete_messages(peer_ref, &[msg_id]).await {
        Ok(_) => {
            let _ = state.archive.delete_messages(Some(chat_id), &[msg_id]).await;
            state.events.send(BackendEvent::MessagesDeleted {
                chat_id: Some(chat_id),
                message_ids: vec![msg_id],
            });
        }
        Err(err) => {
            state.toast(format!("Could not delete message: {err}"), true);
        }
    }
}

pub async fn forward_message(
    state: Arc<BackendState>,
    from_chat_id: i64,
    to_chat_id: i64,
    msg_id: i32,
) {
    let Some(from_ref) = state.resolve_peer_ref(from_chat_id).await else {
        return;
    };
    let Some(to_ref) = state.resolve_peer_ref(to_chat_id).await else {
        return;
    };

    match state
        .client
        .forward_messages(to_ref, &[msg_id], from_ref)
        .await
    {
        Ok(forwarded) => {
            state.toast("Message forwarded", false);
            for item in forwarded.into_iter().flatten() {
                let cm = convert_message(&item, to_chat_id, None, &state.paths);
                let _ = state.archive.upsert_messages(std::slice::from_ref(&cm)).await;
                state.events.send(BackendEvent::NewMessage {
                    chat_id: to_chat_id,
                    message: cm,
                });
            }
        }
        Err(err) => {
            state.toast(format!("Forward failed: {err}"), true);
        }
    }
}

pub async fn set_pinned(state: Arc<BackendState>, chat_id: i64, msg_id: i32, pin: bool) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };
    let res = if pin {
        state.client.pin_message(peer_ref, msg_id).await
    } else {
        state.client.unpin_message(peer_ref, msg_id).await
    };
    match res {
        Ok(()) => {
            load_pinned_message(state, chat_id, peer_ref).await;
        }
        Err(err) => {
            state.toast(format!("Could not update pin: {err}"), true);
        }
    }
}

pub async fn send_reaction(
    state: Arc<BackendState>,
    chat_id: i64,
    msg_id: i32,
    emoji: Option<String>,
) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };
    let reactions = match emoji {
        Some(em) => InputReactions::emoticon(em).add_to_recent(),
        None => InputReactions::remove(),
    };
    if let Err(err) = state
        .client
        .send_reactions(peer_ref, msg_id, reactions)
        .await
    {
        state.toast(format!("Reaction failed: {err}"), true);
    } else if let Ok(mut msgs) = state.client.get_messages_by_id(peer_ref, &[msg_id]).await
        && let Some(Some(updated)) = msgs.pop()
    {
        let cm = convert_message(&updated, chat_id, None, &state.paths);
        let _ = state.archive.upsert_messages(std::slice::from_ref(&cm)).await;
        state.events.send(BackendEvent::MessageEdited {
            chat_id,
            message: cm,
        });
    }
}

pub async fn mark_as_read(state: Arc<BackendState>, chat_id: i64) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };
    let _ = state.client.mark_as_read(peer_ref).await;
}

/// Fetch shared URLs in a chat for the right-hand Info / Links panel.
pub async fn load_peer_links(state: Arc<BackendState>, chat_id: i64) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };
    let mut iter = state
        .client
        .search_messages(peer_ref)
        .filter(tl::enums::MessagesFilter::InputMessagesFilterUrl)
        .limit(30);

    let mut links = Vec::new();
    while let Ok(Some(msg)) = iter.next().await {
        let text = msg.text();
        if let Some(url) = extract_first_url(text) {
            links.push(SharedLink {
                msg_id: msg.id(),
                url,
                snippet: text.replace('\n', " ").chars().take(80).collect(),
                date: msg.date().as_second(),
            });
        }
    }
    state
        .events
        .send(BackendEvent::PeerLinksLoaded { chat_id, links });
}

/// Vote (or retract vote with empty `options_b64`) on an official Telegram Poll / Quiz
/// via `messages.sendVote`, then refresh the message so percentages update live.
pub async fn vote_poll(
    state: Arc<BackendState>,
    chat_id: i64,
    msg_id: i32,
    options_b64: Vec<String>,
) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };
    let options: Vec<Vec<u8>> = options_b64
        .iter()
        .filter_map(|b| base64::engine::general_purpose::STANDARD.decode(b).ok())
        .collect();
    let req = tl::functions::messages::SendVote {
        peer: peer_ref.into(),
        msg_id,
        options,
    };
    match state.client.invoke(&req).await {
        Ok(_) => {
            if let Ok(mut list) = state.client.get_messages_by_id(peer_ref, &[msg_id]).await
                && let Some(Some(updated)) = list.pop()
            {
                let cm = convert_message(&updated, chat_id, None, &state.paths);
                let _ = state.archive.upsert_messages(std::slice::from_ref(&cm)).await;
                state.events.send(BackendEvent::MessageEdited {
                    chat_id,
                    message: cm,
                });
            }
        }
        Err(err) => {
            state.toast(format!("Could not vote in poll: {err}"), true);
        }
    }
}

/// Press an inline bot callback button via `messages.getBotCallbackAnswer`.
pub async fn press_inline_button(
    state: Arc<BackendState>,
    chat_id: i64,
    msg_id: i32,
    data_b64: String,
) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };
    let Ok(data) = base64::engine::general_purpose::STANDARD.decode(&data_b64) else {
        return;
    };
    let req = tl::functions::messages::GetBotCallbackAnswer {
        game: false,
        peer: peer_ref.into(),
        msg_id,
        data: Some(data),
        password: None,
    };
    match state.client.invoke(&req).await {
        Ok(tl::enums::messages::BotCallbackAnswer::Answer(ans)) => {
            if ans.message.is_some() || ans.url.is_some() {
                state.events.send(BackendEvent::BotCallbackResult {
                    message: ans.message,
                    alert: ans.alert,
                    url: ans.url,
                });
            }
        }
        Err(err) => {
            state.toast(format!("Bot button error: {err}"), true);
        }
    }
}

/// Synchronize a message draft to Telegram Cloud (`messages.saveDraft`) so drafts
/// appear seamlessly across Mobile and Telegram Desktop.
pub async fn save_draft(
    state: Arc<BackendState>,
    chat_id: i64,
    text: String,
    reply_to: Option<i32>,
) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };
    let req = tl::functions::messages::SaveDraft {
        no_webpage: false,
        invert_media: false,
        rich_message: None,
        reply_to: reply_to.map(|rid| {
            tl::enums::InputReplyTo::Message(tl::types::InputReplyToMessage {
                reply_to_msg_id: rid,
                top_msg_id: None,
                reply_to_peer_id: None,
                quote_text: None,
                quote_entities: None,
                quote_offset: None,
                monoforum_peer_id: None,
                todo_item_id: None,
                poll_option: None,
            })
        }),
        peer: peer_ref.into(),
        message: text,
        entities: None,
        media: None,
        effect: None,
        suggested_post: None,
    };
    let _ = state.client.invoke(&req).await;
}

fn extract_first_url(text: &str) -> Option<String> {
    for word in text.split_whitespace() {
        let trimmed = word.trim_matches(|c: char| matches!(c, '(' | ')' | '[' | ']' | ',' | '.'));
        if trimmed.starts_with("https://") || trimmed.starts_with("http://") {
            return Some(trimmed.to_owned());
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn formats_group_join_leave_add_and_signup_service_actions() {
        let mut names = HashMap::new();
        names.insert(1086474473, "Jeff Cortez".to_owned());
        names.insert(1554017675, "MiReina 💕".to_owned());

        let left = tl::enums::MessageAction::ChatDeleteUser(tl::types::MessageActionChatDeleteUser {
            user_id: 1554017675,
        });
        assert_eq!(
            format_service_action(&left, "MiReina 💕", Some(1554017675), &names),
            "MiReina 💕 left the group"
        );

        let removed = tl::enums::MessageAction::ChatDeleteUser(
            tl::types::MessageActionChatDeleteUser {
                user_id: 1554017675,
            },
        );
        assert_eq!(
            format_service_action(&removed, "Jeff Cortez", Some(1086474473), &names),
            "Jeff Cortez removed MiReina 💕"
        );

        let added = tl::enums::MessageAction::ChatAddUser(tl::types::MessageActionChatAddUser {
            users: vec![1554017675],
        });
        assert_eq!(
            format_service_action(&added, "Jeff Cortez", Some(1086474473), &names),
            "Jeff Cortez added MiReina 💕"
        );

        let joined_self =
            tl::enums::MessageAction::ChatAddUser(tl::types::MessageActionChatAddUser {
                users: vec![1554017675],
            });
        assert_eq!(
            format_service_action(&joined_self, "MiReina 💕", Some(1554017675), &names),
            "MiReina 💕 joined the group"
        );

        assert_eq!(
            format_service_action(
                &tl::enums::MessageAction::ContactSignUp,
                "Brisa G12",
                Some(9089990943),
                &names
            ),
            "Brisa G12 joined Telegram"
        );
    }
}
