pub mod accounts;
pub mod auth;
pub mod calls;
pub mod dialogs;
pub mod file_loader;
pub mod media;
pub mod messages;
pub mod secret_chats;
pub mod stories;
pub mod sync_state;
pub mod themes;
pub mod updates;
pub mod webapps;

use std::collections::HashMap;
use std::num::NonZeroUsize;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicUsize, Ordering};

use grammers_client::sender::{ConnectionParams, SenderPoolHandle};
use grammers_client::{Client, InvocationError, SenderPool, media::Media, peer::Peer};
use grammers_session::storages::SqliteSession;
use grammers_session::types::{PeerAuth, PeerId, PeerRef};
use grammers_session::updates::UpdatesLike;
use grammers_tl_types as tl;
use tokio::sync::{Mutex, RwLock, Semaphore, mpsc, watch};

use crate::archive::Archive;
use crate::config::AppConfig;
use crate::emoji_sets;
use crate::model::{
    AccountInfo, ActiveSessionInfo, AuthState, BackendCommand, BackendEvent, CallRecord,
    ContactItem, EventSender, FolderEditRequest, PeerFullInfo,
};
use crate::paths::AppPaths;

/// Shared state owned by the Tokio backend tasks.
pub struct BackendState {
    pub client: Client,
    pub session: Arc<SqliteSession>,
    pub sender_handle: SenderPoolHandle,
    pub config: AppConfig,
    pub paths: AppPaths,
    pub archive: Arc<Archive>,
    pub events: EventSender,
    pub cached_peers: RwLock<HashMap<i64, PeerRef>>,
    pub peer_objects: RwLock<HashMap<i64, Peer>>,
    pub media_index: RwLock<HashMap<(i64, i32), Media>>,
    pub story_media_index: RwLock<HashMap<(i64, i32), tl::enums::MessageMedia>>,
    pub accounts_store: Arc<Mutex<accounts::AccountsStore>>,
    pub active_slot_id: u32,
    pub secret_chats: Mutex<secret_chats::SecretChatStore>,
    pub pending_calls: Mutex<HashMap<i64, calls::PendingCallDh>>,
    pub file_loader: Arc<file_loader::FileLoader>,
    pub media_sem: Arc<Semaphore>,
    pub avatar_sem: Arc<Semaphore>,
    pub sticker_sem: Arc<Semaphore>,
    pub active_chat_id: AtomicI64,
    pub auto_download_limit: AtomicUsize,
    pub updates_rx: Mutex<Option<mpsc::Receiver<UpdatesLike>>>,
    pub updates_started: AtomicBool,
    pub stickers_started: AtomicBool,
    pub auth_invalidated: AtomicBool,
    pub qr_cancel: Mutex<Option<watch::Sender<bool>>>,
    pub phone_token: Mutex<Option<grammers_client::client::LoginToken>>,
    pub password_token: Mutex<Option<grammers_client::client::PasswordToken>>,
}

impl BackendState {
    /// Resolve a `PeerRef` from memory cache or session storage.
    pub async fn resolve_peer_ref(&self, chat_id: i64) -> Option<PeerRef> {
        if let Some(peer_ref) = self.cached_peers.read().await.get(&chat_id).copied() {
            return Some(peer_ref);
        }
        let peer_id = PeerId::from_bot_api_dialog_id(chat_id)?;
        if let Ok(Some(info)) = grammers_session::Session::peer(&*self.session, peer_id).await {
            let auth = info.auth().unwrap_or_default();
            let peer_ref = PeerRef { id: peer_id, auth };
            self.cached_peers.write().await.insert(chat_id, peer_ref);
            return Some(peer_ref);
        }
        Some(peer_id.to_ambient_ref())
    }

    /// Cancel any active QR polling loop.
    pub async fn cancel_qr(&self) {
        if let Some(cancel) = self.qr_cancel.lock().await.take() {
            let _ = cancel.send(true);
        }
    }

    /// Send a user-facing toast message to the UI.
    pub fn toast(&self, message: impl Into<String>, is_error: bool) {
        self.events.send(BackendEvent::Toast {
            message: message.into(),
            is_error,
        });
    }
}

/// Spawn the complete Tokio MTProto worker and return a command channel to drive it.
pub fn spawn_backend(
    rt: &tokio::runtime::Handle,
    config: AppConfig,
    paths: AppPaths,
    events: EventSender,
) -> mpsc::UnboundedSender<BackendCommand> {
    let (cmd_tx, cmd_rx) = mpsc::unbounded_channel();
    rt.spawn(async move {
        if let Err(err) = run_backend(config, paths, events.clone(), cmd_rx).await {
            tracing::error!("TeleFast backend terminated with error: {err:#}");
            events.send(BackendEvent::Toast {
                message: format!("Connection error: {err}"),
                is_error: true,
            });
        }
    });
    cmd_tx
}

async fn run_backend(
    config: AppConfig,
    paths: AppPaths,
    events: EventSender,
    mut cmd_rx: mpsc::UnboundedReceiver<BackendCommand>,
) -> anyhow::Result<()> {
    let accounts_store = Arc::new(Mutex::new(accounts::AccountsStore::load(&paths)));

    loop {
        let active_slot_id = {
            let mut store = accounts_store.lock().await;
            store.normalize(&paths);
            events.send(BackendEvent::AccountsUpdated {
                accounts: store.slots.clone(),
                active_slot_id: store.active_slot_id,
            });
            store.active_slot_id
        };

        let archive_path = paths.archive_db_for(active_slot_id);
        let session_path = paths.session_file_for(active_slot_id);
        if let Some(parent) = session_path.parent() {
            let _ = std::fs::create_dir_all(parent);
        }

        // 1. WarmBoot FIRST: open SQLite WAL archive and emit cached dialogs/folders/settings
        //    before touching any network socket for instant startup.
        let archive = Arc::new(Archive::open(&archive_path).await?);
        let mut initial_peers: HashMap<i64, PeerRef> = HashMap::new();
        let mut initial_dl_limit: usize = 28;
        match archive.load_warm_boot().await {
            Ok(mut warm) => {
                initial_dl_limit = warm.settings.auto_download_limit.clamp(5, 100);
                for dialog in &mut warm.dialogs {
                    let av = paths.avatar_path(dialog.peer_id);
                    if av.exists() {
                        dialog.avatar_path = Some(av);
                    }
                    if let Some(peer_id) = PeerId::from_bot_api_dialog_id(dialog.peer_id) {
                        initial_peers.insert(
                            dialog.peer_id,
                            PeerRef {
                                id: peer_id,
                                auth: PeerAuth::from_hash(dialog.access_hash),
                            },
                        );
                    }
                }
                if let Some(ref mut acct) = warm.account {
                    let av = paths.avatar_path(acct.id);
                    if av.exists() {
                        acct.avatar_path = Some(av);
                    }
                }
                events.send(BackendEvent::WarmBoot(warm));
            }
            Err(err) => {
                tracing::warn!("WarmBoot read failed (continuing fresh): {err}");
            }
        }

        // 2. Open persistent MTProto session for the active account slot and start SenderPool.
        let session = Arc::new(SqliteSession::open(&session_path).await?);
        let conn_params = ConnectionParams {
            updates_channel_capacity: NonZeroUsize::new(1024).expect("non-zero capacity"),
            ..Default::default()
        };
        let pool = SenderPool::with_configuration(Arc::clone(&session), config.api_id, conn_params);
        let sender_handle = pool.handle.thin.clone();
        let client = Client::new(pool.handle);
        let updates_rx = pool.updates;

        let runner_handle = tokio::spawn(async move {
            let _ = pool.runner.run().await;
        });

        let secret_store =
            secret_chats::SecretChatStore::load(&paths.secret_chats_file_for(active_slot_id));

        let state = Arc::new(BackendState {
            client,
            session,
            sender_handle,
            config: config.clone(),
            paths: paths.clone(),
            archive,
            events: events.clone(),
            cached_peers: RwLock::new(initial_peers),
            peer_objects: RwLock::new(HashMap::new()),
            media_index: RwLock::new(HashMap::new()),
            story_media_index: RwLock::new(HashMap::new()),
            accounts_store: Arc::clone(&accounts_store),
            active_slot_id,
            secret_chats: Mutex::new(secret_store),
            pending_calls: Mutex::new(HashMap::new()),
            file_loader: Arc::new(file_loader::FileLoader::default()),
            media_sem: Arc::new(Semaphore::new(4)),
            avatar_sem: Arc::new(Semaphore::new(3)),
            sticker_sem: Arc::new(Semaphore::new(4)),
            active_chat_id: AtomicI64::new(0),
            auto_download_limit: AtomicUsize::new(initial_dl_limit),
            updates_rx: Mutex::new(Some(updates_rx)),
            updates_started: AtomicBool::new(false),
            stickers_started: AtomicBool::new(false),
            auth_invalidated: AtomicBool::new(false),
            qr_cancel: Mutex::new(None),
            phone_token: Mutex::new(None),
            password_token: Mutex::new(None),
        });

        // 3. Verify authorization status and either enter main chat sync or start QR login.
        match state.client.is_authorized().await {
            Ok(true) => {
                on_authorized(Arc::clone(&state)).await;
            }
            Ok(false) => {
                auth::spawn_qr_login(Arc::clone(&state));
            }
            Err(err) => {
                tracing::warn!("Failed initial authorization check: {err}");
                state.toast(format!("Could not reach Telegram: {err}"), true);
                auth::spawn_qr_login(Arc::clone(&state));
            }
        }

        // 4. Command dispatch loop (all network work spawned to avoid stalling the loop).
        let mut restart_for_account_switch = false;
        while let Some(cmd) = cmd_rx.recv().await {
            let st = Arc::clone(&state);
            match cmd {
            BackendCommand::RefreshQr | BackendCommand::SwitchToQrLogin => {
                auth::spawn_qr_login(st);
            }
            BackendCommand::SwitchToPhoneLogin => {
                st.cancel_qr().await;
                st.events
                    .send(BackendEvent::AuthStateChanged(AuthState::PhoneInput));
            }
            BackendCommand::RequestPhoneCode { phone } => {
                tokio::spawn(async move {
                    auth::request_phone_code(st, phone).await;
                });
            }
            BackendCommand::SubmitPhoneCode { code } => {
                tokio::spawn(async move {
                    auth::submit_phone_code(st, code).await;
                });
            }
            BackendCommand::Submit2FaPassword { password } => {
                tokio::spawn(async move {
                    auth::submit_2fa_password(st, password).await;
                });
            }
            BackendCommand::SelectChat {
                chat_id,
                topic_id,
                auto_download,
            } => {
                st.active_chat_id.store(chat_id, Ordering::Relaxed);
                st.file_loader.prioritize_chat(chat_id);
                tokio::spawn(async move {
                    messages::select_chat(st, chat_id, topic_id, auto_download).await;
                });
            }
            BackendCommand::ClearActiveChat => {
                st.active_chat_id.store(0, Ordering::Relaxed);
            }
            BackendCommand::FetchAvatar { peer_id } => {
                tokio::spawn(async move {
                    media::download_avatar_by_id(st, peer_id).await;
                });
            }
            BackendCommand::LoadMoreMessages {
                chat_id,
                topic_id,
                offset_id,
                auto_download,
            } => {
                tokio::spawn(async move {
                    messages::load_more_messages(st, chat_id, topic_id, offset_id, auto_download)
                        .await;
                });
            }
            BackendCommand::LoadAroundMessage {
                chat_id,
                topic_id,
                message_id,
                auto_download,
            } => {
                tokio::spawn(async move {
                    messages::load_around_message(st, chat_id, topic_id, message_id, auto_download)
                        .await;
                });
            }
            BackendCommand::LoadPinnedMessages { chat_id } => {
                tokio::spawn(async move {
                    messages::load_all_pinned_messages(st, chat_id).await;
                });
            }
            BackendCommand::GlobalSearch { query, filter } => {
                tokio::spawn(async move {
                    dialogs::global_search(st, query, filter).await;
                });
            }
            BackendCommand::LoadForumTopics { chat_id } => {
                tokio::spawn(async move {
                    dialogs::load_forum_topics(st, chat_id).await;
                });
            }
            BackendCommand::SendText {
                chat_id,
                topic_id,
                text,
                reply_to,
                silent,
                schedule_date,
            } => {
                tokio::spawn(async move {
                    messages::send_text(
                        st,
                        chat_id,
                        topic_id,
                        text,
                        reply_to,
                        silent,
                        schedule_date,
                    )
                    .await;
                });
            }
            BackendCommand::SendAttachment {
                chat_id,
                topic_id,
                path,
                caption,
                reply_to,
                silent,
                schedule_date,
            } => {
                tokio::spawn(async move {
                    messages::send_attachment(
                        st,
                        chat_id,
                        topic_id,
                        path,
                        caption,
                        reply_to,
                        silent,
                        schedule_date,
                    )
                    .await;
                });
            }
            BackendCommand::SendVoiceNote {
                chat_id,
                topic_id,
                path,
                duration_secs,
                reply_to,
            } => {
                tokio::spawn(async move {
                    messages::send_voice_note(st, chat_id, topic_id, path, duration_secs, reply_to)
                        .await;
                });
            }
            BackendCommand::SendVideoNote {
                chat_id,
                topic_id,
                path,
                duration_secs,
                width,
                height,
                round_message,
                caption,
                reply_to,
            } => {
                tokio::spawn(async move {
                    messages::send_video_note(
                        st,
                        chat_id,
                        topic_id,
                        path,
                        duration_secs,
                        width,
                        height,
                        round_message,
                        caption,
                        reply_to,
                    )
                    .await;
                });
            }
            BackendCommand::StartCall { peer_id, video } => {
                tokio::spawn(async move {
                    calls::start_call(st, peer_id, video).await;
                });
            }
            BackendCommand::AcceptCall {
                call_id,
                access_hash,
                video,
            } => {
                tokio::spawn(async move {
                    calls::accept_call(st, call_id, access_hash, video).await;
                });
            }
            BackendCommand::DiscardCall {
                call_id,
                access_hash,
                duration_secs,
                video,
            } => {
                tokio::spawn(async move {
                    calls::discard_call(st, call_id, access_hash, duration_secs, video).await;
                });
            }
            BackendCommand::RateCall {
                call_id,
                access_hash,
                rating,
                comment,
            } => {
                tokio::spawn(async move {
                    calls::rate_call(st, call_id, access_hash, rating, comment).await;
                });
            }
            BackendCommand::LoadSecretChats => {
                tokio::spawn(async move {
                    secret_chats::load_secret_chats(st).await;
                });
            }
            BackendCommand::StartSecretChat { peer_id } => {
                tokio::spawn(async move {
                    secret_chats::start_secret_chat(st, peer_id).await;
                });
            }
            BackendCommand::AcceptSecretChat { secret_chat_id } => {
                tokio::spawn(async move {
                    secret_chats::accept_secret_chat(st, secret_chat_id).await;
                });
            }
            BackendCommand::DiscardSecretChat { secret_chat_id } => {
                tokio::spawn(async move {
                    secret_chats::discard_secret_chat(st, secret_chat_id).await;
                });
            }
            BackendCommand::SendSecretMessage {
                secret_chat_id,
                text,
            } => {
                tokio::spawn(async move {
                    secret_chats::send_secret_message(st, secret_chat_id, text).await;
                });
            }
            BackendCommand::SetSecretChatTtl {
                secret_chat_id,
                ttl_secs,
            } => {
                tokio::spawn(async move {
                    secret_chats::set_secret_chat_ttl(st, secret_chat_id, ttl_secs).await;
                });
            }
            BackendCommand::OpenBotWebApp {
                bot_peer_id,
                chat_peer_id,
                url,
                start_param,
                is_dark,
                bg_hex,
                text_hex,
                accent_hex,
            } => {
                tokio::spawn(async move {
                    webapps::open_bot_web_app(
                        st,
                        bot_peer_id,
                        chat_peer_id,
                        url,
                        start_param,
                        is_dark,
                        bg_hex,
                        text_hex,
                        accent_hex,
                    )
                    .await;
                });
            }
            BackendCommand::LoadCloudThemes => {
                tokio::spawn(async move {
                    themes::load_cloud_themes(st).await;
                });
            }
            BackendCommand::SetChatTheme { chat_id, emoticon } => {
                tokio::spawn(async move {
                    themes::set_chat_theme(st, chat_id, emoticon).await;
                });
            }
            BackendCommand::SendSticker {
                chat_id,
                topic_id,
                sticker,
                reply_to,
                silent,
                schedule_date,
            } => {
                tokio::spawn(async move {
                    messages::send_sticker(
                        st,
                        chat_id,
                        topic_id,
                        sticker,
                        reply_to,
                        silent,
                        schedule_date,
                    )
                    .await;
                });
            }
            BackendCommand::LoadScheduledMessages { chat_id } => {
                tokio::spawn(async move {
                    messages::load_scheduled_messages(st, chat_id).await;
                });
            }
            BackendCommand::DeleteScheduledMessages { chat_id, msg_ids } => {
                tokio::spawn(async move {
                    messages::delete_scheduled_messages(st, chat_id, msg_ids).await;
                });
            }
            BackendCommand::SendScheduledNow { chat_id, msg_ids } => {
                tokio::spawn(async move {
                    messages::send_scheduled_now(st, chat_id, msg_ids).await;
                });
            }
            BackendCommand::LoadCustomEmojis { document_ids } => {
                tokio::spawn(async move {
                    media::load_custom_emojis(st, document_ids).await;
                });
            }
            BackendCommand::LoadAllStories => {
                tokio::spawn(async move {
                    stories::load_all_stories(st).await;
                });
            }
            BackendCommand::ReadStories { peer_id, max_id } => {
                tokio::spawn(async move {
                    stories::read_stories(st, peer_id, max_id).await;
                });
            }
            BackendCommand::DownloadStoryMedia { peer_id, story_id } => {
                tokio::spawn(async move {
                    stories::download_story_media(st, peer_id, story_id).await;
                });
            }
            BackendCommand::ReactStory {
                peer_id,
                story_id,
                emoji,
            } => {
                tokio::spawn(async move {
                    stories::react_story(st, peer_id, story_id, emoji).await;
                });
            }
            BackendCommand::SaveFolder(req) => {
                tokio::spawn(async move {
                    save_folder(st, req).await;
                });
            }
            BackendCommand::LoadAccounts => {
                let mut store = accounts_store.lock().await;
                store.normalize(&paths);
                st.events.send(BackendEvent::AccountsUpdated {
                    accounts: store.slots.clone(),
                    active_slot_id: store.active_slot_id,
                });
            }
            BackendCommand::SwitchAccount { slot_id } => {
                let switched = {
                    let mut store = accounts_store.lock().await;
                    store.switch_to(slot_id, &paths)
                };
                if switched {
                    st.cancel_qr().await;
                    st.client.disconnect();
                    runner_handle.abort();
                    st.events
                        .send(BackendEvent::AuthStateChanged(AuthState::Connecting));
                    restart_for_account_switch = true;
                    break;
                }
            }
            BackendCommand::AddAccount => {
                {
                    let mut store = accounts_store.lock().await;
                    let _ = store.add_slot(&paths);
                }
                st.cancel_qr().await;
                st.client.disconnect();
                runner_handle.abort();
                st.events
                    .send(BackendEvent::AuthStateChanged(AuthState::Connecting));
                restart_for_account_switch = true;
                break;
            }
            BackendCommand::RemoveAccount { slot_id } => {
                let (removed, was_active) = {
                    let mut store = accounts_store.lock().await;
                    let res = store.remove_slot(slot_id, &paths);
                    st.events.send(BackendEvent::AccountsUpdated {
                        accounts: store.slots.clone(),
                        active_slot_id: store.active_slot_id,
                    });
                    res
                };
                if removed {
                    st.toast("Account removed", false);
                    if was_active {
                        st.cancel_qr().await;
                        st.client.disconnect();
                        runner_handle.abort();
                        st.events
                            .send(BackendEvent::AuthStateChanged(AuthState::Connecting));
                        restart_for_account_switch = true;
                        break;
                    }
                }
            }
            BackendCommand::EditMessage {
                chat_id,
                msg_id,
                new_text,
            } => {
                tokio::spawn(async move {
                    messages::edit_message(st, chat_id, msg_id, new_text).await;
                });
            }
            BackendCommand::DeleteMessage { chat_id, msg_id } => {
                tokio::spawn(async move {
                    messages::delete_message(st, chat_id, msg_id).await;
                });
            }
            BackendCommand::ForwardMessage {
                from_chat_id,
                to_chat_id,
                msg_id,
            } => {
                tokio::spawn(async move {
                    messages::forward_message(st, from_chat_id, to_chat_id, msg_id).await;
                });
            }
            BackendCommand::PinMessage { chat_id, msg_id } => {
                tokio::spawn(async move {
                    messages::set_pinned(st, chat_id, msg_id, true).await;
                });
            }
            BackendCommand::UnpinMessage { chat_id, msg_id } => {
                tokio::spawn(async move {
                    messages::set_pinned(st, chat_id, msg_id, false).await;
                });
            }
            BackendCommand::SendReaction {
                chat_id,
                msg_id,
                emoji,
            } => {
                tokio::spawn(async move {
                    messages::send_reaction(st, chat_id, msg_id, emoji).await;
                });
            }
            BackendCommand::VotePoll {
                chat_id,
                msg_id,
                options_b64,
            } => {
                tokio::spawn(async move {
                    messages::vote_poll(st, chat_id, msg_id, options_b64).await;
                });
            }
            BackendCommand::PressInlineButton {
                chat_id,
                msg_id,
                data_b64,
            } => {
                tokio::spawn(async move {
                    messages::press_inline_button(st, chat_id, msg_id, data_b64).await;
                });
            }
            BackendCommand::SaveDraft {
                chat_id,
                text,
                reply_to,
            } => {
                tokio::spawn(async move {
                    messages::save_draft(st, chat_id, text, reply_to).await;
                });
            }
            BackendCommand::LoadPeerFullInfo { chat_id } => {
                tokio::spawn(async move {
                    load_peer_full_info(st, chat_id).await;
                });
            }
            BackendCommand::UpdateProfile {
                first_name,
                last_name,
                bio,
            } => {
                tokio::spawn(async move {
                    update_profile(st, first_name, last_name, bio).await;
                });
            }
            BackendCommand::DeleteFolder { folder_id } => {
                tokio::spawn(async move {
                    delete_folder(st, folder_id).await;
                });
            }
            BackendCommand::MarkAsRead { chat_id } => {
                tokio::spawn(async move {
                    messages::mark_as_read(st, chat_id).await;
                });
            }
            BackendCommand::TogglePinDialog { chat_id, pinned } => {
                tokio::spawn(async move {
                    dialogs::toggle_pin_dialog(st, chat_id, pinned).await;
                });
            }
            BackendCommand::ToggleArchiveDialog { chat_id, archived } => {
                tokio::spawn(async move {
                    dialogs::toggle_archive_dialog(st, chat_id, archived).await;
                });
            }
            BackendCommand::ToggleMuteDialog { chat_id, muted } => {
                tokio::spawn(async move {
                    dialogs::toggle_mute_dialog(st, chat_id, muted).await;
                });
            }
            BackendCommand::DownloadMedia {
                chat_id,
                msg_id,
                save_to,
            } => {
                tokio::spawn(async move {
                    media::download_message_media(st, chat_id, msg_id, save_to).await;
                });
            }
            BackendCommand::FetchMediaThumb { chat_id, msg_id } => {
                tokio::spawn(async move {
                    media::download_message_thumb(st, chat_id, msg_id).await;
                });
            }
            BackendCommand::LoadPeerLinks { chat_id } => {
                tokio::spawn(async move {
                    messages::load_peer_links(st, chat_id).await;
                });
            }
            BackendCommand::DownloadEmojiSet { set } => {
                tokio::spawn(async move {
                    if let Err(err) =
                        emoji_sets::download_emoji_set(set, st.paths.clone(), st.events.clone())
                            .await
                    {
                        tracing::warn!("Failed to download {} emoji set: {err:#}", set.label());
                        st.events.send(BackendEvent::EmojiSetFailed {
                            set,
                            error: format!("{err}"),
                        });
                        st.toast(
                            format!("Failed to download {} emoji set: {err}", set.label()),
                            true,
                        );
                    }
                });
            }
            BackendCommand::FetchEmojiPreviews => {
                tokio::spawn(async move {
                    emoji_sets::download_emoji_previews(st.paths.clone(), st.events.clone()).await;
                });
            }
            BackendCommand::ClearEmojiSetsCache => {
                tokio::spawn(async move {
                    match st.paths.clear_emoji_sets_cache() {
                        Ok(freed_bytes) => {
                            st.events
                                .send(BackendEvent::EmojiSetsCacheCleared { freed_bytes });
                            let mb = freed_bytes as f64 / (1024.0 * 1024.0);
                            st.toast(format!("Cleared {mb:.1} MB of emoji sets cache"), false);
                        }
                        Err(err) => {
                            st.toast(format!("Failed to clear emoji sets cache: {err}"), true);
                        }
                    }
                });
            }
            BackendCommand::LoadActiveSessions => {
                tokio::spawn(async move {
                    load_active_sessions(st).await;
                });
            }
            BackendCommand::TerminateSession { hash } => {
                tokio::spawn(async move {
                    terminate_session(st, hash).await;
                });
            }
            BackendCommand::SendTyping { chat_id } => {
                tokio::spawn(async move {
                    messages::send_typing(st, chat_id).await;
                });
            }
            BackendCommand::LoadContacts => {
                tokio::spawn(async move {
                    load_contacts(st).await;
                });
            }
            BackendCommand::LoadCallHistory => {
                tokio::spawn(async move {
                    load_call_history(st).await;
                });
            }
            BackendCommand::CreateGroup { title, user_ids } => {
                tokio::spawn(async move {
                    create_group(st, title, user_ids).await;
                });
            }
            BackendCommand::CreateChannel { title, about } => {
                tokio::spawn(async move {
                    create_channel(st, title, about).await;
                });
            }
            BackendCommand::SaveSettings(settings) => {
                st.auto_download_limit.store(
                    settings.auto_download_limit.clamp(5, 100),
                    Ordering::Relaxed,
                );
                tokio::spawn(async move {
                    if let Err(err) = st.archive.save_settings(&settings).await {
                        tracing::warn!("Failed to persist settings: {err}");
                    }
                });
            }
            BackendCommand::ClearMediaCache => {
                tokio::spawn(async move {
                    match st.paths.clear_cache() {
                        Ok(freed_bytes) => {
                            st.events.send(BackendEvent::CacheCleared { freed_bytes });
                            let mb = freed_bytes as f64 / (1024.0 * 1024.0);
                            st.toast(format!("Cleared {mb:.1} MB of local cache"), false);
                        }
                        Err(err) => {
                            st.toast(format!("Failed to clear cache: {err}"), true);
                        }
                    }
                });
            }
            BackendCommand::SignOut => {
                st.cancel_qr().await;
                let _ = st.client.sign_out().await;
                let _ = st.archive.clear_account_data().await;
                st.stickers_started.store(false, Ordering::SeqCst);
                st.cached_peers.write().await.clear();
                st.peer_objects.write().await.clear();
                st.media_index.write().await.clear();
                st.toast("Signed out", false);
                auth::spawn_qr_login(st);
            }
            BackendCommand::Shutdown => {
                st.cancel_qr().await;
                st.client.disconnect();
                runner_handle.abort();
                break;
            }
        }
        }

        if !restart_for_account_switch {
            break;
        }
    }

    Ok(())
}

/// Returns `true` when Telegram rejected the current session key with HTTP/MTProto 401
/// (e.g. `AUTH_KEY_UNREGISTERED`, `SESSION_REVOKED`, `SESSION_EXPIRED`, `USER_DEACTIVATED`).
pub fn is_session_invalid(err: &InvocationError) -> bool {
    matches!(err, InvocationError::Rpc(rpc) if rpc.code == 401)
}

/// Gracefully transition the app back to authentication when Telegram invalidates a session.
pub async fn handle_session_invalid(state: &Arc<BackendState>) {
    if state.auth_invalidated.swap(true, Ordering::SeqCst) {
        return;
    }
    tracing::warn!("Telegram session invalidated (401) — transitioning back to login");
    let _ = state.archive.clear_account_data().await;
    state.stickers_started.store(false, Ordering::SeqCst);
    state.cached_peers.write().await.clear();
    state.peer_objects.write().await.clear();
    state.media_index.write().await.clear();
    state.toast("Session expired — please sign in again", true);
    auth::spawn_qr_login(Arc::clone(state));
}

/// Invoked once the session is authorized (on startup or after QR/phone/2FA login).
pub async fn on_authorized(state: Arc<BackendState>) {
    state.cancel_qr().await;
    state.auth_invalidated.store(false, Ordering::SeqCst);

    let account = match state.client.get_me().await {
        Ok(me) => {
            let peer_id = me.id().bot_api_dialog_id_unchecked();
            let avatar_path = state.paths.avatar_path(peer_id);
            let info = AccountInfo {
                id: peer_id,
                first_name: me.first_name().unwrap_or_default().to_owned(),
                last_name: me.last_name().unwrap_or_default().to_owned(),
                username: me.username().map(str::to_owned),
                phone: me.phone().map(str::to_owned),
                avatar_path: avatar_path.exists().then_some(avatar_path),
            };
            let _ = state.archive.save_account(&info).await;
            // Cache self peer & download self avatar in background.
            let peer = Peer::User(me);
            state.peer_objects.write().await.insert(peer_id, peer.clone());
            let st_av = Arc::clone(&state);
            tokio::spawn(async move {
                media::download_peer_avatar(st_av, peer_id, peer).await;
            });
            info
        }
        Err(err) => {
            if is_session_invalid(&err) {
                handle_session_invalid(&state).await;
                return;
            }
            tracing::warn!("get_me failed after auth: {err}");
            AccountInfo::default()
        }
    };

    {
        let mut store = state.accounts_store.lock().await;
        store.update_active_info(&account, &state.paths);
        state.events.send(BackendEvent::AccountsUpdated {
            accounts: store.slots.clone(),
            active_slot_id: store.active_slot_id,
        });
    }

    state
        .events
        .send(BackendEvent::AuthStateChanged(AuthState::Authorized(
            account,
        )));

    // Start live MTProto update stream once + recover missed messages via delta sync (`pts`/`qts`).
    if !state.updates_started.swap(true, Ordering::SeqCst)
        && let Some(rx) = state.updates_rx.lock().await.take()
    {
        updates::spawn_updates_loop(Arc::clone(&state), rx);
    }
    let st_diff = Arc::clone(&state);
    tokio::spawn(async move {
        sync_state::sync_difference(st_diff).await;
    });

    // Load persisted local E2EE Secret Chats immediately (zero network cost).
    let st_sec = Arc::clone(&state);
    tokio::spawn(async move {
        secret_chats::load_secret_chats(st_sec).await;
    });

    // Load dialogs + folders progressively. Stickers are spawned ONLY AFTER initial
    // dialogs sync completes so they never contend for the MTProto socket at boot.
    dialogs::spawn_load_dialogs(state);
}

async fn load_active_sessions(state: Arc<BackendState>) {
    let req = tl::functions::account::GetAuthorizations {};
    match state.client.invoke(&req).await {
        Ok(tl::enums::account::Authorizations::Authorizations(res)) => {
            let mut list: Vec<ActiveSessionInfo> = res
                .authorizations
                .into_iter()
                .map(|a| {
                    let tl::enums::Authorization::Authorization(auth) = a;
                    ActiveSessionInfo {
                        hash: auth.hash,
                        device_model: auth.device_model,
                        platform: auth.platform,
                        system_version: auth.system_version,
                        app_name: auth.app_name,
                        app_version: auth.app_version,
                        country: auth.country,
                        ip: auth.ip,
                        date_active: i64::from(auth.date_active),
                        current: auth.current,
                    }
                })
                .collect();
            list.sort_by(|a, b| {
                b.current
                    .cmp(&a.current)
                    .then_with(|| b.date_active.cmp(&a.date_active))
            });
            state
                .events
                .send(BackendEvent::ActiveSessionsLoaded(list));
        }
        Err(err) => {
            if is_session_invalid(&err) {
                handle_session_invalid(&state).await;
                return;
            }
            tracing::warn!("Failed to fetch active sessions: {err}");
            state.toast(format!("Could not load active sessions: {err}"), true);
        }
    }
}

async fn terminate_session(state: Arc<BackendState>, hash: i64) {
    let req = tl::functions::account::ResetAuthorization { hash };
    match state.client.invoke(&req).await {
        Ok(_) => {
            state
                .events
                .send(BackendEvent::SessionTerminated { hash });
            state.toast("Session terminated", false);
        }
        Err(err) => {
            state.toast(format!("Could not terminate session: {err}"), true);
        }
    }
}

async fn load_contacts(state: Arc<BackendState>) {
    let req = tl::functions::contacts::GetContacts { hash: 0 };
    match state.client.invoke(&req).await {
        Ok(tl::enums::contacts::Contacts::Contacts(res)) => {
            let mut list = Vec::with_capacity(res.users.len());
            let mut peers_to_cache = Vec::with_capacity(res.users.len());
            for raw_user in res.users {
                let tl::enums::User::User(ref u) = raw_user else {
                    continue;
                };
                if u.deleted || u.is_self {
                    continue;
                }
                let title = format!(
                    "{} {}",
                    u.first_name.as_deref().unwrap_or(""),
                    u.last_name.as_deref().unwrap_or("")
                )
                .trim()
                .to_owned();
                let title = if title.is_empty() {
                    u.username
                        .as_deref()
                        .map(|un| format!("@{un}"))
                        .unwrap_or_else(|| format!("User {}", u.id))
                } else {
                    title
                };
                let online = matches!(u.status, Some(tl::enums::UserStatus::Online(_)));
                let av = state.paths.avatar_path(u.id);
                let peer_ref = PeerRef {
                    id: PeerId::user_unchecked(u.id),
                    auth: PeerAuth::from_hash(u.access_hash.unwrap_or(0)),
                };
                let peer = Peer::User(grammers_client::peer::User::from_raw(
                    &state.client,
                    raw_user.clone(),
                ));
                peers_to_cache.push((u.id, peer_ref, peer));
                list.push(ContactItem {
                    peer_id: u.id,
                    title,
                    username: u.username.clone(),
                    phone: u.phone.clone(),
                    online,
                    avatar_path: av.exists().then_some(av),
                });
            }
            if !peers_to_cache.is_empty() {
                let mut refs_guard = state.cached_peers.write().await;
                let mut objs_guard = state.peer_objects.write().await;
                for (pid, pref, pobj) in peers_to_cache {
                    refs_guard.insert(pid, pref);
                    objs_guard.insert(pid, pobj);
                }
            }
            list.sort_by(|a, b| {
                b.online
                    .cmp(&a.online)
                    .then_with(|| a.title.to_lowercase().cmp(&b.title.to_lowercase()))
            });
            state.events.send(BackendEvent::ContactsLoaded(list));
        }
        Ok(tl::enums::contacts::Contacts::NotModified) => {}
        Err(err) => {
            if is_session_invalid(&err) {
                handle_session_invalid(&state).await;
                return;
            }
            tracing::warn!("Failed to load contacts: {err}");
            state.toast(format!("Could not load contacts: {err}"), true);
            state.events.send(BackendEvent::ContactsLoaded(Vec::new()));
        }
    }
}

async fn load_call_history(state: Arc<BackendState>) {
    // Official Telegram MTProto API requires `messages.search` with `InputPeer::Empty`
    // for `InputMessagesFilterPhoneCalls` (`messages.searchGlobal` rejects it with 400 INPUT_FILTER_INVALID).
    let req = tl::functions::messages::Search {
        peer: tl::enums::InputPeer::Empty,
        q: String::new(),
        from_id: None,
        saved_peer_id: None,
        saved_reaction: None,
        top_msg_id: None,
        filter: tl::enums::MessagesFilter::InputMessagesFilterPhoneCalls(
            tl::types::InputMessagesFilterPhoneCalls { missed: false },
        ),
        min_date: 0,
        max_date: 0,
        offset_id: 0,
        add_offset: 0,
        limit: 50,
        max_id: 0,
        min_id: 0,
        hash: 0,
    };
    match state.client.invoke(&req).await {
        Ok(res) => {
            let (raw_msgs, raw_users, _raw_chats) = match res {
                tl::enums::messages::Messages::Messages(m) => (m.messages, m.users, m.chats),
                tl::enums::messages::Messages::Slice(m) => (m.messages, m.users, m.chats),
                tl::enums::messages::Messages::ChannelMessages(m) => (m.messages, m.users, m.chats),
                tl::enums::messages::Messages::NotModified(_) => (Vec::new(), Vec::new(), Vec::new()),
            };
            let mut user_names = HashMap::new();
            let mut peers_to_cache = Vec::new();
            for raw_user in raw_users {
                if let tl::enums::User::User(ref u) = raw_user {
                    let full = format!(
                        "{} {}",
                        u.first_name.as_deref().unwrap_or(""),
                        u.last_name.as_deref().unwrap_or("")
                    )
                    .trim()
                    .to_owned();
                    let label = if !full.is_empty() {
                        full
                    } else if let Some(ref un) = u.username {
                        format!("@{un}")
                    } else {
                        format!("User {}", u.id)
                    };
                    user_names.insert(u.id, label);
                    let pref = PeerRef {
                        id: PeerId::user_unchecked(u.id),
                        auth: PeerAuth::from_hash(u.access_hash.unwrap_or(0)),
                    };
                    let pobj = Peer::User(grammers_client::peer::User::from_raw(
                        &state.client,
                        raw_user.clone(),
                    ));
                    peers_to_cache.push((u.id, pref, pobj));
                }
            }
            if !peers_to_cache.is_empty() {
                let mut refs_guard = state.cached_peers.write().await;
                let mut objs_guard = state.peer_objects.write().await;
                for (pid, pref, pobj) in peers_to_cache {
                    refs_guard.insert(pid, pref);
                    objs_guard.insert(pid, pobj);
                }
            }
            let cached_names = messages::collect_cached_peer_names(&state).await;
            let mut records = Vec::new();
            for raw in raw_msgs {
                let tl::enums::Message::Service(svc) = raw else {
                    continue;
                };
                let tl::enums::MessageAction::PhoneCall(call) = svc.action else {
                    continue;
                };
                let peer_id = PeerId::from(svc.peer_id).bot_api_dialog_id_unchecked();
                let peer_title = user_names
                    .get(&peer_id)
                    .or_else(|| cached_names.get(&peer_id))
                    .cloned()
                    .unwrap_or_else(|| format!("Chat {peer_id}"));
                let missed = matches!(
                    call.reason,
                    Some(
                        tl::enums::PhoneCallDiscardReason::Missed
                            | tl::enums::PhoneCallDiscardReason::Busy
                    )
                );
                records.push(CallRecord {
                    msg_id: svc.id,
                    peer_id,
                    peer_title,
                    outgoing: svc.out,
                    video: call.video,
                    missed,
                    duration_secs: call.duration,
                    date: i64::from(svc.date),
                });
            }
            state.events.send(BackendEvent::CallHistoryLoaded(records));
        }
        Err(err) => {
            if is_session_invalid(&err) {
                handle_session_invalid(&state).await;
                return;
            }
            tracing::warn!("Failed to load call history: {err}");
            state.toast(format!("Could not load calls: {err}"), true);
            state
                .events
                .send(BackendEvent::CallHistoryLoaded(Vec::new()));
        }
    }
}

async fn create_group(state: Arc<BackendState>, title: String, user_ids: Vec<i64>) {
    let trimmed = title.trim();
    if trimmed.is_empty() {
        state.toast("Enter a group name", true);
        return;
    }
    let mut users = Vec::new();
    for uid in user_ids {
        if let Some(pref) = state.resolve_peer_ref(uid).await {
            users.push(tl::enums::InputUser::User(tl::types::InputUser {
                user_id: pref.id.bare_id_unchecked(),
                access_hash: pref.auth.hash(),
            }));
        }
    }
    let req = tl::functions::messages::CreateChat {
        users,
        title: trimmed.to_owned(),
        ttl_period: None,
    };
    match state.client.invoke(&req).await {
        Ok(tl::enums::messages::InvitedUsers::Users(invited)) => {
            let created_id = extract_created_chat_id(&invited.updates);
            state.toast(format!("Group «{trimmed}» created"), false);
            dialogs::spawn_load_dialogs(Arc::clone(&state));
            if let Some(chat_id) = created_id {
                state.events.send(BackendEvent::ChatCreated {
                    chat_id,
                    title: trimmed.to_owned(),
                });
            }
        }
        Err(err) => {
            state.toast(format!("Could not create group: {err}"), true);
        }
    }
}

async fn create_channel(state: Arc<BackendState>, title: String, about: String) {
    let trimmed = title.trim();
    if trimmed.is_empty() {
        state.toast("Enter a channel name", true);
        return;
    }
    let req = tl::functions::channels::CreateChannel {
        broadcast: true,
        megagroup: false,
        for_import: false,
        forum: false,
        title: trimmed.to_owned(),
        about: about.trim().to_owned(),
        geo_point: None,
        address: None,
        ttl_period: None,
    };
    match state.client.invoke(&req).await {
        Ok(updates) => {
            let created_id = extract_created_chat_id(&updates);
            state.toast(format!("Channel «{trimmed}» created"), false);
            dialogs::spawn_load_dialogs(Arc::clone(&state));
            if let Some(chat_id) = created_id {
                state.events.send(BackendEvent::ChatCreated {
                    chat_id,
                    title: trimmed.to_owned(),
                });
            }
        }
        Err(err) => {
            state.toast(format!("Could not create channel: {err}"), true);
        }
    }
}

fn extract_created_chat_id(updates: &tl::enums::Updates) -> Option<i64> {
    let chats = match updates {
        tl::enums::Updates::Updates(u) => &u.chats,
        tl::enums::Updates::Combined(u) => &u.chats,
        _ => return None,
    };
    for chat in chats {
        match chat {
            tl::enums::Chat::Chat(c) => {
                return PeerId::chat(c.id).map(|p| p.bot_api_dialog_id_unchecked());
            }
            tl::enums::Chat::Channel(c) => {
                return PeerId::channel(c.id).map(|p| p.bot_api_dialog_id_unchecked());
            }
            _ => {}
        }
    }
    None
}

async fn load_peer_full_info(state: Arc<BackendState>, chat_id: i64) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };
    let info = match peer_ref.id.kind() {
        grammers_session::types::PeerKind::User => {
            let req = tl::functions::users::GetFullUser {
                id: tl::enums::InputUser::User(tl::types::InputUser {
                    user_id: peer_ref.id.bare_id_unchecked(),
                    access_hash: peer_ref.auth.hash(),
                }),
            };
            match state.client.invoke(&req).await {
                Ok(tl::enums::users::UserFull::Full(res)) => {
                    let tl::enums::UserFull::Full(fu) = res.full_user;
                    Some(PeerFullInfo {
                        peer_id: chat_id,
                        bio: fu.about,
                        members_count: None,
                        online_count: None,
                        common_chats_count: Some(fu.common_chats_count),
                        can_pin: fu.can_pin_message,
                    })
                }
                Err(_) => None,
            }
        }
        grammers_session::types::PeerKind::Channel => {
            let req = tl::functions::channels::GetFullChannel {
                channel: tl::enums::InputChannel::Channel(tl::types::InputChannel {
                    channel_id: peer_ref.id.bare_id_unchecked(),
                    access_hash: peer_ref.auth.hash(),
                }),
            };
            match state.client.invoke(&req).await {
                Ok(tl::enums::messages::ChatFull::Full(res)) => match res.full_chat {
                    tl::enums::ChatFull::ChannelFull(cf) => Some(PeerFullInfo {
                        peer_id: chat_id,
                        bio: if cf.about.is_empty() {
                            None
                        } else {
                            Some(cf.about)
                        },
                        members_count: cf.participants_count,
                        online_count: cf.online_count,
                        common_chats_count: None,
                        can_pin: true,
                    }),
                    _ => None,
                },
                Err(_) => None,
            }
        }
        grammers_session::types::PeerKind::Chat => {
            let req = tl::functions::messages::GetFullChat {
                chat_id: peer_ref.id.bare_id_unchecked(),
            };
            match state.client.invoke(&req).await {
                Ok(tl::enums::messages::ChatFull::Full(res)) => match res.full_chat {
                    tl::enums::ChatFull::Full(cf) => Some(PeerFullInfo {
                        peer_id: chat_id,
                        bio: if cf.about.is_empty() {
                            None
                        } else {
                            Some(cf.about)
                        },
                        members_count: None,
                        online_count: None,
                        common_chats_count: None,
                        can_pin: cf.can_set_username,
                    }),
                    _ => None,
                },
                Err(_) => None,
            }
        }
    };

    if let Some(full) = info {
        state.events.send(BackendEvent::PeerFullInfoLoaded(full));
    }
}

async fn update_profile(
    state: Arc<BackendState>,
    first_name: String,
    last_name: String,
    bio: String,
) {
    let req = tl::functions::account::UpdateProfile {
        first_name: Some(first_name.trim().to_owned()),
        last_name: Some(last_name.trim().to_owned()),
        about: Some(bio.trim().to_owned()),
    };
    match state.client.invoke(&req).await {
        Ok(tl::enums::User::User(u)) => {
            let peer_id = PeerId::user_unchecked(u.id).bot_api_dialog_id_unchecked();
            let av = state.paths.avatar_path(peer_id);
            let info = AccountInfo {
                id: peer_id,
                first_name: u.first_name.unwrap_or_default(),
                last_name: u.last_name.unwrap_or_default(),
                username: u.username,
                phone: u.phone,
                avatar_path: av.exists().then_some(av),
            };
            let _ = state.archive.save_account(&info).await;
            state
                .events
                .send(BackendEvent::AuthStateChanged(AuthState::Authorized(info)));
            state.events.send(BackendEvent::PeerFullInfoLoaded(PeerFullInfo {
                peer_id,
                bio: if bio.trim().is_empty() {
                    None
                } else {
                    Some(bio.trim().to_owned())
                },
                ..Default::default()
            }));
            state.toast("Profile updated", false);
        }
        Ok(_) => {
            state.toast("Profile updated", false);
        }
        Err(err) => {
            state.toast(format!("Could not update profile: {err}"), true);
        }
    }
}

async fn delete_folder(state: Arc<BackendState>, folder_id: i32) {
    let req = tl::functions::messages::UpdateDialogFilter {
        id: folder_id,
        filter: None,
    };
    match state.client.invoke(&req).await {
        Ok(_) => {
            state.toast("Folder removed", false);
            dialogs::load_folders(state).await;
        }
        Err(err) => {
            state.toast(format!("Could not delete folder: {err}"), true);
        }
    }
}

async fn save_folder(state: Arc<BackendState>, req: FolderEditRequest) {
    let title = req.title.trim();
    if title.is_empty() {
        state.toast("Enter a folder name", true);
        return;
    }

    // Pick existing ID on edit, or lowest free Telegram folder ID in 2..=255 on create.
    let folder_id = match req.id {
        Some(id) if id >= 2 => id,
        _ => {
            let mut used = std::collections::HashSet::new();
            if let Ok(tl::enums::messages::DialogFilters::Filters(df)) = state
                .client
                .invoke(&tl::functions::messages::GetDialogFilters {})
                .await
            {
                for f in df.filters {
                    match f {
                        tl::enums::DialogFilter::Filter(fl) => {
                            used.insert(fl.id);
                        }
                        tl::enums::DialogFilter::Chatlist(cl) => {
                            used.insert(cl.id);
                        }
                        tl::enums::DialogFilter::Default => {}
                    }
                }
            }
            (2..=255).find(|id| !used.contains(id)).unwrap_or(2)
        }
    };

    let mut include_peers = Vec::new();
    for pid in req.include_peer_ids {
        if let Some(pref) = state.resolve_peer_ref(pid).await {
            include_peers.push(pref.into());
        }
    }
    let mut exclude_peers = Vec::new();
    for pid in req.exclude_peer_ids {
        if let Some(pref) = state.resolve_peer_ref(pid).await {
            exclude_peers.push(pref.into());
        }
    }
    let mut pinned_peers = Vec::new();
    for pid in req.pinned_peer_ids {
        if let Some(pref) = state.resolve_peer_ref(pid).await {
            pinned_peers.push(pref.into());
        }
    }

    let filter = tl::enums::DialogFilter::Filter(tl::types::DialogFilter {
        contacts: req.contacts,
        non_contacts: req.non_contacts,
        groups: req.groups,
        broadcasts: req.broadcasts,
        bots: req.bots,
        exclude_muted: req.exclude_muted,
        exclude_read: req.exclude_read,
        exclude_archived: req.exclude_archived,
        title_noanimate: false,
        id: folder_id,
        title: tl::enums::TextWithEntities::Entities(tl::types::TextWithEntities {
            text: title.to_owned(),
            entities: Vec::new(),
        }),
        emoticon: req.emoticon.filter(|e| !e.trim().is_empty()),
        color: None,
        pinned_peers,
        include_peers,
        exclude_peers,
    });

    let rpc = tl::functions::messages::UpdateDialogFilter {
        id: folder_id,
        filter: Some(filter),
    };
    match state.client.invoke(&rpc).await {
        Ok(_) => {
            state.toast(
                if req.id.is_some() {
                    format!("Folder «{title}» updated")
                } else {
                    format!("Folder «{title}» created")
                },
                false,
            );
            dialogs::load_folders(state).await;
        }
        Err(err) => {
            state.toast(format!("Could not save folder: {err}"), true);
        }
    }
}
