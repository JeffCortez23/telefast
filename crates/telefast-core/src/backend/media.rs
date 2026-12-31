use std::io::Read as _;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use flate2::read::GzDecoder;
use grammers_client::Client;
use grammers_client::media::{Downloadable, Media};
use grammers_client::peer::Peer;
use grammers_tl_types as tl;
use tokio::sync::Semaphore;

use crate::backend::BackendState;
use crate::backend::file_loader::{DownloadPriority, FileKey};
use crate::ffmpeg;
use crate::model::{BackendEvent, CustomEmojiAsset, StickerItem, StickerPack};
use crate::paths::AppPaths;

/// Downloadable wrapper for peer profile photos with explicit `dc_id` so we never
/// trigger unnecessary `FILE_MIGRATE` errors and can use Telegram's required 64 KiB chunk size.
struct AvatarDownload {
    location: tl::enums::InputFileLocation,
    dc_id: Option<i32>,
}

impl Downloadable for AvatarDownload {
    fn to_raw_input_location(&self) -> Option<tl::enums::InputFileLocation> {
        Some(self.location.clone())
    }

    fn dc_id(&self) -> Option<i32> {
        self.dc_id
    }
}

fn peer_photo_meta(peer: &Peer) -> Option<(i64, i32)> {
    match peer {
        Peer::User(u) => u.photo().map(|p| (p.photo_id, p.dc_id)),
        Peer::Group(g) => g.photo().map(|p| (p.photo_id, p.dc_id)),
        Peer::Channel(c) => c.photo().map(|p| (p.photo_id, p.dc_id)),
        Peer::Community(c) => c.photo().map(|p| (p.photo_id, p.dc_id)),
    }
}

/// On-demand avatar loader invoked for any visible chat row, folder item, search result,
/// or active conversation header.
///
/// Uses cached `Peer` objects when available, or resolves the peer's photo metadata directly
/// via MTProto (`users.getUsers` / `messages.getChats` / `channels.getChannels`) so avatars
/// appear immediately even during WarmBoot or inside filtered folders!
pub async fn download_avatar_by_id(state: Arc<BackendState>, peer_id: i64) {
    let dest = state.paths.avatar_path(peer_id);
    if dest.exists() && std::fs::metadata(&dest).is_ok_and(|m| m.len() > 0) {
        state.events.send(BackendEvent::AvatarReady {
            peer_id,
            path: dest,
        });
        return;
    }

    let cached_peer = state.peer_objects.read().await.get(&peer_id).cloned();
    if let Some(peer) = cached_peer {
        download_peer_avatar(state, peer_id, peer).await;
        return;
    }

    // Peer not in `peer_objects` yet (e.g. WarmBoot before full dialog sync finished):
    // fetch minimal peer info using its cached `PeerRef` so its avatar loads right away!
    let Some(peer_ref) = state.resolve_peer_ref(peer_id).await else {
        return;
    };

    let fetched_peer = match peer_ref.id.kind() {
        grammers_session::types::PeerKind::User => {
            let req = tl::functions::users::GetUsers {
                id: vec![tl::enums::InputUser::User(tl::types::InputUser {
                    user_id: peer_ref.id.bare_id_unchecked(),
                    access_hash: peer_ref.auth.hash(),
                })],
            };
            state.client.invoke(&req).await.ok().and_then(|mut list| {
                list.pop()
                    .map(|u| Peer::User(grammers_client::peer::User::from_raw(&state.client, u)))
            })
        }
        grammers_session::types::PeerKind::Chat => {
            let req = tl::functions::messages::GetChats {
                id: vec![peer_ref.id.bare_id_unchecked()],
            };
            state.client.invoke(&req).await.ok().and_then(|res| {
                let mut chats = match res {
                    tl::enums::messages::Chats::Chats(c) => c.chats,
                    tl::enums::messages::Chats::Slice(c) => c.chats,
                };
                chats.pop().map(|c| Peer::from_raw(&state.client, c))
            })
        }
        grammers_session::types::PeerKind::Channel => {
            let req = tl::functions::channels::GetChannels {
                id: vec![tl::enums::InputChannel::Channel(tl::types::InputChannel {
                    channel_id: peer_ref.id.bare_id_unchecked(),
                    access_hash: peer_ref.auth.hash(),
                })],
            };
            state.client.invoke(&req).await.ok().and_then(|res| {
                let mut chats = match res {
                    tl::enums::messages::Chats::Chats(c) => c.chats,
                    tl::enums::messages::Chats::Slice(c) => c.chats,
                };
                chats.pop().map(|c| Peer::from_raw(&state.client, c))
            })
        }
    };

    if let Some(peer) = fetched_peer {
        state.peer_objects.write().await.insert(peer_id, peer.clone());
        download_peer_avatar(state, peer_id, peer).await;
    }
}

/// Download a peer's profile photo into cache bounded by `avatar_sem`.
///
/// Uses `chunk_size(64 * 1024)` and the exact `dc_id` from `UserProfilePhoto`/`ChatPhoto`,
/// because Telegram's `upload.getFile` rejects `InputPeerPhotoFileLocation` with `LIMIT_INVALID`
/// when given `MAX_CHUNK_SIZE` (512 KiB).
pub async fn download_peer_avatar(state: Arc<BackendState>, peer_id: i64, peer: Peer) {
    let dest = state.paths.avatar_path(peer_id);
    if dest.exists() && std::fs::metadata(&dest).is_ok_and(|m| m.len() > 0) {
        return;
    }

    let Some((photo_id, dc_id)) = peer_photo_meta(&peer) else {
        return;
    };

    let Some(_lease) = state
        .file_loader
        .acquire(FileKey::Avatar(peer_id), dc_id, DownloadPriority::Normal, None)
        .await
    else {
        return;
    };

    let peer_ref = match peer.to_ref().await {
        Ok(Some(r)) => r,
        _ => match state.resolve_peer_ref(peer_id).await {
            Some(r) => r,
            None => return,
        },
    };

    let dl = AvatarDownload {
        location: tl::enums::InputFileLocation::InputPeerPhotoFileLocation(
            tl::types::InputPeerPhotoFileLocation {
                big: false,
                peer: peer_ref.into(),
                photo_id,
            },
        ),
        dc_id: Some(dc_id),
    };

    let mut iter = state.client.iter_download(&dl).chunk_size(64 * 1024);
    let mut bytes = Vec::new();
    loop {
        match iter.next().await {
            Ok(Some(chunk)) => bytes.extend_from_slice(&chunk),
            Ok(None) => break,
            Err(err) => {
                tracing::warn!("Avatar download failed for peer {peer_id} (dc {dc_id}): {err}");
                return;
            }
        }
    }

    if bytes.is_empty() {
        return;
    }

    let tmp = dest.with_extension("jpg.part");
    if tokio::fs::write(&tmp, &bytes).await.is_ok() && std::fs::rename(&tmp, &dest).is_ok() {
        state.events.send(BackendEvent::AvatarReady {
            peer_id,
            path: dest,
        });
    } else {
        let _ = std::fs::remove_file(&tmp);
    }
}

/// Download a message's photo, sticker, or document media.
///
/// - When `save_to` is `None`, downloads into the internal cache directory and
///   emits `explicit_save: false` (so NO `"Saved to ..."` toast is displayed).
/// - When `save_to` is `Some(dest)`, saves to the user-selected destination outside
///   internal cache and emits `explicit_save: true`.
/// - For photos and stickers, computes exact pixel dimensions via
///   `image::image_dimensions(&path)` so the UI preserves true aspect ratio.
pub async fn download_message_media(
    state: Arc<BackendState>,
    chat_id: i64,
    msg_id: i32,
    save_to: Option<PathBuf>,
) {
    let media_obj = state.media_index.read().await.get(&(chat_id, msg_id)).cloned();
    let media_obj = match media_obj {
        Some(m) => m,
        None => {
            // Re-fetch single message if not yet indexed (e.g. opened from SQLite cache).
            let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
                return;
            };
            let Ok(mut fetched) = state.client.get_messages_by_id(peer_ref, &[msg_id]).await else {
                return;
            };
            let Some(Some(msg)) = fetched.pop() else {
                return;
            };
            let Some(m) = msg.media() else {
                return;
            };
            state
                .media_index
                .write()
                .await
                .insert((chat_id, msg_id), m.clone());
            m
        }
    };

    let is_active_chat =
        state.active_chat_id.load(std::sync::atomic::Ordering::Relaxed) == chat_id;
    let priority = if save_to.is_some() {
        DownloadPriority::Urgent
    } else if is_active_chat {
        DownloadPriority::High
    } else {
        DownloadPriority::Normal
    };
    let Some(_lease) = state
        .file_loader
        .acquire(FileKey::Media(chat_id, msg_id), 0, priority, Some(chat_id))
        .await
    else {
        return;
    };

    let explicit_save = save_to
        .as_deref()
        .is_some_and(|p| !state.paths.is_inside_cache(p));

    match media_obj {
        Media::Photo(photo) => {
            let target = save_to.unwrap_or_else(|| state.paths.media_path(chat_id, msg_id, "jpg"));
            if !explicit_save && target.exists() && std::fs::metadata(&target).is_ok_and(|m| m.len() > 0)
            {
                let dims = image::image_dimensions(&target).ok();
                state.events.send(BackendEvent::MediaDownloaded {
                    chat_id,
                    msg_id,
                    path: target,
                    width: dims.map(|d| d.0),
                    height: dims.map(|d| d.1),
                    explicit_save: false,
                });
                return;
            }
            let tmp = target.with_extension("part");
            let downloaded_ok = if state.client.download_media(&photo, &tmp).await.is_ok()
                && std::fs::metadata(&tmp).is_ok_and(|m| m.len() > 0)
            {
                true
            } else {
                let _ = std::fs::remove_file(&tmp);
                // Fallback: explicit InputPhotoFileLocation with 64 KiB chunks & exact dc_id
                if let Some(bytes) = download_best_photo_bytes(&state.client, &photo).await {
                    tokio::fs::write(&tmp, &bytes).await.is_ok()
                } else {
                    false
                }
            };
            if !downloaded_ok {
                let _ = std::fs::remove_file(&tmp);
                tracing::warn!("Photo download failed for chat {chat_id} msg {msg_id}");
                if explicit_save {
                    state.toast("Photo download failed", true);
                }
                return;
            }
            if std::fs::rename(&tmp, &target).is_err() {
                let _ = std::fs::copy(&tmp, &target);
                let _ = std::fs::remove_file(&tmp);
            }
            let dims = image::image_dimensions(&target).ok();
            state.events.send(BackendEvent::MediaDownloaded {
                chat_id,
                msg_id,
                path: target,
                width: dims.map(|d| d.0),
                height: dims.map(|d| d.1),
                explicit_save,
            });
        }
        Media::Sticker(st) => {
            let Some(tl::enums::Document::Document(doc)) = st.document.raw.document.as_ref() else {
                return;
            };
            let dest = state.paths.sticker_png_path(doc.id);
            if let Some(png_path) =
                cache_sticker_to_png(&state.client, doc, &dest, &state.paths).await
            {
                let final_path = if let Some(user_dest) = save_to {
                    if std::fs::copy(&png_path, &user_dest).is_ok() {
                        user_dest
                    } else {
                        png_path
                    }
                } else {
                    png_path
                };
                let dims = image::image_dimensions(&final_path).ok();
                state.events.send(BackendEvent::MediaDownloaded {
                    chat_id,
                    msg_id,
                    path: final_path,
                    width: dims.map(|d| d.0),
                    height: dims.map(|d| d.1),
                    explicit_save,
                });
            }
            // Also cache native animation (.tgs -> decompressed Lottie .json, or .webm video).
            if !explicit_save
                && let Some((anim_path, is_video)) =
                    cache_sticker_animation(&state.client, doc, &state.paths).await
            {
                state.events.send(BackendEvent::StickerAnimReady {
                    doc_id: doc.id,
                    path: anim_path,
                    is_video,
                });
            }
        }
        Media::Document(doc) => {
            let ext = doc
                .name()
                .and_then(|n| n.rsplit('.').next())
                .filter(|e| !e.is_empty())
                .unwrap_or("bin");
            let target = save_to.unwrap_or_else(|| state.paths.media_path(chat_id, msg_id, ext));
            let tmp = target.with_extension("part");
            if let Err(err) = state.client.download_media(&doc, &tmp).await {
                let _ = std::fs::remove_file(&tmp);
                if explicit_save {
                    state.toast(format!("Download failed: {err}"), true);
                }
                return;
            }
            if std::fs::rename(&tmp, &target).is_err() {
                let _ = std::fs::copy(&tmp, &target);
                let _ = std::fs::remove_file(&tmp);
            }
            let dims = image::image_dimensions(&target).ok();
            state.events.send(BackendEvent::MediaDownloaded {
                chat_id,
                msg_id,
                path: target,
                width: dims.map(|d| d.0),
                height: dims.map(|d| d.1),
                explicit_save,
            });
        }
        _ => {}
    }
}

/// Unified sticker decoding & PNG caching pipeline shared between the sticker
/// picker and conversation bubbles.
///
/// 1. Prioritizes full raster thumbnails (`Size`, `Cached`, `Progressive`) over
///    low-res `Stripped` thumbnails.
/// 2. Decodes static WebP/PNG/JPEG stickers directly via `image` preserving alpha.
/// 3. Falls back to `ffmpeg` (with `CREATE_NO_WINDOW` on Windows) for extended /
///    animated WebP and `video/webm` stickers while preserving transparency.
/// 4. If `ffmpeg` is missing on the system, logs `tracing::warn!` and falls back
///    gracefully to the static raster thumbnail without ever crashing.
pub async fn cache_sticker_to_png(
    client: &Client,
    doc: &tl::types::Document,
    dest_png: &Path,
    paths: &AppPaths,
) -> Option<PathBuf> {
    if dest_png.exists() && std::fs::metadata(dest_png).is_ok_and(|m| m.len() > 0) {
        return Some(dest_png.to_path_buf());
    }

    let mime = doc.mime_type.as_str();
    let is_video = mime.starts_with("video/");
    let is_tgs = mime == "application/x-tgsticker";

    // Path A: video/webm stickers -> try ffmpeg alpha frame extraction first.
    if is_video {
        let raw_tmp = paths.sticker_temp_path(doc.id, "webm");
        if download_raw_document(client, doc, &raw_tmp).await {
            if convert_with_ffmpeg_to_png(&raw_tmp, dest_png).await {
                let _ = std::fs::remove_file(&raw_tmp);
                return Some(dest_png.to_path_buf());
            }
            let _ = std::fs::remove_file(&raw_tmp);
        }
        // Fallback when ffmpeg is missing/fails: best static raster thumbnail.
        if let Some(bytes) = download_best_sticker_thumb(client, doc).await
            && decode_bytes_to_png(&bytes, dest_png, paths, doc.id).await
        {
            return Some(dest_png.to_path_buf());
        }
        return None;
    }

    // Path B: Lottie TGS stickers -> prioritize raster thumbnail over Stripped.
    if is_tgs {
        if let Some(bytes) = download_best_sticker_thumb(client, doc).await
            && decode_bytes_to_png(&bytes, dest_png, paths, doc.id).await
        {
            return Some(dest_png.to_path_buf());
        }
        return None;
    }

    // Path C: Static / animated WebP or raster sticker -> download full document first.
    let raw_tmp = paths.sticker_temp_path(doc.id, "webp");
    if download_raw_document(client, doc, &raw_tmp).await {
        if let Ok(bytes) = tokio::fs::read(&raw_tmp).await
            && save_image_bytes_as_png(&bytes, dest_png)
        {
            let _ = std::fs::remove_file(&raw_tmp);
            return Some(dest_png.to_path_buf());
        }
        // Extended/animated WebP unsupported by `image`: try ffmpeg fallback!
        if convert_with_ffmpeg_to_png(&raw_tmp, dest_png).await {
            let _ = std::fs::remove_file(&raw_tmp);
            return Some(dest_png.to_path_buf());
        }
        let _ = std::fs::remove_file(&raw_tmp);
    }

    // Final fallback: raster thumbnail.
    if let Some(bytes) = download_best_sticker_thumb(client, doc).await
        && decode_bytes_to_png(&bytes, dest_png, paths, doc.id).await
    {
        return Some(dest_png.to_path_buf());
    }

    None
}

struct RawDocDownload {
    location: tl::enums::InputFileLocation,
    size: Option<usize>,
    dc_id: Option<i32>,
}

impl Downloadable for RawDocDownload {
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

async fn download_raw_document(client: &Client, doc: &tl::types::Document, dest: &Path) -> bool {
    let dl = RawDocDownload {
        location: tl::types::InputDocumentFileLocation {
            id: doc.id,
            access_hash: doc.access_hash,
            file_reference: doc.file_reference.clone(),
            thumb_size: String::new(),
        }
        .into(),
        size: Some(doc.size as usize),
        dc_id: Some(doc.dc_id),
    };
    client.download_media(&dl, dest).await.is_ok()
        && std::fs::metadata(dest).is_ok_and(|m| m.len() > 0)
}

/// Download a compact preview thumbnail for a video or image document message
/// (or delegate to `download_message_media` for photos/stickers).
///
/// Uses Telegram's embedded/small document thumbnails (`doc.thumbs` / `video_cover`)
/// with 64 KiB chunks and explicit `dc_id` so previews appear almost instantly
/// without downloading multi-megabyte video files.
pub async fn download_message_thumb(state: Arc<BackendState>, chat_id: i64, msg_id: i32) {
    let dest = state.paths.media_thumb_path(chat_id, msg_id);
    if dest.exists() && std::fs::metadata(&dest).is_ok_and(|m| m.len() > 0) {
        let dims = image::image_dimensions(&dest).ok();
        state.events.send(BackendEvent::MediaThumbReady {
            chat_id,
            msg_id,
            path: dest,
            width: dims.map(|d| d.0),
            height: dims.map(|d| d.1),
        });
        return;
    }

    let media_obj = state.media_index.read().await.get(&(chat_id, msg_id)).cloned();
    let media_obj = match media_obj {
        Some(m) => m,
        None => {
            let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
                return;
            };
            let Ok(mut fetched) = state.client.get_messages_by_id(peer_ref, &[msg_id]).await else {
                return;
            };
            let Some(Some(msg)) = fetched.pop() else {
                return;
            };
            let Some(m) = msg.media() else {
                return;
            };
            state
                .media_index
                .write()
                .await
                .insert((chat_id, msg_id), m.clone());
            m
        }
    };

    match media_obj {
        Media::Photo(_) | Media::Sticker(_) => {
            download_message_media(state, chat_id, msg_id, None).await;
        }
        Media::Document(doc) => {
            let Ok(_permit) = state.media_sem.acquire().await else {
                return;
            };

            let mut thumb_bytes: Option<Vec<u8>> = None;

            // 1. Prefer explicit Telegram video cover photo if present.
            if let Some(tl::enums::Photo::Photo(cover)) = &doc.raw.video_cover {
                thumb_bytes = download_raw_photo_bytes(&state.client, cover).await;
            }

            // 2. Otherwise download best raster/cached/stripped thumbnail from Document::thumbs.
            if thumb_bytes.is_none()
                && let Some(tl::enums::Document::Document(raw_doc)) = doc.raw.document.as_ref()
            {
                thumb_bytes = download_best_sticker_thumb(&state.client, raw_doc).await;

                // 3. Fallback for small image documents (< 2.5 MiB) without a `thumbs` array.
                if thumb_bytes.is_none()
                    && raw_doc.mime_type.starts_with("image/")
                    && raw_doc.size > 0
                    && raw_doc.size <= 2_500_000
                {
                    let dl = RawDocDownload {
                        location: tl::types::InputDocumentFileLocation {
                            id: raw_doc.id,
                            access_hash: raw_doc.access_hash,
                            file_reference: raw_doc.file_reference.clone(),
                            thumb_size: String::new(),
                        }
                        .into(),
                        size: Some(raw_doc.size as usize),
                        dc_id: Some(raw_doc.dc_id),
                    };
                    let mut iter = state.client.iter_download(&dl).chunk_size(64 * 1024);
                    let mut buf = Vec::new();
                    while let Ok(Some(chunk)) = iter.next().await {
                        buf.extend_from_slice(&chunk);
                    }
                    if !buf.is_empty() {
                        thumb_bytes = Some(buf);
                    }
                }
            }

            let Some(bytes) = thumb_bytes else {
                return;
            };

            if save_preview_bytes_as_jpeg(&bytes, &dest) {
                let dims = image::image_dimensions(&dest).ok();
                state.events.send(BackendEvent::MediaThumbReady {
                    chat_id,
                    msg_id,
                    path: dest,
                    width: dims.map(|d| d.0),
                    height: dims.map(|d| d.1),
                });
            }
        }
        _ => {}
    }
}

async fn download_best_photo_bytes(
    client: &Client,
    photo: &grammers_client::media::Photo,
) -> Option<Vec<u8>> {
    let tl::enums::Photo::Photo(raw) = photo.raw.photo.as_ref()? else {
        return None;
    };
    download_raw_photo_bytes(client, raw).await
}

async fn download_raw_photo_bytes(
    client: &Client,
    raw: &tl::types::Photo,
) -> Option<Vec<u8>> {
    let best_raster = raw
        .sizes
        .iter()
        .filter_map(|sz| match sz {
            tl::enums::PhotoSize::Size(s) => Some((s.w * s.h, s.r#type.clone())),
            tl::enums::PhotoSize::Progressive(s) => Some((s.w * s.h, s.r#type.clone())),
            _ => None,
        })
        .max_by_key(|(area, _)| *area);

    if let Some((_, thumb_type)) = best_raster {
        let dl = RawDocDownload {
            location: tl::types::InputPhotoFileLocation {
                id: raw.id,
                access_hash: raw.access_hash,
                file_reference: raw.file_reference.clone(),
                thumb_size: thumb_type,
            }
            .into(),
            size: None,
            dc_id: Some(raw.dc_id),
        };
        let mut iter = client.iter_download(&dl).chunk_size(64 * 1024);
        let mut buf = Vec::new();
        while let Ok(Some(chunk)) = iter.next().await {
            buf.extend_from_slice(&chunk);
        }
        if !buf.is_empty() {
            return Some(buf);
        }
    }

    for sz in &raw.sizes {
        if let tl::enums::PhotoSize::PhotoCachedSize(c) = sz
            && !c.bytes.is_empty()
        {
            return Some(c.bytes.clone());
        }
    }
    None
}

fn save_preview_bytes_as_jpeg(bytes: &[u8], dest: &Path) -> bool {
    let tmp = dest.with_extension("jpg.part");
    // Decode & re-encode cleanly to JPEG (handles JPEG, WebP, PNG thumbnails uniformly).
    if let Ok(img) = image::load_from_memory(bytes) {
        let rgb = img.to_rgb8();
        if rgb.save_with_format(&tmp, image::ImageFormat::Jpeg).is_ok() {
            if std::fs::rename(&tmp, dest).is_ok() {
                return true;
            }
            let _ = std::fs::remove_file(&tmp);
        }
    }
    // Fallback: write raw bytes directly if already valid JPEG/PNG.
    if std::fs::write(&tmp, bytes).is_ok() {
        if std::fs::rename(&tmp, dest).is_ok() {
            return true;
        }
        let _ = std::fs::remove_file(&tmp);
    }
    false
}

/// Prioritize full raster thumbnails (`Size`, `Cached`, `Progressive`) strictly
/// ahead of low-resolution `Stripped` thumbnails.
async fn download_best_sticker_thumb(
    client: &Client,
    doc: &tl::types::Document,
) -> Option<Vec<u8>> {
    let thumbs = doc.thumbs.as_ref()?;

    // 1. Prefer full raster downloadable sizes (`Size` / `Progressive`).
    let best_raster = thumbs
        .iter()
        .filter_map(|t| match t {
            tl::enums::PhotoSize::Size(s) => Some((s.w * s.h, s.r#type.clone())),
            tl::enums::PhotoSize::Progressive(s) => Some((s.w * s.h, s.r#type.clone())),
            _ => None,
        })
        .max_by_key(|(area, _)| *area);

    if let Some((_, thumb_type)) = best_raster {
        let dl = RawDocDownload {
            location: tl::types::InputDocumentFileLocation {
                id: doc.id,
                access_hash: doc.access_hash,
                file_reference: doc.file_reference.clone(),
                thumb_size: thumb_type,
            }
            .into(),
            size: None,
            dc_id: Some(doc.dc_id),
        };
        let mut iter = client.iter_download(&dl).chunk_size(64 * 1024);
        let mut buf = Vec::new();
        while let Ok(Some(chunk)) = iter.next().await {
            buf.extend_from_slice(&chunk);
        }
        if !buf.is_empty() {
            return Some(buf);
        }
    }

    // 2. Next prefer inline cached raster bytes (`PhotoCachedSize`).
    for t in thumbs {
        if let tl::enums::PhotoSize::PhotoCachedSize(c) = t
            && !c.bytes.is_empty()
        {
            return Some(c.bytes.clone());
        }
    }

    // 3. Only as last resort: stripped thumbnail expanded via grammers' Document::thumbs().
    let wrapped = grammers_client::media::Document::from_raw_media(
        tl::types::MessageMediaDocument {
            nopremium: false,
            spoiler: false,
            video: false,
            round: false,
            voice: false,
            document: Some(tl::enums::Document::Document(doc.clone())),
            alt_documents: None,
            video_cover: None,
            video_timestamp: None,
            ttl_seconds: None,
        },
    );
    for ps in wrapped.thumbs() {
        if matches!(ps, grammers_client::media::PhotoSize::Stripped(_))
            && let Some(data) = ps.to_data()
        {
            return Some(data);
        }
    }

    None
}

async fn decode_bytes_to_png(
    bytes: &[u8],
    dest_png: &Path,
    paths: &AppPaths,
    doc_id: i64,
) -> bool {
    if save_image_bytes_as_png(bytes, dest_png) {
        return true;
    }
    let tmp = paths.sticker_temp_path(doc_id, "thumb");
    if tokio::fs::write(&tmp, bytes).await.is_ok() {
        let ok = convert_with_ffmpeg_to_png(&tmp, dest_png).await;
        let _ = std::fs::remove_file(&tmp);
        return ok;
    }
    false
}

fn save_image_bytes_as_png(bytes: &[u8], dest_png: &Path) -> bool {
    let Ok(img) = image::load_from_memory(bytes) else {
        return false;
    };
    let rgba = img.to_rgba8();
    let tmp = dest_png.with_extension("png.part");
    if rgba.save_with_format(&tmp, image::ImageFormat::Png).is_ok() {
        if std::fs::rename(&tmp, dest_png).is_ok() {
            return true;
        }
        let _ = std::fs::remove_file(&tmp);
    }
    false
}

async fn convert_with_ffmpeg_to_png(input: &Path, dest_png: &Path) -> bool {
    let Some(ffmpeg_bin) = ffmpeg::find_ffmpeg() else {
        tracing::warn!(
            "ffmpeg not found on PATH; skipping animated/video sticker conversion for {}",
            input.display()
        );
        return false;
    };

    let tmp_png = dest_png.with_extension("ff.png");
    let mut cmd = tokio::process::Command::new(&ffmpeg_bin);
    ffmpeg::configure_tokio_background_command(&mut cmd);
    cmd.args(["-y", "-loglevel", "error"]);
    // For VP9/VP8 webm with alpha channel, specify libvpx decoder hints automatically handled by ffmpeg.
    cmd.arg("-i")
        .arg(input)
        .args([
            "-vframes",
            "1",
            "-vf",
            "scale='min(256,iw)':-1:flags=lanczos",
            "-pix_fmt",
            "rgba",
        ])
        .arg(&tmp_png);

    match cmd.output().await {
        Ok(out) if out.status.success() && tmp_png.exists() => {
            if std::fs::rename(&tmp_png, dest_png).is_ok() {
                return true;
            }
            let _ = std::fs::remove_file(&tmp_png);
            false
        }
        Ok(out) => {
            let stderr = String::from_utf8_lossy(&out.stderr);
            tracing::warn!("ffmpeg sticker decode failed: {}", stderr.trim());
            let _ = std::fs::remove_file(&tmp_png);
            false
        }
        Err(err) => {
            tracing::warn!("Failed to spawn ffmpeg: {err}");
            let _ = std::fs::remove_file(&tmp_png);
            false
        }
    }
}

/// Load Favorite stickers, Recent stickers, and up to 8 installed sticker packs in parallel.
///
/// MUST ONLY be called AFTER initial dialogs finish syncing (never concurrently at startup).
pub fn spawn_load_stickers(state: Arc<BackendState>) {
    tokio::spawn(async move {
        let mut docs_to_cache: Vec<tl::types::Document> = Vec::new();

        // 1. Favorites
        let favorites = match state
            .client
            .invoke(&tl::functions::messages::GetFavedStickers { hash: 0 })
            .await
        {
            Ok(tl::enums::messages::FavedStickers::Stickers(fav)) => {
                convert_sticker_docs(&fav.stickers, &state.paths, &mut docs_to_cache)
            }
            _ => Vec::new(),
        };

        // 2. Recent
        let recent = match state
            .client
            .invoke(&tl::functions::messages::GetRecentStickers {
                attached: false,
                hash: 0,
            })
            .await
        {
            Ok(tl::enums::messages::RecentStickers::Stickers(rec)) => {
                convert_sticker_docs(&rec.stickers, &state.paths, &mut docs_to_cache)
            }
            _ => Vec::new(),
        };

        // 3. Installed sticker packs (fetch up to 8 packs in parallel!)
        let mut packs: Vec<StickerPack> = Vec::new();
        if let Ok(tl::enums::messages::AllStickers::Stickers(all)) = state
            .client
            .invoke(&tl::functions::messages::GetAllStickers { hash: 0 })
            .await
        {
            let sem = Arc::new(Semaphore::new(8));
            let mut handles = Vec::new();
            for set in all.sets.into_iter().take(8) {
                let tl::enums::StickerSet::Set(s) = set;
                let client = state.client.clone();
                let paths = state.paths.clone();
                let sem = Arc::clone(&sem);
                handles.push(tokio::spawn(async move {
                    let _permit = sem.acquire().await.ok()?;
                    let req = tl::functions::messages::GetStickerSet {
                        stickerset: tl::enums::InputStickerSet::Id(tl::types::InputStickerSetId {
                            id: s.id,
                            access_hash: s.access_hash,
                        }),
                        hash: 0,
                    };
                    let tl::enums::messages::StickerSet::Set(full) = client.invoke(&req).await.ok()?
                    else {
                        return None;
                    };
                    let mut raw_docs = Vec::new();
                    let stickers = convert_sticker_docs(&full.documents, &paths, &mut raw_docs);
                    Some((
                        StickerPack {
                            id: s.id,
                            title: s.title,
                            short_name: s.short_name,
                            stickers,
                        },
                        raw_docs,
                    ))
                }));
            }

            for h in handles {
                if let Ok(Some((pack, raw_docs))) = h.await {
                    packs.push(pack);
                    docs_to_cache.extend(raw_docs);
                }
            }
        }

        state.events.send(BackendEvent::StickersLoaded {
            favorites,
            recent,
            packs,
        });

        // Deduplicate & progressively render sticker thumbnails + native animations.
        let mut seen = std::collections::HashSet::new();
        for doc in docs_to_cache {
            if !seen.insert(doc.id) {
                continue;
            }
            let dest = state.paths.sticker_png_path(doc.id);
            let is_tgs = doc.mime_type == "application/x-tgsticker";
            let is_video = doc.mime_type.starts_with("video/");
            let need_png = !(dest.exists() && std::fs::metadata(&dest).is_ok_and(|m| m.len() > 0));
            let need_anim = if is_tgs {
                let p = state.paths.sticker_lottie_path(doc.id);
                !(p.exists() && std::fs::metadata(&p).is_ok_and(|m| m.len() > 0))
            } else if is_video {
                let p = state.paths.sticker_video_path(doc.id);
                !(p.exists() && std::fs::metadata(&p).is_ok_and(|m| m.len() > 0))
            } else {
                false
            };
            if !need_png && !need_anim {
                continue;
            }
            let st = Arc::clone(&state);
            tokio::spawn(async move {
                let Ok(_permit) = st.sticker_sem.acquire().await else {
                    return;
                };
                if need_png
                    && let Some(path) =
                        cache_sticker_to_png(&st.client, &doc, &dest, &st.paths).await
                {
                    st.events.send(BackendEvent::StickerThumbReady {
                        doc_id: doc.id,
                        path,
                    });
                }
                if need_anim
                    && let Some((anim_path, is_vid)) =
                        cache_sticker_animation(&st.client, &doc, &st.paths).await
                {
                    st.events.send(BackendEvent::StickerAnimReady {
                        doc_id: doc.id,
                        path: anim_path,
                        is_video: is_vid,
                    });
                }
            });
        }
    });
}

/// Cache native animation data for a sticker or custom emoji document:
/// - `application/x-tgsticker` (`.tgs`): gzip-decompressed into a standard Lottie `.json` file.
/// - `video/webm`: downloaded directly as `.webm` for native hardware-accelerated looping.
pub async fn cache_sticker_animation(
    client: &Client,
    doc: &tl::types::Document,
    paths: &AppPaths,
) -> Option<(PathBuf, bool)> {
    let mime = doc.mime_type.as_str();
    if mime == "application/x-tgsticker" {
        let dest = paths.sticker_lottie_path(doc.id);
        if dest.exists() && std::fs::metadata(&dest).is_ok_and(|m| m.len() > 0) {
            return Some((dest, false));
        }
        let raw_tmp = paths.sticker_temp_path(doc.id, "tgs");
        if !download_raw_document(client, doc, &raw_tmp).await {
            let _ = std::fs::remove_file(&raw_tmp);
            return None;
        }
        let raw_bytes = tokio::fs::read(&raw_tmp).await.ok();
        let _ = std::fs::remove_file(&raw_tmp);
        let bytes = raw_bytes?;
        let mut decoder = GzDecoder::new(&bytes[..]);
        let mut json_buf = Vec::new();
        if decoder.read_to_end(&mut json_buf).is_err() || json_buf.is_empty() {
            return None;
        }
        let tmp = dest.with_extension("json.part");
        if tokio::fs::write(&tmp, &json_buf).await.is_ok() && std::fs::rename(&tmp, &dest).is_ok() {
            return Some((dest, false));
        }
        let _ = std::fs::remove_file(&tmp);
        return None;
    }

    if mime.starts_with("video/") {
        let dest = paths.sticker_video_path(doc.id);
        if dest.exists() && std::fs::metadata(&dest).is_ok_and(|m| m.len() > 0) {
            return Some((dest, true));
        }
        let tmp = dest.with_extension("webm.part");
        if download_raw_document(client, doc, &tmp).await && std::fs::rename(&tmp, &dest).is_ok() {
            return Some((dest, true));
        }
        let _ = std::fs::remove_file(&tmp);
    }

    None
}

/// Resolve and cache Telegram Custom Emoji documents (`messages.getCustomEmojiDocuments`)
/// into PNG + Lottie JSON / WebM files so custom emojis render inline inside messages.
pub async fn load_custom_emojis(state: Arc<BackendState>, document_ids: Vec<i64>) {
    if document_ids.is_empty() {
        return;
    }
    let mut ready = Vec::new();
    let mut missing = Vec::new();
    let mut seen = std::collections::HashSet::new();

    for doc_id in document_ids {
        if !seen.insert(doc_id) {
            continue;
        }
        let png = state.paths.custom_emoji_path(doc_id, "png");
        let lottie = state.paths.sticker_lottie_path(doc_id);
        let webm = state.paths.sticker_video_path(doc_id);
        let has_png = png.exists() && std::fs::metadata(&png).is_ok_and(|m| m.len() > 0);
        let has_lottie = lottie.exists() && std::fs::metadata(&lottie).is_ok_and(|m| m.len() > 0);
        let has_webm = webm.exists() && std::fs::metadata(&webm).is_ok_and(|m| m.len() > 0);
        if has_png || has_lottie || has_webm {
            ready.push(CustomEmojiAsset {
                doc_id,
                png_path: has_png.then_some(png),
                anim_path: if has_lottie {
                    Some(lottie)
                } else if has_webm {
                    Some(webm)
                } else {
                    None
                },
                is_animated: has_lottie,
                is_video: has_webm,
            });
        } else {
            missing.push(doc_id);
        }
    }

    if !ready.is_empty() {
        state
            .events
            .send(BackendEvent::CustomEmojisLoaded { items: ready });
    }

    for chunk in missing.chunks(100) {
        let req = tl::functions::messages::GetCustomEmojiDocuments {
            document_id: chunk.to_vec(),
        };
        let Ok(docs) = state.client.invoke(&req).await else {
            continue;
        };
        for raw_doc in docs {
            let tl::enums::Document::Document(doc) = raw_doc else {
                continue;
            };
            let st = Arc::clone(&state);
            tokio::spawn(async move {
                let Ok(_permit) = st.sticker_sem.acquire().await else {
                    return;
                };
                let is_tgs = doc.mime_type == "application/x-tgsticker";
                let is_video = doc.mime_type.starts_with("video/");
                let png_dest = st.paths.custom_emoji_path(doc.id, "png");
                let png_path = cache_sticker_to_png(&st.client, &doc, &png_dest, &st.paths).await;
                let anim = if is_tgs || is_video {
                    cache_sticker_animation(&st.client, &doc, &st.paths).await
                } else {
                    None
                };
                if png_path.is_some() || anim.is_some() {
                    st.events.send(BackendEvent::CustomEmojisLoaded {
                        items: vec![CustomEmojiAsset {
                            doc_id: doc.id,
                            png_path,
                            anim_path: anim.as_ref().map(|(p, _)| p.clone()),
                            is_animated: is_tgs && anim.is_some(),
                            is_video: is_video && anim.is_some(),
                        }],
                    });
                }
            });
        }
    }
}

fn convert_sticker_docs(
    docs: &[tl::enums::Document],
    paths: &AppPaths,
    raw_out: &mut Vec<tl::types::Document>,
) -> Vec<StickerItem> {
    let mut items = Vec::new();
    for d in docs {
        let tl::enums::Document::Document(doc) = d else {
            continue;
        };
        let mut emoji = String::new();
        let mut is_animated = doc.mime_type == "application/x-tgsticker";
        for attr in &doc.attributes {
            match attr {
                tl::enums::DocumentAttribute::Sticker(s) => emoji = s.alt.clone(),
                tl::enums::DocumentAttribute::Animated => is_animated = true,
                _ => {}
            }
        }
        let is_video = doc.mime_type.starts_with("video/");
        let cached = paths.sticker_png_path(doc.id);
        let local_path = cached.exists().then_some(cached);
        let anim_path = if is_animated {
            let p = paths.sticker_lottie_path(doc.id);
            p.exists().then_some(p)
        } else if is_video {
            let p = paths.sticker_video_path(doc.id);
            p.exists().then_some(p)
        } else {
            None
        };

        items.push(StickerItem {
            doc_id: doc.id,
            access_hash: doc.access_hash,
            file_reference: doc.file_reference.clone(),
            emoji,
            is_animated,
            is_video,
            local_path,
            anim_path,
        });
        raw_out.push(doc.clone());
    }
    items
}
