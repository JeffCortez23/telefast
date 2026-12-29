use egui::{
    Align, Align2, Color32, CornerRadius, Frame, Layout, Margin, Order, Pos2, Rect, RichText,
    ScrollArea, Sense, Stroke, StrokeKind, Ui, Vec2,
};

use crate::model::{BackendCommand, ThemeMode};
use crate::theme::Icon;
use crate::ui::widgets::{
    AvatarSpec, avatar_widget, font_medium, font_regular, font_semibold, truncate_chars,
    unread_badge,
};
use crate::ui::{FolderSelection, TeleFastApp};

/// Left navigation rail (~68px) inspired by Telegram Desktop & ZapFast:
/// hamburger drawer, real Telegram folders with color emojis & unread counters,
/// archived folder toggle, theme switcher, and Settings.
pub fn show_rail(app: &mut TeleFastApp, ui: &mut Ui) {
    let palette = app.palette.clone();
    let mut drawer_btn_rect = Rect::NOTHING;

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
                drawer_btn_rect = rect;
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
                            // If folder title itself is purely an emoji (e.g. "👤", "🤖"),
                            // promote it to the primary folder icon so it isn't duplicated!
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
                if crate::ui::widgets::icon_button(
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
                if crate::ui::widgets::icon_button(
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

    if app.show_drawer {
        show_drawer_popover(app, ui, drawer_btn_rect);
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
        // Subtle active left indicator bar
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
        // Render folder emoticon in full color via fastframe-emoji!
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

    // Folder title label (EmojiPlugin automatically colors any emoji inside `label`!)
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

fn show_drawer_popover(app: &mut TeleFastApp, ui: &mut Ui, anchor_rect: Rect) {
    let palette = app.palette.clone();
    let pos = Pos2::new(anchor_rect.max.x + 8.0, anchor_rect.min.y);

    let area_resp = egui::Area::new(egui::Id::new("telefast_drawer_menu"))
        .order(Order::Foreground)
        .fixed_pos(pos)
        .show(ui.ctx(), |ui| {
            Frame::NONE
                .fill(palette.panel)
                .stroke(Stroke::new(1.0, palette.outline))
                .corner_radius(CornerRadius::same(14))
                .inner_margin(Margin::same(14))
                .show(ui, |ui| {
                    ui.set_width(236.0);

                    // Profile header with color emoji support in name!
                    if let Some(acct) = app.account.clone() {
                        ui.horizontal(|ui| {
                            avatar_widget(
                                ui,
                                AvatarSpec {
                                    peer_id: acct.id,
                                    title: &acct.display_name(),
                                    path: acct.avatar_path.as_deref(),
                                    size: 42.0,
                                    online: true,
                                },
                                &mut app.image_cache,
                                &palette,
                            );
                            ui.add_space(6.0);
                            ui.vertical(|ui| {
                                ui.label(
                                    RichText::new(acct.display_name())
                                        .font(font_semibold(14.0))
                                        .color(palette.text),
                                );
                                if let Some(ref un) = acct.username {
                                    ui.label(
                                        RichText::new(format!("@{un}"))
                                            .font(font_regular(12.0))
                                            .color(palette.secondary),
                                    );
                                }
                            });
                        });
                        ui.add_space(10.0);
                        ui.separator();
                        ui.add_space(6.0);
                    }

                    if drawer_item(ui, Icon::Bookmark, "Saved Messages", palette.text, &palette) {
                        if let Some(acct_id) = app.account.as_ref().map(|a| a.id) {
                            app.open_chat(acct_id, None);
                        }
                        app.show_drawer = false;
                    }
                    if drawer_item(ui, Icon::Archive, "Archived Chats", palette.text, &palette) {
                        app.selected_folder = FolderSelection::Archived;
                        app.active_forum_chat = None;
                        app.show_drawer = false;
                    }
                    if drawer_item(ui, Icon::Settings, "Settings", palette.text, &palette) {
                        app.show_settings = true;
                        app.show_drawer = false;
                    }

                    ui.add_space(6.0);
                    ui.separator();
                    ui.add_space(6.0);

                    if drawer_item(ui, Icon::LogOut, "Sign Out", palette.danger, &palette) {
                        app.show_drawer = false;
                        app.send_cmd(BackendCommand::SignOut);
                    }
                });
        });

    let clicked_outside = ui.input(|i| {
        i.pointer.primary_clicked()
            && i.pointer.interact_pos().is_some_and(|p| {
                !area_resp.response.rect.contains(p) && !anchor_rect.contains(p)
            })
    });
    if clicked_outside {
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
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(ui.available_width(), 34.0), Sense::click());
    if resp.hovered() {
        ui.painter()
            .rect(rect, CornerRadius::same(8), palette.surface_hover, Stroke::NONE, StrokeKind::Inside);
    }
    let icon_rect = Rect::from_center_size(Pos2::new(rect.min.x + 18.0, rect.center().y), Vec2::splat(16.0));
    icon.image(text_color, 16.0).paint_at(ui, icon_rect);
    ui.painter().text(
        Pos2::new(rect.min.x + 38.0, rect.center().y),
        Align2::LEFT_CENTER,
        label,
        font_medium(13.0),
        text_color,
    );
    resp.clicked()
}
