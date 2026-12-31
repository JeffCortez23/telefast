use egui::{
    Align, Align2, Color32, CornerRadius, Frame, Layout, Margin, Order, Pos2, Rect, RichText,
    ScrollArea, Sense, Stroke, StrokeKind, TextEdit, Ui, Vec2,
};

use crate::model::{BackendCommand, PeerKindTag, ThemeMode};
use crate::theme::Icon;
use crate::ui::widgets::{
    AvatarSpec, avatar_widget, font_bold, font_medium, font_regular, font_semibold,
    format_dialog_time, icon_button, truncate_chars, unread_badge,
};
use crate::ui::{DrawerModal, FolderSelection, SettingsTab, TeleFastApp};

/// Left navigation rail (~68px) inspired by Telegram Desktop & ZapFast:
/// hamburger drawer, real Telegram folders with color emojis & unread counters,
/// archived folder toggle, theme switcher, and Settings.
pub fn show_rail(app: &mut TeleFastApp, ui: &mut Ui) {
    let palette = app.palette.clone();

    egui::Panel::left("telefast_rail")
        .exact_size(68.0)
        .resizable(false)
        .show_separator_line(false)
        .frame(
            Frame::NONE
                .fill(palette.rail)
                .stroke(Stroke::new(1.0, palette.outline))
                .inner_margin(Margin::symmetric(6, 10)),
        )
        .show(ui, |ui| {
            // Top drawer / hamburger menu button
            ui.vertical_centered(|ui| {
                let (rect, resp) = ui.allocate_exact_size(Vec2::new(48.0, 40.0), Sense::click());
                if resp.hovered() || app.show_drawer {
                    ui.painter().rect_filled(
                        rect,
                        CornerRadius::same(10),
                        palette.surface_hover,
                    );
                }
                let icon_rect = Rect::from_center_size(rect.center(), Vec2::splat(20.0));
                Icon::Menu
                    .image(
                        if app.show_drawer {
                            palette.accent
                        } else {
                            palette.secondary
                        },
                        20.0,
                    )
                    .paint_at(ui, icon_rect);
                if resp.on_hover_text("Menu & Account").clicked() {
                    app.show_drawer = !app.show_drawer;
                }
            });

            ui.add_space(8.0);

            // Compute unread counts per view without cloning dialogs.
            let all_unread: i32 = app
                .dialogs
                .iter()
                .filter(|d| !d.archived)
                .map(|d| d.unread_count)
                .sum();
            let archived_count = app.dialogs.iter().filter(|d| d.archived).count();
            let archived_unread: i32 = app
                .dialogs
                .iter()
                .filter(|d| d.archived)
                .map(|d| d.unread_count)
                .sum();

            let bottom_reserved = 96.0;
            let folder_scroll_h = (ui.available_height() - bottom_reserved).max(80.0);

            ScrollArea::vertical()
                .id_salt("rail_folders")
                .max_height(folder_scroll_h)
                .scroll_bar_visibility(egui::scroll_area::ScrollBarVisibility::AlwaysHidden)
                .show(ui, |ui| {
                    ui.vertical_centered(|ui| {
                        // "All Chats"
                        let active = app.selected_folder == FolderSelection::All;
                        let show_badges = app.settings.show_unread_badges;
                        if rail_folder_button(
                            ui,
                            None,
                            Some(Icon::MessageCircle),
                            "All",
                            if show_badges { all_unread } else { 0 },
                            active,
                            &palette,
                        ) {
                            app.selected_folder = FolderSelection::All;
                            app.active_forum_chat = None;
                        }
                        ui.add_space(4.0);

                        // Real Telegram folders (with color emojis in emoticon OR title!)
                        let folders_snapshot: Vec<(i32, Option<String>, String, i32)> = app
                            .folders
                            .iter()
                            .map(|f| {
                                let unread: i32 = app
                                    .dialogs
                                    .iter()
                                    .filter(|d| f.matches(d))
                                    .map(|d| d.unread_count)
                                    .sum();
                                (f.id, f.emoticon.clone(), f.title.clone(), unread)
                            })
                            .collect();

                        for (fid, emoticon, title, unread) in folders_snapshot {
                            let is_active = app.selected_folder == FolderSelection::Folder(fid);
                            let (effective_emoji, label_text) = if emoticon
                                .as_deref()
                                .is_some_and(|e| !e.trim().is_empty())
                            {
                                (emoticon, truncate_chars(&title, 7))
                            } else if fastframe_emoji::only_emoji(title.trim()).is_some() {
                                (Some(title.trim().to_owned()), String::new())
                            } else {
                                (None, truncate_chars(&title, 7))
                            };
                            if rail_folder_button(
                                ui,
                                effective_emoji.as_deref(),
                                Some(Icon::Folder),
                                &label_text,
                                if show_badges { unread } else { 0 },
                                is_active,
                                &palette,
                            ) {
                                app.selected_folder = FolderSelection::Folder(fid);
                                app.active_forum_chat = None;
                            }
                            ui.add_space(4.0);
                        }

                        // Archived folder (respects user setting unless currently viewing Archive)
                        if (app.settings.show_archived_in_rail && archived_count > 0)
                            || app.selected_folder == FolderSelection::Archived
                        {
                            let is_active = app.selected_folder == FolderSelection::Archived;
                            if rail_folder_button(
                                ui,
                                None,
                                Some(Icon::Archive),
                                "Archive",
                                if show_badges { archived_unread } else { 0 },
                                is_active,
                                &palette,
                            ) {
                                app.selected_folder = FolderSelection::Archived;
                                app.active_forum_chat = None;
                            }
                        }
                    });
                });

            // Bottom pinned action buttons (Theme quick toggle + Settings).
            ui.with_layout(Layout::bottom_up(Align::Center), |ui| {
                ui.add_space(2.0);
                let settings_tint = if app.show_settings {
                    palette.accent
                } else {
                    palette.secondary
                };
                if icon_button(
                    ui,
                    Icon::Settings,
                    20.0,
                    42.0,
                    settings_tint,
                    palette.surface_hover,
                    "Settings (Ctrl/Cmd + ,)",
                )
                .clicked()
                {
                    app.show_settings = !app.show_settings;
                }

                ui.add_space(4.0);
                let theme_icon = match app.settings.theme_mode {
                    ThemeMode::FollowSystem => Icon::Monitor,
                    ThemeMode::ZapFastDark | ThemeMode::TelegramNight => Icon::Moon,
                    ThemeMode::Light => Icon::Sun,
                };
                if icon_button(
                    ui,
                    theme_icon,
                    19.0,
                    42.0,
                    palette.secondary,
                    palette.surface_hover,
                    &format!("Theme: {} (click to cycle)", app.settings.theme_mode.label()),
                )
                .clicked()
                {
                    app.cycle_theme(ui.ctx());
                }
            });
        });
}

/// Full-height Telegram Desktop slide-over navigation drawer + its action modals
/// (New Group, New Channel, Contacts, Calls).
pub fn show_drawer_and_modals(app: &mut TeleFastApp, ui: &mut Ui) {
    if app.show_drawer {
        show_telegram_drawer(app, ui);
    }

    match app.drawer_modal {
        Some(DrawerModal::NewGroup) => show_new_group_modal(app, ui),
        Some(DrawerModal::NewChannel) => show_new_channel_modal(app, ui),
        Some(DrawerModal::Contacts) => show_contacts_modal(app, ui),
        Some(DrawerModal::Calls) => show_calls_modal(app, ui),
        None => {}
    }
}

fn rail_folder_button(
    ui: &mut Ui,
    emoji_opt: Option<&str>,
    fallback_icon: Option<Icon>,
    label: &str,
    unread: i32,
    active: bool,
    palette: &crate::theme::TeleFastPalette,
) -> bool {
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(54.0, 52.0), Sense::click());

    if active {
        ui.painter().rect_filled(
            rect,
            CornerRadius::same(12),
            palette.accent.gamma_multiply(0.18),
        );
        let bar = Rect::from_min_size(
            Pos2::new(rect.min.x - 4.0, rect.center().y - 12.0),
            Vec2::new(3.0, 24.0),
        );
        ui.painter()
            .rect_filled(bar, CornerRadius::same(2), palette.accent);
    } else if resp.hovered() {
        ui.painter()
            .rect_filled(rect, CornerRadius::same(12), palette.surface_hover);
    }

    let has_label = !label.is_empty();
    let icon_center = Pos2::new(
        rect.center().x,
        if has_label {
            rect.min.y + 19.0
        } else {
            rect.center().y
        },
    );
    if let Some(em) = emoji_opt.filter(|s| !s.trim().is_empty()) {
        let cell = Rect::from_center_size(
            icon_center,
            Vec2::splat(if has_label { 20.0 } else { 24.0 }),
        );
        crate::emoji::paint_cluster(ui, em.trim(), cell);
    } else if let Some(icon) = fallback_icon {
        let tint = if active {
            palette.accent
        } else {
            palette.secondary
        };
        let icon_rect = Rect::from_center_size(icon_center, Vec2::splat(20.0));
        icon.image(tint, 20.0).paint_at(ui, icon_rect);
    }

    if has_label {
        let label_color = if active {
            palette.accent
        } else {
            palette.secondary
        };
        ui.painter().text(
            Pos2::new(rect.center().x, rect.max.y - 11.0),
            Align2::CENTER_CENTER,
            label,
            font_medium(10.0),
            label_color,
        );
    }

    if unread > 0 {
        unread_badge(
            ui.painter(),
            Pos2::new(rect.max.x - 1.0, rect.min.y + 10.0),
            unread,
            false,
            palette,
        );
    }

    resp.clicked()
}

/// Official Telegram Desktop-style full-height left navigation drawer:
/// profile header with expandable account card, My Profile, New Group, New Channel,
/// Contacts, Calls, Saved Messages, Archived Chats, Settings, Night Mode toggle,
/// and TeleFast Version / About footer.
fn show_telegram_drawer(app: &mut TeleFastApp, ui: &mut Ui) {
    let palette = app.palette.clone();
    let screen = ui.ctx().content_rect();
    let drawer_w = 282.0_f32.min(screen.width() - 48.0);
    let drawer_rect = Rect::from_min_size(screen.min, Vec2::new(drawer_w, screen.height()));

    let mut close_drawer = false;
    let mut toggle_night_mode = false;

    egui::Area::new(egui::Id::new("telefast_telegram_drawer"))
        .order(Order::Foreground)
        .fixed_pos(screen.min)
        .show(ui.ctx(), |ui| {
            // Dimmed backdrop over conversation & chat list
            let (_, bg_resp) = ui.allocate_exact_size(screen.size(), Sense::click());
            ui.painter().rect_filled(screen, 0.0, palette.overlay);

            let mut d_ui = ui.new_child(egui::UiBuilder::new().max_rect(drawer_rect));
            Frame::NONE
                .fill(palette.panel)
                .stroke(Stroke::new(1.0, palette.outline))
                .inner_margin(Margin::ZERO)
                .show(&mut d_ui, |ui| {
                    ui.set_min_size(drawer_rect.size());
                    ui.set_max_size(drawer_rect.size());

                    ui.vertical(|ui| {
                        // 1. Profile Header Banner (matching Telegram Desktop top block)
                        Frame::NONE
                            .fill(palette.rail)
                            .inner_margin(Margin::symmetric(18, 16))
                            .show(ui, |ui| {
                                ui.set_width(drawer_w - 36.0);
                                if let Some(acct) = app.account.clone() {
                                    avatar_widget(
                                        ui,
                                        AvatarSpec {
                                            peer_id: acct.id,
                                            title: &acct.display_name(),
                                            path: acct.avatar_path.as_deref(),
                                            size: 54.0,
                                            online: true,
                                        },
                                        &mut app.image_cache,
                                        &palette,
                                    );
                                    ui.add_space(10.0);

                                    let (hdr_rect, hdr_resp) = ui.allocate_exact_size(
                                        Vec2::new(ui.available_width(), 38.0),
                                        Sense::click(),
                                    );
                                    let mut lbl_ui = ui.new_child(
                                        egui::UiBuilder::new().max_rect(Rect::from_min_max(
                                            hdr_rect.min,
                                            Pos2::new(hdr_rect.max.x - 26.0, hdr_rect.max.y),
                                        )),
                                    );
                                    lbl_ui.vertical(|ui| {
                                        ui.add(
                                            egui::Label::new(
                                                RichText::new(acct.display_name())
                                                    .font(font_semibold(14.5))
                                                    .color(palette.text),
                                            )
                                            .truncate()
                                            .selectable(false),
                                        );
                                        let sub = acct
                                            .username
                                            .as_deref()
                                            .map(|u| format!("@{u}"))
                                            .or_else(|| acct.phone.as_deref().map(|p| format!("+{p}")))
                                            .unwrap_or_else(|| "Telegram Account".to_owned());
                                        ui.label(
                                            RichText::new(sub)
                                                .font(font_regular(12.0))
                                                .color(palette.accent),
                                        );
                                    });

                                    let chev = if app.drawer_account_expanded {
                                        Icon::ChevronUp
                                    } else {
                                        Icon::ChevronDown
                                    };
                                    let chev_r = Rect::from_center_size(
                                        Pos2::new(hdr_rect.max.x - 10.0, hdr_rect.center().y),
                                        Vec2::splat(16.0),
                                    );
                                    chev.image(palette.secondary, 16.0).paint_at(ui, chev_r);
                                    if hdr_resp.clicked() {
                                        app.drawer_account_expanded = !app.drawer_account_expanded;
                                    }
                                }
                            });

                        ui.painter().hline(
                            drawer_rect.x_range(),
                            ui.cursor().top(),
                            Stroke::new(1.0, palette.outline),
                        );

                        // Expandable multi-account switcher (switch slots, + Add Account, Sign Out)
                        if app.drawer_account_expanded {
                            Frame::NONE
                                .fill(palette.surface.gamma_multiply(0.55))
                                .inner_margin(Margin::symmetric(12, 8))
                                .show(ui, |ui| {
                                    ui.set_width(drawer_w - 24.0);
                                    let slots = app.accounts.clone();
                                    for slot in &slots {
                                        let (row_rect, row_resp) = ui.allocate_exact_size(
                                            Vec2::new(ui.available_width(), 34.0),
                                            Sense::click(),
                                        );
                                        if row_resp.hovered() {
                                            ui.painter().rect_filled(
                                                row_rect,
                                                CornerRadius::same(8),
                                                palette.surface_hover,
                                            );
                                        }
                                        let mut row_ui = ui.new_child(
                                            egui::UiBuilder::new().max_rect(row_rect.shrink2(Vec2::new(4.0, 2.0))),
                                        );
                                        row_ui.horizontal(|ui| {
                                            avatar_widget(
                                                ui,
                                                AvatarSpec {
                                                    peer_id: slot.user_id,
                                                    title: &slot.name,
                                                    path: slot.avatar_path.as_deref(),
                                                    size: 26.0,
                                                    online: slot.active,
                                                },
                                                &mut app.image_cache,
                                                &palette,
                                            );
                                            ui.add(
                                                egui::Label::new(
                                                    RichText::new(&slot.name)
                                                        .font(if slot.active {
                                                            font_semibold(12.5)
                                                        } else {
                                                            font_medium(12.5)
                                                        })
                                                        .color(if slot.active {
                                                            palette.accent
                                                        } else {
                                                            palette.text
                                                        }),
                                                )
                                                .truncate()
                                                .selectable(false),
                                            );
                                        });
                                        if row_resp.clicked() && !slot.active {
                                            app.send_cmd(BackendCommand::SwitchAccount {
                                                slot_id: slot.slot_id,
                                            });
                                            close_drawer = true;
                                        }
                                    }
                                    if drawer_item(
                                        ui,
                                        Icon::Plus,
                                        "Add Account",
                                        palette.accent,
                                        &palette,
                                    ) {
                                        app.send_cmd(BackendCommand::AddAccount);
                                        close_drawer = true;
                                    }
                                    if drawer_item(
                                        ui,
                                        Icon::LogOut,
                                        "Sign Out",
                                        palette.danger,
                                        &palette,
                                    ) {
                                        close_drawer = true;
                                        app.send_cmd(BackendCommand::SignOut);
                                    }
                                });
                            ui.painter().hline(
                                drawer_rect.x_range(),
                                ui.cursor().top(),
                                Stroke::new(1.0, palette.outline),
                            );
                        }

                        // 2. Main Telegram Desktop Navigation Menu
                        let footer_h = 62.0_f32;
                        let menu_h = (drawer_rect.max.y - ui.cursor().top() - footer_h).max(120.0);
                        ScrollArea::vertical()
                            .id_salt("telegram_drawer_menu_scroll")
                            .max_height(menu_h)
                            .auto_shrink([false, false])
                            .show(ui, |ui| {
                                Frame::NONE
                                    .inner_margin(Margin::symmetric(10, 10))
                                    .show(ui, |ui| {
                                        ui.set_width(drawer_w - 20.0);

                                        if drawer_item(
                                            ui,
                                            Icon::UserCircle,
                                            "My Profile",
                                            palette.text,
                                            &palette,
                                        ) {
                                            app.settings_tab = SettingsTab::Account;
                                            app.show_settings = true;
                                            close_drawer = true;
                                        }

                                        ui.add_space(6.0);
                                        ui.separator();
                                        ui.add_space(6.0);

                                        if drawer_item(
                                            ui,
                                            Icon::Users,
                                            "New Group",
                                            palette.text,
                                            &palette,
                                        ) {
                                            app.new_chat_title.clear();
                                            app.new_group_members.clear();
                                            app.modal_search.clear();
                                            app.drawer_modal = Some(DrawerModal::NewGroup);
                                            if app.contacts.is_empty() && !app.contacts_loading {
                                                app.contacts_loading = true;
                                                app.send_cmd(BackendCommand::LoadContacts);
                                            }
                                            close_drawer = true;
                                        }

                                        if drawer_item(
                                            ui,
                                            Icon::Megaphone,
                                            "New Channel",
                                            palette.text,
                                            &palette,
                                        ) {
                                            app.new_chat_title.clear();
                                            app.new_chat_about.clear();
                                            app.drawer_modal = Some(DrawerModal::NewChannel);
                                            close_drawer = true;
                                        }

                                        if drawer_item(
                                            ui,
                                            Icon::User,
                                            "Contacts",
                                            palette.text,
                                            &palette,
                                        ) {
                                            app.modal_search.clear();
                                            app.drawer_modal = Some(DrawerModal::Contacts);
                                            if !app.contacts_loading {
                                                app.contacts_loading = true;
                                                app.send_cmd(BackendCommand::LoadContacts);
                                            }
                                            close_drawer = true;
                                        }

                                        if drawer_item(
                                            ui,
                                            Icon::Phone,
                                            "Calls",
                                            palette.text,
                                            &palette,
                                        ) {
                                            app.drawer_modal = Some(DrawerModal::Calls);
                                            if !app.calls_loading {
                                                app.calls_loading = true;
                                                app.send_cmd(BackendCommand::LoadCallHistory);
                                            }
                                            close_drawer = true;
                                        }

                                        if drawer_item(
                                            ui,
                                            Icon::Bookmark,
                                            "Saved Messages",
                                            palette.text,
                                            &palette,
                                        ) {
                                            if let Some(acct_id) = app.account.as_ref().map(|a| a.id)
                                            {
                                                app.open_chat(acct_id, None);
                                            }
                                            close_drawer = true;
                                        }

                                        if drawer_item(
                                            ui,
                                            Icon::Archive,
                                            "Archived Chats",
                                            palette.text,
                                            &palette,
                                        ) {
                                            app.selected_folder = FolderSelection::Archived;
                                            app.active_forum_chat = None;
                                            close_drawer = true;
                                        }

                                        if drawer_item(
                                            ui,
                                            Icon::Settings,
                                            "Settings",
                                            palette.text,
                                            &palette,
                                        ) {
                                            app.show_settings = true;
                                            close_drawer = true;
                                        }

                                        // Night Mode row with live inline toggle switch!
                                        let is_dark = palette.dark;
                                        if drawer_toggle_item(
                                            ui,
                                            Icon::Moon,
                                            "Night Mode",
                                            is_dark,
                                            &palette,
                                        ) {
                                            toggle_night_mode = true;
                                        }
                                    });
                            });

                        // 3. Footer pinned to bottom (`TeleFast` / `Version 0.2.0 — About`)
                        ui.with_layout(Layout::bottom_up(Align::LEFT), |ui| {
                            Frame::NONE
                                .inner_margin(Margin::symmetric(18, 12))
                                .show(ui, |ui| {
                                    ui.vertical(|ui| {
                                        ui.label(
                                            RichText::new("TeleFast")
                                                .font(font_semibold(12.5))
                                                .color(palette.secondary),
                                        );
                                        let about_btn = ui.add(
                                            egui::Button::new(
                                                RichText::new(format!(
                                                    "Version {} — About",
                                                    env!("CARGO_PKG_VERSION")
                                                ))
                                                .font(font_regular(11.5))
                                                .color(palette.dim),
                                            )
                                            .fill(Color32::TRANSPARENT)
                                            .stroke(Stroke::NONE),
                                        );
                                        if about_btn.clicked() {
                                            app.settings_tab = SettingsTab::Account;
                                            app.show_settings = true;
                                            close_drawer = true;
                                        }
                                    });
                                });
                        });
                    });
                });

            if bg_resp.clicked()
                && !drawer_rect
                    .contains(ui.input(|i| i.pointer.interact_pos().unwrap_or_default()))
            {
                close_drawer = true;
            }
        });

    if toggle_night_mode {
        app.settings.custom_theme = None;
        app.settings.theme_mode = if palette.dark {
            ThemeMode::Light
        } else {
            ThemeMode::ZapFastDark
        };
        app.apply_theme(ui.ctx());
        app.persist_settings();
    }
    if close_drawer {
        app.show_drawer = false;
    }
}

fn drawer_item(
    ui: &mut Ui,
    icon: Icon,
    label: &str,
    text_color: Color32,
    palette: &crate::theme::TeleFastPalette,
) -> bool {
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(ui.available_width(), 40.0), Sense::click());
    if resp.hovered() {
        ui.painter().rect(
            rect,
            CornerRadius::same(10),
            palette.surface_hover,
            Stroke::NONE,
            StrokeKind::Inside,
        );
    }
    let icon_rect = Rect::from_center_size(
        Pos2::new(rect.min.x + 22.0, rect.center().y),
        Vec2::splat(18.0),
    );
    let icon_tint = if text_color == palette.danger {
        palette.danger
    } else {
        palette.secondary
    };
    icon.image(icon_tint, 18.0).paint_at(ui, icon_rect);
    ui.painter().text(
        Pos2::new(rect.min.x + 48.0, rect.center().y),
        Align2::LEFT_CENTER,
        label,
        font_medium(13.5),
        text_color,
    );
    resp.clicked()
}

fn drawer_toggle_item(
    ui: &mut Ui,
    icon: Icon,
    label: &str,
    on: bool,
    palette: &crate::theme::TeleFastPalette,
) -> bool {
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(ui.available_width(), 40.0), Sense::click());
    if resp.hovered() {
        ui.painter().rect(
            rect,
            CornerRadius::same(10),
            palette.surface_hover,
            Stroke::NONE,
            StrokeKind::Inside,
        );
    }
    let icon_rect = Rect::from_center_size(
        Pos2::new(rect.min.x + 22.0, rect.center().y),
        Vec2::splat(18.0),
    );
    icon.image(palette.secondary, 18.0).paint_at(ui, icon_rect);
    ui.painter().text(
        Pos2::new(rect.min.x + 48.0, rect.center().y),
        Align2::LEFT_CENTER,
        label,
        font_medium(13.5),
        palette.text,
    );

    // Inline toggle switch on right side (matching Telegram Desktop Night Mode)
    let sw_rect = Rect::from_center_size(
        Pos2::new(rect.max.x - 28.0, rect.center().y),
        Vec2::new(36.0, 20.0),
    );
    let sw_bg = if on {
        palette.accent
    } else {
        palette.surface_active
    };
    ui.painter()
        .rect_filled(sw_rect, CornerRadius::same(10), sw_bg);
    let knob_x = if on {
        sw_rect.max.x - 10.0
    } else {
        sw_rect.min.x + 10.0
    };
    ui.painter()
        .circle_filled(Pos2::new(knob_x, sw_rect.center().y), 7.5, Color32::WHITE);

    resp.clicked()
}

/// Real MTProto `messages.createChat` modal for creating a new group with selected members.
fn show_new_group_modal(app: &mut TeleFastApp, ui: &mut Ui) {
    let palette = app.palette.clone();
    let screen = ui.ctx().content_rect();
    let mut close = false;
    let mut submit = false;

    egui::Area::new(egui::Id::new("telefast_new_group_modal"))
        .order(Order::Foreground)
        .fixed_pos(screen.min)
        .show(ui.ctx(), |ui| {
            let (_, bg_resp) = ui.allocate_exact_size(screen.size(), Sense::click());
            ui.painter().rect_filled(screen, 0.0, palette.overlay);

            let modal_w = 420.0_f32.min(screen.width() - 36.0);
            let modal_h = 520.0_f32.min(screen.height() - 36.0);
            let modal_rect = Rect::from_center_size(screen.center(), Vec2::new(modal_w, modal_h));
            let mut m_ui = ui.new_child(egui::UiBuilder::new().max_rect(modal_rect));
            Frame::NONE
                .fill(palette.panel)
                .stroke(Stroke::new(1.0, palette.outline))
                .corner_radius(CornerRadius::same(16))
                .inner_margin(Margin::same(18))
                .show(&mut m_ui, |ui| {
                    ui.set_min_size(Vec2::new(modal_w - 36.0, modal_h - 36.0));
                    ui.horizontal(|ui| {
                        ui.add(Icon::Users.image(palette.accent, 19.0));
                        ui.label(
                            RichText::new("New Group")
                                .font(font_bold(16.0))
                                .color(palette.text),
                        );
                        ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                            if icon_button(
                                ui,
                                Icon::X,
                                16.0,
                                28.0,
                                palette.secondary,
                                palette.surface_hover,
                                "Close",
                            )
                            .clicked()
                            {
                                close = true;
                            }
                        });
                    });
                    ui.add_space(12.0);

                    Frame::NONE
                        .fill(palette.surface)
                        .stroke(Stroke::new(1.0, palette.outline))
                        .corner_radius(CornerRadius::same(10))
                        .inner_margin(Margin::symmetric(12, 8))
                        .show(ui, |ui| {
                            ui.add(
                                TextEdit::singleline(&mut app.new_chat_title)
                                    .hint_text("Group name…")
                                    .frame(Frame::NONE)
                                    .desired_width(ui.available_width())
                                    .font(font_regular(13.5)),
                            );
                        });
                    ui.add_space(8.0);

                    Frame::NONE
                        .fill(palette.surface)
                        .stroke(Stroke::new(1.0, palette.outline))
                        .corner_radius(CornerRadius::same(10))
                        .inner_margin(Margin::symmetric(10, 6))
                        .show(ui, |ui| {
                            ui.horizontal(|ui| {
                                ui.add(Icon::Search.image(palette.dim, 14.0));
                                ui.add(
                                    TextEdit::singleline(&mut app.modal_search)
                                        .hint_text("Search members to add…")
                                        .frame(Frame::NONE)
                                        .desired_width(ui.available_width())
                                        .font(font_regular(12.5)),
                                );
                            });
                        });
                    ui.add_space(6.0);

                    ui.label(
                        RichText::new(format!(
                            "Selected members: {}",
                            app.new_group_members.len()
                        ))
                        .font(font_medium(11.5))
                        .color(palette.accent),
                    );
                    ui.add_space(6.0);

                    let q = app.modal_search.trim().to_ascii_lowercase();
                    let self_id = app.account.as_ref().map(|a| a.id).unwrap_or(0);
                    let mut candidates: Vec<(i64, String, Option<std::path::PathBuf>)> = Vec::new();
                    let mut seen = std::collections::HashSet::new();
                    for c in &app.contacts {
                        if c.peer_id != self_id
                            && seen.insert(c.peer_id)
                            && (q.is_empty() || c.title.to_ascii_lowercase().contains(&q))
                        {
                            candidates.push((c.peer_id, c.title.clone(), c.avatar_path.clone()));
                        }
                    }
                    for d in &app.dialogs {
                        if d.peer_kind == PeerKindTag::User
                            && !d.is_bot
                            && d.peer_id != self_id
                            && seen.insert(d.peer_id)
                            && (q.is_empty() || d.title.to_ascii_lowercase().contains(&q))
                        {
                            candidates.push((d.peer_id, d.title.clone(), d.avatar_path.clone()));
                        }
                    }

                    let list_h = (modal_h - 235.0).max(120.0);
                    ScrollArea::vertical()
                        .id_salt("new_group_members_scroll")
                        .max_height(list_h)
                        .show(ui, |ui| {
                            for (pid, title, av) in candidates {
                                let selected = app.new_group_members.contains(&pid);
                                let (r, resp) = ui.allocate_exact_size(
                                    Vec2::new(ui.available_width(), 42.0),
                                    Sense::click(),
                                );
                                if selected {
                                    ui.painter().rect_filled(
                                        r,
                                        CornerRadius::same(8),
                                        palette.accent.gamma_multiply(0.16),
                                    );
                                } else if resp.hovered() {
                                    ui.painter().rect_filled(
                                        r,
                                        CornerRadius::same(8),
                                        palette.surface_hover,
                                    );
                                }
                                let av_r = Rect::from_min_size(
                                    Pos2::new(r.min.x + 8.0, r.center().y - 15.0),
                                    Vec2::splat(30.0),
                                );
                                let mut av_ui = ui.new_child(egui::UiBuilder::new().max_rect(av_r));
                                avatar_widget(
                                    &mut av_ui,
                                    AvatarSpec {
                                        peer_id: pid,
                                        title: &title,
                                        path: av.as_deref(),
                                        size: 30.0,
                                        online: false,
                                    },
                                    &mut app.image_cache,
                                    &palette,
                                );
                                ui.painter().text(
                                    Pos2::new(r.min.x + 48.0, r.center().y),
                                    Align2::LEFT_CENTER,
                                    truncate_chars(&title, 30),
                                    font_medium(13.0),
                                    palette.text,
                                );
                                if selected {
                                    let ck = Rect::from_center_size(
                                        Pos2::new(r.max.x - 18.0, r.center().y),
                                        Vec2::splat(16.0),
                                    );
                                    Icon::Check.image(palette.accent, 16.0).paint_at(ui, ck);
                                }
                                if resp.clicked() {
                                    if selected {
                                        app.new_group_members.remove(&pid);
                                    } else {
                                        app.new_group_members.insert(pid);
                                    }
                                }
                            }
                        });

                    ui.add_space(12.0);
                    let can_create = !app.new_chat_title.trim().is_empty();
                    ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                        let create_btn = egui::Button::new(
                            RichText::new("Create Group")
                                .font(font_semibold(13.0))
                                .color(if can_create {
                                    palette.on_accent
                                } else {
                                    palette.dim
                                }),
                        )
                        .fill(if can_create {
                            palette.accent
                        } else {
                            palette.surface
                        })
                        .stroke(Stroke::NONE)
                        .corner_radius(CornerRadius::same(9));
                        if ui.add_enabled(can_create, create_btn).clicked() {
                            submit = true;
                        }
                        if ui
                            .add(
                                egui::Button::new(
                                    RichText::new("Cancel")
                                        .font(font_medium(13.0))
                                        .color(palette.secondary),
                                )
                                .fill(Color32::TRANSPARENT)
                                .stroke(Stroke::NONE),
                            )
                            .clicked()
                        {
                            close = true;
                        }
                    });
                });

            if bg_resp.clicked()
                && !modal_rect
                    .contains(ui.input(|i| i.pointer.interact_pos().unwrap_or_default()))
            {
                close = true;
            }
        });

    if submit {
        let title = app.new_chat_title.trim().to_owned();
        let user_ids: Vec<i64> = app.new_group_members.iter().copied().collect();
        app.send_cmd(BackendCommand::CreateGroup { title, user_ids });
        app.drawer_modal = None;
    } else if close {
        app.drawer_modal = None;
    }
}

/// Real MTProto `channels.createChannel` modal for creating a new broadcast channel.
fn show_new_channel_modal(app: &mut TeleFastApp, ui: &mut Ui) {
    let palette = app.palette.clone();
    let screen = ui.ctx().content_rect();
    let mut close = false;
    let mut submit = false;

    egui::Area::new(egui::Id::new("telefast_new_channel_modal"))
        .order(Order::Foreground)
        .fixed_pos(screen.min)
        .show(ui.ctx(), |ui| {
            let (_, bg_resp) = ui.allocate_exact_size(screen.size(), Sense::click());
            ui.painter().rect_filled(screen, 0.0, palette.overlay);

            let modal_w = 400.0_f32.min(screen.width() - 36.0);
            let modal_rect = Rect::from_center_size(screen.center(), Vec2::new(modal_w, 268.0));
            let mut m_ui = ui.new_child(egui::UiBuilder::new().max_rect(modal_rect));
            Frame::NONE
                .fill(palette.panel)
                .stroke(Stroke::new(1.0, palette.outline))
                .corner_radius(CornerRadius::same(16))
                .inner_margin(Margin::same(18))
                .show(&mut m_ui, |ui| {
                    ui.set_min_size(Vec2::new(modal_w - 36.0, 232.0));
                    ui.horizontal(|ui| {
                        ui.add(Icon::Megaphone.image(palette.accent, 19.0));
                        ui.label(
                            RichText::new("New Channel")
                                .font(font_bold(16.0))
                                .color(palette.text),
                        );
                        ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                            if icon_button(
                                ui,
                                Icon::X,
                                16.0,
                                28.0,
                                palette.secondary,
                                palette.surface_hover,
                                "Close",
                            )
                            .clicked()
                            {
                                close = true;
                            }
                        });
                    });
                    ui.add_space(12.0);

                    Frame::NONE
                        .fill(palette.surface)
                        .stroke(Stroke::new(1.0, palette.outline))
                        .corner_radius(CornerRadius::same(10))
                        .inner_margin(Margin::symmetric(12, 8))
                        .show(ui, |ui| {
                            ui.add(
                                TextEdit::singleline(&mut app.new_chat_title)
                                    .hint_text("Channel name…")
                                    .frame(Frame::NONE)
                                    .desired_width(ui.available_width())
                                    .font(font_regular(13.5)),
                            );
                        });
                    ui.add_space(10.0);

                    Frame::NONE
                        .fill(palette.surface)
                        .stroke(Stroke::new(1.0, palette.outline))
                        .corner_radius(CornerRadius::same(10))
                        .inner_margin(Margin::symmetric(12, 8))
                        .show(ui, |ui| {
                            ui.add(
                                TextEdit::multiline(&mut app.new_chat_about)
                                    .hint_text("Description (optional)…")
                                    .frame(Frame::NONE)
                                    .desired_rows(3)
                                    .desired_width(ui.available_width())
                                    .font(font_regular(12.5)),
                            );
                        });
                    ui.add_space(14.0);

                    let can_create = !app.new_chat_title.trim().is_empty();
                    ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                        let create_btn = egui::Button::new(
                            RichText::new("Create Channel")
                                .font(font_semibold(13.0))
                                .color(if can_create {
                                    palette.on_accent
                                } else {
                                    palette.dim
                                }),
                        )
                        .fill(if can_create {
                            palette.accent
                        } else {
                            palette.surface
                        })
                        .stroke(Stroke::NONE)
                        .corner_radius(CornerRadius::same(9));
                        if ui.add_enabled(can_create, create_btn).clicked() {
                            submit = true;
                        }
                        if ui
                            .add(
                                egui::Button::new(
                                    RichText::new("Cancel")
                                        .font(font_medium(13.0))
                                        .color(palette.secondary),
                                )
                                .fill(Color32::TRANSPARENT)
                                .stroke(Stroke::NONE),
                            )
                            .clicked()
                        {
                            close = true;
                        }
                    });
                });

            if bg_resp.clicked()
                && !modal_rect
                    .contains(ui.input(|i| i.pointer.interact_pos().unwrap_or_default()))
            {
                close = true;
            }
        });

    if submit {
        app.send_cmd(BackendCommand::CreateChannel {
            title: app.new_chat_title.trim().to_owned(),
            about: app.new_chat_about.trim().to_owned(),
        });
        app.drawer_modal = None;
    } else if close {
        app.drawer_modal = None;
    }
}

/// Real MTProto `contacts.getContacts` searchable modal — click any contact to open their chat.
fn show_contacts_modal(app: &mut TeleFastApp, ui: &mut Ui) {
    let palette = app.palette.clone();
    let screen = ui.ctx().content_rect();
    let mut close = false;
    let mut open_peer: Option<i64> = None;
    let mut missing_avatars = Vec::new();

    egui::Area::new(egui::Id::new("telefast_contacts_modal"))
        .order(Order::Foreground)
        .fixed_pos(screen.min)
        .show(ui.ctx(), |ui| {
            let (_, bg_resp) = ui.allocate_exact_size(screen.size(), Sense::click());
            ui.painter().rect_filled(screen, 0.0, palette.overlay);

            let modal_w = 420.0_f32.min(screen.width() - 36.0);
            let modal_h = 540.0_f32.min(screen.height() - 36.0);
            let modal_rect = Rect::from_center_size(screen.center(), Vec2::new(modal_w, modal_h));
            let mut m_ui = ui.new_child(egui::UiBuilder::new().max_rect(modal_rect));
            Frame::NONE
                .fill(palette.panel)
                .stroke(Stroke::new(1.0, palette.outline))
                .corner_radius(CornerRadius::same(16))
                .inner_margin(Margin::same(18))
                .show(&mut m_ui, |ui| {
                    ui.set_min_size(Vec2::new(modal_w - 36.0, modal_h - 36.0));
                    ui.horizontal(|ui| {
                        ui.add(Icon::User.image(palette.accent, 19.0));
                        ui.label(
                            RichText::new(format!("Contacts ({})", app.contacts.len()))
                                .font(font_bold(16.0))
                                .color(palette.text),
                        );
                        ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                            if icon_button(
                                ui,
                                Icon::X,
                                16.0,
                                28.0,
                                palette.secondary,
                                palette.surface_hover,
                                "Close",
                            )
                            .clicked()
                            {
                                close = true;
                            }
                        });
                    });
                    ui.add_space(10.0);

                    Frame::NONE
                        .fill(palette.surface)
                        .stroke(Stroke::new(1.0, palette.outline))
                        .corner_radius(CornerRadius::same(10))
                        .inner_margin(Margin::symmetric(10, 7))
                        .show(ui, |ui| {
                            ui.horizontal(|ui| {
                                ui.add(Icon::Search.image(palette.dim, 14.0));
                                ui.add(
                                    TextEdit::singleline(&mut app.modal_search)
                                        .hint_text("Search contacts…")
                                        .frame(Frame::NONE)
                                        .desired_width(ui.available_width())
                                        .font(font_regular(13.0)),
                                );
                            });
                        });
                    ui.add_space(10.0);

                    let q = app.modal_search.trim().to_ascii_lowercase();
                    let list: Vec<_> = app
                        .contacts
                        .iter()
                        .filter(|c| {
                            q.is_empty()
                                || c.title.to_ascii_lowercase().contains(&q)
                                || c.username
                                    .as_deref()
                                    .is_some_and(|u| u.to_ascii_lowercase().contains(&q))
                        })
                        .cloned()
                        .collect();

                    if app.contacts_loading && list.is_empty() {
                        ui.centered_and_justified(|ui| {
                            ui.label(
                                RichText::new("Loading contacts…")
                                    .font(font_regular(13.0))
                                    .color(palette.secondary),
                            );
                        });
                    } else if list.is_empty() {
                        ui.centered_and_justified(|ui| {
                            ui.label(
                                RichText::new("No matching contacts")
                                    .font(font_regular(13.0))
                                    .color(palette.dim),
                            );
                        });
                    } else {
                        ScrollArea::vertical()
                            .id_salt("contacts_modal_scroll")
                            .max_height((modal_h - 140.0).max(160.0))
                            .show(ui, |ui| {
                                for c in &list {
                                    let disk_av = app.paths.avatar_path(c.peer_id);
                                    let av = c
                                        .avatar_path
                                        .as_deref()
                                        .filter(|p| p.exists())
                                        .or_else(|| disk_av.exists().then_some(disk_av.as_path()));
                                    if av.is_none() {
                                        missing_avatars.push(c.peer_id);
                                    }

                                    let (r, resp) = ui.allocate_exact_size(
                                        Vec2::new(ui.available_width(), 50.0),
                                        Sense::click(),
                                    );
                                    if resp.hovered() {
                                        ui.painter().rect_filled(
                                            r,
                                            CornerRadius::same(10),
                                            palette.surface_hover,
                                        );
                                    }
                                    let av_r = Rect::from_min_size(
                                        Pos2::new(r.min.x + 8.0, r.center().y - 18.0),
                                        Vec2::splat(36.0),
                                    );
                                    let mut av_ui =
                                        ui.new_child(egui::UiBuilder::new().max_rect(av_r));
                                    avatar_widget(
                                        &mut av_ui,
                                        AvatarSpec {
                                            peer_id: c.peer_id,
                                            title: &c.title,
                                            path: av,
                                            size: 36.0,
                                            online: c.online,
                                        },
                                        &mut app.image_cache,
                                        &palette,
                                    );
                                    ui.painter().text(
                                        Pos2::new(r.min.x + 54.0, r.min.y + 17.0),
                                        Align2::LEFT_CENTER,
                                        truncate_chars(&c.title, 30),
                                        font_semibold(13.0),
                                        palette.text,
                                    );
                                    let sub = if c.online {
                                        "online".to_owned()
                                    } else if let Some(ref u) = c.username {
                                        format!("@{u}")
                                    } else if let Some(ref p) = c.phone {
                                        format!("+{p}")
                                    } else {
                                        "Telegram contact".to_owned()
                                    };
                                    ui.painter().text(
                                        Pos2::new(r.min.x + 54.0, r.min.y + 34.0),
                                        Align2::LEFT_CENTER,
                                        sub,
                                        font_regular(11.5),
                                        if c.online {
                                            Color32::from_rgb(34, 197, 94)
                                        } else {
                                            palette.secondary
                                        },
                                    );
                                    if resp.clicked() {
                                        open_peer = Some(c.peer_id);
                                    }
                                }
                            });
                    }
                });

            if bg_resp.clicked()
                && !modal_rect
                    .contains(ui.input(|i| i.pointer.interact_pos().unwrap_or_default()))
            {
                close = true;
            }
        });

    for pid in missing_avatars {
        app.request_avatar_if_missing(pid, false);
    }
    if let Some(pid) = open_peer {
        app.drawer_modal = None;
        app.open_chat(pid, None);
    } else if close {
        app.drawer_modal = None;
    }
}

/// Real MTProto call history modal (`InputMessagesFilterPhoneCalls`).
fn show_calls_modal(app: &mut TeleFastApp, ui: &mut Ui) {
    let palette = app.palette.clone();
    let screen = ui.ctx().content_rect();
    let use_24h = app.settings.use_24h_time;
    let mut close = false;
    let mut open_peer: Option<i64> = None;

    egui::Area::new(egui::Id::new("telefast_calls_modal"))
        .order(Order::Foreground)
        .fixed_pos(screen.min)
        .show(ui.ctx(), |ui| {
            let (_, bg_resp) = ui.allocate_exact_size(screen.size(), Sense::click());
            ui.painter().rect_filled(screen, 0.0, palette.overlay);

            let modal_w = 420.0_f32.min(screen.width() - 36.0);
            let modal_h = 500.0_f32.min(screen.height() - 36.0);
            let modal_rect = Rect::from_center_size(screen.center(), Vec2::new(modal_w, modal_h));
            let mut m_ui = ui.new_child(egui::UiBuilder::new().max_rect(modal_rect));
            Frame::NONE
                .fill(palette.panel)
                .stroke(Stroke::new(1.0, palette.outline))
                .corner_radius(CornerRadius::same(16))
                .inner_margin(Margin::same(18))
                .show(&mut m_ui, |ui| {
                    ui.set_min_size(Vec2::new(modal_w - 36.0, modal_h - 36.0));
                    ui.horizontal(|ui| {
                        ui.add(Icon::Phone.image(palette.accent, 19.0));
                        ui.label(
                            RichText::new("Recent Calls")
                                .font(font_bold(16.0))
                                .color(palette.text),
                        );
                        ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                            if icon_button(
                                ui,
                                Icon::X,
                                16.0,
                                28.0,
                                palette.secondary,
                                palette.surface_hover,
                                "Close",
                            )
                            .clicked()
                            {
                                close = true;
                            }
                        });
                    });
                    ui.add_space(10.0);

                    if app.calls_loading && app.call_history.is_empty() {
                        ui.centered_and_justified(|ui| {
                            ui.label(
                                RichText::new("Loading call history…")
                                    .font(font_regular(13.0))
                                    .color(palette.secondary),
                            );
                        });
                    } else if app.call_history.is_empty() {
                        ui.centered_and_justified(|ui| {
                            ui.label(
                                RichText::new("No recent calls found")
                                    .font(font_regular(13.0))
                                    .color(palette.dim),
                            );
                        });
                    } else {
                        let calls = app.call_history.clone();
                        ScrollArea::vertical()
                            .id_salt("calls_modal_scroll")
                            .max_height((modal_h - 90.0).max(160.0))
                            .show(ui, |ui| {
                                for c in &calls {
                                    let av_path = app.paths.avatar_path(c.peer_id);
                                    let av = av_path.exists().then_some(av_path.as_path());
                                    let (r, resp) = ui.allocate_exact_size(
                                        Vec2::new(ui.available_width(), 52.0),
                                        Sense::click(),
                                    );
                                    if resp.hovered() {
                                        ui.painter().rect_filled(
                                            r,
                                            CornerRadius::same(10),
                                            palette.surface_hover,
                                        );
                                    }
                                    let av_r = Rect::from_min_size(
                                        Pos2::new(r.min.x + 8.0, r.center().y - 18.0),
                                        Vec2::splat(36.0),
                                    );
                                    let mut av_ui =
                                        ui.new_child(egui::UiBuilder::new().max_rect(av_r));
                                    avatar_widget(
                                        &mut av_ui,
                                        AvatarSpec {
                                            peer_id: c.peer_id,
                                            title: &c.peer_title,
                                            path: av,
                                            size: 36.0,
                                            online: false,
                                        },
                                        &mut app.image_cache,
                                        &palette,
                                    );

                                    ui.painter().text(
                                        Pos2::new(r.min.x + 54.0, r.min.y + 18.0),
                                        Align2::LEFT_CENTER,
                                        truncate_chars(&c.peer_title, 26),
                                        font_semibold(13.0),
                                        palette.text,
                                    );

                                    let dir = if c.missed {
                                        "Missed"
                                    } else if c.outgoing {
                                        "Outgoing"
                                    } else {
                                        "Incoming"
                                    };
                                    let kind = if c.video { "video call" } else { "call" };
                                    let dur = c
                                        .duration_secs
                                        .filter(|&d| d > 0)
                                        .map(|d| format!(" ({}m {:02}s)", d / 60, d % 60))
                                        .unwrap_or_default();
                                    ui.painter().text(
                                        Pos2::new(r.min.x + 54.0, r.min.y + 36.0),
                                        Align2::LEFT_CENTER,
                                        format!("{dir} {kind}{dur}"),
                                        font_regular(11.5),
                                        if c.missed {
                                            palette.danger
                                        } else {
                                            palette.secondary
                                        },
                                    );
                                    ui.painter().text(
                                        Pos2::new(r.max.x - 10.0, r.min.y + 18.0),
                                        Align2::RIGHT_CENTER,
                                        format_dialog_time(c.date, use_24h),
                                        font_regular(11.0),
                                        palette.dim,
                                    );
                                    if resp.clicked() {
                                        open_peer = Some(c.peer_id);
                                    }
                                }
                            });
                    }
                });

            if bg_resp.clicked()
                && !modal_rect
                    .contains(ui.input(|i| i.pointer.interact_pos().unwrap_or_default()))
            {
                close = true;
            }
        });

    if let Some(pid) = open_peer {
        app.drawer_modal = None;
        app.open_chat(pid, None);
    } else if close {
        app.drawer_modal = None;
    }
}
