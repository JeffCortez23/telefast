use std::collections::HashMap;
use std::sync::Arc;

use grammers_client::media::Downloadable;
use grammers_client::peer::Peer;
use grammers_session::types::{PeerAuth, PeerId, PeerRef};
use grammers_tl_types as tl;

use crate::backend::file_loader::{DownloadPriority, FileKey};
use crate::backend::{BackendState, is_session_invalid, media};
use crate::model::{BackendEvent, PeerStoriesSummary, StoryItem};

struct StoryDownload {
    location: tl::enums::InputFileLocation,
    size: Option<usize>,
    dc_id: Option<i32>,
}

impl Downloadable for StoryDownload {
    fn to_raw_input_location(&self) -> Option<tl::enums::InputFileLocation> {
        Some(self.location.clone())
    }

    fn size(&self) -> Option<usize> {
        self.size
    }

    fn dc_id(&self) -> Option<i32> {
        self.dc_id
    }
}

/// Fetch active Telegram Stories from all contacts/channels (`stories.getAllStories`).
pub async fn load_all_stories(state: Arc<BackendState>) {
    let req = tl::functions::stories::GetAllStories {
        next: false,
        hidden: false,
        state: None,
    };

    let resp = match state.client.invoke(&req).await {
        Ok(r) => r,
        Err(err) => {
            if !is_session_invalid(&err) {
                tracing::debug!("stories.getAllStories failed: {err}");
            }
            return;
        }
    };

    let tl::enums::stories::AllStories::Stories(all) = resp else {
        return;
    };

    let mut names: HashMap<i64, String> = HashMap::new();
    let mut peers_to_cache: Vec<(i64, PeerRef, Peer)> = Vec::new();

    for raw_user in all.users {
        if let tl::enums::User::User(ref u) = raw_user {
            let pid = PeerId::user_unchecked(u.id).bot_api_dialog_id_unchecked();
            let full = format!(
                "{} {}",
                u.first_name.as_deref().unwrap_or(""),
                u.last_name.as_deref().unwrap_or("")
            )
            .trim()
            .to_owned();
            let title = if u.is_self {
                "My Story".to_owned()
            } else if !full.is_empty() {
                full
            } else if let Some(ref un) = u.username {
                format!("@{un}")
            } else {
                format!("User {}", u.id)
            };
            names.insert(pid, title);
            let pref = PeerRef {
                id: PeerId::user_unchecked(u.id),
                auth: PeerAuth::from_hash(u.access_hash.unwrap_or(0)),
            };
            let pobj = Peer::User(grammers_client::peer::User::from_raw(
                &state.client,
                raw_user.clone(),
            ));
            peers_to_cache.push((pid, pref, pobj));
        }
    }
    for raw_chat in all.chats {
        let pobj = Peer::from_raw(&state.client, raw_chat);
        let pid = pobj.id().bot_api_dialog_id_unchecked();
        if let Some(title) = pobj.name() {
            names.insert(pid, title.to_owned());
        }
        let pref = pobj
            .to_ref()
            .await
            .ok()
            .flatten()
            .unwrap_or_else(|| pobj.id().to_ambient_ref());
        peers_to_cache.push((pid, pref, pobj));
    }

    if !peers_to_cache.is_empty() {
        let mut refs_guard = state.cached_peers.write().await;
        let mut objs_guard = state.peer_objects.write().await;
        for (pid, pref, pobj) in &peers_to_cache {
            refs_guard.entry(*pid).or_insert(*pref);
            objs_guard.entry(*pid).or_insert_with(|| pobj.clone());
        }
    }

    let mut summaries = Vec::new();
    let mut media_to_index: Vec<((i64, i32), tl::enums::MessageMedia)> = Vec::new();
    let mut avatars_to_fetch: Vec<(i64, Peer)> = Vec::new();

    for peer_stories_enum in all.peer_stories {
        let tl::enums::PeerStories::Stories(ps) = peer_stories_enum;
        let peer_id = PeerId::from(ps.peer).bot_api_dialog_id_unchecked();
        let max_read_id = ps.max_read_id.unwrap_or(0);
        let title = names
            .get(&peer_id)
            .cloned()
            .unwrap_or_else(|| format!("Story {peer_id}"));
        let av = state.paths.avatar_path(peer_id);
        let avatar_path = av.exists().then_some(av);
        if avatar_path.is_none()
            && let Some((_, _, pobj)) = peers_to_cache.iter().find(|(id, _, _)| *id == peer_id)
        {
            avatars_to_fetch.push((peer_id, pobj.clone()));
        }

        let mut items = Vec::new();
        for raw_item in ps.stories {
            let tl::enums::StoryItem::Item(si) = raw_item else {
                continue;
            };
            let (is_video, duration_secs) = classify_story_media(&si.media);
            let ext = if is_video { "mp4" } else { "jpg" };
            let cached_media = state.paths.story_media_path(peer_id, si.id, ext);
            let media_path = cached_media.exists().then_some(cached_media);
            let cached_thumb = state.paths.story_media_path(peer_id, si.id, "thumb.jpg");
            let thumb_path = cached_thumb.exists().then_some(cached_thumb);

            let (views_count, reactions_count) = match si.views {
                Some(tl::enums::StoryViews::Views(v)) => {
                    (v.views_count, v.reactions_count.unwrap_or(0))
                }
                None => (0, 0),
            };
            let my_reaction = match si.sent_reaction {
                Some(tl::enums::Reaction::Emoji(e)) => Some(e.emoticon),
                _ => None,
            };

            media_to_index.push(((peer_id, si.id), si.media));
            items.push(StoryItem {
                id: si.id,
                peer_id,
                date: i64::from(si.date),
                expire_date: i64::from(si.expire_date),
                caption: si.caption.unwrap_or_default(),
                is_video,
                duration_secs,
                media_path,
                thumb_path,
                seen: si.id <= max_read_id,
                views_count,
                reactions_count,
                my_reaction,
            });
        }

        if items.is_empty() {
            continue;
        }
        items.sort_by_key(|s| s.id);
        let has_unread = items.iter().any(|s| !s.seen);
        summaries.push(PeerStoriesSummary {
            peer_id,
            title,
            avatar_path,
            max_read_id,
            has_unread,
            stories: items,
        });
    }

    if !media_to_index.is_empty() {
        let mut idx = state.story_media_index.write().await;
        for (k, m) in media_to_index {
            idx.insert(k, m);
        }
    }

    // Unread stories first, preserving Telegram recency within each group.
    summaries.sort_by_key(|a| std::cmp::Reverse(a.has_unread));
    state.events.send(BackendEvent::StoriesLoaded(summaries));

    // Background-download missing avatars for visible story peers (up to 10).
    for (pid, pobj) in avatars_to_fetch.into_iter().take(10) {
        let st_av = Arc::clone(&state);
        tokio::spawn(async move {
            media::download_peer_avatar(st_av, pid, pobj).await;
        });
    }
}

fn classify_story_media(media: &tl::enums::MessageMedia) -> (bool, u32) {
    match media {
        tl::enums::MessageMedia::Document(d) => {
            if let Some(tl::enums::Document::Document(doc)) = &d.document {
                let mut dur = 0u32;
                let mut is_vid = doc.mime_type.starts_with("video/");
                for attr in &doc.attributes {
                    if let tl::enums::DocumentAttribute::Video(v) = attr {
                        is_vid = true;
                        dur = v.duration.max(0.0).round() as u32;
                    }
                }
                return (is_vid, dur);
            }
            (false, 0)
        }
        _ => (false, 0),
    }
}

/// Download a story's photo or video media via `FileLoader` with `Urgent` priority.
pub async fn download_story_media(state: Arc<BackendState>, peer_id: i64, story_id: i32) {
    let media_opt = state
        .story_media_index
        .read()
        .await
        .get(&(peer_id, story_id))
        .cloned();
    let Some(raw_media) = media_opt else {
        return;
    };

    match raw_media {
        tl::enums::MessageMedia::Photo(p) => {
            let Some(tl::enums::Photo::Photo(photo)) = p.photo else {
                return;
            };
            let dest = state.paths.story_media_path(peer_id, story_id, "jpg");
            if dest.exists() && std::fs::metadata(&dest).is_ok_and(|m| m.len() > 0) {
                state.events.send(BackendEvent::StoryMediaReady {
                    peer_id,
                    story_id,
                    path: dest,
                    is_video: false,
                });
                return;
            }
            let Some(_lease) = state
                .file_loader
                .acquire(
                    FileKey::Media(peer_id, story_id.wrapping_add(1_000_000_000)),
                    photo.dc_id,
                    DownloadPriority::Urgent,
                    Some(peer_id),
                )
                .await
            else {
                return;
            };
            let best_type = photo
                .sizes
                .iter()
                .filter_map(|sz| match sz {
                    tl::enums::PhotoSize::Size(s) => Some((s.w * s.h, s.r#type.clone())),
                    tl::enums::PhotoSize::Progressive(s) => Some((s.w * s.h, s.r#type.clone())),
                    _ => None,
                })
                .max_by_key(|(area, _)| *area)
                .map(|(_, t)| t);

            let Some(thumb_size) = best_type else {
                return;
            };
            let dl = StoryDownload {
                location: tl::types::InputPhotoFileLocation {
                    id: photo.id,
                    access_hash: photo.access_hash,
                    file_reference: photo.file_reference,
                    thumb_size,
                }
                .into(),
                size: None,
                dc_id: Some(photo.dc_id),
            };
            let tmp = dest.with_extension("jpg.part");
            let mut iter = state.client.iter_download(&dl).chunk_size(64 * 1024);
            let mut bytes = Vec::new();
            while let Ok(Some(chunk)) = iter.next().await {
                bytes.extend_from_slice(&chunk);
            }
            if !bytes.is_empty()
                && tokio::fs::write(&tmp, &bytes).await.is_ok()
                && std::fs::rename(&tmp, &dest).is_ok()
            {
                state.events.send(BackendEvent::StoryMediaReady {
                    peer_id,
                    story_id,
                    path: dest,
                    is_video: false,
                });
            } else {
                let _ = std::fs::remove_file(&tmp);
            }
        }
        tl::enums::MessageMedia::Document(d) => {
            let Some(tl::enums::Document::Document(doc)) = d.document else {
                return;
            };
            let is_video = doc.mime_type.starts_with("video/");
            let ext = if is_video { "mp4" } else { "jpg" };
            let dest = state.paths.story_media_path(peer_id, story_id, ext);
            if dest.exists() && std::fs::metadata(&dest).is_ok_and(|m| m.len() > 0) {
                state.events.send(BackendEvent::StoryMediaReady {
                    peer_id,
                    story_id,
                    path: dest,
                    is_video,
                });
                return;
            }
            let Some(_lease) = state
                .file_loader
                .acquire(
                    FileKey::Media(peer_id, story_id.wrapping_add(1_000_000_000)),
                    doc.dc_id,
                    DownloadPriority::Urgent,
                    Some(peer_id),
                )
                .await
            else {
                return;
            };
            let dl = StoryDownload {
                location: tl::types::InputDocumentFileLocation {
                    id: doc.id,
                    access_hash: doc.access_hash,
                    file_reference: doc.file_reference,
                    thumb_size: String::new(),
                }
                .into(),
                size: Some(doc.size as usize),
                dc_id: Some(doc.dc_id),
            };
            let tmp = dest.with_extension("part");
            if state.client.download_media(&dl, &tmp).await.is_ok()
                && std::fs::metadata(&tmp).is_ok_and(|m| m.len() > 0)
            {
                if std::fs::rename(&tmp, &dest).is_err() {
                    let _ = std::fs::copy(&tmp, &dest);
                    let _ = std::fs::remove_file(&tmp);
                }
                state.events.send(BackendEvent::StoryMediaReady {
                    peer_id,
                    story_id,
                    path: dest,
                    is_video,
                });
            } else {
                let _ = std::fs::remove_file(&tmp);
            }
        }
        _ => {}
    }
}

/// Mark a peer's stories up to `max_id` as read (`stories.readStories`).
pub async fn read_stories(state: Arc<BackendState>, peer_id: i64, max_id: i32) {
    let Some(peer_ref) = state.resolve_peer_ref(peer_id).await else {
        return;
    };
    let req = tl::functions::stories::ReadStories {
        peer: peer_ref.into(),
        max_id,
    };
    let _ = state.client.invoke(&req).await;
}

/// Send or clear a quick reaction on a Telegram Story (`stories.sendReaction`).
pub async fn react_story(
    state: Arc<BackendState>,
    peer_id: i64,
    story_id: i32,
    emoji: Option<String>,
) {
    let Some(peer_ref) = state.resolve_peer_ref(peer_id).await else {
        return;
    };
    let reaction = match emoji {
        Some(em) if !em.trim().is_empty() => {
            tl::enums::Reaction::Emoji(tl::types::ReactionEmoji { emoticon: em })
        }
        _ => tl::enums::Reaction::Empty,
    };
    let req = tl::functions::stories::SendReaction {
        add_to_recent: true,
        peer: peer_ref.into(),
        story_id,
        reaction,
    };
    if let Err(err) = state.client.invoke(&req).await {
        state.toast(format!("Story reaction failed: {err}"), true);
    }
}
