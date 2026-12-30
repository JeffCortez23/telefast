use std::collections::{HashMap, HashSet};
use std::path::Path;
use std::sync::mpsc::Receiver;

use egui::{
    Align, Color32, CornerRadius, FontId, Frame, Layout, Margin, Pos2, Rect, RichText, ScrollArea,
    Sense, Stroke, Vec2,
};
use qrcode::QrCode;
use telefast_core::model::{
    AccountInfo, AuthState, BackendCommand, BackendEvent, ChatFolder, ChatMessage, ContactItem,
    DialogSummary, MediaKind, ThemeMode, UserSettings,
};
use tokio::runtime::Runtime;
use tokio::sync::mpsc::UnboundedSender;

#[derive(Clone, Copy, PartialEq, Eq)]
enum BottomTab {
    Chats,
    Contacts,
    Settings,
    Profile,
}

#[derive(Clone, Copy)]
struct Palette {
    bg: Color32,
    grouped_bg: Color32,
    card: Color32,
    glass: Color32,
    border: Color32,
    primary: Color32,
    text: Color32,
    muted: Color32,
    bubble_in: Color32,
    bubble_out: Color32,
    bubble_text_in: Color32,
    bubble_text_out: Color32,
    chat_bg: Color32,
}

fn palette_for(mode: ThemeMode) -> Palette {
    match mode {
        ThemeMode::Light => Palette {
            bg: Color32::WHITE,
            grouped_bg: Color32::from_rgb(0xF2, 0xF4, 0xF7),
            card: Color32::WHITE,
            glass: Color32::from_rgba_unmultiplied(0xFF, 0xFF, 0xFF, 0xF2),
            border: Color32::from_rgba_unmultiplied(0x00, 0x00, 0x00, 0x16),
            primary: Color32::from_rgb(0x2A, 0xAB, 0xEE),
            text: Color32::from_rgb(0x11, 0x18, 0x27),
            muted: Color32::from_rgb(0x7B, 0x87, 0x94),
            bubble_in: Color32::WHITE,
            bubble_out: Color32::from_rgb(0x33, 0x90, 0xEC),
            bubble_text_in: Color32::from_rgb(0x11, 0x18, 0x27),
            bubble_text_out: Color32::WHITE,
            chat_bg: Color32::from_rgb(0xD6, 0xE4, 0xF0),
        },
        ThemeMode::TelegramNight => Palette {
            bg: Color32::from_rgb(0x13, 0x1B, 0x26),
            grouped_bg: Color32::from_rgb(0x13, 0x1B, 0x26),
            card: Color32::from_rgb(0x1C, 0x27, 0x33),
            glass: Color32::from_rgba_unmultiplied(0x1C, 0x27, 0x33, 0xEE),
            border: Color32::from_rgba_unmultiplied(0xFF, 0xFF, 0xFF, 0x18),
            primary: Color32::from_rgb(0x5E, 0xB5, 0xF7),
            text: Color32::from_rgb(0xF5, 0xF7, 0xFA),
            muted: Color32::from_rgb(0x7F, 0x91, 0xA4),
            bubble_in: Color32::from_rgb(0x18, 0x25, 0x33),
            bubble_out: Color32::from_rgb(0x2B, 0x52, 0x78),
            bubble_text_in: Color32::from_rgb(0xF5, 0xF7, 0xFA),
            bubble_text_out: Color32::WHITE,
            chat_bg: Color32::from_rgb(0x0E, 0x16, 0x21),
        },
        ThemeMode::ZapFastDark | ThemeMode::FollowSystem => Palette {
            bg: Color32::BLACK,
            grouped_bg: Color32::BLACK,
            card: Color32::from_rgb(0x1C, 0x1C, 0x1E),
            glass: Color32::from_rgba_unmultiplied(0x1A, 0x1C, 0x22, 0xEE),
            border: Color32::from_rgba_unmultiplied(0xFF, 0xFF, 0xFF, 0x1E),
            primary: Color32::from_rgb(0x0A, 0x84, 0xFF),
            text: Color32::WHITE,
            muted: Color32::from_rgb(0x8E, 0x8E, 0x93),
            bubble_in: Color32::from_rgb(0x1F, 0x22, 0x29),
            bubble_out: Color32::from_rgb(0x2B, 0x52, 0x78),
            bubble_text_in: Color32::WHITE,
            bubble_text_out: Color32::WHITE,
            chat_bg: Color32::from_rgb(0x06, 0x09, 0x10),
        },
    }
}

pub struct TeleFastMobileApp {
    cmd_tx: UnboundedSender<BackendCommand>,
    evt_rx: Receiver<BackendEvent>,
    _rt: Runtime,
    is_android: bool,

    auth_state: AuthState,
    account: Option<AccountInfo>,
    settings: UserSettings,
    dialogs: Vec<DialogSummary>,
    folders: Vec<ChatFolder>,
    contacts: Vec<ContactItem>,
    messages: HashMap<i64, Vec<ChatMessage>>,
    pinned_by_chat: HashMap<i64, Vec<ChatMessage>>,
    requested_avatars: HashSet<i64>,
    requested_media: HashSet<(i64, i32)>,

    tab: BottomTab,
    selected_folder: Option<i32>,
    active_chat_id: Option<i64>,
    show_pinned_sheet: bool,
    pinned_cycle_idx: usize,
    highlighted_msg_id: Option<i32>,
    lightbox_path: Option<String>,

    // Search & Recents
    search_open: bool,
    search_query: String,
    last_sent_search: String,
    global_peers: Vec<DialogSummary>,
    global_messages: Vec<ChatMessage>,
    recent_searches: Vec<DialogSummary>,

    // Auth & Composer inputs
    phone_input: String,
    code_input: String,
    password_input: String,
    composer_text: String,
    reply_to: Option<ChatMessage>,
    toast: Option<(String, bool, f64)>,
}

impl TeleFastMobileApp {
    pub fn new(
        ctx: &egui::Context,
        cmd_tx: UnboundedSender<BackendCommand>,
        evt_rx: Receiver<BackendEvent>,
        rt: Runtime,
        is_android: bool,
    ) -> Self {
        ctx.all_styles_mut(|style| {
            style.spacing.interact_size = Vec2::new(40.0, 38.0);
            style.spacing.item_spacing = Vec2::new(8.0, 6.0);
        });

        Self {
            cmd_tx,
            evt_rx,
            _rt: rt,
            is_android,
            auth_state: AuthState::Connecting,
            account: None,
            settings: UserSettings::default(),
            dialogs: Vec::new(),
            folders: Vec::new(),
            contacts: Vec::new(),
            messages: HashMap::new(),
            pinned_by_chat: HashMap::new(),
            requested_avatars: HashSet::new(),
            requested_media: HashSet::new(),
            tab: BottomTab::Chats,
            selected_folder: None,
            active_chat_id: None,
            show_pinned_sheet: false,
            pinned_cycle_idx: 0,
            highlighted_msg_id: None,
            lightbox_path: None,
            search_open: false,
            search_query: String::new(),
            last_sent_search: String::new(),
            global_peers: Vec::new(),
            global_messages: Vec::new(),
            recent_searches: Vec::new(),
            phone_input: String::new(),
            code_input: String::new(),
            password_input: String::new(),
            composer_text: String::new(),
            reply_to: None,
            toast: None,
        }
    }

    fn send(&self, cmd: BackendCommand) {
        let _ = self.cmd_tx.send(cmd);
    }

    fn drain_events(&mut self, now_secs: f64) {
        while let Ok(evt) = self.evt_rx.try_recv() {
            match evt {
                BackendEvent::WarmBoot(warm) => {
                    self.settings = warm.settings;
                    if let Some(acct) = warm.account {
                        if matches!(self.auth_state, AuthState::Connecting) {
                            self.auth_state = AuthState::Authorized(acct.clone());
                        }
                        self.account = Some(acct);
                    }
                    if !warm.dialogs.is_empty() {
                        self.dialogs = warm.dialogs;
                    }
                    if !warm.folders.is_empty() {
                        self.folders = warm.folders;
                    }
                }
                BackendEvent::AuthStateChanged(next) => {
                    if let AuthState::Authorized(ref acct) = next {
                        self.account = Some(acct.clone());
                    }
                    self.auth_state = next;
                }
                BackendEvent::DialogsBatch { dialogs, .. } => {
                    self.dialogs = dialogs;
                }
                BackendEvent::FoldersLoaded(folders) => {
                    self.folders = folders;
                }
                BackendEvent::ContactsLoaded(contacts) => {
                    self.contacts = contacts;
                }
                BackendEvent::MessagesLoaded {
                    chat_id,
                    messages,
                    prepend,
                    ..
                } => {
                    let entry = self.messages.entry(chat_id).or_default();
                    if prepend {
                        let mut by_id: HashMap<i32, ChatMessage> =
                            entry.drain(..).map(|m| (m.id, m)).collect();
                        for m in messages {
                            by_id.insert(m.id, m);
                        }
                        let mut merged: Vec<ChatMessage> = by_id.into_values().collect();
                        merged.sort_by_key(|m| m.id);
                        *entry = merged;
                    } else {
                        *entry = messages;
                    }
                }
                BackendEvent::PinnedMessageLoaded { chat_id, message } => {
                    let entry = self.pinned_by_chat.entry(chat_id).or_default();
                    if let Some(m) = message {
                        if entry.is_empty() {
                            entry.push(m);
                        }
                    } else {
                        entry.clear();
                    }
                }
                BackendEvent::PinnedMessagesLoaded { chat_id, messages } => {
                    self.pinned_by_chat.insert(chat_id, messages);
                }
                BackendEvent::JumpToMessageReady {
                    chat_id,
                    message_id,
                    ..
                } => {
                    if self.active_chat_id == Some(chat_id) {
                        self.highlighted_msg_id = Some(message_id);
                    }
                }
                BackendEvent::GlobalSearchResults {
                    peers, messages, ..
                } => {
                    self.global_peers = peers;
                    self.global_messages = messages;
                }
                BackendEvent::NewMessage { chat_id, message } => {
                    let list = self.messages.entry(chat_id).or_default();
                    if let Some(slot) = list.iter_mut().find(|m| m.id == message.id) {
                        *slot = message.clone();
                    } else {
                        list.push(message.clone());
                        list.sort_by_key(|m| m.id);
                    }
                    if let Some(dlg) = self.dialogs.iter_mut().find(|d| d.peer_id == chat_id) {
                        dlg.last_message_text = if message.text.is_empty() {
                            "[Media]".to_owned()
                        } else {
                            message.text.clone()
                        };
                        dlg.last_message_date = message.date;
                    }
                }
                BackendEvent::MessageEdited { chat_id, message } => {
                    if let Some(list) = self.messages.get_mut(&chat_id)
                        && let Some(slot) = list.iter_mut().find(|m| m.id == message.id)
                    {
                        *slot = message;
                    }
                }
                BackendEvent::MessagesDeleted {
                    chat_id,
                    message_ids,
                } => {
                    let ids: HashSet<i32> = message_ids.into_iter().collect();
                    for (&cid, list) in &mut self.messages {
                        if chat_id.is_none_or(|c| c == cid) {
                            list.retain(|m| !ids.contains(&m.id));
                        }
                    }
                }
                BackendEvent::AvatarReady { peer_id, path } => {
                    for d in &mut self.dialogs {
                        if d.peer_id == peer_id {
                            d.avatar_path = Some(path.clone());
                        }
                    }
                    if let Some(ref mut a) = self.account
                        && a.id == peer_id
                    {
                        a.avatar_path = Some(path);
                    }
                }
                BackendEvent::MediaDownloaded {
                    chat_id,
                    msg_id,
                    path,
                    ..
                } => {
                    if let Some(list) = self.messages.get_mut(&chat_id)
                        && let Some(msg) = list.iter_mut().find(|m| m.id == msg_id)
                    {
                        match &mut msg.media {
                            MediaKind::Photo { local_path, .. }
                            | MediaKind::Sticker { local_path, .. }
                            | MediaKind::Video { local_path, .. }
                            | MediaKind::Document { local_path, .. }
                            | MediaKind::Audio { local_path, .. } => {
                                *local_path = Some(path);
                            }
                            _ => {}
                        }
                    }
                }
                BackendEvent::Toast { message, is_error } => {
                    self.toast = Some((message, is_error, now_secs + 3.5));
                }
                _ => {}
            }
        }
    }

    fn open_chat(&mut self, chat_id: i64) {
        self.active_chat_id = Some(chat_id);
        self.show_pinned_sheet = false;
        self.pinned_cycle_idx = 0;
        self.highlighted_msg_id = None;
        self.reply_to = None;
        self.send(BackendCommand::SelectChat {
            chat_id,
            topic_id: None,
            auto_download: self.settings.auto_download_media,
        });
    }

    fn record_recent(&mut self, dialog: DialogSummary) {
        self.recent_searches.retain(|d| d.peer_id != dialog.peer_id);
        self.recent_searches.insert(0, dialog);
        self.recent_searches.truncate(12);
    }

    fn apply_visuals(&self, ctx: &egui::Context, p: Palette) {
        let mut visuals = if self.settings.theme_mode == ThemeMode::Light {
            egui::Visuals::light()
        } else {
            egui::Visuals::dark()
        };
        visuals.panel_fill = p.bg;
        visuals.window_fill = p.card;
        visuals.selection.bg_fill = p.primary;
        visuals.hyperlink_color = p.primary;
        ctx.set_visuals(visuals);
    }

    fn render_login(&mut self, ui: &mut egui::Ui, p: Palette) {
        ui.vertical_centered(|ui| {
            ui.add_space(56.0);
            Frame::new()
                .fill(p.primary)
                .corner_radius(CornerRadius::same(18))
                .inner_margin(Margin::same(16))
                .show(ui, |ui| {
                    ui.label(
                        RichText::new("⚡")
                            .size(34.0)
                            .color(Color32::WHITE),
                    );
                });
            ui.add_space(12.0);
            ui.label(
                RichText::new("TeleFast")
                    .size(26.0)
                    .strong()
                    .color(p.text),
            );
            ui.label(
                RichText::new("100% Native Rust · egui + wgpu + MTProto")
                    .size(13.0)
                    .color(p.muted),
            );
            ui.add_space(24.0);

            Frame::new()
                .fill(p.card)
                .corner_radius(CornerRadius::same(20))
                .stroke(Stroke::new(1.0, p.border))
                .inner_margin(Margin::same(20))
                .show(ui, |ui| {
                    ui.set_max_width(330.0);
                    match self.auth_state.clone() {
                        AuthState::Connecting | AuthState::QrMigrating => {
                            ui.spinner();
                            ui.add_space(8.0);
                            ui.label(
                                RichText::new("Connecting to Telegram MTProto…")
                                    .color(p.muted),
                            );
                        }
                        AuthState::QrReady { url, .. } => {
                            paint_qr(ui, &url, 180.0);
                            ui.add_space(12.0);
                            ui.label(
                                RichText::new("Scan with Telegram → Settings → Devices")
                                    .size(13.0)
                                    .color(p.muted),
                            );
                            ui.add_space(12.0);
                            if ui.button("Sign in with Phone Number").clicked() {
                                self.send(BackendCommand::SwitchToPhoneLogin);
                            }
                        }
                        AuthState::PhoneInput => {
                            ui.label(RichText::new("Phone number (+country code)").strong());
                            ui.add_space(6.0);
                            ui.text_edit_singleline(&mut self.phone_input);
                            ui.add_space(10.0);
                            if ui.button("Continue").clicked() && !self.phone_input.trim().is_empty()
                            {
                                self.send(BackendCommand::RequestPhoneCode {
                                    phone: self.phone_input.trim().to_owned(),
                                });
                            }
                            ui.add_space(6.0);
                            if ui.button("Use QR Code instead").clicked() {
                                self.send(BackendCommand::SwitchToQrLogin);
                            }
                        }
                        AuthState::CodeInput { phone } => {
                            ui.label(RichText::new(format!("Enter code sent to {phone}")).strong());
                            ui.add_space(6.0);
                            ui.text_edit_singleline(&mut self.code_input);
                            ui.add_space(10.0);
                            if ui.button("Verify Code").clicked()
                                && !self.code_input.trim().is_empty()
                            {
                                self.send(BackendCommand::SubmitPhoneCode {
                                    code: self.code_input.trim().to_owned(),
                                });
                            }
                        }
                        AuthState::PasswordInput { hint } => {
                            ui.label(RichText::new("Two-Step Verification Password").strong());
                            if let Some(h) = hint {
                                ui.label(RichText::new(format!("Hint: {h}")).color(p.muted));
                            }
                            ui.add_space(6.0);
                            ui.add(
                                egui::TextEdit::singleline(&mut self.password_input).password(true),
                            );
                            ui.add_space(10.0);
                            if ui.button("Unlock").clicked() && !self.password_input.is_empty() {
                                self.send(BackendCommand::Submit2FaPassword {
                                    password: self.password_input.clone(),
                                });
                            }
                        }
                        AuthState::Authorized(_) => {}
                    }
                });
        });
    }

    fn render_chats_tab(&mut self, ui: &mut egui::Ui, p: Palette) {
        let top_pad = if self.is_android { 34.0 } else { 10.0 };
        ui.add_space(top_pad);

        // Header
        ui.horizontal(|ui| {
            ui.add_space(14.0);
            ui.label(
                RichText::new("TeleFast")
                    .size(22.0)
                    .strong()
                    .color(p.text),
            );
            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                ui.add_space(14.0);
                let icon = if self.settings.theme_mode == ThemeMode::Light {
                    "🌙"
                } else {
                    "☀"
                };
                if ui.button(icon).clicked() {
                    self.settings.theme_mode = if self.settings.theme_mode == ThemeMode::Light {
                        ThemeMode::ZapFastDark
                    } else {
                        ThemeMode::Light
                    };
                    self.send(BackendCommand::SaveSettings(self.settings.clone()));
                }
            });
        });
        ui.add_space(6.0);

        // Search Bar
        ui.horizontal(|ui| {
            ui.add_space(14.0);
            let resp = ui.add_sized(
                Vec2::new((ui.available_width() - 28.0).max(120.0), 36.0),
                egui::TextEdit::singleline(&mut self.search_query)
                    .hint_text("Search chats, @usernames, messages…"),
            );
            if resp.gained_focus() {
                self.search_open = true;
            }
            if resp.changed() {
                let q = self.search_query.trim().to_owned();
                if q != self.last_sent_search {
                    self.last_sent_search = q.clone();
                    if q.len() >= 2 {
                        self.send(BackendCommand::GlobalSearch {
                            query: q,
                            filter: "all".to_owned(),
                        });
                    } else {
                        self.global_peers.clear();
                        self.global_messages.clear();
                    }
                }
            }
        });

        if self.search_open && (!self.search_query.is_empty() || !self.recent_searches.is_empty()) {
            self.render_search_results(ui, p);
            return;
        }

        // Floating Folder Pill Strip (deduplicated emojis!)
        if !self.folders.is_empty() {
            ui.add_space(6.0);
            ScrollArea::horizontal()
                .id_salt("folders_strip")
                .show(ui, |ui| {
                    ui.horizontal(|ui| {
                        ui.add_space(14.0);
                        let all_selected = self.selected_folder.is_none();
                        if pill_button(ui, "All", all_selected, p) {
                            self.selected_folder = None;
                        }
                        let folders_snap = self.folders.clone();
                        for f in folders_snap {
                            let label = dedup_folder_label(&f);
                            let selected = self.selected_folder == Some(f.id);
                            if pill_button(ui, &label, selected, p) {
                                self.selected_folder = Some(f.id);
                            }
                        }
                    });
                });
        }
        ui.add_space(4.0);

        // Filtered dialog indices (zero-clone virtualized ScrollArea::show_rows)
        let active_folder = self
            .selected_folder
            .and_then(|id| self.folders.iter().find(|f| f.id == id))
            .cloned();
        let indices: Vec<usize> = self
            .dialogs
            .iter()
            .enumerate()
            .filter(|(_, d)| {
                if let Some(ref f) = active_folder {
                    f.matches(d)
                } else {
                    !d.archived
                }
            })
            .map(|(i, _)| i)
            .collect();

        let mut open_id: Option<i64> = None;
        let row_height = 68.0;
        let avail_h = (ui.available_height() - 78.0).max(120.0);

        ScrollArea::vertical()
            .id_salt("mobile_chat_list")
            .max_height(avail_h)
            .show_rows(ui, row_height, indices.len(), |ui, range| {
                for row_i in range {
                    let dlg = &self.dialogs[indices[row_i]];
                    if dlg.avatar_path.is_none() && self.requested_avatars.insert(dlg.peer_id) {
                        self.send(BackendCommand::FetchAvatar {
                            peer_id: dlg.peer_id,
                        });
                    }
                    let (rect, resp) = ui.allocate_exact_size(
                        Vec2::new(ui.available_width(), row_height),
                        Sense::click(),
                    );
                    if resp.clicked() {
                        open_id = Some(dlg.peer_id);
                    }
                    paint_dialog_row(ui, rect, dlg, p);
                }
            });

        if let Some(id) = open_id {
            self.open_chat(id);
        }
    }

    fn render_search_results(&mut self, ui: &mut egui::Ui, p: Palette) {
        ui.horizontal(|ui| {
            ui.add_space(14.0);
            if ui.button("✕ Close Search").clicked() {
                self.search_open = false;
                self.search_query.clear();
                self.last_sent_search.clear();
                self.global_peers.clear();
                self.global_messages.clear();
            }
            if !self.recent_searches.is_empty() && ui.button("Clear Recent").clicked() {
                self.recent_searches.clear();
            }
        });

        let q = self.search_query.trim().to_lowercase();
        let mut to_open: Option<(DialogSummary, Option<i32>)> = None;

        ScrollArea::vertical()
            .id_salt("global_search_scroll")
            .max_height((ui.available_height() - 80.0).max(120.0))
            .show(ui, |ui| {
                if q.is_empty() && !self.recent_searches.is_empty() {
                    ui.label(RichText::new("  Recent").size(12.5).strong().color(p.muted));
                    for d in self.recent_searches.clone() {
                        if ui.selectable_label(false, &d.title).clicked() {
                            to_open = Some((d, None));
                        }
                    }
                    return;
                }

                let locals: Vec<DialogSummary> = self
                    .dialogs
                    .iter()
                    .filter(|d| {
                        d.title.to_lowercase().contains(&q)
                            || d.username
                                .as_deref()
                                .is_some_and(|u| u.to_lowercase().contains(&q))
                    })
                    .take(12)
                    .cloned()
                    .collect();

                if !locals.is_empty() {
                    ui.label(
                        RichText::new("  Chats")
                            .size(12.5)
                            .strong()
                            .color(p.muted),
                    );
                    for d in locals {
                        let label = format!("  {}", d.title);
                        if ui.selectable_label(false, label).clicked() {
                            to_open = Some((d, None));
                        }
                    }
                }

                if !self.global_peers.is_empty() {
                    ui.add_space(6.0);
                    ui.label(
                        RichText::new("  Global Search")
                            .size(12.5)
                            .strong()
                            .color(p.primary),
                    );
                    for peer in self.global_peers.clone() {
                        let sub = peer
                            .username
                            .as_deref()
                            .map(|u| format!(" (@{u})"))
                            .unwrap_or_default();
                        if ui
                            .selectable_label(false, format!("  {}{sub}", peer.title))
                            .clicked()
                        {
                            to_open = Some((peer, None));
                        }
                    }
                }

                if !self.global_messages.is_empty() {
                    ui.add_space(6.0);
                    ui.label(
                        RichText::new("  Messages")
                            .size(12.5)
                            .strong()
                            .color(p.primary),
                    );
                    for msg in self.global_messages.clone() {
                        let preview = format!(
                            "  {}: {}",
                            msg.sender_name,
                            msg.text.chars().take(64).collect::<String>()
                        );
                        if ui.selectable_label(false, preview).clicked() {
                            let dlg = self
                                .dialogs
                                .iter()
                                .find(|d| d.peer_id == msg.chat_id)
                                .cloned()
                                .unwrap_or(DialogSummary {
                                    peer_id: msg.chat_id,
                                    title: msg.sender_name.clone(),
                                    ..Default::default()
                                });
                            to_open = Some((dlg, Some(msg.id)));
                        }
                    }
                }
            });

        if let Some((dlg, jump_msg)) = to_open {
            let cid = dlg.peer_id;
            self.record_recent(dlg);
            self.search_open = false;
            self.open_chat(cid);
            if let Some(mid) = jump_msg {
                self.send(BackendCommand::LoadAroundMessage {
                    chat_id: cid,
                    topic_id: None,
                    message_id: mid,
                    auto_download: self.settings.auto_download_media,
                });
            }
        }
    }

    fn render_conversation(&mut self, ui: &mut egui::Ui, chat_id: i64, p: Palette) {
        let top_pad = if self.is_android { 34.0 } else { 8.0 };
        let title = self
            .dialogs
            .iter()
            .find(|d| d.peer_id == chat_id)
            .map(|d| d.title.clone())
            .unwrap_or_else(|| format!("Chat {chat_id}"));

        // Background
        let full_rect = ui.available_rect_before_wrap();
        ui.painter().rect_filled(full_rect, 0.0, p.chat_bg);

        ui.add_space(top_pad);

        // Floating Header Capsule
        Frame::new()
            .fill(p.glass)
            .corner_radius(CornerRadius::same(20))
            .stroke(Stroke::new(0.8, p.border))
            .inner_margin(Margin::symmetric(10, 6))
            .outer_margin(Margin::symmetric(10, 0))
            .show(ui, |ui| {
                ui.horizontal(|ui| {
                    if ui.button("←").clicked() {
                        self.active_chat_id = None;
                        self.send(BackendCommand::ClearActiveChat);
                    }
                    ui.label(
                        RichText::new(&title)
                            .size(15.5)
                            .strong()
                            .color(p.text),
                    );
                    ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                        if ui.button("📌").clicked() {
                            self.show_pinned_sheet = !self.show_pinned_sheet;
                            if self.show_pinned_sheet {
                                self.send(BackendCommand::LoadPinnedMessages { chat_id });
                            }
                        }
                    });
                });
            });

        // Tappable Multi-Pin Banner
        let pinned_list = self
            .pinned_by_chat
            .get(&chat_id)
            .cloned()
            .unwrap_or_default();
        if !pinned_list.is_empty() && !self.show_pinned_sheet {
            let cur = &pinned_list[self.pinned_cycle_idx % pinned_list.len()];
            ui.add_space(5.0);
            Frame::new()
                .fill(p.glass)
                .corner_radius(CornerRadius::same(16))
                .stroke(Stroke::new(0.8, p.border))
                .inner_margin(Margin::symmetric(12, 6))
                .outer_margin(Margin::symmetric(10, 0))
                .show(ui, |ui| {
                    ui.horizontal(|ui| {
                        let label = if pinned_list.len() > 1 {
                            format!(
                                "Pinned #{} ({}): {}",
                                pinned_list.len() - (self.pinned_cycle_idx % pinned_list.len()),
                                pinned_list.len(),
                                cur.text.chars().take(42).collect::<String>()
                            )
                        } else {
                            format!(
                                "Pinned: {}",
                                cur.text.chars().take(48).collect::<String>()
                            )
                        };
                        if ui
                            .add(
                                egui::Label::new(RichText::new(label).size(12.5).color(p.primary))
                                    .sense(Sense::click()),
                            )
                            .clicked()
                        {
                            self.send(BackendCommand::LoadAroundMessage {
                                chat_id,
                                topic_id: None,
                                message_id: cur.id,
                                auto_download: self.settings.auto_download_media,
                            });
                            self.pinned_cycle_idx =
                                (self.pinned_cycle_idx + 1) % pinned_list.len();
                        }
                        ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                            if ui.small_button("All").clicked() {
                                self.show_pinned_sheet = true;
                                self.send(BackendCommand::LoadPinnedMessages { chat_id });
                            }
                        });
                    });
                });
        }

        // All Pinned Messages Sheet
        if self.show_pinned_sheet {
            ui.add_space(6.0);
            Frame::new()
                .fill(p.card)
                .corner_radius(CornerRadius::same(16))
                .inner_margin(Margin::same(12))
                .outer_margin(Margin::symmetric(10, 0))
                .show(ui, |ui| {
                    ui.horizontal(|ui| {
                        ui.label(
                            RichText::new(format!("Pinned Messages ({})", pinned_list.len()))
                                .strong()
                                .color(p.text),
                        );
                        ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                            if ui.button("Close").clicked() {
                                self.show_pinned_sheet = false;
                            }
                        });
                    });
                    ui.separator();
                    ScrollArea::vertical()
                        .id_salt("pinned_sheet_scroll")
                        .max_height(260.0)
                        .show(ui, |ui| {
                            for pm in &pinned_list {
                                ui.horizontal(|ui| {
                                    let txt = format!(
                                        "{}: {}",
                                        pm.sender_name,
                                        pm.text.chars().take(60).collect::<String>()
                                    );
                                    if ui.selectable_label(false, txt).clicked() {
                                        self.show_pinned_sheet = false;
                                        self.send(BackendCommand::LoadAroundMessage {
                                            chat_id,
                                            topic_id: None,
                                            message_id: pm.id,
                                            auto_download: self.settings.auto_download_media,
                                        });
                                    }
                                });
                            }
                        });
                });
        }

        // Messages List
        let msgs = self.messages.get(&chat_id).cloned().unwrap_or_default();
        let composer_reserve = if self.reply_to.is_some() { 96.0 } else { 66.0 };
        let list_h = (ui.available_height() - composer_reserve).max(120.0);

        ScrollArea::vertical()
            .id_salt(("chat_msgs", chat_id))
            .max_height(list_h)
            .stick_to_bottom(true)
            .show(ui, |ui| {
                ui.set_width(ui.available_width());
                if !msgs.is_empty() && ui.small_button("Load older messages…").clicked() {
                    let oldest_id = msgs[0].id;
                    self.send(BackendCommand::LoadMoreMessages {
                        chat_id,
                        topic_id: None,
                        offset_id: oldest_id,
                        auto_download: self.settings.auto_download_media,
                    });
                }
                for msg in &msgs {
                    if let MediaKind::Photo { local_path: None, .. } = &msg.media
                        && self.settings.auto_download_media
                        && self.requested_media.insert((chat_id, msg.id))
                    {
                        self.send(BackendCommand::DownloadMedia {
                            chat_id,
                            msg_id: msg.id,
                            save_to: None,
                        });
                    }
                    self.render_message_bubble(ui, msg, p);
                }
            });

        // Reply Preview
        if let Some(ref rep) = self.reply_to.clone() {
            ui.horizontal(|ui| {
                ui.add_space(12.0);
                ui.label(
                    RichText::new(format!(
                        "↩ {}: {}",
                        rep.sender_name,
                        rep.text.chars().take(36).collect::<String>()
                    ))
                    .size(12.0)
                    .color(p.primary),
                );
                if ui.small_button("✕").clicked() {
                    self.reply_to = None;
                }
            });
        }

        // Floating Composer Pill
        Frame::new()
            .fill(p.glass)
            .corner_radius(CornerRadius::same(22))
            .stroke(Stroke::new(0.8, p.border))
            .inner_margin(Margin::symmetric(10, 6))
            .outer_margin(Margin::symmetric(10, 6))
            .show(ui, |ui| {
                ui.horizontal(|ui| {
                    let w = (ui.available_width() - 62.0).max(120.0);
                    let resp = ui.add_sized(
                        Vec2::new(w, 34.0),
                        egui::TextEdit::singleline(&mut self.composer_text).hint_text("Message"),
                    );
                    let send_enter = resp.lost_focus() && ui.input(|i| i.key_pressed(egui::Key::Enter));
                    if (ui.button("Send").clicked() || send_enter)
                        && !self.composer_text.trim().is_empty()
                    {
                        let text = std::mem::take(&mut self.composer_text);
                        let reply_id = self.reply_to.take().map(|m| m.id);
                        self.send(BackendCommand::SendText {
                            chat_id,
                            topic_id: None,
                            text,
                            reply_to: reply_id,
                        });
                    }
                });
            });
    }

    fn render_message_bubble(&mut self, ui: &mut egui::Ui, msg: &ChatMessage, p: Palette) {
        if msg.is_service {
            ui.vertical_centered(|ui| {
                Frame::new()
                    .fill(Color32::from_rgba_unmultiplied(0x5A, 0x73, 0x8E, 0xB0))
                    .corner_radius(CornerRadius::same(12))
                    .inner_margin(Margin::symmetric(10, 3))
                    .show(ui, |ui| {
                        ui.label(RichText::new(&msg.text).size(11.5).color(Color32::WHITE));
                    });
            });
            ui.add_space(4.0);
            return;
        }

        let highlighted = self.highlighted_msg_id == Some(msg.id);
        let fill = if highlighted {
            p.primary.linear_multiply(0.85)
        } else if msg.outgoing {
            p.bubble_out
        } else {
            p.bubble_in
        };
        let txt_color = if msg.outgoing || highlighted {
            p.bubble_text_out
        } else {
            p.bubble_text_in
        };
        let layout = if msg.outgoing {
            Layout::right_to_left(Align::Min)
        } else {
            Layout::left_to_right(Align::Min)
        };

        ui.with_layout(layout, |ui| {
            ui.add_space(8.0);
            let max_w = (ui.available_width() * 0.78).max(160.0);
            let frame_resp = Frame::new()
                .fill(fill)
                .corner_radius(CornerRadius::same(16))
                .inner_margin(Margin::symmetric(11, 7))
                .show(ui, |ui| {
                    ui.set_max_width(max_w);
                    ui.vertical(|ui| {
                        if let Some(ref rp) = msg.reply_preview {
                            ui.label(
                                RichText::new(rp)
                                    .size(11.5)
                                    .color(txt_color.linear_multiply(0.8)),
                            );
                        }
                        if let MediaKind::Photo {
                            local_path: Some(path),
                            ..
                        } = &msg.media
                            && path.exists()
                        {
                            let uri = path_to_file_uri(path);
                            let img = ui.add(
                                egui::Image::new(uri)
                                    .max_width(240.0)
                                    .max_height(260.0)
                                    .corner_radius(CornerRadius::same(10))
                                    .sense(Sense::click()),
                            );
                            if img.clicked() {
                                self.lightbox_path = Some(path.to_string_lossy().into_owned());
                            }
                        }
                        if !msg.text.is_empty() {
                            let clock = format_clock(msg.date);
                            let checks = if msg.outgoing { " ✓✓" } else { "" };
                            ui.label(
                                RichText::new(format!("{}   {clock}{checks}", msg.text))
                                    .size(14.5)
                                    .color(txt_color),
                            );
                        } else {
                            ui.label(
                                RichText::new(format_clock(msg.date))
                                    .size(11.0)
                                    .color(txt_color.linear_multiply(0.75)),
                            );
                        }
                    });
                });

            frame_resp.response.context_menu(|ui| {
                if ui.button("Reply").clicked() {
                    self.reply_to = Some(msg.clone());
                    ui.close();
                }
                if ui.button(if msg.pinned { "Unpin" } else { "Pin" }).clicked() {
                    if msg.pinned {
                        self.send(BackendCommand::UnpinMessage {
                            chat_id: msg.chat_id,
                            msg_id: msg.id,
                        });
                    } else {
                        self.send(BackendCommand::PinMessage {
                            chat_id: msg.chat_id,
                            msg_id: msg.id,
                        });
                    }
                    ui.close();
                }
                if ui.button("Delete").clicked() {
                    self.send(BackendCommand::DeleteMessage {
                        chat_id: msg.chat_id,
                        msg_id: msg.id,
                    });
                    ui.close();
                }
            });
        });
        ui.add_space(3.0);
    }

    fn render_contacts_tab(&mut self, ui: &mut egui::Ui, p: Palette) {
        let top_pad = if self.is_android { 34.0 } else { 10.0 };
        ui.add_space(top_pad);
        ui.horizontal(|ui| {
            ui.add_space(14.0);
            ui.label(RichText::new("Contacts").size(22.0).strong().color(p.text));
        });
        ui.add_space(8.0);
        let mut open_id = None;
        ScrollArea::vertical()
            .id_salt("contacts_scroll")
            .max_height((ui.available_height() - 80.0).max(120.0))
            .show(ui, |ui| {
                for c in &self.contacts {
                    if ui
                        .selectable_label(
                            false,
                            format!(
                                "  {}  {}",
                                c.title,
                                if c.online { "● online" } else { "" }
                            ),
                        )
                        .clicked()
                    {
                        open_id = Some(c.peer_id);
                    }
                }
            });
        if let Some(id) = open_id {
            self.open_chat(id);
        }
    }

    fn render_settings_tab(&mut self, ui: &mut egui::Ui, p: Palette) {
        let top_pad = if self.is_android { 34.0 } else { 10.0 };
        ui.add_space(top_pad);
        ScrollArea::vertical()
            .id_salt("settings_scroll")
            .max_height((ui.available_height() - 80.0).max(120.0))
            .show(ui, |ui| {
                ui.vertical_centered(|ui| {
                    if let Some(ref acc) = self.account {
                        ui.label(
                            RichText::new(acc.display_name())
                                .size(22.0)
                                .strong()
                                .color(p.text),
                        );
                        if let Some(ref un) = acc.username {
                            ui.label(RichText::new(format!("@{un}")).color(p.muted));
                        }
                    }
                });
                ui.add_space(14.0);
                Frame::new()
                    .fill(p.card)
                    .corner_radius(CornerRadius::same(18))
                    .inner_margin(Margin::same(14))
                    .outer_margin(Margin::symmetric(14, 0))
                    .show(ui, |ui| {
                        ui.label(RichText::new("Theme").strong().color(p.text));
                        ui.horizontal_wrapped(|ui| {
                            for mode in ThemeMode::ALL {
                                if pill_button(
                                    ui,
                                    mode.label(),
                                    self.settings.theme_mode == mode,
                                    p,
                                ) {
                                    self.settings.theme_mode = mode;
                                    self.send(BackendCommand::SaveSettings(self.settings.clone()));
                                }
                            }
                        });
                        ui.add_space(8.0);
                        if ui
                            .checkbox(
                                &mut self.settings.auto_download_media,
                                "Auto-download photos & media",
                            )
                            .changed()
                        {
                            self.send(BackendCommand::SaveSettings(self.settings.clone()));
                        }
                        ui.add_space(8.0);
                        if ui.button("Clear Media Cache").clicked() {
                            self.send(BackendCommand::ClearMediaCache);
                        }
                        ui.add_space(8.0);
                        if ui
                            .button(RichText::new("Log Out").color(Color32::from_rgb(0xFF, 0x3B, 0x30)))
                            .clicked()
                        {
                            self.send(BackendCommand::SignOut);
                        }
                    });
                ui.add_space(12.0);
                ui.vertical_centered(|ui| {
                    ui.label(
                        RichText::new("TeleFast 100% Rust Mobile · v0.3.0")
                            .size(12.0)
                            .color(p.muted),
                    );
                });
            });
    }

    fn render_profile_tab(&mut self, ui: &mut egui::Ui, p: Palette) {
        let top_pad = if self.is_android { 34.0 } else { 10.0 };
        ui.add_space(top_pad);
        if let Some(acc) = self.account.clone() {
            ui.vertical_centered(|ui| {
                ui.add_space(16.0);
                ui.label(
                    RichText::new(acc.display_name())
                        .size(22.0)
                        .strong()
                        .color(p.text),
                );
                ui.label(RichText::new("online").color(p.primary));
                if let Some(ref un) = acc.username {
                    ui.label(RichText::new(format!("@{un}")).color(p.muted));
                }
                ui.add_space(16.0);
                if ui.button("Open Saved Messages").clicked() {
                    self.open_chat(acc.id);
                }
            });
        }
    }

    fn render_bottom_bar(&mut self, ui: &mut egui::Ui, p: Palette) {
        let unread_chats = self
            .dialogs
            .iter()
            .filter(|d| !d.archived && d.unread_count > 0 && !d.muted)
            .count();

        egui::Panel::bottom("mobile_bottom_tabs")
            .frame(Frame::new().fill(Color32::TRANSPARENT).inner_margin(Margin::symmetric(14, 10)))
            .show_separator_line(false)
            .show(ui, |ui| {
                Frame::new()
                    .fill(p.glass)
                    .corner_radius(CornerRadius::same(28))
                    .stroke(Stroke::new(0.8, p.border))
                    .inner_margin(Margin::symmetric(8, 6))
                    .show(ui, |ui| {
                        ui.columns(4, |cols| {
                            let chat_label = if unread_chats > 0 {
                                format!("Chats ({unread_chats})")
                            } else {
                                "Chats".to_owned()
                            };
                            if tab_button(&mut cols[0], &chat_label, self.tab == BottomTab::Chats, p) {
                                self.tab = BottomTab::Chats;
                            }
                            if tab_button(
                                &mut cols[1],
                                "Contacts",
                                self.tab == BottomTab::Contacts,
                                p,
                            ) {
                                self.tab = BottomTab::Contacts;
                                if self.contacts.is_empty() {
                                    self.send(BackendCommand::LoadContacts);
                                }
                            }
                            if tab_button(
                                &mut cols[2],
                                "Settings",
                                self.tab == BottomTab::Settings,
                                p,
                            ) {
                                self.tab = BottomTab::Settings;
                            }
                            if tab_button(
                                &mut cols[3],
                                "Profile",
                                self.tab == BottomTab::Profile,
                                p,
                            ) {
                                self.tab = BottomTab::Profile;
                            }
                        });
                    });
            });
    }
}

impl eframe::App for TeleFastMobileApp {
    fn ui(&mut self, ui: &mut egui::Ui, _frame: &mut eframe::Frame) {
        let ctx = ui.ctx().clone();
        let now_secs = ctx.input(|i| i.time);
        self.drain_events(now_secs);
        let p = palette_for(self.settings.theme_mode);
        self.apply_visuals(&ctx, p);

        let is_authorized = matches!(self.auth_state, AuthState::Authorized(_));

        if is_authorized && self.active_chat_id.is_none() {
            self.render_bottom_bar(ui, p);
        }

        egui::CentralPanel::default()
            .frame(Frame::new().fill(if self.tab == BottomTab::Settings || self.tab == BottomTab::Profile {
                p.grouped_bg
            } else {
                p.bg
            }))
            .show(ui, |ui| {
                if !is_authorized {
                    self.render_login(ui, p);
                } else if let Some(chat_id) = self.active_chat_id {
                    self.render_conversation(ui, chat_id, p);
                } else {
                    match self.tab {
                        BottomTab::Chats => self.render_chats_tab(ui, p),
                        BottomTab::Contacts => self.render_contacts_tab(ui, p),
                        BottomTab::Settings => self.render_settings_tab(ui, p),
                        BottomTab::Profile => self.render_profile_tab(ui, p),
                    }
                }
            });

        // In-App Photo Lightbox Modal
        if let Some(path) = self.lightbox_path.clone() {
            egui::Area::new(egui::Id::new("photo_lightbox"))
                .fixed_pos(Pos2::ZERO)
                .order(egui::Order::Foreground)
                .show(&ctx, |ui| {
                    let screen = ctx.viewport_rect();
                    ui.painter()
                        .rect_filled(screen, 0.0, Color32::from_black_alpha(235));
                    ui.scope_builder(egui::UiBuilder::new().max_rect(screen), |ui| {
                        ui.add_space(if self.is_android { 38.0 } else { 14.0 });
                        ui.horizontal(|ui| {
                            ui.add_space(12.0);
                            if ui.button("✕ Close").clicked() {
                                self.lightbox_path = None;
                            }
                        });
                        ui.centered_and_justified(|ui| {
                            let uri = path_to_file_uri(Path::new(&path));
                            ui.add(
                                egui::Image::new(uri)
                                    .max_size(screen.size() - Vec2::new(24.0, 120.0)),
                            );
                        });
                    });
                });
        }

        // Toast Banner
        if let Some((ref msg, is_err, expires)) = self.toast {
            if now_secs < expires {
                egui::Area::new(egui::Id::new("mobile_toast"))
                    .anchor(egui::Align2::CENTER_BOTTOM, Vec2::new(0.0, -90.0))
                    .order(egui::Order::Foreground)
                    .show(&ctx, |ui| {
                        Frame::new()
                            .fill(if is_err {
                                Color32::from_rgb(0xFF, 0x3B, 0x30)
                            } else {
                                p.card
                            })
                            .corner_radius(CornerRadius::same(16))
                            .inner_margin(Margin::symmetric(14, 8))
                            .show(ui, |ui| {
                                ui.label(RichText::new(msg).color(Color32::WHITE).size(13.0));
                            });
                    });
            } else {
                self.toast = None;
            }
        }
    }
}

fn dedup_folder_label(folder: &ChatFolder) -> String {
    let emo = folder.emoticon.as_deref().unwrap_or("").trim();
    let title = folder.title.trim();
    if emo.is_empty() {
        title.to_owned()
    } else if title.is_empty() {
        emo.to_owned()
    } else if title.contains(emo) {
        title.to_owned()
    } else {
        format!("{emo} {title}")
    }
}

fn pill_button(ui: &mut egui::Ui, text: &str, selected: bool, p: Palette) -> bool {
    let fill = if selected {
        p.primary.linear_multiply(0.22)
    } else {
        Color32::TRANSPARENT
    };
    let fg = if selected { p.primary } else { p.muted };
    ui.add(
        egui::Button::new(RichText::new(text).size(13.0).strong().color(fg))
            .fill(fill)
            .corner_radius(CornerRadius::same(16)),
    )
    .clicked()
}

fn tab_button(ui: &mut egui::Ui, label: &str, active: bool, p: Palette) -> bool {
    let fill = if active {
        p.primary.linear_multiply(0.18)
    } else {
        Color32::TRANSPARENT
    };
    let fg = if active { p.primary } else { p.muted };
    ui.centered_and_justified(|ui| {
        ui.add(
            egui::Button::new(RichText::new(label).size(12.0).strong().color(fg))
                .fill(fill)
                .frame(active)
                .corner_radius(CornerRadius::same(18)),
        )
        .clicked()
    })
    .inner
}

fn paint_dialog_row(ui: &mut egui::Ui, rect: Rect, dlg: &DialogSummary, p: Palette) {
    let painter = ui.painter();
    let center = Pos2::new(rect.left() + 38.0, rect.center().y);
    let av_color = avatar_color(dlg.peer_id);
    painter.circle_filled(center, 24.0, av_color);
    let initials: String = dlg
        .title
        .split_whitespace()
        .filter_map(|w| w.chars().next())
        .take(2)
        .collect::<String>()
        .to_uppercase();
    painter.text(
        center,
        egui::Align2::CENTER_CENTER,
        if initials.is_empty() { "?" } else { &initials },
        FontId::proportional(15.0),
        Color32::WHITE,
    );

    let text_left = rect.left() + 72.0;
    let time = format_clock(dlg.last_message_date);
    painter.text(
        Pos2::new(text_left, rect.top() + 14.0),
        egui::Align2::LEFT_TOP,
        truncate_chars(&dlg.title, 28),
        FontId::proportional(15.0),
        p.text,
    );
    painter.text(
        Pos2::new(rect.right() - 14.0, rect.top() + 15.0),
        egui::Align2::RIGHT_TOP,
        &time,
        FontId::proportional(12.0),
        p.muted,
    );
    painter.text(
        Pos2::new(text_left, rect.top() + 36.0),
        egui::Align2::LEFT_TOP,
        truncate_chars(&dlg.last_message_text.replace('\n', " "), 36),
        FontId::proportional(13.0),
        p.muted,
    );
    if dlg.unread_count > 0 {
        let badge_text = if dlg.unread_count > 99 {
            "99+".to_owned()
        } else {
            dlg.unread_count.to_string()
        };
        let badge_center = Pos2::new(rect.right() - 24.0, rect.top() + 44.0);
        let badge_bg = if dlg.muted { p.muted } else { p.primary };
        painter.rect_filled(
            Rect::from_center_size(badge_center, Vec2::new(26.0, 20.0)),
            10.0,
            badge_bg,
        );
        painter.text(
            badge_center,
            egui::Align2::CENTER_CENTER,
            badge_text,
            FontId::proportional(11.0),
            Color32::WHITE,
        );
    }
    painter.line_segment(
        [
            Pos2::new(text_left, rect.bottom() - 0.5),
            Pos2::new(rect.right(), rect.bottom() - 0.5),
        ],
        Stroke::new(0.5, p.border),
    );
}

fn paint_qr(ui: &mut egui::Ui, data: &str, size: f32) {
    let Ok(code) = QrCode::new(data.as_bytes()) else {
        return;
    };
    let width = code.width();
    let (rect, _) = ui.allocate_exact_size(Vec2::splat(size), Sense::hover());
    let painter = ui.painter();
    painter.rect_filled(rect, 12.0, Color32::WHITE);
    let pad = 10.0;
    let module = (size - pad * 2.0) / width as f32;
    for y in 0..width {
        for x in 0..width {
            if code[(x, y)] == qrcode::Color::Dark {
                let r = Rect::from_min_size(
                    Pos2::new(
                        rect.left() + pad + x as f32 * module,
                        rect.top() + pad + y as f32 * module,
                    ),
                    Vec2::splat(module + 0.2),
                );
                painter.rect_filled(r, 0.0, Color32::BLACK);
            }
        }
    }
}

fn avatar_color(peer_id: i64) -> Color32 {
    const PALETTE: [Color32; 7] = [
        Color32::from_rgb(0xE1, 0x70, 0x76),
        Color32::from_rgb(0xEE, 0xA3, 0x4E),
        Color32::from_rgb(0x7B, 0xC8, 0x62),
        Color32::from_rgb(0x65, 0xAA, 0xDD),
        Color32::from_rgb(0x6E, 0xC9, 0xCB),
        Color32::from_rgb(0xA6, 0x95, 0xE7),
        Color32::from_rgb(0xEE, 0x7A, 0xAE),
    ];
    PALETTE[peer_id.unsigned_abs() as usize % PALETTE.len()]
}

fn format_clock(unix_secs: i64) -> String {
    if unix_secs <= 0 {
        return String::new();
    }
    let Ok(ts) = jiff::Timestamp::from_second(unix_secs) else {
        return String::new();
    };
    let zdt = ts.to_zoned(jiff::tz::TimeZone::system());
    format!("{:02}:{:02}", zdt.hour(), zdt.minute())
}

fn truncate_chars(s: &str, max: usize) -> String {
    let mut chars = s.chars();
    let head: String = chars.by_ref().take(max).collect();
    if chars.next().is_some() {
        format!("{head}…")
    } else {
        head
    }
}

fn path_to_file_uri(path: &Path) -> String {
    let norm = path.to_string_lossy().replace('\\', "/");
    if norm.starts_with('/') {
        format!("file://{norm}")
    } else {
        format!("file:///{norm}")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn deduplicates_folder_emoticon_in_title() {
        let f1 = ChatFolder {
            id: 1,
            title: "👥".into(),
            emoticon: Some("👥".into()),
            ..Default::default()
        };
        assert_eq!(dedup_folder_label(&f1), "👥");

        let f2 = ChatFolder {
            id: 2,
            title: "Work".into(),
            emoticon: Some("💼".into()),
            ..Default::default()
        };
        assert_eq!(dedup_folder_label(&f2), "💼 Work");
    }
}
