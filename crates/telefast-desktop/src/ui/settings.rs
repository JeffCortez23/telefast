use egui::{
    Align, Color32, CornerRadius, Frame, Layout, Margin, Order, Pos2, Rect, RichText, ScrollArea,
    Sense, Stroke, StrokeKind, Ui, Vec2,
};

use crate::emoji;
use crate::model::{AccentOverride, BackendCommand, EmojiSet, FontChoice, ThemeMode};
use crate::platform;
use crate::theme::Icon;
use crate::ui::widgets::{
    AvatarSpec, avatar_widget, font_bold, font_medium, font_regular, font_semibold, format_bytes,
    format_dialog_time, icon_button,
};
use crate::ui::{SettingsTab, TeleFastApp};

/// Complete ZapFast + official Telegram Desktop tabbed Settings modal:
/// Chat Settings (themes, ZapFast/Omarchy palettes, accent colors, message corners, 12h/24h,
/// fonts, zoom, layout), Stickers & Emoji (live hot-swappable emoji sets with 2x2 previews,
/// large emoji, auto-replace, keyword suggestions, quick reaction, sticker packs),
/// Messaging, Privacy & Active Devices (MTProto authorizations), Chat Folders,
/// Data & Storage, Shortcuts, and Account & About.
pub fn show_settings_modal(app: &mut TeleFastApp, ui: &mut Ui) {
    if !app.show_settings {
        return;
    }

    let palette = app.palette.clone();
    let screen = ui.ctx().content_rect();
    let mut close = false;
    let mut settings_changed = false;
    let mut font_changed = false;
    let mut theme_changed = false;
    let mut reload_themes = false;

    egui::Area::new(egui::Id::new("telefast_settings_modal"))
        .order(Order::Foreground)
        .fixed_pos(screen.min)
        .show(ui.ctx(), |ui| {
            let (_, bg_resp) = ui.allocate_exact_size(screen.size(), Sense::click());
            ui.painter().rect_filled(screen, 0.0, palette.overlay);

            let modal_w = 780.0_f32.min(screen.width() - 36.0);
            let modal_h = 650.0_f32.min(screen.height() - 36.0);
            let modal_rect = Rect::from_center_size(screen.center(), Vec2::new(modal_w, modal_h));

            let mut m_ui = ui.new_child(egui::UiBuilder::new().max_rect(modal_rect));
            Frame::NONE
                .fill(palette.panel)
                .stroke(Stroke::new(1.0, palette.outline))
                .corner_radius(CornerRadius::same(18))
                .inner_margin(Margin::ZERO)
                .show(&mut m_ui, |ui| {
                    ui.set_min_size(Vec2::new(modal_w, modal_h));

                    // Top modal title bar
                    Frame::NONE
                        .fill(palette.panel)
                        .inner_margin(Margin::symmetric(20, 14))
                        .show(ui, |ui| {
                            ui.horizontal(|ui| {
                                ui.add(Icon::Settings.image(palette.accent, 20.0));
                                ui.label(
                                    RichText::new("Settings")
                                        .font(font_bold(17.5))
                                        .color(palette.text),
                                );
                                ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                                    if icon_button(
                                        ui,
                                        Icon::X,
                                        18.0,
                                        30.0,
                                        palette.secondary,
                                        palette.surface_hover,
                                        "Close Settings (Esc)",
                                    )
                                    .clicked()
                                    {
                                        close = true;
                                    }
                                });
                            });
                        });

                    ui.painter().hline(
                        modal_rect.x_range(),
                        ui.cursor().top(),
                        Stroke::new(1.0, palette.outline),
                    );

                    // Split body: Left tab sidebar (194px) + Right scrollable content
                    let body_h = (modal_rect.max.y - ui.cursor().top()).max(220.0);
                    ui.horizontal(|ui| {
                        ui.spacing_mut().item_spacing.x = 0.0;

                        // Left navigation column
                        let nav_w = 196.0_f32;
                        Frame::NONE
                            .fill(palette.rail)
                            .inner_margin(Margin::same(12))
                            .show(ui, |ui| {
                                ui.set_min_size(Vec2::new(nav_w - 24.0, body_h - 24.0));
                                ui.set_max_width(nav_w - 24.0);
                                ui.vertical(|ui| {
                                    for (tab, icon, label) in [
                                        (SettingsTab::Appearance, Icon::Sun, "Chat Settings"),
                                        (
                                            SettingsTab::StickersAndEmoji,
                                            Icon::Smile,
                                            "Stickers & Emoji",
                                        ),
                                        (SettingsTab::Messaging, Icon::MessageCircle, "Messaging"),
                                        (
                                            SettingsTab::PrivacyAndSessions,
                                            Icon::Lock,
                                            "Privacy & Devices",
                                        ),
                                        (SettingsTab::Folders, Icon::Folder, "Chat Folders"),
                                        (SettingsTab::Storage, Icon::Archive, "Data & Storage"),
                                        (SettingsTab::Shortcuts, Icon::Info, "Shortcuts"),
                                        (SettingsTab::Account, Icon::User, "Account"),
                                    ] {
                                        if settings_nav_button(
                                            ui,
                                            icon,
                                            label,
                                            app.settings_tab == tab,
                                            &palette,
                                        ) {
                                            app.settings_tab = tab;
                                            if tab == SettingsTab::StickersAndEmoji
                                                && !app.emoji_previews_requested
                                            {
                                                app.emoji_previews_requested = true;
                                                app.send_cmd(BackendCommand::FetchEmojiPreviews);
                                            }
                                            if tab == SettingsTab::PrivacyAndSessions
                                                && app.active_sessions.is_empty()
                                                && !app.sessions_loading
                                            {
                                                app.sessions_loading = true;
                                                app.send_cmd(BackendCommand::LoadActiveSessions);
                                            }
                                        }
                                        ui.add_space(2.0);
                                    }

                                    ui.add_space(12.0);
                                    ui.separator();
                                    ui.add_space(10.0);

                                    // Compact profile preview pinned in left nav (color emojis!)
                                    if let Some(acct) = app.account.clone() {
                                        ui.horizontal(|ui| {
                                            avatar_widget(
                                                ui,
                                                AvatarSpec {
                                                    peer_id: acct.id,
                                                    title: &acct.display_name(),
                                                    path: acct.avatar_path.as_deref(),
                                                    size: 32.0,
                                                    online: true,
                                                },
                                                &mut app.image_cache,
                                                &palette,
                                            );
                                            ui.vertical(|ui| {
                                                ui.add(
                                                    egui::Label::new(
                                                        RichText::new(acct.display_name())
                                                            .font(font_semibold(12.0))
                                                            .color(palette.text),
                                                    )
                                                    .truncate()
                                                    .selectable(false),
                                                );
                                                if let Some(ref un) = acct.username {
                                                    ui.add(
                                                        egui::Label::new(
                                                            RichText::new(format!("@{un}"))
                                                                .font(font_regular(10.5))
                                                                .color(palette.dim),
                                                        )
                                                        .truncate()
                                                        .selectable(false),
                                                    );
                                                }
                                            });
                                        });
                                    }
                                });
                            });

                        // Vertical divider
                        let div_x = ui.cursor().left();
                        ui.painter().vline(
                            div_x,
                            ui.cursor().top()..=modal_rect.max.y,
                            Stroke::new(1.0, palette.outline),
                        );

                        // Right content pane (explicit vertical layout so ScrollArea never inherits horizontal!)
                        let content_w = (modal_w - nav_w).max(260.0);
                        Frame::NONE
                            .fill(palette.panel)
                            .inner_margin(Margin::same(20))
                            .show(ui, |ui| {
                                ui.vertical(|ui| {
                                    ui.set_min_size(Vec2::new(content_w - 40.0, body_h - 40.0));
                                    ui.set_max_width(content_w - 40.0);
                                    ScrollArea::vertical()
                                        .id_salt(("settings_tab_scroll", app.settings_tab as u8))
                                        .max_height(body_h - 40.0)
                                        .auto_shrink([false, false])
                                        .show(ui, |ui| {
                                            ui.vertical(|ui| {
                                                ui.set_width(content_w - 48.0);
                                                match app.settings_tab {
                                                    SettingsTab::Appearance => {
                                                        show_appearance_tab(
                                                            app,
                                                            ui,
                                                            &palette,
                                                            &mut theme_changed,
                                                            &mut font_changed,
                                                            &mut settings_changed,
                                                            &mut reload_themes,
                                                        );
                                                    }
                                                    SettingsTab::StickersAndEmoji => {
                                                        show_stickers_and_emoji_tab(
                                                            app,
                                                            ui,
                                                            &palette,
                                                            &mut settings_changed,
                                                        );
                                                    }
                                                    SettingsTab::Messaging => {
                                                        show_messaging_tab(
                                                            app,
                                                            ui,
                                                            &palette,
                                                            &mut settings_changed,
                                                        );
                                                    }
                                                    SettingsTab::PrivacyAndSessions => {
                                                        show_privacy_and_sessions_tab(
                                                            app,
                                                            ui,
                                                            &palette,
                                                            &mut settings_changed,
                                                        );
                                                    }
                                                    SettingsTab::Folders => {
                                                        show_folders_tab(app, ui, &palette);
                                                    }
                                                    SettingsTab::Storage => {
                                                        show_storage_tab(app, ui, &palette);
                                                    }
                                                    SettingsTab::Shortcuts => {
                                                        show_shortcuts_tab(ui, &palette);
                                                    }
                                                    SettingsTab::Account => {
                                                        show_account_tab(
                                                            app,
                                                            ui,
                                                            &palette,
                                                            &mut close,
                                                        );
                                                    }
                                                }
                                            });
                                        });
                                });
                            });
                    });
                });

            if bg_resp.clicked()
                && !modal_rect
                    .contains(ui.input(|i| i.pointer.interact_pos().unwrap_or_default()))
            {
                close = true;
            }
        });

    if reload_themes {
        app.reload_themes(ui.ctx());
    }
    if font_changed {
        app.apply_fonts(ui.ctx());
    }
    if theme_changed {
        app.apply_theme(ui.ctx());
    }
    if settings_changed {
        ui.ctx().set_zoom_factor(app.effective_zoom());
        app.persist_settings();
    }
    if close {
        app.show_settings = false;
    }
}

fn show_appearance_tab(
    app: &mut TeleFastApp,
    ui: &mut Ui,
    palette: &crate::theme::TeleFastPalette,
    theme_changed: &mut bool,
    font_changed: &mut bool,
    settings_changed: &mut bool,
    reload_themes: &mut bool,
) {
    section_heading(ui, "Theme Mode", palette);
    ui.add_space(8.0);

    let follows_omarchy = app.theme_catalog.follows_omarchy();
    ui.horizontal_wrapped(|ui| {
        for mode in ThemeMode::ALL {
            let active = app.settings.custom_theme.is_none() && app.settings.theme_mode == mode;
            let label = if mode == ThemeMode::FollowSystem && follows_omarchy {
                "Follow system (Omarchy)".to_owned()
            } else {
                mode.label().to_owned()
            };
            let btn = egui::Button::new(
                RichText::new(label)
                    .font(font_medium(12.5))
                    .color(if active {
                        palette.on_accent
                    } else {
                        palette.text
                    }),
            )
            .fill(if active {
                palette.accent
            } else {
                palette.surface
            })
            .stroke(Stroke::new(
                1.0,
                if active {
                    palette.accent
                } else {
                    palette.outline
                },
            ))
            .corner_radius(CornerRadius::same(10));
            if ui.add(btn).clicked() && !active {
                app.settings.custom_theme = None;
                app.settings.theme_mode = mode;
                *theme_changed = true;
                *settings_changed = true;
            }
        }
    });

    ui.add_space(14.0);
    section_heading(ui, "Accent Color", palette);
    ui.add_space(8.0);

    ui.horizontal_wrapped(|ui| {
        ui.spacing_mut().item_spacing = Vec2::new(8.0, 6.0);
        for accent in AccentOverride::ALL {
            let active = app.settings.accent_override == accent;
            let swatch = accent
                .rgb()
                .map_or(palette.accent, |(r, g, b)| Color32::from_rgb(r, g, b));
            let (rect, resp) = ui.allocate_exact_size(Vec2::new(72.0, 30.0), Sense::click());
            let bg = if active {
                swatch.gamma_multiply(0.22)
            } else if resp.hovered() {
                palette.surface_hover
            } else {
                palette.surface
            };
            ui.painter().rect(
                rect,
                CornerRadius::same(9),
                bg,
                Stroke::new(
                    1.0,
                    if active { swatch } else { palette.outline },
                ),
                StrokeKind::Inside,
            );
            ui.painter()
                .circle_filled(Pos2::new(rect.min.x + 13.0, rect.center().y), 5.5, swatch);
            ui.painter().text(
                Pos2::new(rect.min.x + 24.0, rect.center().y),
                egui::Align2::LEFT_CENTER,
                accent.label(),
                font_medium(11.5),
                if active { palette.text } else { palette.secondary },
            );
            if resp.clicked() && !active {
                app.settings.accent_override = accent;
                *theme_changed = true;
                *settings_changed = true;
            }
        }
    });

    ui.add_space(16.0);

    // ZapFast Color Presets & Custom JSON Palettes from `fastframe-theme::Catalog`
    ui.horizontal(|ui| {
        section_heading(ui, "Color Palettes (ZapFast Presets)", palette);
        ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
            if ui
                .add(
                    egui::Button::new(
                        RichText::new("Reload")
                            .font(font_medium(11.0))
                            .color(palette.secondary),
                    )
                    .fill(palette.surface)
                    .stroke(Stroke::new(1.0, palette.outline))
                    .corner_radius(CornerRadius::same(7)),
                )
                .clicked()
            {
                *reload_themes = true;
            }
            if ui
                .add(
                    egui::Button::new(
                        RichText::new("Themes Folder")
                            .font(font_medium(11.0))
                            .color(palette.secondary),
                    )
                    .fill(palette.surface)
                    .stroke(Stroke::new(1.0, palette.outline))
                    .corner_radius(CornerRadius::same(7)),
                )
                .clicked()
            {
                platform::open_detached(&app.paths.themes_dir);
            }
        });
    });
    ui.add_space(8.0);

    let presets: Vec<(String, String, Color32, Color32, Color32)> = app
        .theme_catalog
        .picker_themes()
        .map(|t| {
            (
                t.filename.clone(),
                fastframe_theme::display_name(&t.filename).to_owned(),
                t.palette.window,
                t.palette.panel,
                t.palette.accent,
            )
        })
        .collect();

    if presets.is_empty() {
        ui.label(
            RichText::new("Scanning palettes…")
                .font(font_regular(12.0))
                .color(palette.dim),
        );
    } else {
        ui.horizontal_wrapped(|ui| {
            ui.spacing_mut().item_spacing = Vec2::new(8.0, 8.0);
            for (filename, display, c_win, c_panel, c_accent) in presets {
                let active = app.settings.custom_theme.as_deref() == Some(filename.as_str());
                let (rect, resp) = ui.allocate_exact_size(Vec2::new(160.0, 36.0), Sense::click());
                let bg = if active {
                    palette.accent.gamma_multiply(0.18)
                } else if resp.hovered() {
                    palette.surface_hover
                } else {
                    palette.surface
                };
                let stroke = Stroke::new(
                    1.0,
                    if active {
                        palette.accent
                    } else {
                        palette.outline
                    },
                );
                ui.painter().rect(
                    rect,
                    CornerRadius::same(10),
                    bg,
                    stroke,
                    StrokeKind::Inside,
                );
                let cy = rect.center().y;
                ui.painter()
                    .circle_filled(Pos2::new(rect.min.x + 14.0, cy), 5.0, c_win);
                ui.painter()
                    .circle_filled(Pos2::new(rect.min.x + 25.0, cy), 5.0, c_panel);
                ui.painter()
                    .circle_filled(Pos2::new(rect.min.x + 36.0, cy), 5.0, c_accent);

                ui.painter().text(
                    Pos2::new(rect.min.x + 48.0, cy),
                    egui::Align2::LEFT_CENTER,
                    &display,
                    font_medium(12.0),
                    if active {
                        palette.accent
                    } else {
                        palette.text
                    },
                );

                if resp.clicked() && !active {
                    app.settings.custom_theme = Some(filename);
                    *theme_changed = true;
                    *settings_changed = true;
                }
            }
        });
    }

    ui.add_space(18.0);
    section_heading(ui, "Typography, Bubbles & Clock", palette);
    ui.add_space(10.0);

    // Interface Font
    ui.horizontal(|ui| {
        ui.label(
            RichText::new("Interface Font")
                .font(font_medium(13.0))
                .color(palette.text),
        );
        ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
            for choice in [FontChoice::System, FontChoice::Inter] {
                let active = app.settings.font_choice == choice;
                let btn = egui::Button::new(
                    RichText::new(choice.label())
                        .font(font_medium(12.0))
                        .color(if active {
                            palette.on_accent
                        } else {
                            palette.text
                        }),
                )
                .fill(if active {
                    palette.accent
                } else {
                    palette.surface
                })
                .stroke(Stroke::NONE)
                .corner_radius(CornerRadius::same(8));
                if ui.add(btn).clicked() && !active {
                    app.settings.font_choice = choice;
                    *font_changed = true;
                    *settings_changed = true;
                }
            }
        });
    });

    ui.add_space(10.0);

    // Time format (24h vs 12h AM/PM)
    ui.horizontal(|ui| {
        ui.label(
            RichText::new("Time Format")
                .font(font_medium(13.0))
                .color(palette.text),
        );
        ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
            for (is_24h, lbl) in [(false, "12-hour (2:05 PM)"), (true, "24-hour (14:05)")] {
                let active = app.settings.use_24h_time == is_24h;
                let btn = egui::Button::new(
                    RichText::new(lbl)
                        .font(font_medium(12.0))
                        .color(if active {
                            palette.on_accent
                        } else {
                            palette.text
                        }),
                )
                .fill(if active {
                    palette.accent
                } else {
                    palette.surface
                })
                .stroke(Stroke::NONE)
                .corner_radius(CornerRadius::same(8));
                if ui.add(btn).clicked() && !active {
                    app.settings.use_24h_time = is_24h;
                    *settings_changed = true;
                }
            }
        });
    });

    ui.add_space(10.0);

    // Message Font Size slider
    ui.horizontal(|ui| {
        ui.label(
            RichText::new(format!(
                "Message Text Size ({:.0} px)",
                app.settings.message_font_size
            ))
            .font(font_medium(13.0))
            .color(palette.text),
        );
        ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
            let slider = egui::Slider::new(&mut app.settings.message_font_size, 12.0..=20.0)
                .step_by(0.5)
                .show_value(false);
            if ui.add(slider).changed() {
                *settings_changed = true;
            }
        });
    });

    ui.add_space(10.0);

    // Message Corners slider (official Telegram Desktop setting!)
    ui.horizontal(|ui| {
        ui.label(
            RichText::new(format!(
                "Message Corners ({:.0} px)",
                app.settings.bubble_corner_radius
            ))
            .font(font_medium(13.0))
            .color(palette.text),
        );
        ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
            let slider = egui::Slider::new(&mut app.settings.bubble_corner_radius, 6.0..=18.0)
                .step_by(1.0)
                .show_value(false);
            if ui.add(slider).changed() {
                *settings_changed = true;
            }
        });
    });

    ui.add_space(10.0);

    // Interface Zoom
    ui.horizontal(|ui| {
        ui.label(
            RichText::new("Interface Zoom (Ctrl/Cmd + / −)")
                .font(font_medium(13.0))
                .color(palette.text),
        );
        ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
            if icon_button(
                ui,
                Icon::Plus,
                15.0,
                28.0,
                palette.text,
                palette.surface_hover,
                "Zoom in",
            )
            .clicked()
            {
                app.settings.zoom = (app.settings.zoom + 0.05).clamp(0.8, 1.5);
                *settings_changed = true;
            }
            ui.label(
                RichText::new(format!("{}%", (app.settings.zoom * 100.0).round() as i32))
                    .font(font_semibold(12.5))
                    .color(palette.accent),
            );
            if icon_button(
                ui,
                Icon::Minus,
                15.0,
                28.0,
                palette.text,
                palette.surface_hover,
                "Zoom out",
            )
            .clicked()
            {
                app.settings.zoom = (app.settings.zoom - 0.05).clamp(0.8, 1.5);
                *settings_changed = true;
            }
            if (app.settings.zoom - 1.0).abs() > 0.01
                && ui
                    .add(
                        egui::Button::new(
                            RichText::new("Reset")
                                .font(font_medium(11.5))
                                .color(palette.secondary),
                        )
                        .fill(Color32::TRANSPARENT)
                        .stroke(Stroke::NONE),
                    )
                    .clicked()
            {
                app.settings.zoom = 1.0;
                *settings_changed = true;
            }
        });
    });

    ui.add_space(16.0);
    section_heading(ui, "Chat Layout", palette);
    ui.add_space(8.0);

    if settings_toggle_row(
        ui,
        "Chat doodle wallpaper",
        "Subtle vector background pattern behind conversations",
        &mut app.settings.show_wallpaper,
        palette,
    ) {
        *settings_changed = true;
    }
    ui.add_space(8.0);
    if settings_toggle_row(
        ui,
        "Compact chat list",
        "Show denser rows with smaller avatars to fit more chats on screen",
        &mut app.settings.compact_chat_list,
        palette,
    ) {
        *settings_changed = true;
    }
    ui.add_space(8.0);
    if settings_toggle_row(
        ui,
        "Show unread badges",
        "Display unread message counts on folders and chat rows",
        &mut app.settings.show_unread_badges,
        palette,
    ) {
        *settings_changed = true;
    }
    ui.add_space(8.0);
    if settings_toggle_row(
        ui,
        "Show Archive in folder rail",
        "Display the Archived Chats shortcut in the left navigation rail",
        &mut app.settings.show_archived_in_rail,
        palette,
    ) {
        *settings_changed = true;
    }
}

/// Official Telegram Desktop-style "Stickers & Emoji" tab featuring the live
/// hot-swappable "Choose emoji set" selector (Mac, Android, Twemoji, JoyPixels, Facebook, System)
/// with authentic 2x2 preview icons, download progress bars, large emoji, auto-replace,
/// `:keyword` suggestions, quick reaction picker, and installed sticker packs.
fn show_stickers_and_emoji_tab(
    app: &mut TeleFastApp,
    ui: &mut Ui,
    palette: &crate::theme::TeleFastPalette,
    settings_changed: &mut bool,
) {
    section_heading(ui, "Choose Emoji Set", palette);
    ui.add_space(4.0);
    ui.label(
        RichText::new(
            "Switch emoji style live across chats, folders, reactions, and the picker — no restart required.",
        )
        .font(font_regular(12.0))
        .color(palette.secondary),
    );
    ui.add_space(10.0);

    Frame::NONE
        .fill(palette.surface)
        .stroke(Stroke::new(1.0, palette.outline))
        .corner_radius(CornerRadius::same(14))
        .inner_margin(Margin::same(8))
        .show(ui, |ui| {
            let mut select_set: Option<EmojiSet> = None;
            for (idx, set) in EmojiSet::ALL.iter().copied().enumerate() {
                if idx > 0 {
                    ui.add_space(3.0);
                }
                let is_current = app.settings.emoji_set == set;
                let downloaded = emoji::is_set_downloaded(set, &app.paths);
                let dl_progress = app.emoji_download_progress.get(&set).copied();

                let (row_rect, resp) =
                    ui.allocate_exact_size(Vec2::new(ui.available_width(), 56.0), Sense::click());
                let bg = if is_current {
                    palette.accent.gamma_multiply(0.14)
                } else if resp.hovered() {
                    palette.surface_hover
                } else {
                    Color32::TRANSPARENT
                };
                if bg != Color32::TRANSPARENT {
                    ui.painter()
                        .rect_filled(row_rect, CornerRadius::same(10), bg);
                }

                // Left 2x2 emoji preview tile (`😀 😉 😔 😨`, just like Telegram Desktop!)
                let preview_box = Rect::from_min_size(
                    Pos2::new(row_rect.min.x + 10.0, row_rect.center().y - 21.0),
                    Vec2::splat(42.0),
                );
                ui.painter().rect_filled(
                    preview_box,
                    CornerRadius::same(9),
                    palette.panel.gamma_multiply(0.8),
                );
                paint_emoji_set_preview_grid(ui, set, preview_box, app);

                // Middle title + status subtitle / download progress bar
                let text_x = preview_box.max.x + 12.0;
                ui.painter().text(
                    Pos2::new(text_x, row_rect.min.y + 18.0),
                    egui::Align2::LEFT_CENTER,
                    set.label(),
                    font_semibold(13.5),
                    palette.text,
                );

                if let Some(pct) = dl_progress {
                    let bar_w = (row_rect.max.x - text_x - 56.0).clamp(80.0, 220.0);
                    let bar_r = Rect::from_min_size(
                        Pos2::new(text_x, row_rect.min.y + 33.0),
                        Vec2::new(bar_w, 6.0),
                    );
                    ui.painter()
                        .rect_filled(bar_r, CornerRadius::same(3), palette.panel);
                    let fill_r = Rect::from_min_size(
                        bar_r.min,
                        Vec2::new(bar_w * pct.clamp(0.0, 1.0), 6.0),
                    );
                    ui.painter()
                        .rect_filled(fill_r, CornerRadius::same(3), palette.accent);
                    ui.painter().text(
                        Pos2::new(bar_r.max.x + 8.0, bar_r.center().y),
                        egui::Align2::LEFT_CENTER,
                        format!("{}%", (pct * 100.0).round() as i32),
                        font_medium(11.0),
                        palette.accent,
                    );
                } else {
                    let (subtitle, sub_color) = if is_current {
                        ("Current set".to_owned(), palette.accent)
                    } else if set.is_sprite_sheet() && downloaded {
                        ("Downloaded • Click to activate".to_owned(), palette.secondary)
                    } else {
                        (set.download_size_hint().to_owned(), palette.secondary)
                    };
                    ui.painter().text(
                        Pos2::new(text_x, row_rect.min.y + 37.0),
                        egui::Align2::LEFT_CENTER,
                        subtitle,
                        font_regular(11.8),
                        sub_color,
                    );
                }

                // Right Telegram-style circular radio indicator
                let radio_c = Pos2::new(row_rect.max.x - 22.0, row_rect.center().y);
                ui.painter().circle_stroke(
                    radio_c,
                    9.5,
                    Stroke::new(
                        1.8,
                        if is_current {
                            palette.accent
                        } else {
                            palette.dim
                        },
                    ),
                );
                if is_current {
                    ui.painter().circle_filled(radio_c, 5.0, palette.accent);
                }

                if resp.clicked() && dl_progress.is_none() {
                    select_set = Some(set);
                }
            }

            if let Some(set) = select_set {
                if emoji::is_set_downloaded(set, &app.paths) {
                    app.settings.emoji_set = set;
                    emoji::apply_emoji_set(ui.ctx(), set);
                    *settings_changed = true;
                } else {
                    app.emoji_download_progress.insert(set, 0.02);
                    app.send_cmd(BackendCommand::DownloadEmojiSet { set });
                }
            }
        });

    ui.add_space(18.0);
    section_heading(ui, "Emoji Behavior", palette);
    ui.add_space(8.0);

    if settings_toggle_row(
        ui,
        "Large emoji",
        "Render messages with 1–3 emojis larger without bubble borders",
        &mut app.settings.large_emoji,
        palette,
    ) {
        *settings_changed = true;
    }
    ui.add_space(8.0);
    if settings_toggle_row(
        ui,
        "Replace emoji automatically",
        "Convert :) :D <3 ;) :P and classic emoticons into emojis when pressing Space",
        &mut app.settings.replace_emoji_automatically,
        palette,
    ) {
        *settings_changed = true;
    }
    ui.add_space(8.0);
    if settings_toggle_row(
        ui,
        "Suggest emoji by keyword",
        "Show quick suggestions above the composer when typing :fire, :heart, :amor, etc.",
        &mut app.settings.suggest_emoji_by_keyword,
        palette,
    ) {
        *settings_changed = true;
    }

    ui.add_space(16.0);
    section_heading(ui, "Quick Reaction", palette);
    ui.add_space(6.0);
    ui.label(
        RichText::new("Your preferred reaction placed first in message context menus:")
            .font(font_regular(12.0))
            .color(palette.secondary),
    );
    ui.add_space(8.0);
    ui.horizontal_wrapped(|ui| {
        ui.spacing_mut().item_spacing = Vec2::new(6.0, 6.0);
        for &em in emoji::QUICK_REACTIONS {
            let active = app.settings.quick_reaction == em;
            let (rect, resp) = ui.allocate_exact_size(Vec2::splat(38.0), Sense::click());
            let bg = if active {
                palette.accent.gamma_multiply(0.24)
            } else if resp.hovered() {
                palette.surface_hover
            } else {
                palette.surface
            };
            ui.painter().rect(
                rect,
                CornerRadius::same(10),
                bg,
                Stroke::new(
                    1.0,
                    if active {
                        palette.accent
                    } else {
                        palette.outline
                    },
                ),
                StrokeKind::Inside,
            );
            let cell = Rect::from_center_size(rect.center(), Vec2::splat(22.0));
            emoji::paint_cluster(ui, em, cell);
            if resp.clicked() && !active {
                app.settings.quick_reaction = em.to_owned();
                *settings_changed = true;
            }
        }
    });

    ui.add_space(18.0);
    section_heading(
        ui,
        &format!("Installed Sticker Packs ({})", app.sticker_packs.len()),
        palette,
    );
    ui.add_space(8.0);

    if app.sticker_packs.is_empty() {
        ui.label(
            RichText::new("Sticker packs load automatically after initial dialog sync.")
                .font(font_regular(12.0))
                .color(palette.dim),
        );
    } else {
        Frame::NONE
            .fill(palette.surface)
            .stroke(Stroke::new(1.0, palette.outline))
            .corner_radius(CornerRadius::same(12))
            .inner_margin(Margin::same(12))
            .show(ui, |ui| {
                for (i, pack) in app.sticker_packs.iter().enumerate() {
                    if i > 0 {
                        ui.add_space(6.0);
                    }
                    ui.horizontal(|ui| {
                        ui.label(
                            RichText::new(&pack.title)
                                .font(font_medium(12.5))
                                .color(palette.text),
                        );
                        ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                            ui.label(
                                RichText::new(format!("{} stickers", pack.stickers.len()))
                                    .font(font_regular(11.5))
                                    .color(palette.dim),
                            );
                        });
                    });
                }
            });
    }
}

fn paint_emoji_set_preview_grid(
    ui: &mut Ui,
    set: EmojiSet,
    box_rect: Rect,
    app: &mut TeleFastApp,
) {
    const PREVIEW_CLUSTERS: [&str; 4] = ["😀", "😉", "😔", "😨"];
    let pad = 3.0_f32;
    let cell_side = (box_rect.width() - pad * 3.0) * 0.5;
    for (idx, (&hex, &cluster)) in emoji::PREVIEW_HEXES
        .iter()
        .zip(PREVIEW_CLUSTERS.iter())
        .enumerate()
    {
        let col = (idx % 2) as f32;
        let row = (idx / 2) as f32;
        let cell = Rect::from_min_size(
            Pos2::new(
                box_rect.min.x + pad + col * (cell_side + pad),
                box_rect.min.y + pad + row * (cell_side + pad),
            ),
            Vec2::splat(cell_side),
        );
        if set != EmojiSet::System {
            let preview_path = app.paths.emoji_preview_path(set.slug(), hex);
            if preview_path.exists() {
                let uri = platform::file_uri(&preview_path);
                app.image_cache.touch(&uri);
                egui::Image::new(uri).shrink_to_fit().paint_at(ui, cell);
                continue;
            }
        }
        // Fallback while preview thumbnails finish fetching (or for System set).
        emoji::paint_cluster(ui, cluster, cell);
    }
}

fn show_messaging_tab(
    app: &mut TeleFastApp,
    ui: &mut Ui,
    palette: &crate::theme::TeleFastPalette,
    settings_changed: &mut bool,
) {
    section_heading(ui, "Sending & Composer", palette);
    ui.add_space(10.0);

    if settings_toggle_row(
        ui,
        "Enter sends message",
        "When disabled, press Ctrl/Cmd + Enter to send and Enter for a new line",
        &mut app.settings.enter_sends,
        palette,
    ) {
        *settings_changed = true;
    }
    ui.add_space(10.0);
    if settings_toggle_row(
        ui,
        "Double-click message to reply",
        "Quickly reply to any message bubble by double-clicking it",
        &mut app.settings.double_click_to_reply,
        palette,
    ) {
        *settings_changed = true;
    }
    ui.add_space(10.0);
    if settings_toggle_row(
        ui,
        "Show web link previews",
        "Display rich link preview cards inside messages containing URLs",
        &mut app.settings.show_link_previews,
        palette,
    ) {
        *settings_changed = true;
    }

    ui.add_space(18.0);
    section_heading(ui, "Automatic Media Pre-caching", palette);
    ui.add_space(10.0);

    if settings_toggle_row(
        ui,
        "Auto-download photos & stickers",
        "Automatically pre-cache photo and sticker previews when opening a chat",
        &mut app.settings.auto_download_media,
        palette,
    ) {
        *settings_changed = true;
    }

    ui.add_space(10.0);
    ui.horizontal(|ui| {
        ui.label(
            RichText::new("Max previews pre-cached per chat")
                .font(font_medium(13.0))
                .color(palette.text),
        );
        ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
            for limit in [50usize, 28, 12] {
                let active = app.settings.auto_download_limit == limit;
                let btn = egui::Button::new(
                    RichText::new(limit.to_string())
                        .font(font_medium(12.0))
                        .color(if active {
                            palette.on_accent
                        } else {
                            palette.text
                        }),
                )
                .fill(if active {
                    palette.accent
                } else {
                    palette.surface
                })
                .stroke(Stroke::NONE)
                .corner_radius(CornerRadius::same(8));
                if ui.add(btn).clicked() && !active {
                    app.settings.auto_download_limit = limit;
                    *settings_changed = true;
                }
            }
        });
    });
}

fn show_privacy_and_sessions_tab(
    app: &mut TeleFastApp,
    ui: &mut Ui,
    palette: &crate::theme::TeleFastPalette,
    settings_changed: &mut bool,
) {
    section_heading(ui, "Privacy & Read Behavior", palette);
    ui.add_space(10.0);

    if settings_toggle_row(
        ui,
        "Send read receipts automatically",
        "Disable to read incoming conversations without marking them as read",
        &mut app.settings.auto_mark_read,
        palette,
    ) {
        *settings_changed = true;
    }
    ui.add_space(10.0);
    if settings_toggle_row(
        ui,
        "Send typing indicator",
        "Notify the other person while you are typing in the message box",
        &mut app.settings.send_typing_status,
        palette,
    ) {
        *settings_changed = true;
    }
    ui.add_space(10.0);
    if settings_toggle_row(
        ui,
        "Confirm before deleting messages",
        "Ask for confirmation before deleting any message from a conversation",
        &mut app.settings.confirm_delete_message,
        palette,
    ) {
        *settings_changed = true;
    }

    ui.add_space(18.0);
    ui.horizontal(|ui| {
        section_heading(
            ui,
            &format!("Active Devices ({})", app.active_sessions.len()),
            palette,
        );
        ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
            if ui
                .add(
                    egui::Button::new(
                        RichText::new(if app.sessions_loading {
                            "Loading…"
                        } else {
                            "Refresh"
                        })
                        .font(font_medium(11.5))
                        .color(palette.accent),
                    )
                    .fill(palette.surface)
                    .stroke(Stroke::new(1.0, palette.outline))
                    .corner_radius(CornerRadius::same(7)),
                )
                .clicked()
                && !app.sessions_loading
            {
                app.sessions_loading = true;
                app.send_cmd(BackendCommand::LoadActiveSessions);
            }
        });
    });
    ui.add_space(8.0);

    if app.active_sessions.is_empty() {
        Frame::NONE
            .fill(palette.surface)
            .stroke(Stroke::new(1.0, palette.outline))
            .corner_radius(CornerRadius::same(12))
            .inner_margin(Margin::same(14))
            .show(ui, |ui| {
                ui.label(
                    RichText::new(if app.sessions_loading {
                        "Fetching active Telegram sessions…"
                    } else {
                        "Click Refresh to load active Telegram sessions on your account."
                    })
                    .font(font_regular(12.5))
                    .color(palette.secondary),
                );
            });
    } else {
        let mut terminate_hash: Option<i64> = None;
        let use_24h = app.settings.use_24h_time;
        for s in &app.active_sessions {
            Frame::NONE
                .fill(palette.surface)
                .stroke(Stroke::new(
                    1.0,
                    if s.current {
                        palette.accent.gamma_multiply(0.7)
                    } else {
                        palette.outline
                    },
                ))
                .corner_radius(CornerRadius::same(11))
                .inner_margin(Margin::symmetric(12, 10))
                .show(ui, |ui| {
                    ui.horizontal(|ui| {
                        ui.vertical(|ui| {
                            ui.horizontal(|ui| {
                                ui.label(
                                    RichText::new(if s.device_model.is_empty() {
                                        &s.app_name
                                    } else {
                                        &s.device_model
                                    })
                                    .font(font_semibold(13.0))
                                    .color(palette.text),
                                );
                                if s.current {
                                    Frame::NONE
                                        .fill(palette.accent.gamma_multiply(0.2))
                                        .corner_radius(CornerRadius::same(6))
                                        .inner_margin(Margin::symmetric(6, 2))
                                        .show(ui, |ui| {
                                            ui.label(
                                                RichText::new("Current")
                                                    .font(font_semibold(10.5))
                                                    .color(palette.accent),
                                            );
                                        });
                                }
                            });
                            ui.label(
                                RichText::new(format!(
                                    "{} {} • {} {}",
                                    s.app_name, s.app_version, s.platform, s.system_version
                                ))
                                .font(font_regular(11.5))
                                .color(palette.secondary),
                            );
                            ui.label(
                                RichText::new(format!(
                                    "{} • {} • Active {}",
                                    s.country,
                                    s.ip,
                                    format_dialog_time(s.date_active, use_24h)
                                ))
                                .font(font_regular(11.0))
                                .color(palette.dim),
                            );
                        });
                        if !s.current {
                            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                                if ui
                                    .add(
                                        egui::Button::new(
                                            RichText::new("Terminate")
                                                .font(font_medium(11.5))
                                                .color(palette.danger),
                                        )
                                        .fill(palette.danger.gamma_multiply(0.14))
                                        .stroke(Stroke::NONE)
                                        .corner_radius(CornerRadius::same(7)),
                                    )
                                    .clicked()
                                {
                                    terminate_hash = Some(s.hash);
                                }
                            });
                        }
                    });
                });
            ui.add_space(6.0);
        }
        if let Some(hash) = terminate_hash {
            app.send_cmd(BackendCommand::TerminateSession { hash });
        }
    }
}

fn show_folders_tab(app: &TeleFastApp, ui: &mut Ui, palette: &crate::theme::TeleFastPalette) {
    section_heading(
        ui,
        &format!("Synced Telegram Chat Folders ({})", app.folders.len()),
        palette,
    );
    ui.add_space(6.0);
    ui.label(
        RichText::new(
            "Folders are synced directly from your Telegram account and filter chats in the left rail.",
        )
        .font(font_regular(12.0))
        .color(palette.secondary),
    );
    ui.add_space(10.0);

    if app.folders.is_empty() {
        Frame::NONE
            .fill(palette.surface)
            .stroke(Stroke::new(1.0, palette.outline))
            .corner_radius(CornerRadius::same(12))
            .inner_margin(Margin::same(14))
            .show(ui, |ui| {
                ui.label(
                    RichText::new("No custom Telegram chat folders configured on this account.")
                        .font(font_regular(12.5))
                        .color(palette.secondary),
                );
            });
        return;
    }

    for folder in &app.folders {
        let total_chats = app.dialogs.iter().filter(|d| folder.matches(d)).count();
        let unread: i32 = app
            .dialogs
            .iter()
            .filter(|d| folder.matches(d))
            .map(|d| d.unread_count)
            .sum();

        let mut tags = Vec::new();
        if folder.contacts {
            tags.push("Contacts");
        }
        if folder.non_contacts {
            tags.push("Non-contacts");
        }
        if folder.groups {
            tags.push("Groups");
        }
        if folder.broadcasts {
            tags.push("Channels");
        }
        if folder.bots {
            tags.push("Bots");
        }
        if folder.exclude_muted {
            tags.push("Excl. muted");
        }
        if folder.exclude_read {
            tags.push("Excl. read");
        }
        if folder.exclude_archived {
            tags.push("Excl. archived");
        }

        Frame::NONE
            .fill(palette.surface)
            .stroke(Stroke::new(1.0, palette.outline))
            .corner_radius(CornerRadius::same(12))
            .inner_margin(Margin::symmetric(12, 10))
            .show(ui, |ui| {
                ui.horizontal(|ui| {
                    if let Some(ref em) = folder.emoticon
                        && !em.trim().is_empty()
                    {
                        let (r, _) = ui.allocate_exact_size(Vec2::splat(22.0), Sense::hover());
                        emoji::paint_cluster(ui, em.trim(), r);
                    }
                    ui.vertical(|ui| {
                        ui.horizontal(|ui| {
                            ui.label(
                                RichText::new(&folder.title)
                                    .font(font_semibold(13.5))
                                    .color(palette.text),
                            );
                            ui.label(
                                RichText::new(format!("• {total_chats} chats"))
                                    .font(font_regular(12.0))
                                    .color(palette.secondary),
                            );
                            if unread > 0 {
                                ui.label(
                                    RichText::new(format!("({unread} unread)"))
                                        .font(font_medium(11.5))
                                        .color(palette.accent),
                                );
                            }
                        });
                        if !tags.is_empty() {
                            ui.label(
                                RichText::new(tags.join(" · "))
                                    .font(font_regular(11.0))
                                    .color(palette.dim),
                            );
                        }
                    });
                });
            });
        ui.add_space(6.0);
    }
}

fn show_storage_tab(app: &mut TeleFastApp, ui: &mut Ui, palette: &crate::theme::TeleFastPalette) {
    let (avatars_b, media_b, stickers_b, emoji_b, db_b) = app.paths.storage_breakdown();
    let total_cache = avatars_b + media_b + stickers_b + emoji_b;

    section_heading(ui, "Local Storage Breakdown", palette);
    ui.add_space(10.0);

    Frame::NONE
        .fill(palette.surface)
        .stroke(Stroke::new(1.0, palette.outline))
        .corner_radius(CornerRadius::same(12))
        .inner_margin(Margin::same(14))
        .show(ui, |ui| {
            for (label, bytes) in [
                ("Profile Avatars", avatars_b),
                ("Photos & Media", media_b),
                ("Stickers (PNG cache)", stickers_b),
                ("Downloaded Emoji Sets", emoji_b),
                ("SQLite WAL Archive", db_b),
            ] {
                ui.horizontal(|ui| {
                    ui.label(
                        RichText::new(label)
                            .font(font_medium(13.0))
                            .color(palette.text),
                    );
                    ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                        ui.label(
                            RichText::new(format_bytes(bytes))
                                .font(font_semibold(12.5))
                                .color(palette.secondary),
                        );
                    });
                });
                ui.add_space(6.0);
            }
            ui.separator();
            ui.add_space(6.0);
            ui.horizontal(|ui| {
                ui.label(
                    RichText::new("Total Local Cache")
                        .font(font_bold(13.5))
                        .color(palette.text),
                );
                ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                    ui.label(
                        RichText::new(format_bytes(total_cache))
                            .font(font_bold(13.5))
                            .color(palette.accent),
                    );
                });
            });
        });

    ui.add_space(14.0);
    ui.horizontal_wrapped(|ui| {
        if ui
            .add(
                egui::Button::new(
                    RichText::new("Open Cache Folder")
                        .font(font_medium(12.5))
                        .color(palette.text),
                )
                .fill(palette.surface)
                .stroke(Stroke::new(1.0, palette.outline))
                .corner_radius(CornerRadius::same(9)),
            )
            .clicked()
        {
            platform::open_detached(&app.paths.cache_dir);
        }

        if ui
            .add(
                egui::Button::new(
                    RichText::new("Clear Media Cache")
                        .font(font_medium(12.5))
                        .color(palette.danger),
                )
                .fill(palette.danger.gamma_multiply(0.14))
                .stroke(Stroke::NONE)
                .corner_radius(CornerRadius::same(9)),
            )
            .clicked()
        {
            app.image_cache.clear_all(ui.ctx());
            app.send_cmd(BackendCommand::ClearMediaCache);
        }

        if emoji_b > 0
            && ui
                .add(
                    egui::Button::new(
                        RichText::new("Clear Emoji Sets")
                            .font(font_medium(12.5))
                            .color(palette.secondary),
                    )
                    .fill(palette.surface)
                    .stroke(Stroke::new(1.0, palette.outline))
                    .corner_radius(CornerRadius::same(9)),
                )
                .clicked()
        {
            app.send_cmd(BackendCommand::ClearEmojiSetsCache);
        }
    });

    ui.add_space(18.0);
    section_heading(ui, "Directories", palette);
    ui.add_space(8.0);

    for (title, path) in [
        ("Downloads Folder", &app.paths.downloads_dir),
        ("Cache Directory", &app.paths.cache_dir),
        ("Data & Session Directory", &app.paths.data_dir),
    ] {
        Frame::NONE
            .fill(palette.surface)
            .stroke(Stroke::new(1.0, palette.outline))
            .corner_radius(CornerRadius::same(10))
            .inner_margin(Margin::symmetric(12, 9))
            .show(ui, |ui| {
                ui.horizontal(|ui| {
                    ui.vertical(|ui| {
                        ui.label(
                            RichText::new(title)
                                .font(font_semibold(12.0))
                                .color(palette.text),
                        );
                        ui.label(
                            RichText::new(path.display().to_string())
                                .font(font_regular(11.0))
                                .color(palette.dim),
                        );
                    });
                    ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                        if ui
                            .add(
                                egui::Button::new(
                                    RichText::new("Open")
                                        .font(font_medium(11.5))
                                        .color(palette.accent),
                                )
                                .fill(Color32::TRANSPARENT)
                                .stroke(Stroke::NONE),
                            )
                            .clicked()
                        {
                            platform::open_detached(path);
                        }
                    });
                });
            });
        ui.add_space(6.0);
    }
}

fn show_shortcuts_tab(ui: &mut Ui, palette: &crate::theme::TeleFastPalette) {
    let mod_key = if cfg!(target_os = "macos") {
        "Cmd"
    } else {
        "Ctrl"
    };

    section_heading(ui, "Keyboard & Mouse Shortcuts", palette);
    ui.add_space(10.0);

    let rows = [
        (format!("{mod_key} + K / F"), "Focus chat search"),
        (format!("{mod_key} + ,"), "Open or close Settings"),
        (format!("{mod_key} + + / ="), "Zoom in interface"),
        (format!("{mod_key} + −"), "Zoom out interface"),
        (format!("{mod_key} + 0"), "Reset zoom to 100%"),
        (
            "Esc".to_owned(),
            "Close modal, cancel reply/edit, or exit active chat",
        ),
        (
            "Tab".to_owned(),
            "Accept first :keyword emoji suggestion in composer",
        ),
        (
            "Double-click".to_owned(),
            "Quick-reply to a message bubble",
        ),
        (
            "Enter".to_owned(),
            "Send message (when Enter sends is enabled)",
        ),
        ("Shift + Enter".to_owned(), "Insert new line in composer"),
    ];

    Frame::NONE
        .fill(palette.surface)
        .stroke(Stroke::new(1.0, palette.outline))
        .corner_radius(CornerRadius::same(12))
        .inner_margin(Margin::same(14))
        .show(ui, |ui| {
            for (idx, (keys, desc)) in rows.iter().enumerate() {
                if idx > 0 {
                    ui.add_space(6.0);
                }
                ui.horizontal(|ui| {
                    ui.label(
                        RichText::new(*desc)
                            .font(font_regular(12.5))
                            .color(palette.text),
                    );
                    ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                        Frame::NONE
                            .fill(palette.panel)
                            .stroke(Stroke::new(1.0, palette.outline))
                            .corner_radius(CornerRadius::same(6))
                            .inner_margin(Margin::symmetric(8, 3))
                            .show(ui, |ui| {
                                ui.label(
                                    RichText::new(keys)
                                        .font(font_semibold(11.5))
                                        .color(palette.accent),
                                );
                            });
                    });
                });
            }
        });
}

fn show_account_tab(
    app: &mut TeleFastApp,
    ui: &mut Ui,
    palette: &crate::theme::TeleFastPalette,
    close: &mut bool,
) {
    section_heading(ui, "Signed-In Account", palette);
    ui.add_space(10.0);

    if let Some(acct) = app.account.clone() {
        Frame::NONE
            .fill(palette.surface)
            .stroke(Stroke::new(1.0, palette.outline))
            .corner_radius(CornerRadius::same(14))
            .inner_margin(Margin::same(16))
            .show(ui, |ui| {
                ui.horizontal(|ui| {
                    avatar_widget(
                        ui,
                        AvatarSpec {
                            peer_id: acct.id,
                            title: &acct.display_name(),
                            path: acct.avatar_path.as_deref(),
                            size: 58.0,
                            online: true,
                        },
                        &mut app.image_cache,
                        palette,
                    );
                    ui.add_space(10.0);
                    ui.vertical(|ui| {
                        ui.label(
                            RichText::new(acct.display_name())
                                .font(font_bold(16.0))
                                .color(palette.text),
                        );
                        if let Some(ref un) = acct.username
                            && ui
                                .add(
                                    egui::Button::new(
                                        RichText::new(format!("@{un}  (click to copy)"))
                                            .font(font_medium(12.5))
                                            .color(palette.accent),
                                    )
                                    .fill(Color32::TRANSPARENT)
                                    .stroke(Stroke::NONE),
                                )
                                .clicked()
                        {
                            ui.ctx().copy_text(format!("@{un}"));
                            app.show_toast(format!("Copied @{un}"), false);
                        }
                        if let Some(ref ph) = acct.phone {
                            ui.label(
                                RichText::new(format!("Phone: +{ph}"))
                                    .font(font_regular(12.0))
                                    .color(palette.secondary),
                            );
                        }
                        ui.label(
                            RichText::new(format!("User ID: {}", acct.id))
                                .font(font_regular(11.5))
                                .color(palette.dim),
                        );
                    });
                });

                ui.add_space(14.0);
                ui.horizontal(|ui| {
                    if ui
                        .add(
                            egui::Button::new(
                                RichText::new("Open Saved Messages")
                                    .font(font_medium(12.5))
                                    .color(palette.text),
                            )
                            .fill(palette.panel)
                            .stroke(Stroke::new(1.0, palette.outline))
                            .corner_radius(CornerRadius::same(9)),
                        )
                        .clicked()
                    {
                        app.open_chat(acct.id, None);
                        *close = true;
                    }
                    ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                        if ui
                            .add(
                                egui::Button::new(
                                    RichText::new("Sign Out")
                                        .font(font_semibold(12.5))
                                        .color(palette.danger),
                                )
                                .fill(palette.danger.gamma_multiply(0.14))
                                .stroke(Stroke::NONE)
                                .corner_radius(CornerRadius::same(9)),
                            )
                            .clicked()
                        {
                            *close = true;
                            app.send_cmd(BackendCommand::SignOut);
                        }
                    });
                });
            });
    }

    ui.add_space(18.0);
    section_heading(ui, "About TeleFast & Runtime Diagnostics", palette);
    ui.add_space(8.0);

    let ffmpeg_status = match platform::find_ffmpeg() {
        Some(p) => format!("Detected ({})", p.display()),
        None => "Not installed (static sticker fallback active)".to_owned(),
    };
    let omarchy_status = if app.theme_catalog.follows_omarchy() {
        "Active (live theme sync)"
    } else {
        "Inactive (OS dark/light mode)"
    };

    Frame::NONE
        .fill(palette.surface)
        .stroke(Stroke::new(1.0, palette.outline))
        .corner_radius(CornerRadius::same(12))
        .inner_margin(Margin::same(14))
        .show(ui, |ui| {
            ui.label(
                RichText::new(format!("TeleFast v{}", env!("CARGO_PKG_VERSION")))
                    .font(font_bold(14.0))
                    .color(palette.text),
            );
            ui.add_space(4.0);
            ui.label(
                RichText::new("Native cross-platform Telegram client • Rust Edition 2024 • MTProto")
                    .font(font_regular(12.0))
                    .color(palette.secondary),
            );
            ui.add_space(8.0);
            ui.label(
                RichText::new(format!(
                    "Loaded chats: {} • Folders: {} • Active emoji set: {}",
                    app.dialogs.len(),
                    app.folders.len(),
                    app.settings.emoji_set.label()
                ))
                .font(font_regular(11.5))
                .color(palette.dim),
            );
            ui.label(
                RichText::new(format!("Desktop theme: {omarchy_status}"))
                    .font(font_regular(11.5))
                    .color(palette.dim),
            );
            ui.label(
                RichText::new(format!("Video stickers (ffmpeg): {ffmpeg_status}"))
                    .font(font_regular(11.5))
                    .color(palette.dim),
            );
        });
}

fn settings_nav_button(
    ui: &mut Ui,
    icon: Icon,
    label: &str,
    active: bool,
    palette: &crate::theme::TeleFastPalette,
) -> bool {
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(ui.available_width(), 34.0), Sense::click());
    let bg = if active {
        palette.accent.gamma_multiply(0.18)
    } else if resp.hovered() {
        palette.surface_hover
    } else {
        Color32::TRANSPARENT
    };
    if bg != Color32::TRANSPARENT {
        ui.painter()
            .rect_filled(rect, CornerRadius::same(9), bg);
    }
    let fg = if active {
        palette.accent
    } else {
        palette.text
    };
    let icon_r = Rect::from_center_size(
        Pos2::new(rect.min.x + 17.0, rect.center().y),
        Vec2::splat(16.0),
    );
    icon.image(fg, 16.0).paint_at(ui, icon_r);
    ui.painter().text(
        Pos2::new(rect.min.x + 34.0, rect.center().y),
        egui::Align2::LEFT_CENTER,
        label,
        if active {
            font_semibold(12.8)
        } else {
            font_medium(12.8)
        },
        fg,
    );
    resp.clicked()
}

fn section_heading(ui: &mut Ui, title: &str, palette: &crate::theme::TeleFastPalette) {
    ui.label(
        RichText::new(title.to_ascii_uppercase())
            .font(font_semibold(11.0))
            .color(palette.dim),
    );
}

fn settings_toggle_row(
    ui: &mut Ui,
    title: &str,
    subtitle: &str,
    value: &mut bool,
    palette: &crate::theme::TeleFastPalette,
) -> bool {
    let mut changed = false;
    ui.horizontal(|ui| {
        ui.vertical(|ui| {
            ui.label(
                RichText::new(title)
                    .font(font_medium(13.0))
                    .color(palette.text),
            );
            ui.label(
                RichText::new(subtitle)
                    .font(font_regular(11.5))
                    .color(palette.secondary),
            );
        });
        ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
            if toggle_switch(ui, value, palette) {
                changed = true;
            }
        });
    });
    changed
}

fn toggle_switch(ui: &mut Ui, on: &mut bool, palette: &crate::theme::TeleFastPalette) -> bool {
    let desired = Vec2::new(40.0, 22.0);
    let (rect, resp) = ui.allocate_exact_size(desired, Sense::click());
    if resp.clicked() {
        *on = !*on;
    }
    let bg = if *on {
        palette.accent
    } else {
        palette.surface_active
    };
    ui.painter()
        .rect_filled(rect, CornerRadius::same(11), bg);
    let knob_x = if *on {
        rect.max.x - 11.0
    } else {
        rect.min.x + 11.0
    };
    ui.painter()
        .circle_filled(Pos2::new(knob_x, rect.center().y), 8.5, Color32::WHITE);
    resp.clicked()
}
