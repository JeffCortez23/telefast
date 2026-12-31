use egui::{
    Align2, Color32, CornerRadius, Frame, Margin, Order, Pos2, Rect, RichText, ScrollArea, Sense,
    Stroke, Ui, Vec2,
};

use crate::emoji;
use crate::model::{BackendCommand, StickerItem};
use crate::platform;
use crate::theme::Icon;
use crate::ui::widgets::{font_medium, font_regular, font_semibold, truncate_chars};
use crate::ui::{PickerTab, StickerSection, TeleFastApp};

/// Floating Emoji & Sticker popover anchored cleanly above the composer toggle button.
///
/// Anti-error rule #5: Never close the popover on the same frame the toggle button
/// was clicked — outside click detection checks `!popover_rect.contains(pos) &&
/// !toggle_button_rect.contains(pos)` and skips closing when `just_opened` is true.
pub fn show_picker(
    app: &mut TeleFastApp,
    ui: &mut Ui,
    toggle_button_rect: Rect,
    just_opened: bool,
) {
    if !app.picker_open {
        return;
    }

    let palette = app.palette.clone();
    let popover_w = 348.0_f32;
    let popover_h = 372.0_f32;

    let screen = ui.ctx().content_rect();
    let x = (toggle_button_rect.max.x - popover_w).clamp(screen.min.x + 8.0, screen.max.x - popover_w - 8.0);
    let y = (toggle_button_rect.min.y - popover_h - 8.0).max(screen.min.y + 8.0);

    let mut inserted_emoji: Option<String> = None;
    let mut send_sticker: Option<StickerItem> = None;

    let area = egui::Area::new(egui::Id::new("telefast_emoji_sticker_picker"))
        .order(Order::Foreground)
        .fixed_pos(Pos2::new(x, y))
        .show(ui.ctx(), |ui| {
            Frame::NONE
                .fill(palette.panel)
                .stroke(Stroke::new(1.0, palette.outline))
                .corner_radius(CornerRadius::same(16))
                .inner_margin(Margin::same(10))
                .show(ui, |ui| {
                    ui.set_width(popover_w - 20.0);
                    ui.set_height(popover_h - 20.0);

                    // Top tab selector: Emoji | Stickers
                    ui.horizontal(|ui| {
                        let tab_w = (ui.available_width() - 6.0) * 0.5;
                        for (tab, icon, title) in [
                            (PickerTab::Emoji, Icon::Smile, "Emoji"),
                            (PickerTab::Stickers, Icon::Sticker, "Stickers"),
                        ] {
                            let active = app.picker_tab == tab;
                            let (rect, resp) =
                                ui.allocate_exact_size(Vec2::new(tab_w, 32.0), Sense::click());
                            let bg = if active {
                                palette.accent.gamma_multiply(0.18)
                            } else if resp.hovered() {
                                palette.surface_hover
                            } else {
                                Color32::TRANSPARENT
                            };
                            ui.painter().rect_filled(rect, CornerRadius::same(9), bg);
                            let fg = if active {
                                palette.accent
                            } else {
                                palette.secondary
                            };
                            let icon_r = Rect::from_center_size(
                                Pos2::new(rect.center().x - 28.0, rect.center().y),
                                Vec2::splat(16.0),
                            );
                            icon.image(fg, 16.0).paint_at(ui, icon_r);
                            ui.painter().text(
                                Pos2::new(rect.center().x - 14.0, rect.center().y),
                                Align2::LEFT_CENTER,
                                title,
                                font_semibold(12.5),
                                fg,
                            );
                            if resp.clicked() {
                                app.picker_tab = tab;
                            }
                        }
                    });

                    ui.add_space(6.0);
                    ui.separator();
                    ui.add_space(6.0);

                    match app.picker_tab {
                        PickerTab::Emoji => {
                            // Category strip
                            ui.horizontal(|ui| {
                                for (idx, cat) in emoji::CATEGORIES.iter().enumerate() {
                                    let active = app.emoji_category == idx;
                                    let (rect, resp) =
                                        ui.allocate_exact_size(Vec2::splat(34.0), Sense::click());
                                    if active {
                                        ui.painter().rect_filled(
                                            rect,
                                            CornerRadius::same(8),
                                            palette.accent.gamma_multiply(0.22),
                                        );
                                    } else if resp.hovered() {
                                        ui.painter().rect_filled(
                                            rect,
                                            CornerRadius::same(8),
                                            palette.surface_hover,
                                        );
                                    }
                                    let cell = Rect::from_center_size(rect.center(), Vec2::splat(20.0));
                                    emoji::paint_cluster(ui, cat.icon, cell);
                                    if resp.on_hover_text(cat.name).clicked() {
                                        app.emoji_category = idx;
                                    }
                                }
                            });

                            ui.add_space(6.0);

                            let cat = &emoji::CATEGORIES
                                [app.emoji_category.min(emoji::CATEGORIES.len() - 1)];
                            ui.label(
                                RichText::new(cat.name)
                                    .font(font_semibold(11.5))
                                    .color(palette.dim),
                            );
                            ui.add_space(4.0);

                            ScrollArea::vertical()
                                .id_salt("emoji_grid_scroll")
                                .max_height(ui.available_height())
                                .show(ui, |ui| {
                                    let cols = 8usize;
                                    let cell_side = 36.0_f32;
                                    for row in cat.emojis.chunks(cols) {
                                        ui.horizontal(|ui| {
                                            ui.spacing_mut().item_spacing.x = 3.0;
                                            for &cluster in row {
                                                let (rect, resp) = ui.allocate_exact_size(
                                                    Vec2::splat(cell_side),
                                                    Sense::click(),
                                                );
                                                if resp.hovered() {
                                                    ui.painter().rect_filled(
                                                        rect,
                                                        CornerRadius::same(8),
                                                        palette.surface_hover,
                                                    );
                                                }
                                                let emoji_r = Rect::from_center_size(
                                                    rect.center(),
                                                    Vec2::splat(24.0),
                                                );
                                                emoji::paint_cluster(ui, cluster, emoji_r);
                                                if resp.clicked() {
                                                    inserted_emoji = Some(cluster.to_owned());
                                                }
                                            }
                                        });
                                        ui.add_space(2.0);
                                    }
                                });
                        }
                        PickerTab::Stickers => {
                            // Horizontal chip bar: Favorites, Recent, Installed Packs
                            ScrollArea::horizontal()
                                .id_salt("sticker_pack_chips")
                                .scroll_bar_visibility(
                                    egui::scroll_area::ScrollBarVisibility::AlwaysHidden,
                                )
                                .show(ui, |ui| {
                                    ui.horizontal(|ui| {
                                        let mut chip = |ui: &mut Ui,
                                                        sec: StickerSection,
                                                        label: &str| {
                                            let active = app.sticker_section == sec;
                                            let btn = egui::Button::new(
                                                RichText::new(label)
                                                    .font(font_medium(11.5))
                                                    .color(if active {
                                                        palette.on_accent
                                                    } else {
                                                        palette.secondary
                                                    }),
                                            )
                                            .fill(if active {
                                                palette.accent
                                            } else {
                                                palette.surface
                                            })
                                            .stroke(Stroke::NONE)
                                            .corner_radius(CornerRadius::same(12));
                                            if ui.add(btn).clicked() {
                                                app.sticker_section = sec;
                                            }
                                        };

                                        chip(ui, StickerSection::Favorites, "⭐ Favorites");
                                        chip(ui, StickerSection::Recent, "🕒 Recent");
                                        let pack_chips: Vec<(usize, String)> = app
                                            .sticker_packs
                                            .iter()
                                            .enumerate()
                                            .map(|(i, p)| (i, truncate_chars(&p.title, 12)))
                                            .collect();
                                        for (idx, name) in pack_chips {
                                            chip(ui, StickerSection::Pack(idx), &name);
                                        }
                                    });
                                });

                            ui.add_space(8.0);

                            let stickers: Vec<StickerItem> = match app.sticker_section {
                                StickerSection::Favorites => app.favorite_stickers.clone(),
                                StickerSection::Recent => app.recent_stickers.clone(),
                                StickerSection::Pack(i) => app
                                    .sticker_packs
                                    .get(i)
                                    .map(|p| p.stickers.clone())
                                    .unwrap_or_default(),
                            };

                            if stickers.is_empty() {
                                ui.centered_and_justified(|ui| {
                                    ui.label(
                                        RichText::new("No stickers loaded in this section yet")
                                            .font(font_regular(12.5))
                                            .color(palette.dim),
                                    );
                                });
                            } else {
                                ScrollArea::vertical()
                                    .id_salt("sticker_grid_scroll")
                                    .max_height(ui.available_height())
                                    .show(ui, |ui| {
                                        let cols = 4usize;
                                        let cell_size = 74.0_f32;
                                        for row in stickers.chunks(cols) {
                                            ui.horizontal(|ui| {
                                                ui.spacing_mut().item_spacing.x = 6.0;
                                                for sticker in row {
                                                    let (rect, resp) = ui.allocate_exact_size(
                                                        Vec2::splat(cell_size),
                                                        Sense::click(),
                                                    );
                                                    if resp.hovered() {
                                                        ui.painter().rect_filled(
                                                            rect,
                                                            CornerRadius::same(10),
                                                            palette.surface_hover,
                                                        );
                                                    }
                                                    let img_r = rect.shrink(6.0);
                                                    if let Some(ref path) = sticker.local_path
                                                        && path.exists()
                                                    {
                                                        let uri = platform::file_uri(path);
                                                        app.image_cache.touch(&uri);
                                                        egui::Image::new(uri)
                                                            .shrink_to_fit()
                                                            .paint_at(ui, img_r);
                                                    } else if !sticker.emoji.is_empty() {
                                                        let em_r = Rect::from_center_size(
                                                            rect.center(),
                                                            Vec2::splat(34.0),
                                                        );
                                                        emoji::paint_cluster(
                                                            ui,
                                                            &sticker.emoji,
                                                            em_r,
                                                        );
                                                    }
                                                    if resp.clicked() {
                                                        send_sticker = Some(sticker.clone());
                                                    }
                                                }
                                            });
                                            ui.add_space(6.0);
                                        }
                                    });
                            }
                        }
                    }
                });
        });

    if let Some(em) = inserted_emoji {
        app.composer_text.push_str(&em);
    }
    if let Some(st) = send_sticker {
        if let Some(chat_id) = app.active_chat_id {
            let reply_to = app.replying_to.take().map(|m| m.id);
            let topic_id = app.active_topic_id;
            app.send_cmd(BackendCommand::SendSticker {
                chat_id,
                topic_id,
                sticker: st,
                reply_to,
                silent: false,
                schedule_date: None,
            });
        }
        app.picker_open = false;
        return;
    }

    // Outside click detection — strictly ignores toggle button rect AND opening frame!
    if !just_opened {
        let clicked_outside = ui.input(|i| {
            i.pointer.primary_clicked()
                && i.pointer.interact_pos().is_some_and(|p| {
                    !area.response.rect.contains(p) && !toggle_button_rect.contains(p)
                })
        });
        if clicked_outside {
            app.picker_open = false;
        }
    }
}
