use egui::{
    Align, Color32, CornerRadius, Frame, Layout, Margin, RichText, Sense, Stroke, TextEdit, Ui,
    Vec2,
};

use crate::model::{AuthState, BackendCommand};
use crate::qr;
use crate::theme::Icon;
use crate::ui::TeleFastApp;
use crate::ui::widgets::{font_bold, font_medium, font_regular, font_semibold};
use crate::wallpaper;

/// Render the centered ZapFast-inspired QR login screen with procedural doodle
/// wallpaper, 64x64 `resvg` emblem, numbered amber instructions, and dark modal
/// for phone number / verification code / 2FA cloud password.
pub fn show_login_screen(app: &mut TeleFastApp, ui: &mut Ui) {
    let palette = app.palette.clone();
    let full_rect = ui.max_rect();

    // Background fill + vector doodle wallpaper.
    ui.painter().rect_filled(full_rect, 0.0, palette.chat_bg);
    wallpaper::paint_doodle_wallpaper(ui.painter(), full_rect, palette.dark, palette.accent);

    // Centered login card.
    let card_w = 428.0_f32.min(full_rect.width() - 32.0);
    let card_h = 560.0_f32.min(full_rect.height() - 32.0);
    let card_rect = egui::Rect::from_center_size(full_rect.center(), Vec2::new(card_w, card_h));

    // Soft drop shadow behind card.
    ui.painter().rect_filled(
        card_rect.translate(Vec2::new(0.0, 10.0)).expand(2.0),
        CornerRadius::same(22),
        palette.shadow,
    );

    let mut card_ui = ui.new_child(
        egui::UiBuilder::new()
            .max_rect(card_rect)
            .layout(Layout::top_down(Align::Center)),
    );

    Frame::NONE
        .fill(palette.panel)
        .stroke(Stroke::new(1.0, palette.outline))
        .corner_radius(CornerRadius::same(20))
        .inner_margin(Margin::symmetric(32, 28))
        .show(&mut card_ui, |ui| {
            ui.set_min_size(Vec2::new(card_w - 64.0, card_h - 56.0));
            ui.vertical_centered(|ui| {
                // 64x64 resvg TeleFast SVG emblem.
                if let Some(tex) = &app.emblem_texture {
                    ui.add(
                        egui::Image::from_texture(tex)
                            .fit_to_exact_size(Vec2::splat(64.0))
                            .corner_radius(CornerRadius::same(16)),
                    );
                }
                ui.add_space(12.0);
                ui.label(
                    RichText::new("Sign in to TeleFast")
                        .font(font_bold(22.0))
                        .color(palette.text),
                );
                ui.add_space(4.0);
                ui.label(
                    RichText::new("Scan the QR code with your Telegram mobile app")
                        .font(font_regular(13.0))
                        .color(palette.secondary),
                );
                ui.add_space(18.0);

                // Crisp white QR box (216x216).
                let qr_size = Vec2::splat(216.0);
                let (qr_rect, _) = ui.allocate_exact_size(qr_size, Sense::hover());

                match &app.auth_state {
                    AuthState::QrReady { url, .. } => {
                        qr::paint_qr_code(ui.painter(), qr_rect, url, palette.accent);
                    }
                    AuthState::QrMigrating => {
                        ui.painter().rect_filled(
                            qr_rect,
                            CornerRadius::same(16),
                            palette.surface,
                        );
                        ui.painter().text(
                            qr_rect.center(),
                            egui::Align2::CENTER_CENTER,
                            "Switching datacenter…",
                            font_medium(13.5),
                            palette.accent,
                        );
                    }
                    _ => {
                        ui.painter().rect_filled(
                            qr_rect,
                            CornerRadius::same(16),
                            palette.surface,
                        );
                        ui.painter().text(
                            qr_rect.center(),
                            egui::Align2::CENTER_CENTER,
                            "Generating QR code…",
                            font_medium(13.5),
                            palette.secondary,
                        );
                    }
                }

                ui.add_space(10.0);
                if ui
                    .add(
                        egui::Button::new(
                            RichText::new("Refresh QR")
                                .font(font_medium(12.0))
                                .color(palette.secondary),
                        )
                        .fill(Color32::TRANSPARENT)
                        .stroke(Stroke::NONE),
                    )
                    .clicked()
                {
                    app.send_cmd(BackendCommand::RefreshQr);
                }

                ui.add_space(12.0);

                // Numbered steps with amber accent badges.
                let steps = [
                    "Open Telegram on your phone",
                    "Go to Settings → Devices → Link Desktop Device",
                    "Point your phone at this screen to confirm login",
                ];
                ui.with_layout(Layout::top_down(Align::Min), |ui| {
                    ui.set_max_width(340.0);
                    for (idx, step) in steps.iter().enumerate() {
                        ui.horizontal(|ui| {
                            let (badge_rect, _) =
                                ui.allocate_exact_size(Vec2::splat(20.0), Sense::hover());
                            ui.painter().circle_filled(
                                badge_rect.center(),
                                10.0,
                                palette.accent,
                            );
                            ui.painter().text(
                                badge_rect.center(),
                                egui::Align2::CENTER_CENTER,
                                format!("{}", idx + 1),
                                font_bold(11.0),
                                palette.on_accent,
                            );
                            ui.add_space(4.0);
                            ui.label(
                                RichText::new(*step)
                                    .font(font_regular(12.5))
                                    .color(palette.text),
                            );
                        });
                        ui.add_space(4.0);
                    }
                });

                ui.add_space(14.0);

                let link_btn = ui.add(
                    egui::Button::new(
                        RichText::new("Link with phone number instead")
                            .font(font_semibold(13.0))
                            .color(palette.accent),
                    )
                    .fill(Color32::TRANSPARENT)
                    .stroke(Stroke::NONE),
                );
                if link_btn.clicked() {
                    app.send_cmd(BackendCommand::SwitchToPhoneLogin);
                }
            });
        });

    // Dark modal overlay for Phone, Code, and 2FA Password steps.
    let show_modal = matches!(
        app.auth_state,
        AuthState::PhoneInput | AuthState::CodeInput { .. } | AuthState::PasswordInput { .. }
    );
    if show_modal {
        show_auth_modal(app, ui, full_rect);
    }
}

fn show_auth_modal(app: &mut TeleFastApp, ui: &mut Ui, full_rect: egui::Rect) {
    let palette = app.palette.clone();
    // Dimmed backdrop covering the whole window.
    ui.painter().rect_filled(full_rect, 0.0, palette.overlay);

    let modal_w = 390.0_f32.min(full_rect.width() - 32.0);
    let modal_h = 310.0_f32;
    let modal_rect = egui::Rect::from_center_size(full_rect.center(), Vec2::new(modal_w, modal_h));

    let mut modal_ui = ui.new_child(
        egui::UiBuilder::new()
            .max_rect(modal_rect)
            .layout(Layout::top_down(Align::Min)),
    );

    Frame::NONE
        .fill(palette.panel)
        .stroke(Stroke::new(1.0, palette.outline))
        .corner_radius(CornerRadius::same(18))
        .inner_margin(Margin::same(26))
        .show(&mut modal_ui, |ui| {
            ui.set_min_size(Vec2::new(modal_w - 52.0, modal_h - 52.0));

            match app.auth_state.clone() {
                AuthState::PhoneInput => {
                    ui.horizontal(|ui| {
                        ui.add(Icon::Smartphone.image(palette.accent, 20.0));
                        ui.label(
                            RichText::new("Sign in with Phone")
                                .font(font_bold(18.0))
                                .color(palette.text),
                        );
                    });
                    ui.add_space(6.0);
                    ui.label(
                        RichText::new("Include your country code (e.g. +51 987 654 321).")
                            .font(font_regular(12.5))
                            .color(palette.secondary),
                    );
                    ui.add_space(16.0);

                    let resp = ui.add(
                        TextEdit::singleline(&mut app.login_phone)
                            .hint_text("+51 999 999 999")
                            .desired_width(f32::INFINITY)
                            .margin(Margin::symmetric(12, 10))
                            .font(font_medium(15.0)),
                    );
                    let enter = resp.lost_focus()
                        && ui.input(|i| i.key_pressed(egui::Key::Enter));

                    ui.add_space(18.0);
                    let send_clicked = primary_accent_button(ui, "Send Verification Code", &palette);
                    if send_clicked || enter {
                        let phone = app.login_phone.clone();
                        app.send_cmd(BackendCommand::RequestPhoneCode { phone });
                    }

                    ui.add_space(10.0);
                    if secondary_link_button(ui, "← Back to QR code", &palette) {
                        app.send_cmd(BackendCommand::SwitchToQrLogin);
                    }
                }
                AuthState::CodeInput { phone } => {
                    ui.horizontal(|ui| {
                        ui.add(Icon::Smartphone.image(palette.accent, 20.0));
                        ui.label(
                            RichText::new("Enter Login Code")
                                .font(font_bold(18.0))
                                .color(palette.text),
                        );
                    });
                    ui.add_space(6.0);
                    ui.label(
                        RichText::new(format!("We sent a Telegram code to {phone}."))
                            .font(font_regular(12.5))
                            .color(palette.secondary),
                    );
                    ui.add_space(16.0);

                    let resp = ui.add(
                        TextEdit::singleline(&mut app.login_code)
                            .hint_text("12345")
                            .desired_width(f32::INFINITY)
                            .margin(Margin::symmetric(12, 10))
                            .font(font_bold(18.0)),
                    );
                    let enter = resp.lost_focus()
                        && ui.input(|i| i.key_pressed(egui::Key::Enter));

                    ui.add_space(18.0);
                    let submit = primary_accent_button(ui, "Sign In", &palette);
                    if submit || enter {
                        let code = app.login_code.clone();
                        app.send_cmd(BackendCommand::SubmitPhoneCode { code });
                    }

                    ui.add_space(10.0);
                    ui.horizontal(|ui| {
                        if secondary_link_button(ui, "Change number", &palette) {
                            app.login_code.clear();
                            app.send_cmd(BackendCommand::SwitchToPhoneLogin);
                        }
                        ui.add_space(12.0);
                        if secondary_link_button(ui, "Use QR code", &palette) {
                            app.login_code.clear();
                            app.send_cmd(BackendCommand::SwitchToQrLogin);
                        }
                    });
                }
                AuthState::PasswordInput { hint } => {
                    ui.horizontal(|ui| {
                        ui.add(Icon::Lock.image(palette.accent, 20.0));
                        ui.label(
                            RichText::new("Two-Step Verification")
                                .font(font_bold(18.0))
                                .color(palette.text),
                        );
                    });
                    ui.add_space(6.0);
                    let sub = match hint.as_deref().filter(|h| !h.is_empty()) {
                        Some(h) => format!("Your account is protected. Hint: {h}"),
                        None => "Enter your Telegram cloud password to finish signing in.".to_owned(),
                    };
                    ui.label(
                        RichText::new(sub)
                            .font(font_regular(12.5))
                            .color(palette.secondary),
                    );
                    ui.add_space(16.0);

                    let mut enter = false;
                    ui.horizontal(|ui| {
                        let resp = ui.add(
                            TextEdit::singleline(&mut app.login_password)
                                .password(!app.login_show_password)
                                .hint_text("Cloud password")
                                .desired_width(ui.available_width() - 38.0)
                                .margin(Margin::symmetric(12, 10))
                                .font(font_medium(14.5)),
                        );
                        enter = resp.lost_focus()
                            && ui.input(|i| i.key_pressed(egui::Key::Enter));

                        let eye_icon = if app.login_show_password {
                            Icon::EyeOff
                        } else {
                            Icon::Eye
                        };
                        if crate::ui::widgets::icon_button(
                            ui,
                            eye_icon,
                            18.0,
                            34.0,
                            palette.secondary,
                            palette.surface_hover,
                            "Show/hide password",
                        )
                        .clicked()
                        {
                            app.login_show_password = !app.login_show_password;
                        }
                    });

                    ui.add_space(18.0);
                    let submit = primary_accent_button(ui, "Verify Password", &palette);
                    if submit || enter {
                        let password = std::mem::take(&mut app.login_password);
                        app.send_cmd(BackendCommand::Submit2FaPassword { password });
                    }

                    ui.add_space(10.0);
                    if secondary_link_button(ui, "← Back to QR code", &palette) {
                        app.login_password.clear();
                        app.send_cmd(BackendCommand::SwitchToQrLogin);
                    }
                }
                _ => {}
            }
        });
}

fn primary_accent_button(
    ui: &mut Ui,
    label: &str,
    palette: &crate::theme::TeleFastPalette,
) -> bool {
    ui.add_sized(
        Vec2::new(ui.available_width(), 40.0),
        egui::Button::new(
            RichText::new(label)
                .font(font_semibold(14.0))
                .color(palette.on_accent),
        )
        .fill(palette.accent)
        .stroke(Stroke::NONE)
        .corner_radius(CornerRadius::same(10)),
    )
    .clicked()
}

fn secondary_link_button(
    ui: &mut Ui,
    label: &str,
    palette: &crate::theme::TeleFastPalette,
) -> bool {
    ui.add(
        egui::Button::new(
            RichText::new(label)
                .font(font_medium(12.5))
                .color(palette.secondary),
        )
        .fill(Color32::TRANSPARENT)
        .stroke(Stroke::NONE),
    )
    .clicked()
}
