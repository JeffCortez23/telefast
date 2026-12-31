pub mod chats;
pub mod conversation;
pub mod login;
pub mod picker;
pub mod rail;
pub mod settings;
pub mod widgets;

use std::collections::{HashMap, HashSet};
use std::path::PathBuf;
use std::sync::mpsc::Receiver;
use std::time::{Duration, Instant};

use egui::{Color32, ColorImage, CornerRadius, Frame, Margin, Order, Pos2, RichText, Stroke, TextureHandle, TextureOptions};
use fastframe_fonts::{FontSetup, Primary};
use fastframe_text::TextRendering;
use fastframe_theme::{Catalog, Waker};
use tokio::sync::mpsc::UnboundedSender;

use crate::backend::dialogs::sort_dialogs;
use crate::emoji;
use crate::image_cache::ImageCache;
use crate::model::{
    AccountInfo, AccountSlot, ActiveSessionInfo, AuthState, BackendCommand, BackendEvent,
    CallRecord, ChatFolder, ChatMessage, CloudThemeItem, CloudWallpaperItem, ContactItem,
    CustomEmojiAsset, DialogSummary, EmojiSet, EventSender, FontChoice, ForumTopic, MediaKind,
    PeerKindTag, PeerStoriesSummary, ReactionItem, SecretChatSummary, SecretMessage, SharedLink,
    StickerItem, StickerPack, ThemeMode, UserSettings,
};
use crate::paths::AppPaths;
use crate::platform;
use crate::theme::{self, Icon, TeleFastPalette};
use crate::ui::widgets::font_medium;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum FolderSelection {
    #[default]
    All,
    Archived,
    Folder(i32),
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum PickerTab {
    #[default]
    Emoji,
    Stickers,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum StickerSection {
    #[default]
    Favorites,
    Recent,
    Pack(usize),
}

#[derive(Clone, Debug)]
pub struct LightboxImage {
    pub chat_id: i64,
    pub msg_id: i32,
    pub path: PathBuf,
    pub caption: String,
}

#[derive(Clone, Debug)]
pub struct ToastBanner {
    pub message: String,
    pub is_error: bool,
    pub created_at: Instant,
}

/// Optional visual preview mode for verifying the 3 core screens cleanly.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum SettingsTab {
    #[default]
    Appearance,
    StickersAndEmoji,
    Messaging,
    PrivacyAndSessions,
    Folders,
    Storage,
    Shortcuts,
    Account,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DrawerModal {
    NewGroup,
    NewChannel,
    Contacts,
    Calls,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DemoScreen {
    Login,
    Chat,
    Settings,
}

pub struct TeleFastApp {
    pub cmd_tx: Option<UnboundedSender<BackendCommand>>,
    pub event_rx: Receiver<BackendEvent>,
    pub event_sender: EventSender,
    pub paths: AppPaths,

    // Auth & account
    pub auth_state: AuthState,
    pub account: Option<AccountInfo>,
    pub accounts: Vec<AccountSlot>,
    pub active_slot_id: u32,
    pub stories: Vec<PeerStoriesSummary>,
    pub scheduled_messages: HashMap<i64, Vec<ChatMessage>>,
    pub custom_emojis: HashMap<i64, CustomEmojiAsset>,
    pub secret_chats: Vec<SecretChatSummary>,
    pub secret_messages: HashMap<i32, Vec<SecretMessage>>,
    pub cloud_themes: Vec<CloudThemeItem>,
    pub cloud_wallpapers: Vec<CloudWallpaperItem>,
    pub login_phone: String,
    pub login_code: String,
    pub login_password: String,
    pub login_show_password: bool,

    // Dialogs, folders, topics, messages
    pub dialogs: Vec<DialogSummary>,
    pub dialogs_loading: bool,
    pub folders: Vec<ChatFolder>,
    pub selected_folder: FolderSelection,
    pub active_forum_chat: Option<i64>,
    pub forum_topics: HashMap<i64, Vec<ForumTopic>>,
    pub active_chat_id: Option<i64>,
    pub active_topic_id: Option<i32>,
    pub messages: HashMap<(i64, Option<i32>), Vec<ChatMessage>>,
    pub has_more_messages: HashMap<(i64, Option<i32>), bool>,
    pub loading_older: HashSet<(i64, Option<i32>)>,
    pub downloading_media: HashSet<(i64, i32)>,
    pub requested_previews: HashSet<(i64, i32)>,
    pub requested_avatars: HashSet<i64>,
    pub pinned_messages: HashMap<i64, ChatMessage>,
    pub peer_links: HashMap<i64, Vec<SharedLink>>,

    // Stickers
    pub favorite_stickers: Vec<StickerItem>,
    pub recent_stickers: Vec<StickerItem>,
    pub sticker_packs: Vec<StickerPack>,

    // Composer & modals
    pub search_query: String,
    pub focus_search: bool,
    pub filter_unread_only: bool,
    pub in_chat_search_open: bool,
    pub in_chat_search_query: String,
    pub composer_text: String,
    pub replying_to: Option<ChatMessage>,
    pub editing_msg: Option<ChatMessage>,
    pub highlight_msg_id: Option<i32>,
    pub stick_to_bottom: bool,
    pub scroll_to_bottom_now: bool,
    pub unread_below: i32,
    pub picker_open: bool,
    pub picker_tab: PickerTab,
    pub emoji_category: usize,
    pub sticker_section: StickerSection,
    pub show_drawer: bool,
    pub drawer_account_expanded: bool,
    pub drawer_modal: Option<DrawerModal>,
    pub contacts: Vec<ContactItem>,
    pub contacts_loading: bool,
    pub call_history: Vec<CallRecord>,
    pub calls_loading: bool,
    pub new_chat_title: String,
    pub new_chat_about: String,
    pub new_group_members: HashSet<i64>,
    pub modal_search: String,
    pub show_info_panel: bool,
    pub show_settings: bool,
    pub settings_tab: SettingsTab,
    pub lightbox: Option<LightboxImage>,
    pub forwarding_msg: Option<(i64, i32)>,
    pub forward_search: String,
    pub confirm_delete_msg: Option<(i64, i32)>,
    pub last_typing_sent: Option<(i64, Instant)>,
    pub emoji_download_progress: HashMap<EmojiSet, f32>,
    pub emoji_previews_requested: bool,
    pub active_sessions: Vec<ActiveSessionInfo>,
    pub sessions_loading: bool,
    pub toast: Option<ToastBanner>,

    // Appearance, GPU cache & assets
    pub settings: UserSettings,
    pub palette: TeleFastPalette,
    pub text_rendering: TextRendering,
    pub desktop_text_scale: f32,
    pub theme_catalog: Catalog<TeleFastPalette>,
    pub last_system_dark: bool,
    pub image_cache: ImageCache,
    pub emblem_texture: Option<TextureHandle>,
    pub cached_disk_bytes: u64,
}

impl TeleFastApp {
    pub fn new(
        cc: &eframe::CreationContext<'_>,
        cmd_tx: Option<UnboundedSender<BackendCommand>>,
        event_rx: Receiver<BackendEvent>,
        event_sender: EventSender,
        paths: AppPaths,
        rt_handle: tokio::runtime::Handle,
        demo: Option<DemoScreen>,
    ) -> Self {
        // 1. Register image loaders FIRST, then fastframe icons (Anti-error #1!), then dynamic color emoji.
        egui_extras::install_image_loaders(&cc.egui_ctx);
        fastframe_icons::install::<Icon>(&cc.egui_ctx);
        emoji::install(&cc.egui_ctx, paths.clone(), rt_handle);

        // Bind egui context to EventSender so Tokio wakes the UI immediately with 0% idle CPU.
        let wake_ctx = cc.egui_ctx.clone();
        event_sender.bind_waker(move || wake_ctx.request_repaint());

        let text_rendering = fastframe_text::detect();
        let desktop_text_scale = fastframe_text::text_scale();
        let mut theme_catalog = theme::create_theme_catalog();
        let ctx_waker = cc.egui_ctx.clone();
        let waker = Waker::new(move || ctx_waker.request_repaint());
        theme_catalog.start(paths.themes_dir.clone(), std::iter::empty::<String>(), &waker);

        let system_dark = cc.egui_ctx.theme() == egui::Theme::Dark;
        let settings = UserSettings::default();
        let palette = TeleFastPalette::resolve(
            settings.theme_mode,
            settings.custom_theme.as_deref(),
            settings.accent_override,
            system_dark,
            &theme_catalog,
        );

        // Rasterize TeleFast SVG emblem via resvg (128px for crisp HiDPI 64pt display).
        let emblem_texture = theme::render_emblem_rgba(128).map(|(rgba, w, h)| {
            let img = ColorImage::from_rgba_unmultiplied([w as usize, h as usize], &rgba);
            cc.egui_ctx
                .load_texture("telefast_emblem", img, TextureOptions::LINEAR)
        });

        let cached_disk_bytes = paths.cache_size_bytes();

        let mut app = Self {
            cmd_tx,
            event_rx,
            event_sender,
            paths,
            auth_state: AuthState::Connecting,
            account: None,
            accounts: Vec::new(),
            active_slot_id: 0,
            stories: Vec::new(),
            scheduled_messages: HashMap::new(),
            custom_emojis: HashMap::new(),
            secret_chats: Vec::new(),
            secret_messages: HashMap::new(),
            cloud_themes: Vec::new(),
            cloud_wallpapers: Vec::new(),
            login_phone: String::new(),
            login_code: String::new(),
            login_password: String::new(),
            login_show_password: false,
            dialogs: Vec::new(),
            dialogs_loading: true,
            folders: Vec::new(),
            selected_folder: FolderSelection::All,
            active_forum_chat: None,
            forum_topics: HashMap::new(),
            active_chat_id: None,
            active_topic_id: None,
            messages: HashMap::new(),
            has_more_messages: HashMap::new(),
            loading_older: HashSet::new(),
            downloading_media: HashSet::new(),
            requested_previews: HashSet::new(),
            requested_avatars: HashSet::new(),
            pinned_messages: HashMap::new(),
            peer_links: HashMap::new(),
            favorite_stickers: Vec::new(),
            recent_stickers: Vec::new(),
            sticker_packs: Vec::new(),
            search_query: String::new(),
            focus_search: false,
            filter_unread_only: false,
            in_chat_search_open: false,
            in_chat_search_query: String::new(),
            composer_text: String::new(),
            replying_to: None,
            editing_msg: None,
            highlight_msg_id: None,
            stick_to_bottom: true,
            scroll_to_bottom_now: false,
            unread_below: 0,
            picker_open: false,
            picker_tab: PickerTab::Emoji,
            emoji_category: 0,
            sticker_section: StickerSection::Favorites,
            show_drawer: false,
            drawer_account_expanded: false,
            drawer_modal: None,
            contacts: Vec::new(),
            contacts_loading: false,
            call_history: Vec::new(),
            calls_loading: false,
            new_chat_title: String::new(),
            new_chat_about: String::new(),
            new_group_members: HashSet::new(),
            modal_search: String::new(),
            show_info_panel: false,
            show_settings: false,
            settings_tab: SettingsTab::Appearance,
            lightbox: None,
            forwarding_msg: None,
            forward_search: String::new(),
            confirm_delete_msg: None,
            last_typing_sent: None,
            emoji_download_progress: HashMap::new(),
            emoji_previews_requested: false,
            active_sessions: Vec::new(),
            sessions_loading: false,
            toast: None,
            settings,
            palette,
            text_rendering,
            desktop_text_scale,
            theme_catalog,
            last_system_dark: system_dark,
            image_cache: ImageCache::new(),
            emblem_texture,
            cached_disk_bytes,
        };

        app.apply_fonts(&cc.egui_ctx);
        app.apply_theme(&cc.egui_ctx);
        cc.egui_ctx.set_zoom_factor(app.effective_zoom());

        if let Some(screen) = demo {
            app.populate_demo_screen(screen);
        }

        app
    }

    pub fn send_cmd(&self, cmd: BackendCommand) {
        if let Some(ref tx) = self.cmd_tx {
            let _ = tx.send(cmd);
        }
    }

    pub fn effective_zoom(&self) -> f32 {
        (self.settings.zoom * self.desktop_text_scale).clamp(0.75, 2.0)
    }

    pub fn apply_fonts(&self, ctx: &egui::Context) {
        let primary = match self.settings.font_choice {
            FontChoice::Inter => Primary::Inter,
            FontChoice::System => Primary::System,
        };
        let mut defs = FontSetup::default().primary(primary).definitions();
        self.text_rendering.apply_to(&mut defs);
        ctx.set_fonts(defs);
    }

    pub fn apply_theme(&mut self, ctx: &egui::Context) {
        let system_dark = ctx.theme() == egui::Theme::Dark;
        self.last_system_dark = system_dark;
        self.palette = TeleFastPalette::resolve(
            self.settings.theme_mode,
            self.settings.custom_theme.as_deref(),
            self.settings.accent_override,
            system_dark,
            &self.theme_catalog,
        );
        self.palette.apply(ctx, self.text_rendering);
        ctx.request_repaint();
    }

    pub fn cycle_theme(&mut self, ctx: &egui::Context) {
        self.settings.custom_theme = None;
        self.settings.theme_mode = match self.settings.theme_mode {
            ThemeMode::FollowSystem => ThemeMode::ZapFastDark,
            ThemeMode::ZapFastDark => ThemeMode::TelegramNight,
            ThemeMode::TelegramNight => ThemeMode::Light,
            ThemeMode::Light => ThemeMode::FollowSystem,
        };
        self.apply_theme(ctx);
        self.persist_settings();
    }

    pub fn reload_themes(&mut self, ctx: &egui::Context) {
        let ctx_waker = ctx.clone();
        let waker = Waker::new(move || ctx_waker.request_repaint());
        let selected = self.settings.custom_theme.clone().into_iter();
        self.theme_catalog
            .start(self.paths.themes_dir.clone(), selected, &waker);
    }

    pub fn persist_settings(&self) {
        self.send_cmd(BackendCommand::SaveSettings(self.settings.clone()));
    }

    pub fn request_avatar_if_missing(&mut self, peer_id: i64, has_avatar: bool) {
        if !has_avatar && self.requested_avatars.insert(peer_id) {
            self.send_cmd(BackendCommand::FetchAvatar { peer_id });
        }
    }

    pub fn open_chat(&mut self, chat_id: i64, topic_id: Option<i32>) {
        self.active_chat_id = Some(chat_id);
        self.active_topic_id = topic_id;
        self.replying_to = None;
        self.editing_msg = None;
        self.highlight_msg_id = None;
        self.in_chat_search_open = false;
        self.in_chat_search_query.clear();
        self.stick_to_bottom = true;
        self.scroll_to_bottom_now = true;
        self.unread_below = 0;

        // Optimistically clear unread counter if opening a chat with unreads.
        if self.settings.auto_mark_read
            && let Some(d) = self.dialogs.iter_mut().find(|d| d.peer_id == chat_id)
            && d.unread_count > 0
        {
            d.unread_count = 0;
            self.send_cmd(BackendCommand::MarkAsRead { chat_id });
        }

        self.send_cmd(BackendCommand::SelectChat {
            chat_id,
            topic_id,
            auto_download: self.settings.auto_download_media,
        });
        if self.show_info_panel {
            self.send_cmd(BackendCommand::LoadPeerLinks { chat_id });
        }
    }

    pub fn apply_optimistic_dialog_cmd(&mut self, cmd: &BackendCommand) {
        match *cmd {
            BackendCommand::TogglePinDialog { chat_id, pinned } => {
                if let Some(d) = self.dialogs.iter_mut().find(|d| d.peer_id == chat_id) {
                    d.pinned = pinned;
                }
                sort_dialogs(&mut self.dialogs);
            }
            BackendCommand::ToggleArchiveDialog { chat_id, archived } => {
                if let Some(d) = self.dialogs.iter_mut().find(|d| d.peer_id == chat_id) {
                    d.archived = archived;
                }
            }
            BackendCommand::ToggleMuteDialog { chat_id, muted } => {
                if let Some(d) = self.dialogs.iter_mut().find(|d| d.peer_id == chat_id) {
                    d.muted = muted;
                }
            }
            BackendCommand::MarkAsRead { chat_id } => {
                if let Some(d) = self.dialogs.iter_mut().find(|d| d.peer_id == chat_id) {
                    d.unread_count = 0;
                }
            }
            _ => {}
        }
    }

    pub fn show_toast(&mut self, message: impl Into<String>, is_error: bool) {
        self.toast = Some(ToastBanner {
            message: message.into(),
            is_error,
            created_at: Instant::now(),
        });
    }

    fn drain_events(&mut self, ctx: &egui::Context) {
        while let Ok(event) = self.event_rx.try_recv() {
            match event {
                BackendEvent::WarmBoot(warm) => {
                    let prev_font = self.settings.font_choice;
                    self.settings = warm.settings;
                    if self.settings.custom_theme.is_some() {
                        self.reload_themes(ctx);
                    }
                    if self.settings.font_choice != prev_font {
                        self.apply_fonts(ctx);
                    }
                    emoji::apply_emoji_set(ctx, self.settings.emoji_set);
                    self.apply_theme(ctx);
                    ctx.set_zoom_factor(self.effective_zoom());

                    if !warm.dialogs.is_empty() && self.dialogs.is_empty() {
                        self.dialogs = warm.dialogs;
                    }
                    if !warm.folders.is_empty() && self.folders.is_empty() {
                        self.folders = warm.folders;
                    }
                    if let Some(acct) = warm.account {
                        self.account = Some(acct.clone());
                        if matches!(self.auth_state, AuthState::Connecting) {
                            self.auth_state = AuthState::Authorized(acct);
                        }
                    }
                }
                BackendEvent::AuthStateChanged(state) => {
                    if let AuthState::Authorized(ref acct) = state {
                        self.account = Some(acct.clone());
                    } else {
                        self.requested_avatars.clear();
                    }
                    self.auth_state = state;
                }
                BackendEvent::Toast { message, is_error } => {
                    self.show_toast(message, is_error);
                }
                BackendEvent::DialogsBatch {
                    mut dialogs,
                    complete,
                } => {
                    // Preserve any live-arrived newer message preview/unread count if a
                    // real-time update landed while `iter_dialogs()` was still running.
                    let existing_by_id: HashMap<i64, &DialogSummary> = self
                        .dialogs
                        .iter()
                        .map(|d| (d.peer_id, d))
                        .collect();
                    for d in &mut dialogs {
                        if d.avatar_path.is_none() {
                            let av = self.paths.avatar_path(d.peer_id);
                            if av.exists() {
                                d.avatar_path = Some(av);
                            }
                        }
                        if let Some(prev) = existing_by_id.get(&d.peer_id)
                            && (prev.last_message_date > d.last_message_date
                                || (prev.last_message_date == d.last_message_date
                                    && prev.last_message_id > d.last_message_id))
                        {
                            d.last_message_id = prev.last_message_id;
                            d.last_message_date = prev.last_message_date;
                            d.last_message_text = prev.last_message_text.clone();
                            d.unread_count = d.unread_count.max(prev.unread_count);
                        }
                    }
                    sort_dialogs(&mut dialogs);
                    self.dialogs = dialogs;
                    self.dialogs_loading = !complete;
                    if complete {
                        // Allow any visible chat whose pre-sync avatar lookup failed
                        // to retry once all peer objects are populated in memory.
                        self.requested_avatars.clear();
                    }
                }
                BackendEvent::FoldersLoaded(folders) => {
                    self.folders = folders;
                }
                BackendEvent::ForumTopicsLoaded { chat_id, topics } => {
                    self.forum_topics.insert(chat_id, topics);
                }
                BackendEvent::MessagesLoaded {
                    chat_id,
                    topic_id,
                    messages,
                    prepend,
                    from_cache,
                    has_more,
                } => {
                    let key = (chat_id, topic_id);
                    self.loading_older.remove(&key);
                    if prepend {
                        let entry = self.messages.entry(key).or_default();
                        let existing_ids: HashSet<i32> = entry.iter().map(|m| m.id).collect();
                        let mut combined: Vec<ChatMessage> = messages
                            .into_iter()
                            .filter(|m| !existing_ids.contains(&m.id))
                            .collect();
                        let added = combined.len();
                        combined.append(entry);
                        *entry = combined;
                        self.has_more_messages.insert(key, has_more && added > 0);
                    } else if !from_cache {
                        // Merge fresh newest page with any previously paginated older history
                        // so scrolling back never loses loaded messages on refresh!
                        let existing = self.messages.entry(key).or_default();
                        let fresh_min_id = messages.first().map(|m| m.id).unwrap_or(i32::MAX);
                        let mut merged: Vec<ChatMessage> = existing
                            .iter()
                            .filter(|m| m.id < fresh_min_id)
                            .cloned()
                            .collect();
                        merged.extend(messages);
                        *existing = merged;
                        self.has_more_messages.insert(key, has_more);
                        self.stick_to_bottom = true;
                    } else if let std::collections::hash_map::Entry::Vacant(e) =
                        self.messages.entry(key)
                    {
                        e.insert(messages);
                        self.has_more_messages.insert(key, true);
                        self.stick_to_bottom = true;
                    }
                }
                BackendEvent::PinnedMessageLoaded { chat_id, message } => {
                    if let Some(m) = message {
                        self.pinned_messages.insert(chat_id, m);
                    } else {
                        self.pinned_messages.remove(&chat_id);
                    }
                }
                BackendEvent::PinnedMessagesLoaded { .. }
                | BackendEvent::JumpToMessageReady { .. }
                | BackendEvent::GlobalSearchResults { .. }
                | BackendEvent::PeerFullInfoLoaded(_)
                | BackendEvent::BotCallbackResult { .. } => {}
                BackendEvent::NewMessage { chat_id, message } => {
                    let topic_id = message.topic_id;
                    for key in [(chat_id, None), (chat_id, topic_id)] {
                        if let Some(list) = self.messages.get_mut(&key) {
                            if let Some(slot) = list.iter_mut().find(|m| m.id == message.id) {
                                *slot = message.clone();
                            } else {
                                list.push(message.clone());
                            }
                        }
                    }
                    if self.active_chat_id == Some(chat_id) {
                        if message.outgoing {
                            self.stick_to_bottom = true;
                            self.scroll_to_bottom_now = true;
                        } else {
                            self.unread_below += 1;
                        }
                    }
                    // Update dialog preview & sort order (including media-only & brand-new chats)
                    let preview_text = if !message.text.trim().is_empty() {
                        message.text.replace('\n', " ")
                    } else {
                        match &message.media {
                            MediaKind::Photo { .. } => "📷 Photo".to_owned(),
                            MediaKind::Sticker { emoji, .. } => {
                                if emoji.is_empty() {
                                    "😊 Sticker".to_owned()
                                } else {
                                    format!("{emoji} Sticker")
                                }
                            }
                            MediaKind::Video { .. } => "🎬 Video".to_owned(),
                            MediaKind::Audio { .. } => "🎵 Audio".to_owned(),
                            MediaKind::Document { file_name, .. } => format!("📎 {file_name}"),
                            MediaKind::WebPage { title, .. } => title.clone(),
                            MediaKind::Poll { question, .. } => format!("📊 {question}"),
                            MediaKind::Contact { first_name, .. } => format!("👤 {first_name}"),
                            MediaKind::Geo { title, .. } => {
                                format!("📍 {}", title.as_deref().unwrap_or("Location"))
                            }
                            MediaKind::Dice { emoticon, .. } => emoticon.clone(),
                            MediaKind::None => String::new(),
                        }
                    };

                    if let Some(d) = self.dialogs.iter_mut().find(|d| d.peer_id == chat_id) {
                        d.last_message_id = message.id;
                        d.last_message_date = message.date;
                        if !preview_text.is_empty() {
                            d.last_message_text = preview_text;
                        }
                        if !message.outgoing && self.active_chat_id != Some(chat_id) {
                            d.unread_count += 1;
                        }
                    } else {
                        let peer_kind = if chat_id > 0 {
                            PeerKindTag::User
                        } else if chat_id <= -1_000_000_000_000 {
                            PeerKindTag::Channel
                        } else {
                            PeerKindTag::Group
                        };
                        self.dialogs.push(DialogSummary {
                            peer_id: chat_id,
                            peer_kind,
                            title: message.sender_name.clone(),
                            last_message_id: message.id,
                            last_message_text: preview_text,
                            last_message_date: message.date,
                            unread_count: i32::from(
                                !message.outgoing && self.active_chat_id != Some(chat_id),
                            ),
                            ..Default::default()
                        });
                    }
                    sort_dialogs(&mut self.dialogs);
                }
                BackendEvent::MessageEdited { chat_id, message } => {
                    for ((cid, _), list) in &mut self.messages {
                        if *cid == chat_id
                            && let Some(slot) = list.iter_mut().find(|m| m.id == message.id)
                        {
                            *slot = message.clone();
                        }
                    }
                }
                BackendEvent::MessagesDeleted {
                    chat_id,
                    message_ids,
                } => {
                    for ((cid, _), list) in &mut self.messages {
                        if chat_id.is_none() || chat_id == Some(*cid) {
                            list.retain(|m| !message_ids.contains(&m.id));
                        }
                    }
                }
                BackendEvent::DialogRead {
                    chat_id,
                    unread_count,
                } => {
                    if let Some(d) = self.dialogs.iter_mut().find(|d| d.peer_id == chat_id) {
                        d.unread_count = unread_count;
                    }
                }
                BackendEvent::AvatarReady { peer_id, path } => {
                    let uri = platform::file_uri(&path);
                    self.image_cache.invalidate(ctx, &uri);
                    if let Some(d) = self.dialogs.iter_mut().find(|d| d.peer_id == peer_id) {
                        d.avatar_path = Some(path.clone());
                    }
                    if let Some(ref mut acct) = self.account
                        && acct.id == peer_id
                    {
                        acct.avatar_path = Some(path);
                    }
                    self.cached_disk_bytes = self.paths.cache_size_bytes();
                }
                BackendEvent::MediaDownloaded {
                    chat_id,
                    msg_id,
                    path,
                    width,
                    height,
                    explicit_save,
                } => {
                    self.downloading_media.remove(&(chat_id, msg_id));
                    // Anti-error #7: update real width/height from image_dimensions so aspect ratio is exact!
                    let uri = platform::file_uri(&path);
                    self.image_cache.invalidate(ctx, &uri);
                    for ((cid, _), list) in &mut self.messages {
                        if *cid != chat_id {
                            continue;
                        }
                        if let Some(msg) = list.iter_mut().find(|m| m.id == msg_id) {
                            match &mut msg.media {
                                MediaKind::Photo {
                                    width: mw,
                                    height: mh,
                                    local_path,
                                } => {
                                    if let (Some(rw), Some(rh)) = (width, height) {
                                        *mw = rw;
                                        *mh = rh;
                                    }
                                    if !explicit_save || local_path.is_none() {
                                        *local_path = Some(path.clone());
                                    }
                                }
                                MediaKind::Sticker {
                                    width: mw,
                                    height: mh,
                                    local_path,
                                    ..
                                } => {
                                    if let (Some(rw), Some(rh)) = (width, height) {
                                        *mw = rw;
                                        *mh = rh;
                                    }
                                    if !explicit_save || local_path.is_none() {
                                        *local_path = Some(path.clone());
                                    }
                                }
                                MediaKind::Video { local_path, .. }
                                | MediaKind::Audio { local_path, .. }
                                | MediaKind::Document { local_path, .. }
                                    if !explicit_save || local_path.is_none() =>
                                {
                                    *local_path = Some(path.clone());
                                }
                                _ => {}
                            }
                        }
                    }

                    // Anti-error #6: NEVER show "Saved to ..." toast on automatic background cache downloads!
                    if explicit_save {
                        self.show_toast(format!("Saved to {}", path.display()), false);
                    }
                    self.cached_disk_bytes = self.paths.cache_size_bytes();
                }
                BackendEvent::MediaThumbReady {
                    chat_id,
                    msg_id,
                    path,
                    width,
                    height,
                } => {
                    let uri = platform::file_uri(&path);
                    self.image_cache.invalidate(ctx, &uri);
                    for ((cid, _), list) in &mut self.messages {
                        if *cid != chat_id {
                            continue;
                        }
                        if let Some(msg) = list.iter_mut().find(|m| m.id == msg_id) {
                            match &mut msg.media {
                                MediaKind::Video {
                                    width: mw,
                                    height: mh,
                                    thumb_path,
                                    ..
                                } => {
                                    if (*mw == 0 || *mh == 0 || (*mw == 320 && *mh == 240))
                                        && let (Some(rw), Some(rh)) = (width, height)
                                    {
                                        *mw = rw;
                                        *mh = rh;
                                    }
                                    *thumb_path = Some(path.clone());
                                }
                                MediaKind::Document { thumb_path, .. } => {
                                    *thumb_path = Some(path.clone());
                                }
                                _ => {}
                            }
                        }
                    }
                    self.cached_disk_bytes = self.paths.cache_size_bytes();
                }
                BackendEvent::StickersLoaded {
                    favorites,
                    recent,
                    packs,
                } => {
                    self.favorite_stickers = favorites;
                    self.recent_stickers = recent;
                    self.sticker_packs = packs;
                }
                BackendEvent::StickerThumbReady { doc_id, path } => {
                    let uri = platform::file_uri(&path);
                    self.image_cache.invalidate(ctx, &uri);
                    for list in [&mut self.favorite_stickers, &mut self.recent_stickers] {
                        for st in list.iter_mut() {
                            if st.doc_id == doc_id {
                                st.local_path = Some(path.clone());
                            }
                        }
                    }
                    for pack in &mut self.sticker_packs {
                        for st in &mut pack.stickers {
                            if st.doc_id == doc_id {
                                st.local_path = Some(path.clone());
                            }
                        }
                    }
                }
                BackendEvent::PeerLinksLoaded { chat_id, links } => {
                    self.peer_links.insert(chat_id, links);
                }
                BackendEvent::CacheCleared { freed_bytes } => {
                    tracing::info!("Local media cache cleared ({freed_bytes} bytes freed)");
                    self.cached_disk_bytes = 0;
                    self.requested_avatars.clear();
                    self.requested_previews.clear();
                    for d in &mut self.dialogs {
                        d.avatar_path = None;
                    }
                    for list in self.messages.values_mut() {
                        for m in list {
                            match &mut m.media {
                                MediaKind::Photo { local_path, .. }
                                | MediaKind::Sticker { local_path, .. }
                                | MediaKind::Audio { local_path, .. } => *local_path = None,
                                MediaKind::Video {
                                    local_path,
                                    thumb_path,
                                    ..
                                }
                                | MediaKind::Document {
                                    local_path,
                                    thumb_path,
                                    ..
                                } => {
                                    *local_path = None;
                                    *thumb_path = None;
                                }
                                _ => {}
                            }
                        }
                    }
                }
                BackendEvent::EmojiSetDownloadProgress { set, progress } => {
                    self.emoji_download_progress.insert(set, progress);
                }
                BackendEvent::EmojiSetReady { set } => {
                    self.emoji_download_progress.remove(&set);
                    self.settings.emoji_set = set;
                    emoji::apply_emoji_set(ctx, set);
                    self.persist_settings();
                    self.cached_disk_bytes = self.paths.cache_size_bytes();
                    self.show_toast(format!("Switched emoji set to {}", set.label()), false);
                }
                BackendEvent::EmojiSetFailed { set, error } => {
                    tracing::warn!("Emoji set {} failed: {error}", set.label());
                    self.emoji_download_progress.remove(&set);
                }
                BackendEvent::EmojiPreviewsReady => {
                    ctx.request_repaint();
                }
                BackendEvent::EmojiSetsCacheCleared { freed_bytes } => {
                    tracing::info!("Emoji sets cache cleared ({freed_bytes} bytes freed)");
                    self.emoji_download_progress.clear();
                    self.emoji_previews_requested = false;
                    if self.settings.emoji_set.is_sprite_sheet() {
                        self.settings.emoji_set = EmojiSet::System;
                        emoji::apply_emoji_set(ctx, EmojiSet::System);
                        self.persist_settings();
                    }
                    self.cached_disk_bytes = self.paths.cache_size_bytes();
                }
                BackendEvent::ActiveSessionsLoaded(sessions) => {
                    self.sessions_loading = false;
                    self.active_sessions = sessions;
                }
                BackendEvent::SessionTerminated { hash } => {
                    self.active_sessions.retain(|s| s.hash != hash);
                }
                BackendEvent::ContactsLoaded(contacts) => {
                    self.contacts_loading = false;
                    self.contacts = contacts;
                }
                BackendEvent::CallHistoryLoaded(calls) => {
                    self.calls_loading = false;
                    self.call_history = calls;
                }
                BackendEvent::ChatCreated { chat_id, title } => {
                    self.drawer_modal = None;
                    self.new_chat_title.clear();
                    self.new_chat_about.clear();
                    self.new_group_members.clear();
                    if !self.dialogs.iter().any(|d| d.peer_id == chat_id) {
                        self.dialogs.push(DialogSummary {
                            peer_id: chat_id,
                            peer_kind: if chat_id <= -1_000_000_000_000 {
                                PeerKindTag::Channel
                            } else {
                                PeerKindTag::Group
                            },
                            title,
                            last_message_date: jiff::Timestamp::now().as_second(),
                            ..Default::default()
                        });
                        sort_dialogs(&mut self.dialogs);
                    }
                    self.open_chat(chat_id, None);
                }
                BackendEvent::FilePickedForSend {
                    chat_id,
                    topic_id,
                    path,
                } => {
                    let caption = std::mem::take(&mut self.composer_text);
                    let reply_to = self.replying_to.take().map(|m| m.id);
                    self.send_cmd(BackendCommand::SendAttachment {
                        chat_id,
                        topic_id,
                        path,
                        caption,
                        reply_to,
                        silent: false,
                        schedule_date: None,
                    });
                }
                BackendEvent::FilePickedForSave {
                    chat_id,
                    msg_id,
                    dest_path,
                } => {
                    self.send_cmd(BackendCommand::DownloadMedia {
                        chat_id,
                        msg_id,
                        save_to: Some(dest_path),
                    });
                }
                BackendEvent::CallStateChanged {
                    peer_title,
                    phase,
                    detail,
                    ..
                } => {
                    let msg = detail.unwrap_or_else(|| format!("{peer_title}: {phase}"));
                    self.show_toast(msg, phase == "Failed");
                }
                BackendEvent::StickerAnimReady { doc_id, path, .. } => {
                    for msgs in self.messages.values_mut() {
                        for m in msgs.iter_mut() {
                            if let MediaKind::Sticker {
                                doc_id: d,
                                anim_path,
                                ..
                            } = &mut m.media
                                && *d == doc_id
                            {
                                *anim_path = Some(path.clone());
                            }
                        }
                    }
                    for st in self
                        .favorite_stickers
                        .iter_mut()
                        .chain(self.recent_stickers.iter_mut())
                        .chain(self.sticker_packs.iter_mut().flat_map(|p| p.stickers.iter_mut()))
                    {
                        if st.doc_id == doc_id {
                            st.anim_path = Some(path.clone());
                        }
                    }
                }
                BackendEvent::CustomEmojisLoaded { items } => {
                    for item in items {
                        self.custom_emojis.insert(item.doc_id, item);
                    }
                }
                BackendEvent::ScheduledMessagesLoaded { chat_id, messages } => {
                    self.scheduled_messages.insert(chat_id, messages);
                }
                BackendEvent::StoriesLoaded(stories) => {
                    self.stories = stories;
                }
                BackendEvent::StoryMediaReady {
                    peer_id,
                    story_id,
                    path,
                    ..
                } => {
                    for group in &mut self.stories {
                        if group.peer_id == peer_id {
                            for item in &mut group.stories {
                                if item.id == story_id {
                                    item.media_path = Some(path.clone());
                                }
                            }
                        }
                    }
                }
                BackendEvent::AccountsUpdated {
                    accounts,
                    active_slot_id,
                } => {
                    self.accounts = accounts;
                    self.active_slot_id = active_slot_id;
                }
                BackendEvent::SecretChatsLoaded {
                    chats,
                    messages_by_chat,
                } => {
                    self.secret_chats = chats;
                    self.secret_messages = messages_by_chat;
                }
                BackendEvent::SecretChatUpdated(summary) => {
                    if let Some(existing) =
                        self.secret_chats.iter_mut().find(|c| c.id == summary.id)
                    {
                        *existing = summary;
                    } else {
                        self.secret_chats.insert(0, summary);
                    }
                }
                BackendEvent::SecretMessageReceived(msg) => {
                    self.secret_messages
                        .entry(msg.secret_chat_id)
                        .or_default()
                        .push(msg);
                }
                BackendEvent::WebAppOpened { url, bot_title, .. } => {
                    crate::platform::open_detached(&url);
                    self.show_toast(format!("Opened Mini App: {bot_title}"), false);
                }
                BackendEvent::CloudThemesLoaded { themes, wallpapers } => {
                    self.cloud_themes = themes;
                    self.cloud_wallpapers = wallpapers;
                }
            }
        }
    }

    fn handle_shortcuts(&mut self, ctx: &egui::Context) {
        let mut zoom_delta: Option<f32> = None;
        let mut reset_zoom = false;

        ctx.input_mut(|i| {
            // Cross-platform Cmd (macOS) / Ctrl (Linux & Windows) via Modifiers::COMMAND
            if i.consume_key(egui::Modifiers::COMMAND, egui::Key::Plus)
                || i.consume_key(egui::Modifiers::COMMAND, egui::Key::Equals)
            {
                zoom_delta = Some(0.05);
            }
            if i.consume_key(egui::Modifiers::COMMAND, egui::Key::Minus) {
                zoom_delta = Some(-0.05);
            }
            if i.consume_key(egui::Modifiers::COMMAND, egui::Key::Num0) {
                reset_zoom = true;
            }
            if i.consume_key(egui::Modifiers::COMMAND, egui::Key::K)
                || i.consume_key(egui::Modifiers::COMMAND, egui::Key::F)
            {
                self.focus_search = true;
            }
            if i.consume_key(egui::Modifiers::COMMAND, egui::Key::Comma)
                && matches!(self.auth_state, AuthState::Authorized(_))
            {
                self.show_settings = !self.show_settings;
            }
            if i.consume_key(egui::Modifiers::NONE, egui::Key::Escape) {
                if self.confirm_delete_msg.is_some() {
                    self.confirm_delete_msg = None;
                } else if self.lightbox.is_some() {
                    self.lightbox = None;
                } else if self.forwarding_msg.is_some() {
                    self.forwarding_msg = None;
                } else if self.picker_open {
                    self.picker_open = false;
                } else if self.show_settings {
                    self.show_settings = false;
                } else if self.drawer_modal.is_some() {
                    self.drawer_modal = None;
                } else if self.show_drawer {
                    self.show_drawer = false;
                } else if self.in_chat_search_open {
                    self.in_chat_search_open = false;
                    self.in_chat_search_query.clear();
                } else if self.editing_msg.is_some() {
                    self.editing_msg = None;
                    self.composer_text.clear();
                } else if self.replying_to.is_some() {
                    self.replying_to = None;
                } else if self.show_info_panel {
                    self.show_info_panel = false;
                } else if self.active_topic_id.is_some() {
                    self.active_topic_id = None;
                } else if self.active_chat_id.is_some() {
                    self.active_chat_id = None;
                    self.send_cmd(BackendCommand::ClearActiveChat);
                } else if self.active_forum_chat.is_some() {
                    self.active_forum_chat = None;
                } else if !self.search_query.is_empty() {
                    self.search_query.clear();
                }
            }
        });

        if let Some(delta) = zoom_delta {
            self.settings.zoom = (self.settings.zoom + delta).clamp(0.8, 1.5);
            ctx.set_zoom_factor(self.effective_zoom());
            self.persist_settings();
        } else if reset_zoom {
            self.settings.zoom = 1.0;
            ctx.set_zoom_factor(self.effective_zoom());
            self.persist_settings();
        }
    }

    fn show_toast_overlay(&mut self, ctx: &egui::Context) {
        let Some(ref toast) = self.toast else {
            return;
        };
        let elapsed = toast.created_at.elapsed();
        if elapsed >= Duration::from_secs(4) {
            self.toast = None;
            return;
        }
        // Schedule one-shot repaint solely to dismiss the toast cleanly after it expires.
        ctx.request_repaint_after(Duration::from_secs(4).saturating_sub(elapsed));

        let palette = &self.palette;
        let screen = ctx.content_rect();
        let bg = if toast.is_error {
            palette.danger
        } else {
            palette.panel
        };
        let fg = if toast.is_error {
            Color32::WHITE
        } else {
            palette.text
        };

        egui::Area::new(egui::Id::new("telefast_toast"))
            .order(Order::Tooltip)
            .anchor(egui::Align2::CENTER_TOP, egui::vec2(0.0, 16.0))
            .show(ctx, |ui| {
                let _ = screen;
                Frame::NONE
                    .fill(bg)
                    .stroke(Stroke::new(1.0, palette.outline))
                    .corner_radius(CornerRadius::same(12))
                    .inner_margin(Margin::symmetric(16, 10))
                    .show(ui, |ui| {
                        ui.horizontal(|ui| {
                            let icon = if toast.is_error {
                                Icon::CircleAlert
                            } else {
                                Icon::CircleCheck
                            };
                            ui.add(icon.image(if toast.is_error { Color32::WHITE } else { palette.accent }, 16.0));
                            ui.label(
                                RichText::new(&toast.message)
                                    .font(font_medium(12.5))
                                    .color(fg),
                            );
                        });
                    });
            });
    }

    /// Populate representative sample data when invoked with `--demo-screen` for visual verification.
    fn populate_demo_screen(&mut self, screen: DemoScreen) {
        self.dialogs_loading = false;
        let now = jiff::Timestamp::now().as_second();

        if screen == DemoScreen::Login {
            self.auth_state = AuthState::QrReady {
                url: "tg://login?token=VGVsZUZhc3QtRGVtby1RUl9Ub2tlbl8yMDI2".to_owned(),
                expires_at: now + 30,
            };
            return;
        }

        let acct = AccountInfo {
            id: 1001,
            first_name: "Eliezer".into(),
            last_name: "🚀".into(),
            username: Some("elyefris".into()),
            phone: Some("+51 987 654 321".into()),
            avatar_path: None,
        };
        self.account = Some(acct.clone());
        self.auth_state = AuthState::Authorized(acct);

        self.folders = vec![
            ChatFolder {
                id: 2,
                title: "Work".into(),
                emoticon: Some("💼".into()),
                groups: true,
                ..Default::default()
            },
            ChatFolder {
                id: 3,
                title: "Rust".into(),
                emoticon: Some("🦀".into()),
                groups: true,
                broadcasts: true,
                ..Default::default()
            },
        ];

        self.dialogs = vec![
            DialogSummary {
                peer_id: 2001,
                peer_kind: PeerKindTag::User,
                title: "Antonella ✨".into(),
                username: Some("antonella".into()),
                last_message_text: "Nos vemos a las 7 en Yanahuara ☕🔥".into(),
                last_message_date: now - 120,
                unread_count: 2,
                pinned: true,
                online: true,
                is_contact: true,
                ..Default::default()
            },
            DialogSummary {
                peer_id: -1001234567890,
                peer_kind: PeerKindTag::Group,
                title: "Rust Systems Lab 🦀".into(),
                username: Some("rustlab".into()),
                last_message_text: "Zero clippy warnings on edition 2024!".into(),
                last_message_date: now - 540,
                unread_count: 14,
                pinned: true,
                is_forum: true,
                members_count: Some(412),
                ..Default::default()
            },
            DialogSummary {
                peer_id: -1009876543210,
                peer_kind: PeerKindTag::Channel,
                title: "Telegram Engineering".into(),
                username: Some("tgdev".into()),
                last_message_text: "MTProto layer update is live".into(),
                last_message_date: now - 3600,
                unread_count: 3,
                muted: true,
                is_verified: true,
                members_count: Some(128400),
                ..Default::default()
            },
            DialogSummary {
                peer_id: 2002,
                peer_kind: PeerKindTag::User,
                title: "Diego".into(),
                username: Some("diego_dev".into()),
                last_message_text: "Te pasé el archivo del build".into(),
                last_message_date: now - 86400,
                is_contact: true,
                ..Default::default()
            },
        ];

        self.active_chat_id = Some(2001);
        let pinned_msg = ChatMessage {
            id: 101,
            chat_id: 2001,
            sender_id: Some(2001),
            sender_name: "Antonella ✨".into(),
            outgoing: false,
            text: "Reunión de lanzamiento TeleFast — Viernes 19:00 🚀".into(),
            date: now - 7200,
            pinned: true,
            ..Default::default()
        };
        self.pinned_messages.insert(2001, pinned_msg.clone());

        self.messages.insert(
            (2001, None),
            vec![
                pinned_msg,
                ChatMessage {
                    id: 102,
                    chat_id: 2001,
                    sender_id: Some(1001),
                    sender_name: "Eliezer 🚀".into(),
                    outgoing: true,
                    text: "Acabo de compilar TeleFast en Rust edition 2024 con 0% CPU en reposo y cambio de chat <1ms ⚡".into(),
                    date: now - 420,
                    reactions: vec![
                        ReactionItem { emoji: "🔥".into(), count: 2, chosen: true },
                        ReactionItem { emoji: "❤️".into(), count: 1, chosen: false },
                    ],
                    ..Default::default()
                },
                ChatMessage {
                    id: 103,
                    chat_id: 2001,
                    sender_id: Some(2001),
                    sender_name: "Antonella ✨".into(),
                    outgoing: false,
                    text: "Qué increíble se ve el estilo ZapFast con burbujas con cola y emojis a color!".into(),
                    date: now - 260,
                    reply_to_id: Some(102),
                    reply_preview: Some("Eliezer 🚀: Acabo de compilar TeleFast en Rust edition 2024…".into()),
                    ..Default::default()
                },
                ChatMessage {
                    id: 104,
                    chat_id: 2001,
                    sender_id: Some(2001),
                    sender_name: "Antonella ✨".into(),
                    outgoing: false,
                    text: "Nos vemos a las 7 en Yanahuara ☕🔥".into(),
                    date: now - 120,
                    ..Default::default()
                },
                ChatMessage {
                    id: 105,
                    chat_id: 2001,
                    sender_id: Some(1001),
                    sender_name: "Eliezer 🚀".into(),
                    outgoing: true,
                    text: "🚀🔥".into(),
                    date: now - 60,
                    ..Default::default()
                },
            ],
        );

        if screen == DemoScreen::Settings {
            self.show_settings = true;
        }
    }
}

impl eframe::App for TeleFastApp {
    fn ui(&mut self, ui: &mut egui::Ui, _frame: &mut eframe::Frame) {
        let ctx = ui.ctx().clone();
        self.image_cache.begin_frame();

        // Poll desktop theme watcher / Omarchy catalog and OS dark-mode changes.
        if self.theme_catalog.needs_reload() {
            let ctx_waker = ctx.clone();
            let waker = Waker::new(move || ctx_waker.request_repaint());
            self.theme_catalog.start(
                self.paths.themes_dir.clone(),
                std::iter::empty::<String>(),
                &waker,
            );
        }
        let catalog_changed = self.theme_catalog.poll();
        let system_dark = ctx.theme() == egui::Theme::Dark;
        if catalog_changed
            || (self.settings.custom_theme.is_none()
                && self.settings.theme_mode == ThemeMode::FollowSystem
                && system_dark != self.last_system_dark)
        {
            self.apply_theme(&ctx);
        }

        // Drain events from Tokio backend (reactive wake — zero polling).
        self.drain_events(&ctx);

        // Cross-platform keyboard shortcuts (Cmd on macOS, Ctrl on Linux/Windows).
        self.handle_shortcuts(&ctx);

        match self.auth_state {
            AuthState::Authorized(_) => {
                // Keep exact panel order: Rail (left) -> Chats (left) -> Conversation (CentralPanel last!)
                rail::show_rail(self, ui);
                chats::show_chats_panel(self, ui);
                conversation::show_conversation_area(self, ui);
                rail::show_drawer_and_modals(self, ui);
                settings::show_settings_modal(self, ui);
            }
            _ => {
                egui::CentralPanel::default()
                    .frame(Frame::NONE.fill(self.palette.chat_bg))
                    .show(ui, |ui| {
                        login::show_login_screen(self, ui);
                    });
            }
        }

        self.show_toast_overlay(&ctx);
        self.image_cache.end_frame(&ctx);
    }

    fn on_exit(&mut self) {
        self.persist_settings();
        self.send_cmd(BackendCommand::Shutdown);
    }
}

/// Helper to keep unused Pos2 import warnings away if optimized away.
#[allow(dead_code)]
const _ORIGIN_CHECK: Pos2 = Pos2::ZERO;
