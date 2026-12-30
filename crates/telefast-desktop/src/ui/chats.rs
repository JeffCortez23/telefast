use egui::{
    Align2, Color32, CornerRadius, Frame, Margin, Pos2, Rect, RichText, ScrollArea, Sense, Stroke,
    TextEdit, Ui, Vec2,
};

use crate::model::{BackendCommand, PeerKindTag};
use crate::theme::Icon;
use crate::ui::widgets::{
    AvatarSpec, avatar_widget, font_bold, font_medium, font_regular, font_semibold,
    format_dialog_time, icon_button, topic_color, truncate_chars, unread_badge,
};
use crate::ui::{FolderSelection, TeleFastApp};

/// Resizable chats sidebar featuring zero-clone virtualized rows (`ScrollArea::show_rows`),
/// search, unread filter, archived view, Forum Topics sub-view, and right-click context menu.
pub fn show_chats_panel(app: &mut TeleFastApp, ui: &mut Ui) {
    let palette = app.palette.clone();

    egui::Panel::left("telefast_chats_list")
        .default_size(312.0)
        .size_range(240.0..=450.0)
        .resizable(true)
        .show_separator_line(false)
        .frame(
            Frame::NONE
                .fill(palette.panel)
                .stroke(Stroke::new(1.0, palette.outline))
                .inner_margin(Margin::ZERO),
        )
        .show(ui, |ui| {
            // If a Forum group is expanded, show its Topics sidebar instead of the chat list.
            if let Some(forum_chat_id) = app.active_forum_chat {
                show_forum_topics_sidebar(app, ui, forum_chat_id);
                return;
            }

            // Top bar: Search input or Archived header
            Frame::NONE
                .fill(palette.panel)
                .inner_margin(Margin::symmetric(12, 10))
                .show(ui, |ui| {
                    if app.selected_folder == FolderSelection::Archived {
                        ui.horizontal(|ui| {
                            if icon_button(
                                ui,
                                Icon::ArrowLeft,
                                18.0,
                                32.0,
                                palette.text,
                                palette.surface_hover,
                                "Back to All Chats",
                            )
                            .clicked()
                            {
                                app.selected_folder = FolderSelection::All;
                            }
                            ui.add_space(4.0);
                            ui.label(
                                RichText::new("Archived Chats")
                                    .font(font_semibold(15.0))
                                    .color(palette.text),
                            );
                        });
                        ui.add_space(8.0);
                    } else if let FolderSelection::Folder(fid) = app.selected_folder
                        && let Some(folder) = app.folders.iter().find(|f| f.id == fid)
                    {
                        ui.horizontal(|ui| {
                            if let Some(ref em) = folder.emoticon
                                && !em.trim().is_empty()
                            {
                                let (r, _) =
                                    ui.allocate_exact_size(Vec2::splat(18.0), Sense::hover());
                                crate::emoji::paint_cluster(ui, em.trim(), r);
                            }
                            ui.label(
                                RichText::new(&folder.title)
                                    .font(font_semibold(15.0))
                                    .color(palette.text),
                            );
                        });
                        ui.add_space(8.0);
                    }

                    // Search field + Unread toggle chip
                    ui.horizontal(|ui| {
                        let search_frame = Frame::NONE
                            .fill(palette.surface)
                            .stroke(Stroke::new(1.0, palette.outline))
                            .corner_radius(CornerRadius::same(10))
                            .inner_margin(Margin::symmetric(10, 6));
                        search_frame.show(ui, |ui| {
                            ui.horizontal(|ui| {
                                ui.add(Icon::Search.image(palette.dim, 15.0));
                                let edit_w = (ui.available_width()
                                    - if app.search_query.is_empty() { 4.0 } else { 24.0 })
                                    .max(60.0);
                                let resp = ui.add(
                                    TextEdit::singleline(&mut app.search_query)
                                        .hint_text("Search chats…")
                                        .frame(Frame::NONE)
                                        .desired_width(edit_w)
                                        .font(font_regular(13.0)),
                                );
                                if app.focus_search {
                                    resp.request_focus();
                                    app.focus_search = false;
                                }
                                if !app.search_query.is_empty()
                                    && icon_button(
                                        ui,
                                        Icon::X,
                                        13.0,
                                        20.0,
                                        palette.secondary,
                                        palette.surface_hover,
                                        "Clear search",
                                    )
                                    .clicked()
                                {
                                    app.search_query.clear();
                                }
                            });
                        });
                    });

                    ui.add_space(6.0);
                    ui.horizontal(|ui| {
                        let unread_btn = egui::Button::new(
                            RichText::new("Unread")
                                .font(font_medium(11.5))
                                .color(if app.filter_unread_only {
                                    palette.on_accent
                                } else {
                                    palette.secondary
                                }),
                        )
                        .fill(if app.filter_unread_only {
                            palette.accent
                        } else {
                            palette.surface
                        })
                        .stroke(Stroke::NONE)
                        .corner_radius(CornerRadius::same(10));
                        if ui.add(unread_btn).clicked() {
                            app.filter_unread_only = !app.filter_unread_only;
                        }

                        if app.dialogs_loading {
                            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                                ui.label(
                                    RichText::new(format!("Syncing ({})…", app.dialogs.len()))
                                        .font(font_regular(11.0))
                                        .color(palette.dim),
                                );
                            });
                        }
                    });
                });

            ui.painter().hline(
                ui.max_rect().x_range(),
                ui.cursor().top(),
                Stroke::new(1.0, palette.outline),
            );

            // Build lightweight index list — ZERO cloning of `DialogSummary`!
            let query = app.search_query.trim().to_ascii_lowercase();
            let active_folder = match app.selected_folder {
                FolderSelection::Folder(fid) => app.folders.iter().find(|f| f.id == fid).cloned(),
                _ => None,
            };

            let filtered_indices: Vec<usize> = app
                .dialogs
                .iter()
                .enumerate()
                .filter(|(_, d)| {
                    match app.selected_folder {
                        FolderSelection::All => {
                            if d.archived && query.is_empty() {
                                return false;
                            }
                        }
                        FolderSelection::Archived => {
                            if !d.archived {
                                return false;
                            }
                        }
                        FolderSelection::Folder(_) => {
                            if let Some(ref folder) = active_folder
                                && !folder.matches(d)
                            {
                                return false;
                            }
                        }
                    }
                    if app.filter_unread_only && d.unread_count == 0 {
                        return false;
                    }
                    if !query.is_empty() {
                        let in_title = d.title.to_ascii_lowercase().contains(&query);
                        let in_user = d
                            .username
                            .as_deref()
                            .is_some_and(|u| u.to_ascii_lowercase().contains(&query));
                        let in_last = d.last_message_text.to_ascii_lowercase().contains(&query);
                        return in_title || in_user || in_last;
                    }
                    true
                })
                .map(|(i, _)| i)
                .collect();

            if filtered_indices.is_empty() {
                ui.centered_and_justified(|ui| {
                    let msg = if app.dialogs_loading {
                        "Loading conversations…"
                    } else if !query.is_empty() {
                        "No matching chats"
                    } else {
                        "No conversations here"
                    };
                    ui.label(
                        RichText::new(msg)
                            .font(font_regular(13.0))
                            .color(palette.dim),
                    );
                });
                return;
            }

            let compact = app.settings.compact_chat_list;
            let show_badges = app.settings.show_unread_badges;
            let row_height = if compact { 54.0_f32 } else { 66.0_f32 };
            let av_size = if compact { 36.0_f32 } else { 44.0_f32 };
            let mut open_action: Option<(i64, bool)> = None;
            let mut ctx_command: Option<BackendCommand> = None;
            let mut open_info_chat: Option<i64> = None;
            let mut missing_avatars: Vec<i64> = Vec::new();

            ScrollArea::vertical()
                .id_salt("virtualized_chats_scroll")
                .auto_shrink([false, false])
                .show_rows(ui, row_height, filtered_indices.len(), |ui, row_range| {
                    ui.spacing_mut().item_spacing.y = 0.0;
                    for slot in row_range {
                        let idx = filtered_indices[slot];
                        let peer_id = app.dialogs[idx].peer_id;
                        let is_selected = app.active_chat_id == Some(peer_id);

                        let (rect, resp) = ui.allocate_exact_size(
                            Vec2::new(ui.available_width(), row_height),
                            Sense::click(),
                        );

                        // Row background
                        let bg = if is_selected {
                            palette.surface_active
                        } else if resp.hovered() {
                            palette.surface_hover
                        } else {
                            Color32::TRANSPARENT
                        };
                        if bg != Color32::TRANSPARENT {
                            ui.painter().rect_filled(
                                rect.shrink2(Vec2::new(6.0, 2.0)),
                                CornerRadius::same(10),
                                bg,
                            );
                        }

                        // Borrow dialog immutably after extracting primitive copies needed for avatar.
                        let (
                            title,
                            last_text,
                            last_date,
                            unread,
                            pinned,
                            archived,
                            muted,
                            is_forum,
                            is_verified,
                            online,
                            peer_kind,
                            avatar_path,
                        ) = {
                            let d = &app.dialogs[idx];
                            (
                                d.title.as_str(),
                                d.last_message_text.as_str(),
                                d.last_message_date,
                                d.unread_count,
                                d.pinned,
                                d.archived,
                                d.muted,
                                d.is_forum,
                                d.is_verified,
                                d.online,
                                d.peer_kind,
                                d.avatar_path.clone(),
                            )
                        };

                        // Queue visible peer's avatar on demand if not yet cached!
                        if avatar_path.is_none() {
                            missing_avatars.push(peer_id);
                        }

                        // Avatar on left
                        let av_rect = Rect::from_min_size(
                            Pos2::new(rect.min.x + 14.0, rect.center().y - av_size * 0.5),
                            Vec2::splat(av_size),
                        );
                        let mut av_ui = ui.new_child(egui::UiBuilder::new().max_rect(av_rect));
                        avatar_widget(
                            &mut av_ui,
                            AvatarSpec {
                                peer_id,
                                title,
                                path: avatar_path.as_deref(),
                                size: av_size,
                                online,
                            },
                            &mut app.image_cache,
                            &palette,
                        );

                        // Text area bounds
                        let text_left = rect.min.x + 14.0 + av_size + 10.0;
                        let text_right = rect.max.x - 14.0;
                        let top_y = rect.min.y + if compact { 8.0 } else { 13.0 };
                        let bot_y = rect.min.y + if compact { 30.0 } else { 39.0 };

                        // Right-aligned timestamp
                        let time_str = format_dialog_time(last_date, app.settings.use_24h_time);
                        let time_galley = ui.painter().layout_no_wrap(
                            time_str,
                            font_regular(11.0),
                            palette.dim,
                        );
                        let time_w = time_galley.size().x;
                        ui.painter().galley(
                            Pos2::new(text_right - time_w, top_y + 1.0),
                            time_galley,
                            palette.dim,
                        );

                        // Kind prefix icon (Forum / Channel / Group)
                        let mut title_x = text_left;
                        if is_forum {
                            let ir = Rect::from_min_size(
                                Pos2::new(title_x, top_y + 1.5),
                                Vec2::splat(13.0),
                            );
                            Icon::Hash.image(palette.accent, 13.0).paint_at(ui, ir);
                            title_x += 17.0;
                        } else if peer_kind == PeerKindTag::Channel {
                            let ir = Rect::from_min_size(
                                Pos2::new(title_x, top_y + 1.5),
                                Vec2::splat(13.0),
                            );
                            Icon::Megaphone
                                .image(palette.secondary, 13.0)
                                .paint_at(ui, ir);
                            title_x += 17.0;
                        } else if peer_kind == PeerKindTag::Group {
                            let ir = Rect::from_min_size(
                                Pos2::new(title_x, top_y + 1.5),
                                Vec2::splat(13.0),
                            );
                            Icon::Users
                                .image(palette.secondary, 13.0)
                                .paint_at(ui, ir);
                            title_x += 17.0;
                        }

                        // Chat title (truncated cleanly with full-color emoji via EmojiPlugin!)
                        let title_max_w = (text_right - time_w - 10.0 - title_x).max(40.0);
                        let title_rect = Rect::from_min_size(
                            Pos2::new(title_x, top_y - 1.0),
                            Vec2::new(title_max_w, 20.0),
                        );
                        let title_display = if is_verified {
                            format!("{title} ✓")
                        } else {
                            title.to_owned()
                        };
                        let mut title_ui = ui.new_child(egui::UiBuilder::new().max_rect(title_rect));
                        title_ui.add(
                            egui::Label::new(
                                RichText::new(title_display)
                                    .font(font_semibold(13.5))
                                    .color(palette.text),
                            )
                            .truncate()
                            .selectable(false),
                        );

                        // Bottom right badges: Unread count, Mute icon, Pin icon
                        let mut right_edge = text_right;
                        if show_badges && unread > 0 {
                            let bw = unread_badge(
                                ui.painter(),
                                Pos2::new(right_edge, bot_y + 7.0),
                                unread,
                                muted,
                                &palette,
                            );
                            right_edge -= bw + 6.0;
                        }
                        if pinned {
                            let pr = Rect::from_center_size(
                                Pos2::new(right_edge - 6.0, bot_y + 7.0),
                                Vec2::splat(12.0),
                            );
                            Icon::Pin.image(palette.dim, 12.0).paint_at(ui, pr);
                            right_edge -= 16.0;
                        }
                        if muted {
                            let mr = Rect::from_center_size(
                                Pos2::new(right_edge - 6.0, bot_y + 7.0),
                                Vec2::splat(12.0),
                            );
                            Icon::VolumeOff.image(palette.dim, 12.0).paint_at(ui, mr);
                            right_edge -= 16.0;
                        }

                        // Last message snippet (color emojis rendered by EmojiPlugin)
                        let preview_w = (right_edge - text_left - 4.0).max(40.0);
                        let preview_rect = Rect::from_min_size(
                            Pos2::new(text_left, bot_y),
                            Vec2::new(preview_w, 18.0),
                        );
                        let mut prev_ui =
                            ui.new_child(egui::UiBuilder::new().max_rect(preview_rect));
                        prev_ui.add(
                            egui::Label::new(
                                RichText::new(if last_text.is_empty() {
                                    "No messages yet"
                                } else {
                                    last_text
                                })
                                .font(font_regular(12.5))
                                .color(palette.secondary),
                            )
                            .truncate()
                            .selectable(false),
                        );

                        if resp.clicked() {
                            open_action = Some((peer_id, is_forum));
                        }

                        // Right-click context menu
                        resp.context_menu(|ui| {
                            if ui
                                .button(if pinned { "Unpin chat" } else { "Pin chat" })
                                .clicked()
                            {
                                ctx_command = Some(BackendCommand::TogglePinDialog {
                                    chat_id: peer_id,
                                    pinned: !pinned,
                                });
                                ui.close();
                            }
                            if ui
                                .button(if muted {
                                    "Unmute notifications"
                                } else {
                                    "Mute notifications"
                                })
                                .clicked()
                            {
                                ctx_command = Some(BackendCommand::ToggleMuteDialog {
                                    chat_id: peer_id,
                                    muted: !muted,
                                });
                                ui.close();
                            }
                            if ui
                                .button(if archived {
                                    "Unarchive chat"
                                } else {
                                    "Archive chat"
                                })
                                .clicked()
                            {
                                ctx_command = Some(BackendCommand::ToggleArchiveDialog {
                                    chat_id: peer_id,
                                    archived: !archived,
                                });
                                ui.close();
                            }
                            if unread > 0 && ui.button("Mark as read").clicked() {
                                ctx_command = Some(BackendCommand::MarkAsRead { chat_id: peer_id });
                                ui.close();
                            }
                            ui.separator();
                            if ui.button("Chat info").clicked() {
                                open_info_chat = Some(peer_id);
                                ui.close();
                            }
                        });
                    }
                });

            for pid in missing_avatars {
                app.request_avatar_if_missing(pid, false);
            }
            if let Some((peer_id, is_forum)) = open_action {
                if is_forum {
                    app.active_forum_chat = Some(peer_id);
                    app.send_cmd(BackendCommand::LoadForumTopics { chat_id: peer_id });
                } else {
                    app.open_chat(peer_id, None);
                }
            }
            if let Some(cmd) = ctx_command {
                app.apply_optimistic_dialog_cmd(&cmd);
                app.send_cmd(cmd);
            }
            if let Some(peer_id) = open_info_chat {
                app.open_chat(peer_id, None);
                app.show_info_panel = true;
                app.send_cmd(BackendCommand::LoadPeerLinks { chat_id: peer_id });
            }
        });
}

fn show_forum_topics_sidebar(app: &mut TeleFastApp, ui: &mut Ui, chat_id: i64) {
    let palette = app.palette.clone();
    let forum_title = app
        .dialogs
        .iter()
        .find(|d| d.peer_id == chat_id)
        .map(|d| d.title.clone())
        .unwrap_or_else(|| "Forum".to_owned());

    Frame::NONE
        .fill(palette.panel)
        .inner_margin(Margin::symmetric(12, 10))
        .show(ui, |ui| {
            ui.horizontal(|ui| {
                if icon_button(
                    ui,
                    Icon::ArrowLeft,
                    18.0,
                    32.0,
                    palette.text,
                    palette.surface_hover,
                    "Back to chats",
                )
                .clicked()
                {
                    app.active_forum_chat = None;
                }
                ui.add_space(4.0);
                ui.vertical(|ui| {
                    ui.add(
                        egui::Label::new(
                            RichText::new(&forum_title)
                                .font(font_semibold(14.5))
                                .color(palette.text),
                        )
                        .truncate()
                        .selectable(false),
                    );
                    let count = app.forum_topics.get(&chat_id).map_or(0, Vec::len);
                    ui.label(
                        RichText::new(format!("{count} topics"))
                            .font(font_regular(11.5))
                            .color(palette.secondary),
                    );
                });
            });
        });

    ui.painter().hline(
        ui.max_rect().x_range(),
        ui.cursor().top(),
        Stroke::new(1.0, palette.outline),
    );

    let topics = app.forum_topics.get(&chat_id).cloned().unwrap_or_default();
    if topics.is_empty() {
        ui.centered_and_justified(|ui| {
            ui.label(
                RichText::new("Loading forum topics…")
                    .font(font_regular(13.0))
                    .color(palette.dim),
            );
        });
        return;
    }

    let mut select_topic: Option<i32> = None;
    ScrollArea::vertical()
        .id_salt(("forum_topics", chat_id))
        .auto_shrink([false, false])
        .show(ui, |ui| {
            ui.spacing_mut().item_spacing.y = 2.0;
            for topic in &topics {
                let selected =
                    app.active_chat_id == Some(chat_id) && app.active_topic_id == Some(topic.id);
                let (rect, resp) =
                    ui.allocate_exact_size(Vec2::new(ui.available_width(), 60.0), Sense::click());
                let bg = if selected {
                    palette.surface_active
                } else if resp.hovered() {
                    palette.surface_hover
                } else {
                    Color32::TRANSPARENT
                };
                if bg != Color32::TRANSPARENT {
                    ui.painter().rect_filled(
                        rect.shrink2(Vec2::new(6.0, 2.0)),
                        CornerRadius::same(10),
                        bg,
                    );
                }

                // Topic badge icon
                let badge_c = Pos2::new(rect.min.x + 30.0, rect.center().y);
                let tint = topic_color(topic.icon_color);
                ui.painter()
                    .circle_filled(badge_c, 16.0, tint.gamma_multiply(0.22));
                ui.painter().text(
                    badge_c,
                    Align2::CENTER_CENTER,
                    "#",
                    font_bold(15.0),
                    tint,
                );

                let text_left = rect.min.x + 56.0;
                let text_right = rect.max.x - 14.0;
                let time_str = format_dialog_time(topic.last_message_date, app.settings.use_24h_time);
                let time_galley =
                    ui.painter()
                        .layout_no_wrap(time_str, font_regular(11.0), palette.dim);
                let time_w = time_galley.size().x;
                ui.painter().galley(
                    Pos2::new(text_right - time_w, rect.min.y + 11.0),
                    time_galley,
                    palette.dim,
                );

                let title_rect = Rect::from_min_size(
                    Pos2::new(text_left, rect.min.y + 10.0),
                    Vec2::new((text_right - time_w - text_left - 8.0).max(40.0), 19.0),
                );
                let mut t_ui = ui.new_child(egui::UiBuilder::new().max_rect(title_rect));
                t_ui.add(
                    egui::Label::new(
                        RichText::new(&topic.title)
                            .font(font_semibold(13.5))
                            .color(palette.text),
                    )
                    .truncate()
                    .selectable(false),
                );

                let mut right_edge = text_right;
                if topic.unread_count > 0 {
                    let bw = unread_badge(
                        ui.painter(),
                        Pos2::new(right_edge, rect.min.y + 41.0),
                        topic.unread_count,
                        false,
                        &palette,
                    );
                    right_edge -= bw + 6.0;
                }

                let prev_rect = Rect::from_min_size(
                    Pos2::new(text_left, rect.min.y + 33.0),
                    Vec2::new((right_edge - text_left - 4.0).max(40.0), 18.0),
                );
                let mut p_ui = ui.new_child(egui::UiBuilder::new().max_rect(prev_rect));
                p_ui.add(
                    egui::Label::new(
                        RichText::new(truncate_chars(&topic.last_message_text, 64))
                            .font(font_regular(12.0))
                            .color(palette.secondary),
                    )
                    .truncate()
                    .selectable(false),
                );

                if resp.clicked() {
                    select_topic = Some(topic.id);
                }
            }
        });

    if let Some(tid) = select_topic {
        app.open_chat(chat_id, Some(tid));
    }
}
