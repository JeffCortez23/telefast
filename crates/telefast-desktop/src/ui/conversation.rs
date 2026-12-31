use std::path::PathBuf;

use egui::{
    Align, Color32, CornerRadius, Frame, Layout, Margin, Order, Pos2, Rect, RichText, ScrollArea,
    Sense, Stroke, StrokeKind, TextEdit, Ui, Vec2,
};

use crate::emoji;
use crate::model::{BackendCommand, BackendEvent, ChatMessage, MediaKind, PeerKindTag};
use crate::platform;
use crate::theme::Icon;
use crate::ui::widgets::{
    AvatarSpec, avatar_color, avatar_widget, date_separator_pill, font_bold, font_medium,
    font_regular, font_semibold, format_bytes, format_date_separator, format_dialog_time,
    format_time_hm, icon_button, local_day_key, paint_bubble_with_tail, service_message_pill,
    truncate_chars,
};
use crate::ui::{LightboxImage, TeleFastApp, picker};
use crate::wallpaper;

/// Main conversation workspace: header, pinned banner, doodle canvas, tailed message
/// bubbles, photos/stickers/jumbo emojis, composer with attachments & picker,
/// collapsible info/links panel, lightbox viewer, and forward destination modal.
pub fn show_conversation_area(app: &mut TeleFastApp, ui: &mut Ui) {
    let palette = app.palette.clone();

    // Collapsible right-side Info & Shared Links panel.
    if app.show_info_panel
        && let Some(chat_id) = app.active_chat_id
    {
        show_info_side_panel(app, ui, chat_id);
    }

    egui::CentralPanel::default()
        .frame(Frame::NONE.fill(palette.chat_bg))
        .show(ui, |ui| {
            let Some(chat_id) = app.active_chat_id else {
                show_empty_conversation(app, ui);
                return;
            };

            let dialog = app
                .dialogs
                .iter()
                .find(|d| d.peer_id == chat_id)
                .cloned();
            let topic_title = app.active_topic_id.and_then(|tid| {
                app.forum_topics
                    .get(&chat_id)
                    .and_then(|list| list.iter().find(|t| t.id == tid))
                    .map(|t| t.title.clone())
            });

            // 1. Conversation Header Bar (56px)
            show_conversation_header(app, ui, chat_id, dialog.as_ref(), topic_title.as_deref());

            // 2. Optional in-chat search bar
            if app.in_chat_search_open {
                Frame::NONE
                    .fill(palette.panel)
                    .stroke(Stroke::new(1.0, palette.outline))
                    .inner_margin(Margin::symmetric(14, 6))
                    .show(ui, |ui| {
                        ui.horizontal(|ui| {
                            ui.add(Icon::Search.image(palette.dim, 15.0));
                            ui.add(
                                TextEdit::singleline(&mut app.in_chat_search_query)
                                    .hint_text("Filter messages in this conversation…")
                                    .frame(Frame::NONE)
                                    .desired_width(ui.available_width() - 32.0)
                                    .font(font_regular(13.0)),
                            );
                            if icon_button(
                                ui,
                                Icon::X,
                                15.0,
                                24.0,
                                palette.secondary,
                                palette.surface_hover,
                                "Close search",
                            )
                            .clicked()
                            {
                                app.in_chat_search_open = false;
                                app.in_chat_search_query.clear();
                            }
                        });
                    });
            }

            // 3. Pinned Message Banner
            if let Some(pinned) = app.pinned_messages.get(&chat_id).cloned() {
                show_pinned_banner(app, ui, chat_id, &pinned);
            }

            // 4. Bottom Composer Panel (reserve space first so messages scroll cleanly above it)
            let mut emoji_toggle_rect = Rect::NOTHING;
            let mut picker_just_opened = false;

            egui::Panel::bottom("telefast_composer_panel")
                .resizable(false)
                .show_separator_line(false)
                .frame(
                    Frame::NONE
                        .fill(palette.panel)
                        .stroke(Stroke::new(1.0, palette.outline))
                        .inner_margin(Margin::symmetric(14, 10)),
                )
                .show(ui, |ui| {
                    let (rect, opened) = show_composer(app, ui, chat_id);
                    emoji_toggle_rect = rect;
                    picker_just_opened = opened;
                });

            // 5. Scrollable Conversation Canvas with procedural doodle wallpaper
            let canvas_rect = ui.available_rect_before_wrap();
            ui.painter().rect_filled(canvas_rect, 0.0, palette.chat_bg);
            if app.settings.show_wallpaper {
                wallpaper::paint_doodle_wallpaper(
                    ui.painter(),
                    canvas_rect,
                    palette.dark,
                    palette.accent,
                );
            }

            show_messages_stream(app, ui, chat_id, canvas_rect);

            // 6. Floating Emoji / Sticker Picker Popover (Anti-error #5)
            picker::show_picker(app, ui, emoji_toggle_rect, picker_just_opened);
        });

    // 7. Lightbox Image Viewer Modal
    if app.lightbox.is_some() {
        show_lightbox_modal(app, ui);
    }

    // 8. Native Forward Destination Modal
    if app.forwarding_msg.is_some() {
        show_forward_modal(app, ui);
    }

    // 9. Optional Delete Confirmation Modal
    if app.confirm_delete_msg.is_some() {
        show_confirm_delete_modal(app, ui);
    }
}

fn show_empty_conversation(app: &TeleFastApp, ui: &mut Ui) {
    let palette = &app.palette;
    let rect = ui.max_rect();
    ui.painter().rect_filled(rect, 0.0, palette.chat_bg);
    if app.settings.show_wallpaper {
        wallpaper::paint_doodle_wallpaper(ui.painter(), rect, palette.dark, palette.accent);
    }

    ui.centered_and_justified(|ui| {
        Frame::NONE
            .fill(palette.panel.gamma_multiply(0.92))
            .stroke(Stroke::new(1.0, palette.outline))
            .corner_radius(CornerRadius::same(16))
            .inner_margin(Margin::symmetric(24, 14))
            .show(ui, |ui| {
                ui.label(
                    RichText::new("Select a conversation to start messaging")
                        .font(font_medium(14.0))
                        .color(palette.secondary),
                );
            });
    });
}

fn show_conversation_header(
    app: &mut TeleFastApp,
    ui: &mut Ui,
    chat_id: i64,
    dialog: Option<&crate::model::DialogSummary>,
    topic_title: Option<&str>,
) {
    let palette = app.palette.clone();
    let title = dialog
        .map(|d| d.title.as_str())
        .unwrap_or("Conversation");
    let full_title = match topic_title {
        Some(t) => format!("{title}  /  # {t}"),
        None => title.to_owned(),
    };
    let subtitle = match dialog {
        Some(d) if d.online => "online".to_owned(),
        Some(d) if d.members_count.is_some() => {
            format!("{} members", d.members_count.unwrap_or(0))
        }
        Some(d) if d.username.is_some() => format!("@{}", d.username.as_deref().unwrap_or("")),
        Some(d) if d.peer_kind == PeerKindTag::Channel => "Channel".to_owned(),
        Some(d) if d.peer_kind == PeerKindTag::Group => "Group".to_owned(),
        _ => "Telegram".to_owned(),
    };
    let subtitle_color = if dialog.is_some_and(|d| d.online) {
        Color32::from_rgb(34, 197, 94)
    } else {
        palette.secondary
    };

    Frame::NONE
        .fill(palette.panel)
        .stroke(Stroke::new(1.0, palette.outline))
        .inner_margin(Margin::symmetric(16, 8))
        .show(ui, |ui| {
            ui.set_min_height(40.0);
            ui.horizontal(|ui| {
                let header_avatar = dialog.and_then(|d| d.avatar_path.as_deref());
                app.request_avatar_if_missing(chat_id, header_avatar.is_some());
                avatar_widget(
                    ui,
                    AvatarSpec {
                        peer_id: chat_id,
                        title,
                        path: header_avatar,
                        size: 38.0,
                        online: dialog.is_some_and(|d| d.online),
                    },
                    &mut app.image_cache,
                    &palette,
                );
                ui.add_space(6.0);
                ui.vertical(|ui| {
                    ui.add(
                        egui::Label::new(
                            RichText::new(full_title)
                                .font(font_semibold(14.5))
                                .color(palette.text),
                        )
                        .truncate()
                        .selectable(false),
                    );
                    ui.label(
                        RichText::new(subtitle)
                            .font(font_regular(12.0))
                            .color(subtitle_color),
                    );
                });

                ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                    let info_tint = if app.show_info_panel {
                        palette.accent
                    } else {
                        palette.secondary
                    };
                    if icon_button(
                        ui,
                        Icon::Info,
                        19.0,
                        34.0,
                        info_tint,
                        palette.surface_hover,
                        "Chat info & shared links",
                    )
                    .clicked()
                    {
                        app.show_info_panel = !app.show_info_panel;
                        if app.show_info_panel {
                            app.send_cmd(BackendCommand::LoadPeerLinks { chat_id });
                        }
                    }

                    let search_tint = if app.in_chat_search_open {
                        palette.accent
                    } else {
                        palette.secondary
                    };
                    if icon_button(
                        ui,
                        Icon::Search,
                        18.0,
                        34.0,
                        search_tint,
                        palette.surface_hover,
                        "Search in chat",
                    )
                    .clicked()
                    {
                        app.in_chat_search_open = !app.in_chat_search_open;
                        if !app.in_chat_search_open {
                            app.in_chat_search_query.clear();
                        }
                    }
                });
            });
        });
}

fn show_pinned_banner(
    app: &mut TeleFastApp,
    ui: &mut Ui,
    chat_id: i64,
    pinned: &ChatMessage,
) {
    let palette = app.palette.clone();
    let preview = if !pinned.text.trim().is_empty() {
        truncate_chars(&pinned.text.replace('\n', " "), 90)
    } else {
        match &pinned.media {
            MediaKind::Photo { .. } => "📷 Photo".to_owned(),
            MediaKind::Sticker { emoji, .. } => format!("{emoji} Sticker"),
            MediaKind::Document { file_name, .. } => format!("📎 {file_name}"),
            _ => "Pinned message".to_owned(),
        }
    };

    Frame::NONE
        .fill(palette.surface)
        .stroke(Stroke::new(1.0, palette.outline))
        .inner_margin(Margin::symmetric(16, 6))
        .show(ui, |ui| {
            ui.horizontal(|ui| {
                // Vertical amber accent bar
                let (bar_r, _) = ui.allocate_exact_size(Vec2::new(3.0, 28.0), Sense::hover());
                ui.painter()
                    .rect_filled(bar_r, CornerRadius::same(2), palette.accent);
                ui.add_space(6.0);

                let text_resp = ui
                    .vertical(|ui| {
                        ui.label(
                            RichText::new("Pinned Message")
                                .font(font_semibold(11.5))
                                .color(palette.accent),
                        );
                        ui.add(
                            egui::Label::new(
                                RichText::new(preview)
                                    .font(font_regular(12.5))
                                    .color(palette.text),
                            )
                            .truncate()
                            .selectable(false),
                        );
                    })
                    .response
                    .interact(Sense::click());
                if text_resp.clicked() {
                    app.highlight_msg_id = Some(pinned.id);
                }

                ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                    if icon_button(
                        ui,
                        Icon::X,
                        15.0,
                        26.0,
                        palette.secondary,
                        palette.surface_hover,
                        "Unpin message",
                    )
                    .clicked()
                    {
                        app.send_cmd(BackendCommand::UnpinMessage {
                            chat_id,
                            msg_id: pinned.id,
                        });
                    }
                });
            });
        });
}

fn show_messages_stream(app: &mut TeleFastApp, ui: &mut Ui, chat_id: i64, canvas_rect: Rect) {
    let palette = app.palette.clone();
    let key = (chat_id, app.active_topic_id);
    let all_msgs = app.messages.get(&key).cloned().unwrap_or_default();
    let has_more = app.has_more_messages.get(&key).copied().unwrap_or(true);
    let is_loading_older = app.loading_older.contains(&key);
    let msg_font_size = app.settings.message_font_size;
    let bubble_radius = (app.settings.bubble_corner_radius.round() as u8).clamp(6, 18);
    let use_24h = app.settings.use_24h_time;
    let large_emoji = app.settings.large_emoji;
    let show_link_previews = app.settings.show_link_previews;
    let double_click_to_reply = app.settings.double_click_to_reply;
    let quick_reaction = app.settings.quick_reaction.clone();
    let is_group = app
        .dialogs
        .iter()
        .find(|d| d.peer_id == chat_id)
        .is_some_and(|d| d.peer_kind != PeerKindTag::User);

    let filter = app.in_chat_search_query.trim().to_ascii_lowercase();
    let messages: Vec<&ChatMessage> = if filter.is_empty() {
        all_msgs.iter().collect()
    } else {
        all_msgs
            .iter()
            .filter(|m| {
                m.text.to_ascii_lowercase().contains(&filter)
                    || m.sender_name.to_ascii_lowercase().contains(&filter)
            })
            .collect()
    };

    let mut action_reply: Option<ChatMessage> = None;
    let mut action_edit: Option<ChatMessage> = None;
    let mut action_forward: Option<(i64, i32)> = None;
    let mut action_delete: Option<(i64, i32)> = None;
    let mut action_cmd: Option<BackendCommand> = None;
    let mut action_download_media: Option<(i64, i32)> = None;
    let mut preview_requests: Vec<(i64, i32, bool)> = Vec::new();
    let mut action_lightbox: Option<LightboxImage> = None;
    let mut action_save_media: Option<(i64, i32, String)> = None;
    let mut action_load_more: Option<i32> = None;

    let stick = app.stick_to_bottom;
    let jump_bottom = app.scroll_to_bottom_now;
    let scroll_resp = ScrollArea::vertical()
        .id_salt(("msg_scroll", chat_id, app.active_topic_id))
        .stick_to_bottom(true)
        .animated(!jump_bottom)
        .auto_shrink([false, false])
        .show(ui, |ui| {
            Frame::NONE
                .inner_margin(Margin::symmetric(18, 12))
                .show(ui, |ui| {
                    ui.set_min_width(ui.available_width());

                    if has_more && filter.is_empty() && !messages.is_empty() {
                        ui.vertical_centered(|ui| {
                            if is_loading_older {
                                ui.label(
                                    RichText::new("Loading older messages…")
                                        .font(font_medium(12.0))
                                        .color(palette.accent),
                                );
                            } else {
                                let load_btn = egui::Button::new(
                                    RichText::new("Load older messages")
                                        .font(font_medium(12.0))
                                        .color(palette.secondary),
                                )
                                .fill(palette.panel.gamma_multiply(0.9))
                                .stroke(Stroke::new(1.0, palette.outline))
                                .corner_radius(CornerRadius::same(12));
                                if ui.add(load_btn).clicked() {
                                    action_load_more = Some(messages[0].id);
                                }
                            }
                        });
                        ui.add_space(10.0);
                    }

                    let mut prev_day: Option<(i16, i8, i8)> = None;
                    let max_bubble_w = (ui.available_width() * 0.68).clamp(240.0, 560.0);

                    for (idx, msg) in messages.iter().enumerate() {
                        let day = local_day_key(msg.date);
                        if prev_day != Some(day) && msg.date > 0 {
                            date_separator_pill(ui, &format_date_separator(msg.date), &palette);
                            prev_day = Some(day);
                        }

                        // Centered service message pill (e.g. join/leave/add/remove/pin/call)
                        if msg.is_service {
                            let label = if msg.text.trim().is_empty() {
                                "Service message"
                            } else {
                                msg.text.as_str()
                            };
                            let resp = service_message_pill(ui, label, &palette);
                            attach_message_context_menu(
                                &resp,
                                msg,
                                chat_id,
                                &quick_reaction,
                                &mut action_reply,
                                &mut action_edit,
                                &mut action_forward,
                                &mut action_delete,
                                &mut action_cmd,
                                &mut action_save_media,
                            );
                            continue;
                        }

                        // Grouping logic: same sender within 5 minutes (never across service messages)
                        let same_as_prev = idx > 0
                            && !messages[idx - 1].is_service
                            && messages[idx - 1].outgoing == msg.outgoing
                            && messages[idx - 1].sender_id == msg.sender_id
                            && (msg.date - messages[idx - 1].date).abs() < 300
                            && local_day_key(messages[idx - 1].date) == day;
                        let same_as_next = idx + 1 < messages.len()
                            && !messages[idx + 1].is_service
                            && messages[idx + 1].outgoing == msg.outgoing
                            && messages[idx + 1].sender_id == msg.sender_id
                            && (messages[idx + 1].date - msg.date).abs() < 300
                            && local_day_key(messages[idx + 1].date) == day;

                        let show_sender = is_group && !msg.outgoing && !same_as_prev;
                        let has_tail = !same_as_next;

                        ui.add_space(if same_as_prev { 2.0 } else { 8.0 });

                        let is_highlighted = app.highlight_msg_id == Some(msg.id);
                        let is_sticker = matches!(msg.media, MediaKind::Sticker { .. });
                        let jumbo = if large_emoji
                            && matches!(msg.media, MediaKind::None)
                            && msg.reply_to_id.is_none()
                            && msg.forwarded_from.is_none()
                        {
                            emoji::jumbo_clusters(&msg.text)
                        } else {
                            None
                        };

                        let row_layout = Layout::top_down(if msg.outgoing {
                            Align::Max
                        } else {
                            Align::Min
                        });

                        ui.with_layout(row_layout, |ui| {
                            if is_sticker {
                                let resp = render_borderless_sticker(
                                    ui,
                                    msg,
                                    use_24h,
                                    &mut app.image_cache,
                                    &palette,
                                );
                                attach_message_context_menu(
                                    &resp,
                                    msg,
                                    chat_id,
                                    &quick_reaction,
                                    &mut action_reply,
                                    &mut action_edit,
                                    &mut action_forward,
                                    &mut action_delete,
                                    &mut action_cmd,
                                    &mut action_save_media,
                                );
                                return;
                            }

                            if let Some(clusters) = jumbo {
                                let resp =
                                    render_jumbo_emoji_msg(ui, msg, &clusters, use_24h, &palette);
                                attach_message_context_menu(
                                    &resp,
                                    msg,
                                    chat_id,
                                    &quick_reaction,
                                    &mut action_reply,
                                    &mut action_edit,
                                    &mut action_forward,
                                    &mut action_delete,
                                    &mut action_cmd,
                                    &mut action_save_media,
                                );
                                return;
                            }

                            // Standard message bubble painted with custom epaint::Mesh tail!
                            let fill = if msg.outgoing {
                                palette.bubble_out
                            } else {
                                palette.bubble_in
                            };
                            let text_color = if msg.outgoing {
                                palette.bubble_out_text
                            } else {
                                palette.bubble_in_text
                            };
                            let border = if is_highlighted {
                                Some(palette.accent)
                            } else if !palette.dark && !msg.outgoing {
                                Some(palette.outline)
                            } else {
                                None
                            };

                            // Measure footer metadata + exact content width first so EVERY bubble
                            // (incoming, outgoing, photo, reply, or short word) shrink-wraps tightly
                            // to its content just like ZapFast — zero stretched empty space!
                            let time_text = format_time_hm(msg.date, use_24h);
                            let mut meta_parts = Vec::new();
                            if let Some(views) = msg.views {
                                meta_parts.push(format!("{views} views"));
                            }
                            if msg.edited {
                                meta_parts.push("edited".to_owned());
                            }
                            meta_parts.push(time_text);
                            let meta_str = meta_parts.join(" · ");
                            let meta_galley = ui.painter().layout_no_wrap(
                                meta_str,
                                font_regular(10.5),
                                palette.dim,
                            );
                            let check_w = if msg.outgoing { 16.0 } else { 0.0 };
                            let min_footer_w = meta_galley.size().x + check_w + 4.0;

                            let is_photo_bubble = matches!(
                                msg.media,
                                MediaKind::Photo { .. } | MediaKind::Video { .. }
                            ) || matches!(
                                &msg.media,
                                MediaKind::Document { mime_type, .. }
                                    if mime_type.starts_with("image/")
                            );
                            let pad_x: i8 = if is_photo_bubble { 5 } else { 11 };
                            let pad_y: i8 = if is_photo_bubble { 5 } else { 7 };
                            let inner_cap_w = (max_bubble_w - f32::from(pad_x) * 2.0).max(160.0);

                            let has_text = !msg.text.trim().is_empty();
                            let has_media = !matches!(msg.media, MediaKind::None);
                            let text_galley_opt = has_text.then(|| {
                                ui.painter().layout(
                                    msg.text.clone(),
                                    font_regular(msg_font_size),
                                    text_color,
                                    inner_cap_w,
                                )
                            });
                            let text_w = text_galley_opt.as_ref().map_or(0.0, |g| g.size().x);
                            let is_single_line_text = text_galley_opt
                                .as_ref()
                                .is_some_and(|g| g.rows.len() <= 1 && !msg.text.contains('\n'));

                            // Inline timestamp next to short single-line text (ZapFast style!)
                            let inline_footer = has_text
                                && !has_media
                                && msg.reactions.is_empty()
                                && is_single_line_text
                                && (text_w + 10.0 + min_footer_w <= inner_cap_w);

                            let mut needed_w = if inline_footer {
                                text_w + 10.0 + min_footer_w
                            } else {
                                text_w.max(min_footer_w)
                            };

                            if show_sender {
                                let sg = ui.painter().layout_no_wrap(
                                    msg.sender_name.clone(),
                                    font_semibold(12.5),
                                    palette.text,
                                );
                                needed_w = needed_w.max(sg.size().x);
                            }
                            if let Some(ref fwd) = msg.forwarded_from {
                                let fg = ui.painter().layout_no_wrap(
                                    format!("Forwarded from {fwd}"),
                                    font_medium(11.5),
                                    palette.accent,
                                );
                                needed_w = needed_w.max(fg.size().x);
                            }
                            if msg.reply_to_id.is_some() {
                                let preview = msg
                                    .reply_preview
                                    .as_deref()
                                    .unwrap_or("Replied message");
                                let rg = ui.painter().layout_no_wrap(
                                    truncate_chars(preview, 68),
                                    font_regular(11.5),
                                    palette.secondary,
                                );
                                // Reply box padding (16) + accent bar (2.5) + spacing (8)
                                needed_w = needed_w.max(rg.size().x + 28.0);
                            }
                            match &msg.media {
                                MediaKind::Photo { width, height, .. }
                                | MediaKind::Video { width, height, .. } => {
                                    let ps = compute_photo_display_size(*width, *height, inner_cap_w);
                                    needed_w = needed_w.max(ps.x);
                                }
                                MediaKind::Document { mime_type, .. }
                                    if mime_type.starts_with("image/") =>
                                {
                                    let ps = compute_photo_display_size(320, 240, inner_cap_w);
                                    needed_w = needed_w.max(ps.x);
                                }
                                MediaKind::Audio { .. } | MediaKind::Document { .. } => {
                                    needed_w = needed_w.max(240.0_f32.min(inner_cap_w));
                                }
                                MediaKind::WebPage { .. } if show_link_previews => {
                                    needed_w = needed_w.max(230.0_f32.min(inner_cap_w));
                                }
                                _ => {}
                            }
                            if !msg.reactions.is_empty() {
                                let rx_w: f32 = msg
                                    .reactions
                                    .iter()
                                    .map(|r| 44.0 + r.count.to_string().len() as f32 * 7.0)
                                    .sum();
                                needed_w = needed_w.max(rx_w);
                            }

                            let bubble_inner_w = needed_w.clamp(min_footer_w, inner_cap_w);

                            // Measure & draw bubble contents on a deferred paint layer so we paint
                            // the exact `epaint::Mesh` bubble behind the content.
                            let bg_idx = ui.painter().add(egui::Shape::Noop);
                            let mut media_resp_for_menu: Option<egui::Response> = None;
                            let bubble_resp = Frame::NONE
                                .inner_margin(Margin::symmetric(pad_x, pad_y))
                                .show(ui, |ui| {
                                    ui.set_width(bubble_inner_w);
                                    ui.vertical(|ui| {
                                        ui.set_width(bubble_inner_w);
                                        if show_sender {
                                            let sender_col =
                                                avatar_color(msg.sender_id.unwrap_or(msg.id as i64));
                                            ui.horizontal(|ui| {
                                                if is_photo_bubble {
                                                    ui.add_space(4.0);
                                                }
                                                ui.label(
                                                    RichText::new(&msg.sender_name)
                                                        .font(font_semibold(12.5))
                                                        .color(sender_col),
                                                );
                                            });
                                            ui.add_space(2.0);
                                        }

                                        if let Some(ref fwd) = msg.forwarded_from {
                                            ui.horizontal(|ui| {
                                                if is_photo_bubble {
                                                    ui.add_space(4.0);
                                                }
                                                ui.label(
                                                    RichText::new(format!("Forwarded from {fwd}"))
                                                        .font(font_medium(11.5))
                                                        .italics()
                                                        .color(palette.accent),
                                                );
                                            });
                                            ui.add_space(2.0);
                                        }

                                        if let Some(rid) = msg.reply_to_id {
                                            let preview = msg
                                                .reply_preview
                                                .as_deref()
                                                .unwrap_or("Replied message");
                                            Frame::NONE
                                                .fill(palette.accent.gamma_multiply(0.12))
                                                .corner_radius(CornerRadius::same(6))
                                                .inner_margin(Margin::symmetric(8, 4))
                                                .show(ui, |ui| {
                                                    ui.set_max_width((bubble_inner_w - 16.0).max(60.0));
                                                    ui.horizontal(|ui| {
                                                        let (bar, _) = ui.allocate_exact_size(
                                                            Vec2::new(2.5, 16.0),
                                                            Sense::hover(),
                                                        );
                                                        ui.painter().rect_filled(
                                                            bar,
                                                            CornerRadius::same(2),
                                                            palette.accent,
                                                        );
                                                        ui.add(
                                                            egui::Label::new(
                                                                RichText::new(truncate_chars(
                                                                    preview, 68,
                                                                ))
                                                                .font(font_regular(11.5))
                                                                .color(palette.secondary),
                                                            )
                                                            .truncate()
                                                            .selectable(false),
                                                        );
                                                    });
                                                });
                                            let _ = rid;
                                            ui.add_space(4.0);
                                        }

                                        // Embedded Media (Photo / Video / Audio / Document / WebPage)
                                        let is_dl =
                                            app.downloading_media.contains(&(msg.chat_id, msg.id));
                                        media_resp_for_menu = render_bubble_media(
                                            ui,
                                            msg,
                                            bubble_inner_w,
                                            is_dl,
                                            app.settings.auto_download_media,
                                            show_link_previews,
                                            &app.paths,
                                            &mut app.image_cache,
                                            &palette,
                                            &mut action_download_media,
                                            &mut preview_requests,
                                            &mut action_lightbox,
                                            &mut action_save_media,
                                        );

                                        // Message text / caption
                                        if let Some(galley) = text_galley_opt {
                                            if has_media {
                                                ui.add_space(4.0);
                                            }
                                            if is_photo_bubble {
                                                Frame::NONE
                                                    .inner_margin(Margin::symmetric(6, 1))
                                                    .show(ui, |ui| {
                                                        ui.set_width((bubble_inner_w - 12.0).max(40.0));
                                                        let (tr, _) = ui.allocate_exact_size(
                                                            galley.size(),
                                                            Sense::hover(),
                                                        );
                                                        ui.painter().galley(tr.min, galley, text_color);
                                                    });
                                            } else {
                                                let (tr, _) = ui.allocate_exact_size(
                                                    galley.size(),
                                                    Sense::hover(),
                                                );
                                                ui.painter().galley(tr.min, galley, text_color);
                                            }
                                        }

                                        // Reactions pills
                                        if !msg.reactions.is_empty() {
                                            ui.add_space(4.0);
                                            ui.horizontal_wrapped(|ui| {
                                                ui.spacing_mut().item_spacing = Vec2::new(4.0, 4.0);
                                                for r in &msg.reactions {
                                                    let bg_r = if r.chosen {
                                                        palette.accent.gamma_multiply(0.28)
                                                    } else {
                                                        palette.surface_hover
                                                    };
                                                    let stroke_r = if r.chosen {
                                                        Stroke::new(1.0, palette.accent)
                                                    } else {
                                                        Stroke::NONE
                                                    };
                                                    let btn = egui::Button::new(
                                                        RichText::new(format!(
                                                            "{} {}",
                                                            r.emoji, r.count
                                                        ))
                                                        .font(font_medium(11.5))
                                                        .color(palette.text),
                                                    )
                                                    .fill(bg_r)
                                                    .stroke(stroke_r)
                                                    .corner_radius(CornerRadius::same(12));
                                                    if ui.add(btn).clicked() {
                                                        let next = if r.chosen {
                                                            None
                                                        } else {
                                                            Some(r.emoji.clone())
                                                        };
                                                        action_cmd =
                                                            Some(BackendCommand::SendReaction {
                                                                chat_id,
                                                                msg_id: msg.id,
                                                                emoji: next,
                                                            });
                                                    }
                                                }
                                            });
                                        }

                                        // Only reserve a separate footer row when timestamp doesn't fit inline!
                                        if !inline_footer {
                                            ui.allocate_exact_size(
                                                Vec2::new(min_footer_w, 14.0),
                                                Sense::hover(),
                                            );
                                        }
                                    });
                                });

                            let rect = bubble_resp.response.rect;
                            paint_bubble_into_slot(
                                ui.painter(),
                                bg_idx,
                                rect,
                                fill,
                                border,
                                msg.outgoing,
                                has_tail,
                                bubble_radius,
                            );

                            // Optional Telegram-style double-click on bubble to quick-reply
                            // without interfering with single clicks on photos or buttons.
                            if double_click_to_reply
                                && ui.input(|i| {
                                    i.pointer
                                        .button_double_clicked(egui::PointerButton::Primary)
                                        && i.pointer
                                            .interact_pos()
                                            .is_some_and(|p| rect.contains(p))
                                })
                            {
                                action_reply = Some((*msg).clone());
                            }

                            // Paint bottom-right timestamp + checkmark flush inside bubble bounds.
                            let right_pad = if is_photo_bubble { 10.0 } else { 11.0 };
                            let bottom_pad = if is_photo_bubble { 6.0 } else { 6.5 };
                            let footer_y = rect.max.y - bottom_pad - meta_galley.size().y;
                            let text_x = rect.max.x - right_pad - check_w - meta_galley.size().x;
                            ui.painter().galley(
                                Pos2::new(text_x, footer_y),
                                meta_galley,
                                palette.dim,
                            );
                            if msg.outgoing {
                                let ck_rect = Rect::from_min_size(
                                    Pos2::new(rect.max.x - right_pad - 13.0, footer_y),
                                    Vec2::splat(13.0),
                                );
                                Icon::CheckCheck
                                    .image(palette.accent, 13.0)
                                    .paint_at(ui, ck_rect);
                            }

                            // Attach right-click context menu WITHOUT creating an overlapping
                            // `Sense::click()` rect that would steal clicks from photos/buttons!
                            attach_message_context_menu(
                                &bubble_resp.response,
                                msg,
                                chat_id,
                                &quick_reaction,
                                &mut action_reply,
                                &mut action_edit,
                                &mut action_forward,
                                &mut action_delete,
                                &mut action_cmd,
                                &mut action_save_media,
                            );
                            if let Some(mresp) = media_resp_for_menu {
                                attach_message_context_menu(
                                    &mresp,
                                    msg,
                                    chat_id,
                                    &quick_reaction,
                                    &mut action_reply,
                                    &mut action_edit,
                                    &mut action_forward,
                                    &mut action_delete,
                                    &mut action_cmd,
                                    &mut action_save_media,
                                );
                            }
                        });
                    }
                    ui.add_space(8.0);
                    if jump_bottom {
                        ui.scroll_to_cursor(Some(Align::BOTTOM));
                    }
                });
        });

    let max_scroll_y = (scroll_resp.content_size.y - scroll_resp.inner_rect.height()).max(0.0);
    let distance_from_bottom = max_scroll_y - scroll_resp.state.offset.y;

    // Automatic infinite scroll-up pagination when scrolled near the top of the history!
    if action_load_more.is_none()
        && has_more
        && !is_loading_older
        && filter.is_empty()
        && !stick
        && !jump_bottom
        && !messages.is_empty()
        && scroll_resp.content_size.y > scroll_resp.inner_rect.height() + 40.0
        && scroll_resp.state.offset.y <= 90.0
    {
        action_load_more = Some(messages[0].id);
    }

    app.stick_to_bottom = false;
    app.scroll_to_bottom_now = false;

    if distance_from_bottom <= 40.0 {
        app.unread_below = 0;
    }

    // Floating circular "Jump to latest message" button whenever scrolled up!
    let modal_blocking = app.show_settings
        || app.show_drawer
        || app.drawer_modal.is_some()
        || app.lightbox.is_some()
        || app.forwarding_msg.is_some()
        || app.confirm_delete_msg.is_some()
        || app.picker_open;
    if !modal_blocking && distance_from_bottom > 90.0 && max_scroll_y > 100.0 {
        let fab_size = 42.0_f32;
        let fab_pos = Pos2::new(
            canvas_rect.max.x - fab_size - 18.0,
            canvas_rect.max.y - fab_size - 18.0,
        );
        egui::Area::new(egui::Id::new(("scroll_to_bottom_fab", chat_id)))
            .order(Order::Middle)
            .fixed_pos(fab_pos)
            .show(ui.ctx(), |ui| {
                let (rect, resp) = ui.allocate_exact_size(Vec2::splat(fab_size), Sense::click());
                // Soft drop shadow
                ui.painter().circle_filled(
                    rect.center() + Vec2::new(0.0, 3.0),
                    fab_size * 0.5,
                    palette.shadow,
                );
                let fill = if resp.hovered() {
                    palette.surface_hover
                } else {
                    palette.panel
                };
                let stroke = Stroke::new(
                    1.0,
                    if resp.hovered() {
                        palette.accent
                    } else {
                        palette.outline
                    },
                );
                ui.painter()
                    .circle(rect.center(), fab_size * 0.5, fill, stroke);
                let icon_r = Rect::from_center_size(rect.center(), Vec2::splat(20.0));
                Icon::ChevronDown
                    .image(
                        if resp.hovered() {
                            palette.accent
                        } else {
                            palette.text
                        },
                        20.0,
                    )
                    .paint_at(ui, icon_r);

                if app.unread_below > 0 {
                    crate::ui::widgets::unread_badge(
                        ui.painter(),
                        Pos2::new(rect.max.x + 2.0, rect.min.y + 4.0),
                        app.unread_below,
                        false,
                        &palette,
                    );
                }

                if resp.on_hover_text("Jump to latest message").clicked() {
                    app.scroll_to_bottom_now = true;
                    app.stick_to_bottom = true;
                    app.unread_below = 0;
                    ui.ctx().request_repaint();
                }
            });
    }

    if let Some(m) = action_reply {
        app.editing_msg = None;
        app.replying_to = Some(m);
    }
    if let Some(m) = action_edit {
        app.replying_to = None;
        app.composer_text = m.text.clone();
        app.editing_msg = Some(m);
    }
    if let Some((from_chat_id, msg_id)) = action_forward {
        app.forwarding_msg = Some((from_chat_id, msg_id));
        app.forward_search.clear();
    }
    if let Some((cid, mid)) = action_delete {
        if app.settings.confirm_delete_message {
            app.confirm_delete_msg = Some((cid, mid));
        } else {
            app.send_cmd(BackendCommand::DeleteMessage {
                chat_id: cid,
                msg_id: mid,
            });
        }
    }
    if let Some(cmd) = action_cmd {
        app.send_cmd(cmd);
    }
    if let Some((cid, mid)) = action_download_media {
        app.downloading_media.insert((cid, mid));
        app.send_cmd(BackendCommand::DownloadMedia {
            chat_id: cid,
            msg_id: mid,
            save_to: None,
        });
    }
    for (cid, mid, is_thumb) in preview_requests {
        if app.requested_previews.insert((cid, mid)) {
            if is_thumb {
                app.send_cmd(BackendCommand::FetchMediaThumb {
                    chat_id: cid,
                    msg_id: mid,
                });
            } else {
                app.downloading_media.insert((cid, mid));
                app.send_cmd(BackendCommand::DownloadMedia {
                    chat_id: cid,
                    msg_id: mid,
                    save_to: None,
                });
            }
        }
    }
    if let Some(lb) = action_lightbox {
        app.lightbox = Some(lb);
    }
    if let Some((cid, mid, suggested_name)) = action_save_media {
        let events = app.event_sender.clone();
        let downloads_dir = app.paths.downloads_dir.clone();
        std::thread::spawn(move || {
            if let Some(dest_path) = platform::pick_save_file(&suggested_name, &downloads_dir) {
                events.send(BackendEvent::FilePickedForSave {
                    chat_id: cid,
                    msg_id: mid,
                    dest_path,
                });
            }
        });
    }
    if let Some(offset_id) = action_load_more {
        app.loading_older.insert(key);
        app.send_cmd(BackendCommand::LoadMoreMessages {
            chat_id,
            topic_id: app.active_topic_id,
            offset_id,
            auto_download: app.settings.auto_download_media,
        });
    }
}

/// Paint the tailed `epaint::Mesh` bubble into the pre-allocated background shape slot
/// so it renders strictly behind the bubble's text, images, and reactions.
#[allow(clippy::too_many_arguments)]
fn paint_bubble_into_slot(
    painter: &egui::Painter,
    slot: egui::layers::ShapeIdx,
    rect: Rect,
    fill: Color32,
    border: Option<Color32>,
    outgoing: bool,
    has_tail: bool,
    radius: u8,
) {
    let cr = if has_tail {
        if outgoing {
            CornerRadius {
                nw: radius,
                ne: radius,
                sw: radius,
                se: 4,
            }
        } else {
            CornerRadius {
                nw: radius,
                ne: radius,
                sw: 4,
                se: radius,
            }
        }
    } else {
        CornerRadius::same(radius)
    };

    let mut shapes = Vec::with_capacity(2);
    shapes.push(egui::Shape::Rect(egui::epaint::RectShape::new(
        rect,
        cr,
        fill,
        border.map_or(Stroke::NONE, |c| Stroke::new(1.0, c)),
        StrokeKind::Inside,
    )));

    if has_tail {
        let mut mesh = egui::epaint::Mesh::default();
        let tail_w = 8.0_f32;
        let tail_h = 11.0_f32;
        let overlap = 2.0_f32;
        let pts = if outgoing {
            let x0 = rect.max.x - overlap;
            let y = rect.max.y;
            [
                Pos2::new(x0, y - tail_h),
                Pos2::new(x0 + tail_w * 0.45, y - tail_h * 0.32),
                Pos2::new(x0 + tail_w, y),
                Pos2::new(x0 - 3.0, y),
            ]
        } else {
            let x0 = rect.min.x + overlap;
            let y = rect.max.y;
            [
                Pos2::new(x0, y - tail_h),
                Pos2::new(x0 - tail_w * 0.45, y - tail_h * 0.32),
                Pos2::new(x0 - tail_w, y),
                Pos2::new(x0 + 3.0, y),
            ]
        };
        for p in pts {
            mesh.colored_vertex(p, fill);
        }
        mesh.add_triangle(0, 1, 3);
        mesh.add_triangle(1, 2, 3);
        shapes.push(egui::Shape::mesh(mesh));
    }

    // Also keep helper symbol used cleanly in widgets tests/callers.
    let _ = paint_bubble_with_tail;
    painter.set(slot, egui::Shape::Vec(shapes));
}

fn render_borderless_sticker(
    ui: &mut Ui,
    msg: &ChatMessage,
    use_24h: bool,
    image_cache: &mut crate::image_cache::ImageCache,
    palette: &crate::theme::TeleFastPalette,
) -> egui::Response {
    let MediaKind::Sticker {
        emoji: ref em,
        width,
        height,
        local_path: ref path_opt,
        ..
    } = msg.media
    else {
        return ui.allocate_response(Vec2::ZERO, Sense::hover());
    };

    let aspect = (width.max(1) as f32) / (height.max(1) as f32);
    let max_side = 176.0_f32;
    let size = if aspect >= 1.0 {
        Vec2::new(max_side, (max_side / aspect).clamp(64.0, max_side))
    } else {
        Vec2::new((max_side * aspect).clamp(64.0, max_side), max_side)
    };

    let (rect, resp) = ui.allocate_exact_size(size, Sense::click());
    if let Some(path) = path_opt
        && path.exists()
    {
        let uri = platform::file_uri(path);
        image_cache.touch(&uri);
        egui::Image::new(uri).shrink_to_fit().paint_at(ui, rect);
    } else if !em.is_empty() {
        let cell = Rect::from_center_size(rect.center(), Vec2::splat(72.0));
        emoji::paint_cluster(ui, em, cell);
    } else {
        ui.painter()
            .rect_filled(rect, CornerRadius::same(14), palette.surface);
    }

    // Subtle floating timestamp pill at bottom-right of borderless sticker
    paint_floating_time_pill(ui.painter(), rect, msg, use_24h, palette);
    resp
}

fn render_jumbo_emoji_msg(
    ui: &mut Ui,
    msg: &ChatMessage,
    clusters: &[&str],
    use_24h: bool,
    palette: &crate::theme::TeleFastPalette,
) -> egui::Response {
    let resp = emoji::paint_jumbo(ui, clusters);
    ui.horizontal(|ui| {
        ui.label(
            RichText::new(format_time_hm(msg.date, use_24h))
                .font(font_regular(10.5))
                .color(palette.dim),
        );
        if msg.outgoing {
            ui.add(Icon::CheckCheck.image(palette.accent, 12.0));
        }
    });
    resp
}

fn paint_floating_time_pill(
    painter: &egui::Painter,
    rect: Rect,
    msg: &ChatMessage,
    use_24h: bool,
    palette: &crate::theme::TeleFastPalette,
) {
    let label = format_time_hm(msg.date, use_24h);
    let galley = painter.layout_no_wrap(label, font_regular(10.5), Color32::WHITE);
    let pill_w = galley.size().x + 14.0;
    let pill_h = 18.0;
    let pill_rect = Rect::from_min_size(
        Pos2::new(rect.max.x - pill_w - 4.0, rect.max.y - pill_h - 4.0),
        Vec2::new(pill_w, pill_h),
    );
    painter.rect_filled(
        pill_rect,
        CornerRadius::same(9),
        Color32::from_rgba_unmultiplied(15, 18, 24, 175),
    );
    painter.galley(
        Pos2::new(
            pill_rect.center().x - galley.size().x * 0.5,
            pill_rect.center().y - galley.size().y * 0.5,
        ),
        galley,
        if msg.outgoing {
            palette.accent
        } else {
            Color32::WHITE
        },
    );
}

fn compute_photo_display_size(width: u32, height: u32, max_w: f32) -> Vec2 {
    let w_f = width.max(1) as f32;
    let h_f = height.max(1) as f32;
    let aspect = w_f / h_f;
    let max_display_w = max_w.min(360.0);
    let max_display_h = 360.0_f32;
    let mut disp_w = max_display_w.min(w_f);
    let mut disp_h = disp_w / aspect;
    if disp_h > max_display_h {
        disp_h = max_display_h;
        disp_w = (disp_h * aspect).min(max_display_w);
    }
    Vec2::new(disp_w.max(96.0), disp_h.max(72.0))
}

#[allow(clippy::too_many_arguments)]
fn render_bubble_media(
    ui: &mut Ui,
    msg: &ChatMessage,
    max_w: f32,
    is_downloading: bool,
    auto_download_media: bool,
    show_link_previews: bool,
    paths: &crate::paths::AppPaths,
    image_cache: &mut crate::image_cache::ImageCache,
    palette: &crate::theme::TeleFastPalette,
    action_download_media: &mut Option<(i64, i32)>,
    preview_requests: &mut Vec<(i64, i32, bool)>,
    action_lightbox: &mut Option<LightboxImage>,
    action_save_media: &mut Option<(i64, i32, String)>,
) -> Option<egui::Response> {
    match &msg.media {
        MediaKind::None | MediaKind::Sticker { .. } => None,
        MediaKind::Photo {
            width,
            height,
            local_path,
        } => {
            let disk_fallback = paths.media_path(msg.chat_id, msg.id, "jpg");
            let resolved_path = local_path
                .as_ref()
                .filter(|p| p.exists())
                .or_else(|| disk_fallback.exists().then_some(&disk_fallback));

            // Preserve true photo aspect ratio (Anti-error #7) using exact shared sizing helper.
            let size = compute_photo_display_size(*width, *height, max_w);
            let (rect, resp) = ui.allocate_exact_size(size, Sense::click());

            if let Some(path) = resolved_path {
                let uri = platform::file_uri(path);
                image_cache.touch(&uri);
                egui::Image::new(uri)
                    .fit_to_exact_size(size)
                    .corner_radius(CornerRadius::same(10))
                    .paint_at(ui, rect);
                if resp.clicked() {
                    *action_lightbox = Some(LightboxImage {
                        chat_id: msg.chat_id,
                        msg_id: msg.id,
                        path: path.clone(),
                        caption: msg.text.clone(),
                    });
                }
            } else {
                if auto_download_media && ui.is_rect_visible(rect) {
                    preview_requests.push((msg.chat_id, msg.id, false));
                }
                ui.painter().rect_filled(
                    rect,
                    CornerRadius::same(10),
                    palette.surface_hover,
                );
                let icon_r = Rect::from_center_size(
                    rect.center() - Vec2::new(0.0, 10.0),
                    Vec2::splat(24.0),
                );
                Icon::Download
                    .image(palette.accent, 24.0)
                    .paint_at(ui, icon_r);
                ui.painter().text(
                    rect.center() + Vec2::new(0.0, 14.0),
                    egui::Align2::CENTER_CENTER,
                    if is_downloading || auto_download_media {
                        "Loading photo…"
                    } else {
                        "Click to download photo"
                    },
                    font_medium(12.0),
                    palette.secondary,
                );
                if resp.clicked() {
                    *action_download_media = Some((msg.chat_id, msg.id));
                }
            }
            Some(resp)
        }
        MediaKind::Video {
            duration_secs,
            width,
            height,
            size_bytes,
            local_path,
            thumb_path,
            ..
        } => {
            let thumb_fallback = paths.media_thumb_path(msg.chat_id, msg.id);
            let resolved_thumb = thumb_path
                .as_ref()
                .filter(|p| p.exists())
                .or_else(|| thumb_fallback.exists().then_some(&thumb_fallback));
            let resolved_video = local_path.as_ref().filter(|p| p.exists());

            let size = compute_photo_display_size(*width, *height, max_w);
            let (rect, resp) = ui.allocate_exact_size(size, Sense::click());

            if let Some(tpath) = resolved_thumb {
                let uri = platform::file_uri(tpath);
                image_cache.touch(&uri);
                egui::Image::new(uri)
                    .fit_to_exact_size(size)
                    .corner_radius(CornerRadius::same(10))
                    .paint_at(ui, rect);
            } else {
                if ui.is_rect_visible(rect) {
                    preview_requests.push((msg.chat_id, msg.id, true));
                }
                ui.painter()
                    .rect_filled(rect, CornerRadius::same(10), palette.surface_hover);
            }

            // Center circular play / download overlay badge
            let center = rect.center();
            let circle_r = 22.0_f32;
            ui.painter().circle_filled(
                center,
                circle_r,
                Color32::from_black_alpha(150),
            );
            if is_downloading {
                ui.painter().text(
                    center,
                    egui::Align2::CENTER_CENTER,
                    "…",
                    font_semibold(16.0),
                    Color32::WHITE,
                );
            } else if resolved_video.is_some() {
                // Crisp white Play triangle
                let tri = vec![
                    center + Vec2::new(-5.5, -8.5),
                    center + Vec2::new(9.5, 0.0),
                    center + Vec2::new(-5.5, 8.5),
                ];
                ui.painter()
                    .add(egui::Shape::convex_polygon(tri, Color32::WHITE, Stroke::NONE));
            } else {
                // Crisp white Play triangle with subtle download indicator
                let tri = vec![
                    center + Vec2::new(-5.5, -8.5),
                    center + Vec2::new(9.5, 0.0),
                    center + Vec2::new(-5.5, 8.5),
                ];
                ui.painter()
                    .add(egui::Shape::convex_polygon(tri, Color32::WHITE, Stroke::NONE));
            }

            // Top-left frosted duration & file size pill (`0:14 • 4.2 MB`)
            let mins = duration_secs / 60;
            let secs = duration_secs % 60;
            let badge_label = if is_downloading {
                format!("{mins}:{secs:02} • Downloading…")
            } else if resolved_video.is_some() {
                format!("{mins}:{secs:02} • Ready")
            } else {
                format!("{mins}:{secs:02} • {}", format_bytes(*size_bytes))
            };
            let galley = ui.painter().layout_no_wrap(
                badge_label,
                font_medium(11.0),
                Color32::WHITE,
            );
            let pill_rect = Rect::from_min_size(
                rect.min + Vec2::new(8.0, 8.0),
                galley.size() + Vec2::new(12.0, 5.0),
            );
            ui.painter().rect_filled(
                pill_rect,
                CornerRadius::same(8),
                Color32::from_black_alpha(145),
            );
            ui.painter().galley(
                pill_rect.min + Vec2::new(6.0, 2.5),
                galley,
                Color32::WHITE,
            );

            if resp.clicked() {
                if let Some(video_path) = resolved_video {
                    platform::open_detached(video_path);
                } else {
                    *action_download_media = Some((msg.chat_id, msg.id));
                }
            }
            Some(resp)
        }
        MediaKind::Audio {
            file_name,
            title,
            performer,
            duration_secs,
            size_bytes,
            local_path,
            is_voice,
        } => {
            let label = if *is_voice {
                "Voice message".to_owned()
            } else {
                match (performer.as_deref(), title.as_deref()) {
                    (Some(p), Some(t)) => format!("{p} — {t}"),
                    (None, Some(t)) => t.to_owned(),
                    _ => file_name.clone(),
                }
            };
            let kind_tag = if *is_voice { "Voice" } else { "Audio" };
            render_file_card(
                ui,
                msg,
                &label,
                &format!("{kind_tag} • {}s • {}", duration_secs, format_bytes(*size_bytes)),
                local_path.as_ref(),
                palette,
                action_download_media,
                action_save_media,
            );
            None
        }
        MediaKind::Document {
            file_name,
            mime_type,
            size_bytes,
            local_path,
            thumb_path,
        } => {
            if mime_type.starts_with("image/") {
                let thumb_fallback = paths.media_thumb_path(msg.chat_id, msg.id);
                let resolved_img = local_path
                    .as_ref()
                    .filter(|p| p.exists())
                    .or_else(|| thumb_path.as_ref().filter(|p| p.exists()))
                    .or_else(|| thumb_fallback.exists().then_some(&thumb_fallback));
                let (w, h) = resolved_img
                    .and_then(|p| image::image_dimensions(p).ok())
                    .unwrap_or((320, 240));
                let size = compute_photo_display_size(w, h, max_w);
                let (rect, resp) = ui.allocate_exact_size(size, Sense::click());
                if let Some(img_path) = resolved_img {
                    let uri = platform::file_uri(img_path);
                    image_cache.touch(&uri);
                    egui::Image::new(uri)
                        .fit_to_exact_size(size)
                        .corner_radius(CornerRadius::same(10))
                        .paint_at(ui, rect);
                    if resp.clicked() {
                        *action_lightbox = Some(LightboxImage {
                            chat_id: msg.chat_id,
                            msg_id: msg.id,
                            path: img_path.clone(),
                            caption: msg.text.clone(),
                        });
                    }
                } else {
                    if ui.is_rect_visible(rect) {
                        preview_requests.push((msg.chat_id, msg.id, true));
                    }
                    ui.painter().rect_filled(
                        rect,
                        CornerRadius::same(10),
                        palette.surface_hover,
                    );
                    ui.painter().text(
                        rect.center(),
                        egui::Align2::CENTER_CENTER,
                        "Loading image preview…",
                        font_medium(12.0),
                        palette.secondary,
                    );
                    if resp.clicked() {
                        *action_download_media = Some((msg.chat_id, msg.id));
                    }
                }
                // Subtle filename pill at top-left
                let galley = ui.painter().layout_no_wrap(
                    format!("{} • {}", truncate_chars(file_name, 26), format_bytes(*size_bytes)),
                    font_medium(10.5),
                    Color32::WHITE,
                );
                let pill_rect = Rect::from_min_size(
                    rect.min + Vec2::new(8.0, 8.0),
                    galley.size() + Vec2::new(10.0, 4.0),
                );
                ui.painter().rect_filled(
                    pill_rect,
                    CornerRadius::same(7),
                    Color32::from_black_alpha(140),
                );
                ui.painter().galley(
                    pill_rect.min + Vec2::new(5.0, 2.0),
                    galley,
                    Color32::WHITE,
                );
                return Some(resp);
            }
            render_file_card(
                ui,
                msg,
                file_name,
                &format_bytes(*size_bytes),
                local_path.as_ref(),
                palette,
                action_download_media,
                action_save_media,
            );
            None
        }
        MediaKind::WebPage {
            title,
            site_name,
            url,
        } => {
            if !show_link_previews {
                return None;
            }
            Frame::NONE
                .fill(palette.surface.gamma_multiply(0.75))
                .stroke(Stroke::new(1.0, palette.outline))
                .corner_radius(CornerRadius::same(8))
                .inner_margin(Margin::symmetric(10, 6))
                .show(ui, |ui| {
                    if !site_name.is_empty() {
                        ui.label(
                            RichText::new(site_name)
                                .font(font_semibold(11.5))
                                .color(palette.accent),
                        );
                    }
                    let link = ui.add(
                        egui::Button::new(
                            RichText::new(truncate_chars(title, 60))
                                .font(font_medium(12.5))
                                .color(palette.text),
                        )
                        .fill(Color32::TRANSPARENT)
                        .stroke(Stroke::NONE),
                    );
                    if link.on_hover_text(url).clicked() {
                        platform::open_detached(url);
                    }
                });
            None
        }
        MediaKind::Poll {
            question,
            total_voters,
            ..
        } => {
            ui.label(
                RichText::new(format!("📊 {question} ({total_voters} votes)"))
                    .font(font_medium(13.0))
                    .color(palette.text),
            );
            None
        }
        MediaKind::Contact {
            first_name,
            last_name,
            phone,
            ..
        } => {
            ui.label(
                RichText::new(format!(
                    "👤 {} {} ({phone})",
                    first_name, last_name
                ))
                .font(font_medium(13.0))
                .color(palette.text),
            );
            None
        }
        MediaKind::Geo {
            lat_e6,
            lon_e6,
            title,
            ..
        } => {
            let label = title.as_deref().unwrap_or("Location");
            let lat = *lat_e6 as f64 / 1_000_000.0;
            let lon = *lon_e6 as f64 / 1_000_000.0;
            if ui
                .button(format!("📍 {label} ({lat:.4}, {lon:.4})"))
                .clicked()
            {
                platform::open_detached(format!("https://maps.google.com/?q={lat:.6},{lon:.6}"));
            }
            None
        }
        MediaKind::Dice { emoticon, value } => {
            ui.label(
                RichText::new(format!("{emoticon} ({value})"))
                    .font(font_medium(20.0))
                    .color(palette.text),
            );
            None
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn render_file_card(
    ui: &mut Ui,
    msg: &ChatMessage,
    title: &str,
    meta: &str,
    local_path: Option<&PathBuf>,
    palette: &crate::theme::TeleFastPalette,
    action_download_media: &mut Option<(i64, i32)>,
    action_save_media: &mut Option<(i64, i32, String)>,
) {
    Frame::NONE
        .fill(palette.surface.gamma_multiply(0.85))
        .stroke(Stroke::new(1.0, palette.outline))
        .corner_radius(CornerRadius::same(10))
        .inner_margin(Margin::symmetric(10, 8))
        .show(ui, |ui| {
            ui.horizontal(|ui| {
                let (icon_box, resp) = ui.allocate_exact_size(Vec2::splat(36.0), Sense::click());
                ui.painter().circle_filled(
                    icon_box.center(),
                    18.0,
                    palette.accent.gamma_multiply(0.22),
                );
                let is_downloaded = local_path.is_some_and(|p| p.exists());
                let icon = if is_downloaded {
                    Icon::File
                } else {
                    Icon::Download
                };
                icon.image(palette.accent, 18.0)
                    .paint_at(ui, Rect::from_center_size(icon_box.center(), Vec2::splat(18.0)));
                if resp.clicked() {
                    if let Some(p) = local_path.filter(|p| p.exists()) {
                        platform::open_detached(p);
                    } else {
                        *action_download_media = Some((msg.chat_id, msg.id));
                    }
                }

                ui.vertical(|ui| {
                    ui.add(
                        egui::Label::new(
                            RichText::new(truncate_chars(title, 34))
                                .font(font_semibold(12.5))
                                .color(palette.text),
                        )
                        .truncate()
                        .selectable(false),
                    );
                    ui.horizontal(|ui| {
                        ui.label(
                            RichText::new(meta)
                                .font(font_regular(11.0))
                                .color(palette.secondary),
                        );
                        if ui
                            .add(
                                egui::Button::new(
                                    RichText::new("Save As…")
                                        .font(font_medium(11.0))
                                        .color(palette.accent),
                                )
                                .fill(Color32::TRANSPARENT)
                                .stroke(Stroke::NONE),
                            )
                            .clicked()
                        {
                            *action_save_media = Some((msg.chat_id, msg.id, title.to_owned()));
                        }
                    });
                });
            });
        });
}

#[allow(clippy::too_many_arguments)]
fn attach_message_context_menu(
    response: &egui::Response,
    msg: &ChatMessage,
    chat_id: i64,
    quick_reaction: &str,
    action_reply: &mut Option<ChatMessage>,
    action_edit: &mut Option<ChatMessage>,
    action_forward: &mut Option<(i64, i32)>,
    action_delete: &mut Option<(i64, i32)>,
    action_cmd: &mut Option<BackendCommand>,
    action_save_media: &mut Option<(i64, i32, String)>,
) {
    response.context_menu(|ui| {
        // Quick reaction bar (user's preferred quick reaction always first!)
        ui.horizontal(|ui| {
            let mut shown = Vec::with_capacity(emoji::QUICK_REACTIONS.len() + 1);
            if !quick_reaction.trim().is_empty() {
                shown.push(quick_reaction.trim());
            }
            for &em in emoji::QUICK_REACTIONS {
                if !shown.contains(&em) {
                    shown.push(em);
                }
            }
            for em in shown {
                if ui.button(em).clicked() {
                    *action_cmd = Some(BackendCommand::SendReaction {
                        chat_id,
                        msg_id: msg.id,
                        emoji: Some(em.to_owned()),
                    });
                    ui.close();
                }
            }
        });
        ui.separator();

        if ui.button("Reply").clicked() {
            *action_reply = Some(msg.clone());
            ui.close();
        }
        if msg.outgoing && !msg.text.trim().is_empty() && ui.button("Edit").clicked() {
            *action_edit = Some(msg.clone());
            ui.close();
        }
        if !msg.text.trim().is_empty() && ui.button("Copy text").clicked() {
            ui.ctx().copy_text(msg.text.clone());
            ui.close();
        }
        if ui
            .button(if msg.pinned { "Unpin" } else { "Pin message" })
            .clicked()
        {
            *action_cmd = Some(if msg.pinned {
                BackendCommand::UnpinMessage {
                    chat_id,
                    msg_id: msg.id,
                }
            } else {
                BackendCommand::PinMessage {
                    chat_id,
                    msg_id: msg.id,
                }
            });
            ui.close();
        }
        if ui.button("Forward…").clicked() {
            *action_forward = Some((chat_id, msg.id));
            ui.close();
        }
        if !matches!(msg.media, MediaKind::None | MediaKind::WebPage { .. })
            && ui.button("Save media as…").clicked()
        {
            let name = match &msg.media {
                MediaKind::Photo { .. } => format!("photo_{}.jpg", msg.id),
                MediaKind::Sticker { doc_id, .. } => format!("sticker_{doc_id}.png"),
                MediaKind::Video { file_name, .. }
                | MediaKind::Audio { file_name, .. }
                | MediaKind::Document { file_name, .. } => file_name.clone(),
                _ => format!("file_{}", msg.id),
            };
            *action_save_media = Some((chat_id, msg.id, name));
            ui.close();
        }
        ui.separator();
        if ui
            .button(RichText::new("Delete").color(Color32::from_rgb(239, 68, 68)))
            .clicked()
        {
            *action_delete = Some((chat_id, msg.id));
            ui.close();
        }
    });
}

fn show_composer(app: &mut TeleFastApp, ui: &mut Ui, chat_id: i64) -> (Rect, bool) {
    let palette = app.palette.clone();

    // Active Reply or Edit banner above composer input
    if let Some(ref editing) = app.editing_msg.clone() {
        ui.horizontal(|ui| {
            ui.add(Icon::Pencil.image(palette.accent, 15.0));
            ui.label(
                RichText::new(format!("Editing: {}", truncate_chars(&editing.text, 60)))
                    .font(font_medium(12.0))
                    .color(palette.accent),
            );
            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                if icon_button(
                    ui,
                    Icon::X,
                    14.0,
                    22.0,
                    palette.secondary,
                    palette.surface_hover,
                    "Cancel edit",
                )
                .clicked()
                {
                    app.editing_msg = None;
                    app.composer_text.clear();
                }
            });
        });
        ui.add_space(4.0);
    } else if let Some(ref reply) = app.replying_to.clone() {
        ui.horizontal(|ui| {
            ui.add(Icon::Reply.image(palette.accent, 15.0));
            ui.label(
                RichText::new(format!(
                    "Replying to {}: {}",
                    reply.sender_name,
                    truncate_chars(&reply.text, 55)
                ))
                .font(font_medium(12.0))
                .color(palette.secondary),
            );
            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                if icon_button(
                    ui,
                    Icon::X,
                    14.0,
                    22.0,
                    palette.secondary,
                    palette.surface_hover,
                    "Cancel reply",
                )
                .clicked()
                {
                    app.replying_to = None;
                }
            });
        });
        ui.add_space(4.0);
    }

    // Optional Telegram-style `:keyword` emoji suggestion strip above composer
    if app.settings.suggest_emoji_by_keyword
        && let Some((colon_idx, query)) = emoji::extract_emoji_keyword_query(&app.composer_text)
    {
        let suggestions = emoji::suggest_emojis_for_keyword(query);
        if !suggestions.is_empty() {
            let mut chosen: Option<&'static str> = None;
            if ui.input_mut(|i| i.consume_key(egui::Modifiers::NONE, egui::Key::Tab)) {
                chosen = Some(suggestions[0].0);
            }
            Frame::NONE
                .fill(palette.surface)
                .stroke(Stroke::new(1.0, palette.outline))
                .corner_radius(CornerRadius::same(10))
                .inner_margin(Margin::symmetric(8, 5))
                .show(ui, |ui| {
                    ui.horizontal_wrapped(|ui| {
                        ui.spacing_mut().item_spacing = Vec2::new(6.0, 4.0);
                        for (em, kw) in &suggestions {
                            let resp = ui.add(
                                egui::Button::new(
                                    RichText::new(format!("{em} :{kw}"))
                                        .font(font_medium(12.0))
                                        .color(palette.text),
                                )
                                .fill(palette.panel)
                                .stroke(Stroke::new(1.0, palette.outline))
                                .corner_radius(CornerRadius::same(8)),
                            );
                            if resp.clicked() {
                                chosen = Some(*em);
                            }
                        }
                    });
                });
            ui.add_space(4.0);
            if let Some(em) = chosen {
                app.composer_text.truncate(colon_idx);
                app.composer_text.push_str(em);
                app.composer_text.push(' ');
            }
        }
    }

    let mut toggle_rect = Rect::NOTHING;
    let mut just_opened = false;
    let mut trigger_send = false;

    // Intercept Enter vs Shift+Enter before TextEdit consumes newline when `enter_sends` is enabled.
    let enter_should_send = ui.input_mut(|i| {
        if app.settings.enter_sends {
            i.consume_key(egui::Modifiers::NONE, egui::Key::Enter)
        } else {
            i.consume_key(egui::Modifiers::COMMAND, egui::Key::Enter)
        }
    });

    ui.horizontal(|ui| {
        // Attach file button (native rfd file picker on background thread)
        if icon_button(
            ui,
            Icon::Paperclip,
            19.0,
            36.0,
            palette.secondary,
            palette.surface_hover,
            "Attach photo or file",
        )
        .clicked()
        {
            let events = app.event_sender.clone();
            let topic_id = app.active_topic_id;
            std::thread::spawn(move || {
                if let Some(path) = platform::pick_attachment_file() {
                    events.send(BackendEvent::FilePickedForSend {
                        chat_id,
                        topic_id,
                        path,
                    });
                }
            });
        }

        // Multiline text input inside clean rounded surface
        let input_w = (ui.available_width() - 88.0).max(120.0);
        let input_resp = Frame::NONE
            .fill(palette.surface)
            .stroke(Stroke::new(1.0, palette.outline))
            .corner_radius(CornerRadius::same(12))
            .inner_margin(Margin::symmetric(12, 8))
            .show(ui, |ui| {
                ui.add(
                    TextEdit::multiline(&mut app.composer_text)
                        .hint_text(if app.editing_msg.is_some() {
                            "Edit message…"
                        } else {
                            "Write a message…"
                        })
                        .frame(Frame::NONE)
                        .desired_rows(1)
                        .desired_width(input_w - 24.0)
                        .font(font_regular(13.8)),
                )
            })
            .inner;

        if input_resp.changed() {
            if app.settings.replace_emoji_automatically
                && let Some(replaced) = emoji::apply_emoji_auto_replace(&app.composer_text)
            {
                app.composer_text = replaced;
            }
            if app.settings.send_typing_status && !app.composer_text.trim().is_empty() {
                let now = std::time::Instant::now();
                let should_send = match app.last_typing_sent {
                    Some((cid, t)) if cid == chat_id => {
                        now.duration_since(t) >= std::time::Duration::from_secs(4)
                    }
                    _ => true,
                };
                if should_send {
                    app.last_typing_sent = Some((chat_id, now));
                    app.send_cmd(BackendCommand::SendTyping { chat_id });
                }
            }
        }

        if input_resp.has_focus() && enter_should_send && !app.composer_text.trim().is_empty() {
            trigger_send = true;
        }

        // Emoji & Stickers toggle button — capture exact Rect for Anti-Error #5!
        let emoji_tint = if app.picker_open {
            palette.accent
        } else {
            palette.secondary
        };
        let emoji_resp = icon_button(
            ui,
            Icon::Smile,
            20.0,
            36.0,
            emoji_tint,
            palette.surface_hover,
            "Emoji & Stickers",
        );
        toggle_rect = emoji_resp.rect;
        if emoji_resp.clicked() {
            app.picker_open = !app.picker_open;
            if app.picker_open {
                just_opened = true;
                emoji::prewarm_picker(ui.ctx());
            }
        }

        // Send / Save Edit button
        let can_send = !app.composer_text.trim().is_empty();
        let (send_rect, send_resp) = ui.allocate_exact_size(Vec2::splat(36.0), Sense::click());
        let send_bg = if can_send {
            if send_resp.hovered() {
                palette.accent_hover
            } else {
                palette.accent
            }
        } else {
            palette.surface
        };
        ui.painter()
            .circle_filled(send_rect.center(), 18.0, send_bg);
        let send_icon = if app.editing_msg.is_some() {
            Icon::Check
        } else {
            Icon::Send
        };
        let send_fg = if can_send {
            palette.on_accent
        } else {
            palette.dim
        };
        send_icon
            .image(send_fg, 17.0)
            .paint_at(ui, Rect::from_center_size(send_rect.center(), Vec2::splat(17.0)));
        if can_send && send_resp.clicked() {
            trigger_send = true;
        }
        let mut send_silent = false;
        let mut schedule_in_secs: Option<i64> = None;
        if can_send && app.editing_msg.is_none() {
            send_resp.context_menu(|ui| {
                if ui.button("🔇 Send without sound").clicked() {
                    send_silent = true;
                    ui.close();
                }
                if ui.button("🕒 Schedule in 1 hour").clicked() {
                    schedule_in_secs = Some(3600);
                    ui.close();
                }
                if ui.button("📅 Schedule in 24 hours").clicked() {
                    schedule_in_secs = Some(86400);
                    ui.close();
                }
            });
        }
        if send_silent || schedule_in_secs.is_some() {
            let text = std::mem::take(&mut app.composer_text);
            let reply_to = app.replying_to.take().map(|m| m.id);
            let sched = schedule_in_secs
                .map(|delta| (jiff::Timestamp::now().as_second() + delta) as i32);
            app.send_cmd(BackendCommand::SendText {
                chat_id,
                topic_id: app.active_topic_id,
                text,
                reply_to,
                silent: send_silent,
                schedule_date: sched,
            });
            app.stick_to_bottom = true;
        }
    });

    if trigger_send {
        let text = std::mem::take(&mut app.composer_text);
        if let Some(editing) = app.editing_msg.take() {
            app.send_cmd(BackendCommand::EditMessage {
                chat_id,
                msg_id: editing.id,
                new_text: text,
            });
        } else {
            let reply_to = app.replying_to.take().map(|m| m.id);
            app.send_cmd(BackendCommand::SendText {
                chat_id,
                topic_id: app.active_topic_id,
                text,
                reply_to,
                silent: false,
                schedule_date: None,
            });
            app.stick_to_bottom = true;
        }
    }

    (toggle_rect, just_opened)
}

fn show_info_side_panel(app: &mut TeleFastApp, ui: &mut Ui, chat_id: i64) {
    let palette = app.palette.clone();
    let dialog = app.dialogs.iter().find(|d| d.peer_id == chat_id).cloned();
    let links = app.peer_links.get(&chat_id).cloned().unwrap_or_default();

    egui::Panel::right("telefast_info_panel")
        .exact_size(286.0)
        .resizable(false)
        .show_separator_line(false)
        .frame(
            Frame::NONE
                .fill(palette.panel)
                .stroke(Stroke::new(1.0, palette.outline))
                .inner_margin(Margin::same(16)),
        )
        .show(ui, |ui| {
            ui.horizontal(|ui| {
                ui.label(
                    RichText::new("Chat Info")
                        .font(font_semibold(15.0))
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
                        "Close info",
                    )
                    .clicked()
                    {
                        app.show_info_panel = false;
                    }
                });
            });

            ui.add_space(14.0);

            if let Some(d) = dialog {
                ui.vertical_centered(|ui| {
                    avatar_widget(
                        ui,
                        AvatarSpec {
                            peer_id: d.peer_id,
                            title: &d.title,
                            path: d.avatar_path.as_deref(),
                            size: 68.0,
                            online: d.online,
                        },
                        &mut app.image_cache,
                        &palette,
                    );
                    ui.add_space(8.0);
                    ui.label(
                        RichText::new(&d.title)
                            .font(font_bold(15.5))
                            .color(palette.text),
                    );
                    if let Some(ref un) = d.username {
                        ui.label(
                            RichText::new(format!("@{un}"))
                                .font(font_regular(12.5))
                                .color(palette.accent),
                        );
                    }
                });

                ui.add_space(14.0);
                ui.horizontal(|ui| {
                    let mute_btn = egui::Button::new(
                        RichText::new(if d.muted { "Unmute" } else { "Mute" })
                            .font(font_medium(12.0)),
                    )
                    .fill(palette.surface)
                    .corner_radius(CornerRadius::same(8));
                    if ui.add(mute_btn).clicked() {
                        let cmd = BackendCommand::ToggleMuteDialog {
                            chat_id,
                            muted: !d.muted,
                        };
                        app.apply_optimistic_dialog_cmd(&cmd);
                        app.send_cmd(cmd);
                    }

                    let pin_btn = egui::Button::new(
                        RichText::new(if d.pinned { "Unpin" } else { "Pin" })
                            .font(font_medium(12.0)),
                    )
                    .fill(palette.surface)
                    .corner_radius(CornerRadius::same(8));
                    if ui.add(pin_btn).clicked() {
                        let cmd = BackendCommand::TogglePinDialog {
                            chat_id,
                            pinned: !d.pinned,
                        };
                        app.apply_optimistic_dialog_cmd(&cmd);
                        app.send_cmd(cmd);
                    }

                    let arch_btn = egui::Button::new(
                        RichText::new(if d.archived { "Unarchive" } else { "Archive" })
                            .font(font_medium(12.0)),
                    )
                    .fill(palette.surface)
                    .corner_radius(CornerRadius::same(8));
                    if ui.add(arch_btn).clicked() {
                        let cmd = BackendCommand::ToggleArchiveDialog {
                            chat_id,
                            archived: !d.archived,
                        };
                        app.apply_optimistic_dialog_cmd(&cmd);
                        app.send_cmd(cmd);
                    }
                });
            }

            ui.add_space(14.0);
            ui.separator();
            ui.add_space(10.0);

            ui.label(
                RichText::new("Shared Links")
                    .font(font_semibold(13.0))
                    .color(palette.text),
            );
            ui.add_space(6.0);

            if links.is_empty() {
                ui.label(
                    RichText::new("No shared links found")
                        .font(font_regular(12.0))
                        .color(palette.dim),
                );
            } else {
                ScrollArea::vertical()
                    .id_salt(("peer_links", chat_id))
                    .show(ui, |ui| {
                        for item in &links {
                            Frame::NONE
                                .fill(palette.surface)
                                .corner_radius(CornerRadius::same(8))
                                .inner_margin(Margin::symmetric(10, 7))
                                .show(ui, |ui| {
                                    ui.set_width(ui.available_width());
                                    if ui
                                        .add(
                                            egui::Button::new(
                                                RichText::new(truncate_chars(&item.url, 34))
                                                    .font(font_medium(12.0))
                                                    .color(palette.accent),
                                            )
                                            .fill(Color32::TRANSPARENT)
                                            .stroke(Stroke::NONE),
                                        )
                                        .clicked()
                                    {
                                        platform::open_detached(&item.url);
                                    }
                                    if !item.snippet.is_empty() {
                                        let jump = ui
                                            .horizontal(|ui| {
                                                ui.label(
                                                    RichText::new(truncate_chars(&item.snippet, 38))
                                                        .font(font_regular(11.0))
                                                        .color(palette.secondary),
                                                );
                                                ui.with_layout(
                                                    Layout::right_to_left(Align::Center),
                                                    |ui| {
                                                        ui.label(
                                                            RichText::new(format_dialog_time(
                                                                item.date,
                                                                app.settings.use_24h_time,
                                                            ))
                                                            .font(font_regular(10.0))
                                                            .color(palette.dim),
                                                        );
                                                    },
                                                );
                                            })
                                            .response
                                            .interact(Sense::click());
                                        if jump.clicked() {
                                            app.highlight_msg_id = Some(item.msg_id);
                                        }
                                    }
                                });
                            ui.add_space(6.0);
                        }
                    });
            }
        });
}

/// Full-window Lightbox respecting exact photo aspect ratio via `shrink_to_fit()` (Anti-error #7).
fn show_lightbox_modal(app: &mut TeleFastApp, ui: &mut Ui) {
    let Some(lb) = app.lightbox.clone() else {
        return;
    };
    let palette = app.palette.clone();
    let screen = ui.ctx().content_rect();
    let mut close = false;

    egui::Area::new(egui::Id::new("telefast_lightbox"))
        .order(Order::Foreground)
        .fixed_pos(screen.min)
        .show(ui.ctx(), |ui| {
            let (_, bg_resp) = ui.allocate_exact_size(screen.size(), Sense::click());
            ui.painter().rect_filled(screen, 0.0, Color32::from_rgba_unmultiplied(6, 8, 12, 228));

            // Top floating action bar
            let bar_rect = Rect::from_min_size(
                Pos2::new(screen.min.x + 16.0, screen.min.y + 14.0),
                Vec2::new(screen.width() - 32.0, 40.0),
            );
            let mut bar_ui = ui.new_child(egui::UiBuilder::new().max_rect(bar_rect));
            bar_ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                if icon_button(
                    ui,
                    Icon::X,
                    20.0,
                    36.0,
                    Color32::WHITE,
                    Color32::from_rgba_unmultiplied(255, 255, 255, 30),
                    "Close (Esc)",
                )
                .clicked()
                {
                    close = true;
                }
                if icon_button(
                    ui,
                    Icon::ExternalLink,
                    18.0,
                    36.0,
                    Color32::WHITE,
                    Color32::from_rgba_unmultiplied(255, 255, 255, 30),
                    "Open in external viewer",
                )
                .clicked()
                {
                    platform::open_detached(&lb.path);
                }
                if icon_button(
                    ui,
                    Icon::Download,
                    18.0,
                    36.0,
                    palette.accent,
                    Color32::from_rgba_unmultiplied(255, 255, 255, 30),
                    "Save image as…",
                )
                .clicked()
                {
                    let events = app.event_sender.clone();
                    let downloads_dir = app.paths.downloads_dir.clone();
                    let default_name = format!("telefast_photo_{}.jpg", lb.msg_id);
                    std::thread::spawn(move || {
                        if let Some(dest_path) =
                            platform::pick_save_file(&default_name, &downloads_dir)
                        {
                            events.send(BackendEvent::FilePickedForSave {
                                chat_id: lb.chat_id,
                                msg_id: lb.msg_id,
                                dest_path,
                            });
                        }
                    });
                }
            });

            // Centered image region honoring true aspect ratio via `.shrink_to_fit()`
            let img_area = screen.shrink2(Vec2::new(64.0, 74.0));
            let mut img_ui = ui.new_child(egui::UiBuilder::new().max_rect(img_area));
            let img_resp = img_ui
                .centered_and_justified(|ui| {
                    let uri = platform::file_uri(&lb.path);
                    app.image_cache.touch(&uri);
                    ui.add(
                        egui::Image::new(uri)
                            .shrink_to_fit()
                            .corner_radius(CornerRadius::same(10)),
                    )
                })
                .inner;

            if !lb.caption.trim().is_empty() {
                let cap_rect = Rect::from_min_size(
                    Pos2::new(screen.min.x + 48.0, screen.max.y - 54.0),
                    Vec2::new(screen.width() - 96.0, 42.0),
                );
                let mut cap_ui = ui.new_child(egui::UiBuilder::new().max_rect(cap_rect));
                cap_ui.vertical_centered(|ui| {
                    ui.label(
                        RichText::new(truncate_chars(&lb.caption, 140))
                            .font(font_regular(13.0))
                            .color(Color32::WHITE),
                    );
                });
            }

            if bg_resp.clicked() && !img_resp.hovered() {
                close = true;
            }
        });

    if close {
        app.lightbox = None;
    }
}

fn show_forward_modal(app: &mut TeleFastApp, ui: &mut Ui) {
    let Some((from_chat_id, msg_id)) = app.forwarding_msg else {
        return;
    };
    let palette = app.palette.clone();
    let screen = ui.ctx().content_rect();
    let mut chosen_dest: Option<i64> = None;
    let mut cancel = false;

    egui::Area::new(egui::Id::new("telefast_forward_modal"))
        .order(Order::Foreground)
        .fixed_pos(screen.min)
        .show(ui.ctx(), |ui| {
            let (_, bg_resp) = ui.allocate_exact_size(screen.size(), Sense::click());
            ui.painter().rect_filled(screen, 0.0, palette.overlay);

            let modal_rect = Rect::from_center_size(
                screen.center(),
                Vec2::new(380.0_f32.min(screen.width() - 32.0), 460.0),
            );
            let mut m_ui = ui.new_child(egui::UiBuilder::new().max_rect(modal_rect));
            Frame::NONE
                .fill(palette.panel)
                .stroke(Stroke::new(1.0, palette.outline))
                .corner_radius(CornerRadius::same(16))
                .inner_margin(Margin::same(16))
                .show(&mut m_ui, |ui| {
                    ui.horizontal(|ui| {
                        ui.add(Icon::Forward.image(palette.accent, 18.0));
                        ui.label(
                            RichText::new("Forward message to…")
                                .font(font_bold(15.5))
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
                                "Cancel",
                            )
                            .clicked()
                            {
                                cancel = true;
                            }
                        });
                    });

                    ui.add_space(10.0);
                    ui.add(
                        TextEdit::singleline(&mut app.forward_search)
                            .hint_text("Search destination chat…")
                            .desired_width(f32::INFINITY)
                            .margin(Margin::symmetric(10, 7)),
                    );
                    ui.add_space(8.0);

                    let q = app.forward_search.trim().to_ascii_lowercase();
                    let matches: Vec<(i64, String, Option<PathBuf>)> = app
                        .dialogs
                        .iter()
                        .filter(|d| q.is_empty() || d.title.to_ascii_lowercase().contains(&q))
                        .take(80)
                        .map(|d| (d.peer_id, d.title.clone(), d.avatar_path.clone()))
                        .collect();

                    ScrollArea::vertical()
                        .id_salt("forward_targets_scroll")
                        .max_height(ui.available_height())
                        .show(ui, |ui| {
                            for (pid, title, av) in matches {
                                let (r, resp) = ui.allocate_exact_size(
                                    Vec2::new(ui.available_width(), 44.0),
                                    Sense::click(),
                                );
                                if resp.hovered() {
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
                                let lbl_r = Rect::from_min_size(
                                    Pos2::new(r.min.x + 48.0, r.center().y - 9.0),
                                    Vec2::new(r.width() - 56.0, 18.0),
                                );
                                let mut lbl_ui =
                                    ui.new_child(egui::UiBuilder::new().max_rect(lbl_r));
                                lbl_ui.add(
                                    egui::Label::new(
                                        RichText::new(&title)
                                            .font(font_medium(13.0))
                                            .color(palette.text),
                                    )
                                    .truncate()
                                    .selectable(false),
                                );
                                if resp.clicked() {
                                    chosen_dest = Some(pid);
                                }
                            }
                        });
                });

            if bg_resp.clicked() && !modal_rect.contains(ui.input(|i| i.pointer.interact_pos().unwrap_or_default())) {
                cancel = true;
            }
        });

    if let Some(to_chat_id) = chosen_dest {
        app.send_cmd(BackendCommand::ForwardMessage {
            from_chat_id,
            to_chat_id,
            msg_id,
        });
        app.forwarding_msg = None;
    } else if cancel {
        app.forwarding_msg = None;
    }
}

fn show_confirm_delete_modal(app: &mut TeleFastApp, ui: &mut Ui) {
    let Some((chat_id, msg_id)) = app.confirm_delete_msg else {
        return;
    };
    let palette = app.palette.clone();
    let screen = ui.ctx().content_rect();
    let mut confirm = false;
    let mut cancel = false;

    egui::Area::new(egui::Id::new("telefast_confirm_delete_modal"))
        .order(Order::Foreground)
        .fixed_pos(screen.min)
        .show(ui.ctx(), |ui| {
            let (_, bg_resp) = ui.allocate_exact_size(screen.size(), Sense::click());
            ui.painter().rect_filled(screen, 0.0, palette.overlay);

            let modal_rect = Rect::from_center_size(screen.center(), Vec2::new(340.0, 152.0));
            let mut m_ui = ui.new_child(egui::UiBuilder::new().max_rect(modal_rect));
            Frame::NONE
                .fill(palette.panel)
                .stroke(Stroke::new(1.0, palette.outline))
                .corner_radius(CornerRadius::same(16))
                .inner_margin(Margin::same(18))
                .show(&mut m_ui, |ui| {
                    ui.set_min_size(Vec2::new(304.0, 116.0));
                    ui.label(
                        RichText::new("Delete message?")
                            .font(font_bold(15.5))
                            .color(palette.text),
                    );
                    ui.add_space(6.0);
                    ui.label(
                        RichText::new("Are you sure you want to delete this message?")
                            .font(font_regular(12.5))
                            .color(palette.secondary),
                    );
                    ui.add_space(18.0);
                    ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                        if ui
                            .add(
                                egui::Button::new(
                                    RichText::new("Delete")
                                        .font(font_semibold(12.5))
                                        .color(Color32::WHITE),
                                )
                                .fill(palette.danger)
                                .stroke(Stroke::NONE)
                                .corner_radius(CornerRadius::same(8)),
                            )
                            .clicked()
                        {
                            confirm = true;
                        }
                        if ui
                            .add(
                                egui::Button::new(
                                    RichText::new("Cancel")
                                        .font(font_medium(12.5))
                                        .color(palette.text),
                                )
                                .fill(palette.surface)
                                .stroke(Stroke::new(1.0, palette.outline))
                                .corner_radius(CornerRadius::same(8)),
                            )
                            .clicked()
                        {
                            cancel = true;
                        }
                    });
                });

            if bg_resp.clicked()
                && !modal_rect
                    .contains(ui.input(|i| i.pointer.interact_pos().unwrap_or_default()))
            {
                cancel = true;
            }
        });

    if confirm {
        app.send_cmd(BackendCommand::DeleteMessage { chat_id, msg_id });
        app.confirm_delete_msg = None;
    } else if cancel {
        app.confirm_delete_msg = None;
    }
}
