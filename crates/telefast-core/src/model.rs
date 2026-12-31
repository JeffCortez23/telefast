use std::path::PathBuf;
use std::sync::mpsc::Sender;
use std::sync::{Arc, OnceLock};

use serde::{Deserialize, Serialize};

/// Wake-on-event sender from the Tokio backend to any UI frontend (Desktop `egui` or Mobile Flutter).
///
/// Storing a UI-agnostic wake callback lets the backend notify the frontend
/// immediately whenever an event arrives, achieving reactive updates with 0%
/// idle CPU and zero polling timers, while keeping `telefast-core` free of GUI dependencies.
#[derive(Clone)]
pub struct EventSender {
    tx: Sender<BackendEvent>,
    waker: Arc<OnceLock<Arc<dyn Fn() + Send + Sync>>>,
}

impl EventSender {
    #[must_use]
    pub fn new(tx: Sender<BackendEvent>) -> Self {
        Self {
            tx,
            waker: Arc::new(OnceLock::new()),
        }
    }

    /// Bind a UI wake callback (for example, `move || egui_ctx.request_repaint()`).
    pub fn bind_waker(&self, waker: impl Fn() + Send + Sync + 'static) {
        let _ = self.waker.set(Arc::new(waker));
    }

    pub fn send(&self, event: BackendEvent) {
        if self.tx.send(event).is_ok()
            && let Some(wake) = self.waker.get()
        {
            wake();
        }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum ThemeMode {
    #[default]
    FollowSystem,
    ZapFastDark,
    TelegramNight,
    Light,
}

impl ThemeMode {
    pub const ALL: [Self; 4] = [
        Self::FollowSystem,
        Self::ZapFastDark,
        Self::TelegramNight,
        Self::Light,
    ];

    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::FollowSystem => "Follow system",
            Self::ZapFastDark => "ZapFast Dark",
            Self::TelegramNight => "Telegram Night",
            Self::Light => "Light",
        }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum FontChoice {
    #[default]
    Inter,
    System,
}

impl FontChoice {
    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Inter => "Inter",
            Self::System => "System",
        }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum EmojiSet {
    #[default]
    System,
    Apple,
    Android,
    Twemoji,
    JoyPixels,
    Facebook,
}

impl EmojiSet {
    pub const ALL: [Self; 6] = [
        Self::System,
        Self::Apple,
        Self::Android,
        Self::Twemoji,
        Self::JoyPixels,
        Self::Facebook,
    ];

    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::System => "System Default",
            Self::Apple => "Mac (Apple)",
            Self::Android => "Android (Noto)",
            Self::Twemoji => "Twemoji",
            Self::JoyPixels => "JoyPixels",
            Self::Facebook => "Facebook",
        }
    }

    #[must_use]
    pub const fn slug(self) -> &'static str {
        match self {
            Self::System => "system",
            Self::Apple => "apple",
            Self::Android => "google",
            Self::Twemoji => "twitter",
            Self::JoyPixels => "joypixels",
            Self::Facebook => "facebook",
        }
    }

    #[must_use]
    pub const fn download_size_hint(self) -> &'static str {
        match self {
            Self::System => "Built-in OS color font",
            Self::Apple => "Download 4.3 MB",
            Self::Android => "Download 3.3 MB",
            Self::Twemoji => "Download 2.8 MB",
            Self::JoyPixels => "Instant on-demand PNGs",
            Self::Facebook => "Download 4.5 MB",
        }
    }

    #[must_use]
    pub const fn is_sprite_sheet(self) -> bool {
        matches!(
            self,
            Self::Apple | Self::Android | Self::Twemoji | Self::Facebook
        )
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum AccentOverride {
    #[default]
    ThemeDefault,
    TelegramBlue,
    Amber,
    Emerald,
    Violet,
    Rose,
    Cyan,
}

impl AccentOverride {
    pub const ALL: [Self; 7] = [
        Self::ThemeDefault,
        Self::TelegramBlue,
        Self::Amber,
        Self::Emerald,
        Self::Violet,
        Self::Rose,
        Self::Cyan,
    ];

    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::ThemeDefault => "Default",
            Self::TelegramBlue => "Blue",
            Self::Amber => "Amber",
            Self::Emerald => "Emerald",
            Self::Violet => "Violet",
            Self::Rose => "Rose",
            Self::Cyan => "Cyan",
        }
    }

    #[must_use]
    pub const fn rgb(self) -> Option<(u8, u8, u8)> {
        match self {
            Self::ThemeDefault => None,
            Self::TelegramBlue => Some((51, 144, 236)),
            Self::Amber => Some((245, 158, 11)),
            Self::Emerald => Some((16, 185, 129)),
            Self::Violet => Some((139, 92, 246)),
            Self::Rose => Some((244, 63, 94)),
            Self::Cyan => Some((6, 182, 212)),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ActiveSessionInfo {
    pub hash: i64,
    pub device_model: String,
    pub platform: String,
    pub system_version: String,
    pub app_name: String,
    pub app_version: String,
    pub country: String,
    pub ip: String,
    pub date_active: i64,
    pub current: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ContactItem {
    pub peer_id: i64,
    pub title: String,
    pub username: Option<String>,
    pub phone: Option<String>,
    pub online: bool,
    pub avatar_path: Option<PathBuf>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CallRecord {
    pub msg_id: i32,
    pub peer_id: i64,
    pub peer_title: String,
    pub outgoing: bool,
    pub video: bool,
    pub missed: bool,
    pub duration_secs: Option<i32>,
    pub date: i64,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct UserSettings {
    pub theme_mode: ThemeMode,
    pub custom_theme: Option<String>,
    pub accent_override: AccentOverride,
    pub font_choice: FontChoice,
    pub message_font_size: f32,
    pub bubble_corner_radius: f32,
    pub use_24h_time: bool,
    pub zoom: f32,
    pub compact_chat_list: bool,
    pub show_unread_badges: bool,
    pub show_archived_in_rail: bool,
    pub enter_sends: bool,
    pub double_click_to_reply: bool,
    pub confirm_delete_message: bool,
    pub show_link_previews: bool,
    pub send_typing_status: bool,
    pub auto_download_media: bool,
    pub auto_download_limit: usize,
    pub auto_mark_read: bool,
    pub show_wallpaper: bool,
    pub emoji_set: EmojiSet,
    pub large_emoji: bool,
    pub replace_emoji_automatically: bool,
    pub suggest_emoji_by_keyword: bool,
    pub quick_reaction: String,
}

impl Default for UserSettings {
    fn default() -> Self {
        Self {
            theme_mode: ThemeMode::FollowSystem,
            custom_theme: None,
            accent_override: AccentOverride::ThemeDefault,
            font_choice: FontChoice::Inter,
            message_font_size: 13.8,
            bubble_corner_radius: 14.0,
            use_24h_time: true,
            zoom: 1.0,
            compact_chat_list: false,
            show_unread_badges: true,
            show_archived_in_rail: true,
            enter_sends: true,
            double_click_to_reply: true,
            confirm_delete_message: false,
            show_link_previews: true,
            send_typing_status: true,
            auto_download_media: true,
            auto_download_limit: 28,
            auto_mark_read: true,
            show_wallpaper: true,
            emoji_set: EmojiSet::System,
            large_emoji: true,
            replace_emoji_automatically: true,
            suggest_emoji_by_keyword: true,
            quick_reaction: "❤️".to_owned(),
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct AccountInfo {
    pub id: i64,
    pub first_name: String,
    pub last_name: String,
    pub username: Option<String>,
    pub phone: Option<String>,
    pub avatar_path: Option<PathBuf>,
}

impl AccountInfo {
    #[must_use]
    pub fn display_name(&self) -> String {
        let full = format!("{} {}", self.first_name.trim(), self.last_name.trim())
            .trim()
            .to_owned();
        if full.is_empty() {
            self.username
                .as_deref()
                .map(|u| format!("@{u}"))
                .unwrap_or_else(|| "Telegram User".to_owned())
        } else {
            full
        }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum PeerKindTag {
    #[default]
    User,
    Group,
    Channel,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct DialogSummary {
    pub peer_id: i64,
    pub access_hash: i64,
    pub peer_kind: PeerKindTag,
    pub title: String,
    pub username: Option<String>,
    pub last_message_text: String,
    pub last_message_id: i32,
    pub last_message_date: i64,
    pub unread_count: i32,
    pub pinned: bool,
    pub archived: bool,
    pub muted: bool,
    pub is_forum: bool,
    pub is_contact: bool,
    pub is_bot: bool,
    pub is_verified: bool,
    pub online: bool,
    pub members_count: Option<i32>,
    pub avatar_path: Option<PathBuf>,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct ChatFolder {
    pub id: i32,
    pub title: String,
    pub emoticon: Option<String>,
    pub contacts: bool,
    pub non_contacts: bool,
    pub groups: bool,
    pub broadcasts: bool,
    pub bots: bool,
    pub exclude_muted: bool,
    pub exclude_read: bool,
    pub exclude_archived: bool,
    pub pinned_peers: Vec<i64>,
    pub include_peers: Vec<i64>,
    pub exclude_peers: Vec<i64>,
}

impl ChatFolder {
    /// Returns `true` if `dialog` belongs to this Telegram folder filter.
    #[must_use]
    pub fn matches(&self, dialog: &DialogSummary) -> bool {
        if self.exclude_peers.contains(&dialog.peer_id) {
            return false;
        }
        if self.pinned_peers.contains(&dialog.peer_id)
            || self.include_peers.contains(&dialog.peer_id)
        {
            return true;
        }
        if self.exclude_archived && dialog.archived {
            return false;
        }
        if self.exclude_muted && dialog.muted {
            return false;
        }
        if self.exclude_read && dialog.unread_count == 0 {
            return false;
        }
        match dialog.peer_kind {
            PeerKindTag::User => {
                if dialog.is_bot {
                    self.bots
                } else if dialog.is_contact {
                    self.contacts
                } else {
                    self.non_contacts
                }
            }
            PeerKindTag::Group => self.groups,
            PeerKindTag::Channel => self.broadcasts,
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct ForumTopic {
    pub id: i32,
    pub title: String,
    pub icon_color: i32,
    pub top_message: i32,
    pub unread_count: i32,
    pub pinned: bool,
    pub closed: bool,
    pub last_message_text: String,
    pub last_message_date: i64,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReactionItem {
    pub emoji: String,
    pub count: i32,
    pub chosen: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct TextEntity {
    pub kind: String,
    pub offset: usize,
    pub length: usize,
    #[serde(default)]
    pub url: Option<String>,
    #[serde(default)]
    pub custom_emoji_id: Option<i64>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct InlineButton {
    pub text: String,
    #[serde(default)]
    pub url: Option<String>,
    #[serde(default)]
    pub callback_data_b64: Option<String>,
    #[serde(default)]
    pub is_web_app: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct PollOption {
    pub text: String,
    pub option_b64: String,
    pub voters: i32,
    pub chosen: bool,
    pub correct: bool,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct PeerFullInfo {
    pub peer_id: i64,
    #[serde(default)]
    pub bio: Option<String>,
    #[serde(default)]
    pub members_count: Option<i32>,
    #[serde(default)]
    pub online_count: Option<i32>,
    #[serde(default)]
    pub common_chats_count: Option<i32>,
    #[serde(default)]
    pub can_pin: bool,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum MediaKind {
    #[default]
    None,
    Photo {
        width: u32,
        height: u32,
        local_path: Option<PathBuf>,
    },
    Sticker {
        doc_id: i64,
        emoji: String,
        width: u32,
        height: u32,
        is_animated: bool,
        is_video: bool,
        local_path: Option<PathBuf>,
        #[serde(default)]
        anim_path: Option<PathBuf>,
    },
    Video {
        file_name: String,
        duration_secs: u32,
        width: u32,
        height: u32,
        size_bytes: u64,
        local_path: Option<PathBuf>,
        #[serde(default)]
        thumb_path: Option<PathBuf>,
        #[serde(default)]
        round_message: bool,
    },
    Audio {
        file_name: String,
        title: Option<String>,
        performer: Option<String>,
        duration_secs: u32,
        size_bytes: u64,
        local_path: Option<PathBuf>,
        #[serde(default)]
        is_voice: bool,
    },
    Document {
        file_name: String,
        mime_type: String,
        size_bytes: u64,
        local_path: Option<PathBuf>,
        #[serde(default)]
        thumb_path: Option<PathBuf>,
    },
    WebPage {
        title: String,
        site_name: String,
        url: String,
    },
    Poll {
        question: String,
        options: Vec<PollOption>,
        total_voters: i32,
        closed: bool,
        quiz: bool,
        multiple_choice: bool,
        #[serde(default)]
        solution: Option<String>,
    },
    Contact {
        phone: String,
        first_name: String,
        last_name: String,
        user_id: i64,
    },
    Geo {
        lat_e6: i64,
        lon_e6: i64,
        #[serde(default)]
        title: Option<String>,
        #[serde(default)]
        address: Option<String>,
    },
    Dice {
        emoticon: String,
        value: i32,
    },
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct ChatMessage {
    pub id: i32,
    pub chat_id: i64,
    pub topic_id: Option<i32>,
    pub sender_id: Option<i64>,
    pub sender_name: String,
    pub outgoing: bool,
    #[serde(default)]
    pub is_service: bool,
    pub text: String,
    pub date: i64,
    pub edited: bool,
    pub pinned: bool,
    pub reply_to_id: Option<i32>,
    pub reply_preview: Option<String>,
    pub forwarded_from: Option<String>,
    pub media: MediaKind,
    pub reactions: Vec<ReactionItem>,
    pub views: Option<i32>,
    #[serde(default)]
    pub entities: Vec<TextEntity>,
    #[serde(default)]
    pub inline_keyboard: Vec<Vec<InlineButton>>,
    #[serde(default)]
    pub grouped_id: Option<i64>,
    #[serde(default)]
    pub scheduled: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct StickerItem {
    pub doc_id: i64,
    pub access_hash: i64,
    pub file_reference: Vec<u8>,
    pub emoji: String,
    pub is_animated: bool,
    pub is_video: bool,
    pub local_path: Option<PathBuf>,
    #[serde(default)]
    pub anim_path: Option<PathBuf>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CustomEmojiAsset {
    pub doc_id: i64,
    pub png_path: Option<PathBuf>,
    pub anim_path: Option<PathBuf>,
    pub is_animated: bool,
    pub is_video: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct StoryItem {
    pub id: i32,
    pub peer_id: i64,
    pub date: i64,
    pub expire_date: i64,
    pub caption: String,
    pub is_video: bool,
    pub duration_secs: u32,
    pub media_path: Option<PathBuf>,
    pub thumb_path: Option<PathBuf>,
    pub seen: bool,
    pub views_count: i32,
    pub reactions_count: i32,
    pub my_reaction: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct PeerStoriesSummary {
    pub peer_id: i64,
    pub title: String,
    pub avatar_path: Option<PathBuf>,
    pub max_read_id: i32,
    pub has_unread: bool,
    pub stories: Vec<StoryItem>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct AccountSlot {
    pub slot_id: u32,
    pub user_id: i64,
    pub name: String,
    pub username: Option<String>,
    pub phone: Option<String>,
    pub avatar_path: Option<PathBuf>,
    pub active: bool,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct FolderEditRequest {
    #[serde(default)]
    pub id: Option<i32>,
    pub title: String,
    #[serde(default)]
    pub emoticon: Option<String>,
    #[serde(default)]
    pub contacts: bool,
    #[serde(default)]
    pub non_contacts: bool,
    #[serde(default)]
    pub groups: bool,
    #[serde(default)]
    pub broadcasts: bool,
    #[serde(default)]
    pub bots: bool,
    #[serde(default)]
    pub exclude_muted: bool,
    #[serde(default)]
    pub exclude_read: bool,
    #[serde(default)]
    pub exclude_archived: bool,
    #[serde(default)]
    pub include_peer_ids: Vec<i64>,
    #[serde(default)]
    pub exclude_peer_ids: Vec<i64>,
    #[serde(default)]
    pub pinned_peer_ids: Vec<i64>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct SecretChatSummary {
    pub id: i32,
    pub access_hash: i64,
    pub peer_id: i64,
    pub peer_title: String,
    pub avatar_path: Option<PathBuf>,
    pub state: String,
    pub is_creator: bool,
    pub key_fingerprint: i64,
    pub key_visual_hex: String,
    pub key_emojis: Vec<String>,
    pub ttl_secs: i32,
    pub last_message_text: String,
    pub last_message_date: i64,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct SecretMessage {
    pub id: i64,
    pub secret_chat_id: i32,
    pub outgoing: bool,
    pub text: String,
    pub date: i64,
    pub ttl_secs: i32,
    pub is_service: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CallEndpoint {
    pub id: i64,
    pub ip: String,
    pub port: i32,
    pub is_webrtc: bool,
    pub turn: bool,
    pub stun: bool,
    pub username: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CloudThemeItem {
    pub id: i64,
    pub slug: String,
    pub title: String,
    pub emoticon: Option<String>,
    pub is_dark: bool,
    pub accent_argb: u32,
    pub outbox_accent_argb: Option<u32>,
    pub message_colors: Vec<u32>,
    pub wallpaper_colors: Vec<u32>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CloudWallpaperItem {
    pub id: i64,
    pub slug: String,
    pub is_dark: bool,
    pub colors: Vec<u32>,
    pub emoticon: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct StickerPack {
    pub id: i64,
    pub title: String,
    pub short_name: String,
    pub stickers: Vec<StickerItem>,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "type", content = "data")]
pub enum AuthState {
    #[default]
    Connecting,
    QrReady {
        url: String,
        expires_at: i64,
    },
    QrMigrating,
    PhoneInput,
    CodeInput {
        phone: String,
    },
    PasswordInput {
        hint: Option<String>,
    },
    Authorized(AccountInfo),
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct WarmBootData {
    pub account: Option<AccountInfo>,
    pub dialogs: Vec<DialogSummary>,
    pub folders: Vec<ChatFolder>,
    pub settings: UserSettings,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SharedLink {
    pub msg_id: i32,
    pub url: String,
    pub snippet: String,
    pub date: i64,
}

/// Commands dispatched from any UI frontend (Desktop or Mobile) to the background Tokio worker.
#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(tag = "type", content = "data")]
pub enum BackendCommand {
    RefreshQr,
    SwitchToPhoneLogin,
    SwitchToQrLogin,
    RequestPhoneCode {
        phone: String,
    },
    SubmitPhoneCode {
        code: String,
    },
    Submit2FaPassword {
        password: String,
    },
    SelectChat {
        chat_id: i64,
        topic_id: Option<i32>,
        auto_download: bool,
    },
    LoadMoreMessages {
        chat_id: i64,
        topic_id: Option<i32>,
        offset_id: i32,
        auto_download: bool,
    },
    LoadAroundMessage {
        chat_id: i64,
        topic_id: Option<i32>,
        message_id: i32,
        auto_download: bool,
    },
    LoadPinnedMessages {
        chat_id: i64,
    },
    GlobalSearch {
        query: String,
        filter: String,
    },
    LoadForumTopics {
        chat_id: i64,
    },
    SendText {
        chat_id: i64,
        topic_id: Option<i32>,
        text: String,
        reply_to: Option<i32>,
        #[serde(default)]
        silent: bool,
        #[serde(default)]
        schedule_date: Option<i32>,
    },
    SendAttachment {
        chat_id: i64,
        topic_id: Option<i32>,
        path: PathBuf,
        caption: String,
        reply_to: Option<i32>,
        #[serde(default)]
        silent: bool,
        #[serde(default)]
        schedule_date: Option<i32>,
    },
    SendVoiceNote {
        chat_id: i64,
        topic_id: Option<i32>,
        path: PathBuf,
        duration_secs: u32,
        reply_to: Option<i32>,
    },
    SendVideoNote {
        chat_id: i64,
        topic_id: Option<i32>,
        path: PathBuf,
        duration_secs: u32,
        width: u32,
        height: u32,
        round_message: bool,
        caption: String,
        reply_to: Option<i32>,
    },
    StartCall {
        peer_id: i64,
        video: bool,
    },
    AcceptCall {
        call_id: i64,
        access_hash: i64,
        video: bool,
    },
    DiscardCall {
        call_id: i64,
        access_hash: i64,
        duration_secs: i32,
        video: bool,
    },
    RateCall {
        call_id: i64,
        access_hash: i64,
        rating: i32,
        comment: String,
    },
    LoadSecretChats,
    StartSecretChat {
        peer_id: i64,
    },
    AcceptSecretChat {
        secret_chat_id: i32,
    },
    DiscardSecretChat {
        secret_chat_id: i32,
    },
    SendSecretMessage {
        secret_chat_id: i32,
        text: String,
    },
    SetSecretChatTtl {
        secret_chat_id: i32,
        ttl_secs: i32,
    },
    OpenBotWebApp {
        bot_peer_id: i64,
        #[serde(default)]
        chat_peer_id: Option<i64>,
        #[serde(default)]
        url: Option<String>,
        #[serde(default)]
        start_param: Option<String>,
        #[serde(default)]
        is_dark: bool,
        #[serde(default)]
        bg_hex: String,
        #[serde(default)]
        text_hex: String,
        #[serde(default)]
        accent_hex: String,
    },
    LoadCloudThemes,
    SetChatTheme {
        chat_id: i64,
        emoticon: Option<String>,
    },
    SendSticker {
        chat_id: i64,
        topic_id: Option<i32>,
        sticker: StickerItem,
        reply_to: Option<i32>,
        #[serde(default)]
        silent: bool,
        #[serde(default)]
        schedule_date: Option<i32>,
    },
    LoadScheduledMessages {
        chat_id: i64,
    },
    DeleteScheduledMessages {
        chat_id: i64,
        msg_ids: Vec<i32>,
    },
    SendScheduledNow {
        chat_id: i64,
        msg_ids: Vec<i32>,
    },
    LoadCustomEmojis {
        document_ids: Vec<i64>,
    },
    LoadAllStories,
    ReadStories {
        peer_id: i64,
        max_id: i32,
    },
    DownloadStoryMedia {
        peer_id: i64,
        story_id: i32,
    },
    ReactStory {
        peer_id: i64,
        story_id: i32,
        emoji: Option<String>,
    },
    SaveFolder(FolderEditRequest),
    LoadAccounts,
    SwitchAccount {
        slot_id: u32,
    },
    AddAccount,
    RemoveAccount {
        slot_id: u32,
    },
    EditMessage {
        chat_id: i64,
        msg_id: i32,
        new_text: String,
    },
    DeleteMessage {
        chat_id: i64,
        msg_id: i32,
    },
    ForwardMessage {
        from_chat_id: i64,
        to_chat_id: i64,
        msg_id: i32,
    },
    PinMessage {
        chat_id: i64,
        msg_id: i32,
    },
    UnpinMessage {
        chat_id: i64,
        msg_id: i32,
    },
    SendReaction {
        chat_id: i64,
        msg_id: i32,
        emoji: Option<String>,
    },
    VotePoll {
        chat_id: i64,
        msg_id: i32,
        options_b64: Vec<String>,
    },
    PressInlineButton {
        chat_id: i64,
        msg_id: i32,
        data_b64: String,
    },
    SaveDraft {
        chat_id: i64,
        text: String,
        reply_to: Option<i32>,
    },
    LoadPeerFullInfo {
        chat_id: i64,
    },
    UpdateProfile {
        first_name: String,
        last_name: String,
        bio: String,
    },
    DeleteFolder {
        folder_id: i32,
    },
    MarkAsRead {
        chat_id: i64,
    },
    TogglePinDialog {
        chat_id: i64,
        pinned: bool,
    },
    ToggleArchiveDialog {
        chat_id: i64,
        archived: bool,
    },
    ToggleMuteDialog {
        chat_id: i64,
        muted: bool,
    },
    DownloadMedia {
        chat_id: i64,
        msg_id: i32,
        save_to: Option<PathBuf>,
    },
    FetchMediaThumb {
        chat_id: i64,
        msg_id: i32,
    },
    LoadPeerLinks {
        chat_id: i64,
    },
    ClearActiveChat,
    FetchAvatar {
        peer_id: i64,
    },
    DownloadEmojiSet {
        set: EmojiSet,
    },
    FetchEmojiPreviews,
    ClearEmojiSetsCache,
    LoadActiveSessions,
    TerminateSession {
        hash: i64,
    },
    SendTyping {
        chat_id: i64,
    },
    LoadContacts,
    LoadCallHistory,
    CreateGroup {
        title: String,
        user_ids: Vec<i64>,
    },
    CreateChannel {
        title: String,
        about: String,
    },
    SaveSettings(UserSettings),
    ClearMediaCache,
    SignOut,
    Shutdown,
}

/// Events emitted from the Tokio backend back to the UI thread.
#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(tag = "type", content = "data")]
pub enum BackendEvent {
    WarmBoot(WarmBootData),
    AuthStateChanged(AuthState),
    Toast {
        message: String,
        is_error: bool,
    },
    DialogsBatch {
        dialogs: Vec<DialogSummary>,
        complete: bool,
    },
    FoldersLoaded(Vec<ChatFolder>),
    ForumTopicsLoaded {
        chat_id: i64,
        topics: Vec<ForumTopic>,
    },
    MessagesLoaded {
        chat_id: i64,
        topic_id: Option<i32>,
        messages: Vec<ChatMessage>,
        prepend: bool,
        from_cache: bool,
        has_more: bool,
    },
    PinnedMessageLoaded {
        chat_id: i64,
        message: Option<ChatMessage>,
    },
    PinnedMessagesLoaded {
        chat_id: i64,
        messages: Vec<ChatMessage>,
    },
    JumpToMessageReady {
        chat_id: i64,
        topic_id: Option<i32>,
        message_id: i32,
    },
    GlobalSearchResults {
        query: String,
        filter: String,
        peers: Vec<DialogSummary>,
        messages: Vec<ChatMessage>,
    },
    PeerFullInfoLoaded(PeerFullInfo),
    BotCallbackResult {
        message: Option<String>,
        alert: bool,
        url: Option<String>,
    },
    NewMessage {
        chat_id: i64,
        message: ChatMessage,
    },
    MessageEdited {
        chat_id: i64,
        message: ChatMessage,
    },
    MessagesDeleted {
        chat_id: Option<i64>,
        message_ids: Vec<i32>,
    },
    DialogRead {
        chat_id: i64,
        unread_count: i32,
    },
    AvatarReady {
        peer_id: i64,
        path: PathBuf,
    },
    MediaDownloaded {
        chat_id: i64,
        msg_id: i32,
        path: PathBuf,
        width: Option<u32>,
        height: Option<u32>,
        explicit_save: bool,
    },
    MediaThumbReady {
        chat_id: i64,
        msg_id: i32,
        path: PathBuf,
        width: Option<u32>,
        height: Option<u32>,
    },
    StickersLoaded {
        favorites: Vec<StickerItem>,
        recent: Vec<StickerItem>,
        packs: Vec<StickerPack>,
    },
    StickerThumbReady {
        doc_id: i64,
        path: PathBuf,
    },
    StickerAnimReady {
        doc_id: i64,
        path: PathBuf,
        is_video: bool,
    },
    CustomEmojisLoaded {
        items: Vec<CustomEmojiAsset>,
    },
    ScheduledMessagesLoaded {
        chat_id: i64,
        messages: Vec<ChatMessage>,
    },
    StoriesLoaded(Vec<PeerStoriesSummary>),
    StoryMediaReady {
        peer_id: i64,
        story_id: i32,
        path: PathBuf,
        is_video: bool,
    },
    AccountsUpdated {
        accounts: Vec<AccountSlot>,
        active_slot_id: u32,
    },
    PeerLinksLoaded {
        chat_id: i64,
        links: Vec<SharedLink>,
    },
    CacheCleared {
        freed_bytes: u64,
    },
    EmojiSetDownloadProgress {
        set: EmojiSet,
        progress: f32,
    },
    EmojiSetReady {
        set: EmojiSet,
    },
    EmojiSetFailed {
        set: EmojiSet,
        error: String,
    },
    EmojiPreviewsReady,
    EmojiSetsCacheCleared {
        freed_bytes: u64,
    },
    ActiveSessionsLoaded(Vec<ActiveSessionInfo>),
    SessionTerminated {
        hash: i64,
    },
    ContactsLoaded(Vec<ContactItem>),
    CallHistoryLoaded(Vec<CallRecord>),
    CallStateChanged {
        call_id: i64,
        access_hash: i64,
        peer_id: i64,
        peer_title: String,
        video: bool,
        phase: String,
        detail: Option<String>,
        #[serde(default)]
        incoming: bool,
        #[serde(default)]
        emojis: Vec<String>,
        #[serde(default)]
        endpoints: Vec<CallEndpoint>,
    },
    SecretChatsLoaded {
        chats: Vec<SecretChatSummary>,
        messages_by_chat: std::collections::HashMap<i32, Vec<SecretMessage>>,
    },
    SecretChatUpdated(SecretChatSummary),
    SecretMessageReceived(SecretMessage),
    WebAppOpened {
        query_id: Option<i64>,
        url: String,
        bot_title: String,
        bot_peer_id: i64,
    },
    CloudThemesLoaded {
        themes: Vec<CloudThemeItem>,
        wallpapers: Vec<CloudWallpaperItem>,
    },
    ChatCreated {
        chat_id: i64,
        title: String,
    },
    FilePickedForSend {
        chat_id: i64,
        topic_id: Option<i32>,
        path: PathBuf,
    },
    FilePickedForSave {
        chat_id: i64,
        msg_id: i32,
        dest_path: PathBuf,
    },
}
