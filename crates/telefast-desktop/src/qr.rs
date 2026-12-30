use egui::{Color32, CornerRadius, Painter, Pos2, Rect, Stroke, StrokeKind, Vec2};
use qrcode::{Color, QrCode};

/// Crisp vector renderer for Telegram `tg://login?token=...` QR codes.
///
/// Draws exact vector rectangles directly into egui's painter inside a clean
/// white rounded frame with a proper quiet zone, so the QR code remains sharp
/// at every DPI scale and zoom factor.
pub fn paint_qr_code(painter: &Painter, outer_rect: Rect, data: &str, accent: Color32) {
    // Pure white card with subtle rounded corners (high contrast for phone cameras).
    painter.rect(
        outer_rect,
        CornerRadius::same(16),
        Color32::WHITE,
        Stroke::new(1.0, Color32::from_gray(225)),
        StrokeKind::Outside,
    );

    let Ok(code) = QrCode::new(data.as_bytes()) else {
        return;
    };

    let side = code.width();
    if side == 0 {
        return;
    }

    let quiet_zone = 2.0_f32;
    let total_modules = side as f32 + quiet_zone * 2.0;
    let inner_size = outer_rect.width().min(outer_rect.height());
    let module_px = inner_size / total_modules;
    let origin = Pos2::new(
        outer_rect.center().x - inner_size * 0.5 + quiet_zone * module_px,
        outer_rect.center().y - inner_size * 0.5 + quiet_zone * module_px,
    );

    let dark = Color32::from_rgb(17, 19, 24);
    let colors = code.to_colors();

    // Slightly expand each module by 0.25px to eliminate hairline subpixel seams.
    let seam = 0.25_f32;
    let badge_radius = inner_size * 0.125;
    let center = outer_rect.center();

    for y in 0..side {
        for x in 0..side {
            if colors[y * side + x] != Color::Dark {
                continue;
            }
            let min = Pos2::new(
                origin.x + x as f32 * module_px,
                origin.y + y as f32 * module_px,
            );
            let module_rect = Rect::from_min_size(min, Vec2::splat(module_px + seam));
            // Keep center clear for small TeleFast emblem badge (ECC easily tolerates <5%).
            if module_rect.center().distance(center) < badge_radius * 0.92 {
                continue;
            }
            painter.rect_filled(module_rect, CornerRadius::same(1), dark);
        }
    }

    // Center badge circle + lightning paper-plane accent.
    painter.circle_filled(center, badge_radius, Color32::WHITE);
    painter.circle_filled(center, badge_radius * 0.80, accent);

    // Minimal vector paper-plane silhouette inside the badge.
    let s = badge_radius * 0.42;
    let plane = vec![
        Pos2::new(center.x + s * 1.05, center.y - s * 0.85),
        Pos2::new(center.x - s * 1.05, center.y - s * 0.05),
        Pos2::new(center.x - s * 0.15, center.y + s * 0.25),
        Pos2::new(center.x + s * 0.45, center.y + s * 0.95),
    ];
    painter.add(egui::Shape::convex_polygon(
        plane,
        Color32::WHITE,
        Stroke::NONE,
    ));
}
