use egui::{Color32, CornerRadius, Painter, Pos2, Rect, Stroke, StrokeKind, Vec2};

/// Procedural vector doodle wallpaper inspired by ZapFast and Telegram Desktop.
///
/// Paints a subtle, tiled geometric pattern (chat bubbles, paper planes, stars,
/// sparks, headphones/circles, envelopes) clipped strictly to `bounds`.
/// Zero bitmap allocations and virtually zero GPU cost.
pub fn paint_doodle_wallpaper(painter: &Painter, bounds: Rect, dark_mode: bool, accent: Color32) {
    let clipped = painter.with_clip_rect(bounds);

    let line_color = if dark_mode {
        Color32::from_rgba_unmultiplied(255, 255, 255, 11)
    } else {
        Color32::from_rgba_unmultiplied(25, 35, 50, 14)
    };
    let accent_soft = Color32::from_rgba_unmultiplied(
        accent.r(),
        accent.g(),
        accent.b(),
        if dark_mode { 14 } else { 16 },
    );

    let stroke = Stroke::new(1.25, line_color);
    let accent_stroke = Stroke::new(1.25, accent_soft);

    let tile = 136.0_f32;
    let cols = (bounds.width() / tile).ceil() as i32 + 1;
    let rows = (bounds.height() / tile).ceil() as i32 + 1;

    for r in 0..rows {
        for c in 0..cols {
            let ox = bounds.min.x + c as f32 * tile + if r % 2 == 1 { tile * 0.5 } else { 0.0 };
            let oy = bounds.min.y + r as f32 * tile;
            let origin = Pos2::new(ox, oy);

            // 1. Mini chat bubble
            let bubble = Rect::from_min_size(origin + Vec2::new(14.0, 16.0), Vec2::new(26.0, 18.0));
            clipped.rect_stroke(bubble, CornerRadius::same(6), stroke, StrokeKind::Inside);
            clipped.line_segment(
                [
                    bubble.min + Vec2::new(6.0, 7.0),
                    bubble.min + Vec2::new(19.0, 7.0),
                ],
                stroke,
            );
            clipped.line_segment(
                [
                    bubble.min + Vec2::new(6.0, 11.5),
                    bubble.min + Vec2::new(14.0, 11.5),
                ],
                stroke,
            );

            // 2. Paper plane doodle (tinted softly with theme accent)
            let p = origin + Vec2::new(82.0, 22.0);
            clipped.line_segment([p, p + Vec2::new(22.0, -7.0)], accent_stroke);
            clipped.line_segment(
                [p + Vec2::new(22.0, -7.0), p + Vec2::new(15.0, 12.0)],
                accent_stroke,
            );
            clipped.line_segment(
                [p + Vec2::new(15.0, 12.0), p + Vec2::new(9.0, 5.0)],
                accent_stroke,
            );
            clipped.line_segment([p + Vec2::new(9.0, 5.0), p], accent_stroke);
            clipped.line_segment(
                [p + Vec2::new(9.0, 5.0), p + Vec2::new(22.0, -7.0)],
                accent_stroke,
            );

            // 3. Four-point sparkle star
            let s = origin + Vec2::new(56.0, 74.0);
            clipped.line_segment([s + Vec2::new(0.0, -9.0), s + Vec2::new(0.0, 9.0)], stroke);
            clipped.line_segment([s + Vec2::new(-9.0, 0.0), s + Vec2::new(9.0, 0.0)], stroke);
            clipped.circle_stroke(s, 3.0, stroke);

            // 4. Lightning bolt (Fast motif)
            let z = origin + Vec2::new(104.0, 84.0);
            clipped.line_segment([z + Vec2::new(4.0, -10.0), z + Vec2::new(-4.0, 1.0)], accent_stroke);
            clipped.line_segment([z + Vec2::new(-4.0, 1.0), z + Vec2::new(2.0, 1.0)], accent_stroke);
            clipped.line_segment([z + Vec2::new(2.0, 1.0), z + Vec2::new(-3.0, 11.0)], accent_stroke);

            // 5. Small concentric dot / ring
            let d = origin + Vec2::new(24.0, 98.0);
            clipped.circle_stroke(d, 7.0, stroke);
            clipped.circle_filled(d, 2.0, line_color);
        }
    }
}
