use std::path::Path;

use egui::epaint::{Mesh, WHITE_UV};
use egui::{
    Align2, Color32, CornerRadius, FontId, Painter, Pos2, Rect, Response, Sense, Stroke,
    StrokeKind, Ui, Vec2,
};
use fastframe_fonts::Weight;
use jiff::Timestamp;
use jiff::tz::TimeZone;

use crate::image_cache::ImageCache;
use crate::platform;
use crate::theme::{Icon, TeleFastPalette};

/// Draw a Telegram/ZapFast message bubble with a smooth speech tail rendered via `epaint::Mesh`.
pub fn paint_bubble_with_tail(
    painter: &Painter,
    rect: Rect,
    fill: Color32,
    stroke_color: Option<Color32>,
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

    painter.rect(
        rect,
        cr,
        fill,
        stroke_color.map_or(Stroke::NONE, |c| Stroke::new(1.0, c)),
        StrokeKind::Inside,
    );

    if !has_tail {
        return;
    }

    // Build a clean smooth triangular/curved tail mesh attached to the bottom outer corner.
    let mut mesh = Mesh::default();
    let tail_w = 8.0_f32;
    let tail_h = 11.0_f32;
    let overlap = 2.0_f32;

    if outgoing {
        let x0 = rect.max.x - overlap;
        let y_bot = rect.max.y;
        let p0 = Pos2::new(x0, y_bot - tail_h);
        let p1 = Pos2::new(x0 + tail_w * 0.45, y_bot - tail_h * 0.32);
        let p2 = Pos2::new(x0 + tail_w, y_bot);
        let p3 = Pos2::new(x0 - 3.0, y_bot);
        let idx = [
            mesh.vertices.len() as u32,
            (mesh.vertices.len() + 1) as u32,
            (mesh.vertices.len() + 2) as u32,
            (mesh.vertices.len() + 3) as u32,
        ];
        for p in [p0, p1, p2, p3] {
            mesh.colored_vertex(p, fill);
        }
        mesh.add_triangle(idx[0], idx[1], idx[3]);
        mesh.add_triangle(idx[1], idx[2], idx[3]);
    } else {
        let x0 = rect.min.x + overlap;
        let y_bot = rect.max.y;
        let p0 = Pos2::new(x0, y_bot - tail_h);
        let p1 = Pos2::new(x0 - tail_w * 0.45, y_bot - tail_h * 0.32);
        let p2 = Pos2::new(x0 - tail_w, y_bot);
        let p3 = Pos2::new(x0 + 3.0, y_bot);
        let idx = [
            mesh.vertices.len() as u32,
            (mesh.vertices.len() + 1) as u32,
            (mesh.vertices.len() + 2) as u32,
            (mesh.vertices.len() + 3) as u32,
        ];
        for p in [p0, p1, p2, p3] {
            mesh.colored_vertex(p, fill);
        }
        mesh.add_triangle(idx[0], idx[1], idx[3]);
        mesh.add_triangle(idx[1], idx[2], idx[3]);
    }

    // Ensure WHITE_UV is referenced cleanly (colored_vertex already sets WHITE_UV).
    let _ = WHITE_UV;
    painter.add(egui::Shape::mesh(mesh));
}

/// Draw a compact, centered date separator pill whose width strictly wraps its text
/// (never stretched across the full width of the conversation).
pub fn date_separator_pill(ui: &mut Ui, label: &str, palette: &TeleFastPalette) {
    let font = Weight::Medium.font_id(11.5);
    let text_color = if palette.dark {
        Color32::from_rgba_unmultiplied(235, 240, 248, 220)
    } else {
        Color32::from_rgba_unmultiplied(32, 38, 48, 220)
    };
    let galley = ui
        .painter()
        .layout_no_wrap(label.to_owned(), font, text_color);

    let pill_w = galley.size().x + 22.0;
    let pill_h = (galley.size().y + 8.0).max(22.0);
    let avail_w = ui.available_width();
    let (row_rect, _) = ui.allocate_exact_size(Vec2::new(avail_w, pill_h + 10.0), Sense::hover());

    let pill_rect = Rect::from_center_size(row_rect.center(), Vec2::new(pill_w, pill_h));
    let bg = if palette.dark {
        Color32::from_rgba_unmultiplied(24, 28, 36, 215)
    } else {
        Color32::from_rgba_unmultiplied(255, 255, 255, 225)
    };
    ui.painter().rect(
        pill_rect,
        CornerRadius::same((pill_h * 0.5).round() as u8),
        bg,
        Stroke::new(1.0, palette.outline.gamma_multiply(0.65)),
        StrokeKind::Inside,
    );
    let text_pos = Pos2::new(
        pill_rect.center().x - galley.size().x * 0.5,
        pill_rect.center().y - galley.size().y * 0.5,
    );
    ui.painter().galley(text_pos, galley, text_color);
}

/// Draw a compact, centered service message pill (e.g. `"MiReina 💕 left the group"`,
/// `"Jeff added MiReina 💕"`, `"Brisa joined Telegram"`) matching Telegram Desktop.
pub fn service_message_pill(ui: &mut Ui, label: &str, palette: &TeleFastPalette) -> Response {
    let font = Weight::Medium.font_id(12.0);
    let text_color = if palette.dark {
        Color32::from_rgba_unmultiplied(238, 242, 248, 232)
    } else {
        Color32::from_rgba_unmultiplied(30, 36, 46, 232)
    };
    let avail_w = ui.available_width();
    let max_text_w = (avail_w - 56.0).clamp(160.0, 440.0);
    let galley = ui
        .painter()
        .layout(label.to_owned(), font, text_color, max_text_w);

    let pill_w = galley.size().x + 24.0;
    let pill_h = (galley.size().y + 10.0).max(24.0);
    let (row_rect, _) = ui.allocate_exact_size(Vec2::new(avail_w, pill_h + 8.0), Sense::hover());

    let pill_rect = Rect::from_center_size(row_rect.center(), Vec2::new(pill_w, pill_h));
    let pill_resp = ui.interact(
        pill_rect,
        ui.make_persistent_id(("service_pill", label, row_rect.min.y.to_bits())),
        Sense::hover(),
    );
    let bg = if palette.dark {
        Color32::from_rgba_unmultiplied(24, 28, 36, 215)
    } else {
        Color32::from_rgba_unmultiplied(255, 255, 255, 225)
    };
    ui.painter().rect(
        pill_rect,
        CornerRadius::same(12),
        bg,
        Stroke::new(1.0, palette.outline.gamma_multiply(0.65)),
        StrokeKind::Inside,
    );
    let text_pos = Pos2::new(
        pill_rect.center().x - galley.size().x * 0.5,
        pill_rect.center().y - galley.size().y * 0.5,
    );
    ui.painter().galley(text_pos, galley, text_color);
    pill_resp
}

/// Descriptor for [`avatar_widget`].
pub struct AvatarSpec<'a> {
    pub peer_id: i64,
    pub title: &'a str,
    pub path: Option<&'a Path>,
    pub size: f32,
    pub online: bool,
}

/// Circular peer avatar: displays cached local image if available, otherwise a
/// rich deterministic colored monogram badge.
pub fn avatar_widget(
    ui: &mut Ui,
    spec: AvatarSpec<'_>,
    image_cache: &mut ImageCache,
    palette: &TeleFastPalette,
) -> Response {
    let AvatarSpec {
        peer_id,
        title,
        path: avatar_path,
        size,
        online,
    } = spec;
    let (rect, response) = ui.allocate_exact_size(Vec2::splat(size), Sense::hover());
    let bg = avatar_color(peer_id);

    if let Some(path) = avatar_path
        && path.exists()
    {
        let uri = platform::file_uri(path);
        image_cache.touch(&uri);
        ui.painter()
            .circle_filled(rect.center(), size * 0.5, palette.surface);
        egui::Image::new(uri)
            .fit_to_exact_size(Vec2::splat(size))
            .corner_radius(CornerRadius::same((size * 0.5).round() as u8))
            .paint_at(ui, rect);
    } else {
        ui.painter().circle_filled(rect.center(), size * 0.5, bg);
        let initials = extract_initials(title);
        ui.painter().text(
            rect.center(),
            Align2::CENTER_CENTER,
            initials,
            Weight::SemiBold.font_id((size * 0.39).clamp(11.0, 24.0)),
            Color32::WHITE,
        );
    }

    if online {
        let dot_r = (size * 0.13).clamp(4.0, 6.5);
        let dot_center = Pos2::new(rect.max.x - dot_r * 0.9, rect.max.y - dot_r * 0.9);
        ui.painter()
            .circle_filled(dot_center, dot_r + 1.6, palette.panel);
        ui.painter()
            .circle_filled(dot_center, dot_r, Color32::from_rgb(34, 197, 94));
    }

    response
}

/// Compact unread counter pill.
pub fn unread_badge(
    painter: &Painter,
    right_center: Pos2,
    count: i32,
    muted: bool,
    palette: &TeleFastPalette,
) -> f32 {
    if count <= 0 {
        return 0.0;
    }
    let text = if count > 999 {
        "999+".to_owned()
    } else {
        count.to_string()
    };
    let fg = if muted {
        Color32::WHITE
    } else {
        palette.on_accent
    };
    let bg = if muted {
        palette.badge_muted
    } else {
        palette.accent
    };
    let galley = painter.layout_no_wrap(text, Weight::SemiBold.font_id(11.0), fg);
    let h = 19.0_f32;
    let w = (galley.size().x + 12.0).max(h);
    let rect = Rect::from_min_size(
        Pos2::new(right_center.x - w, right_center.y - h * 0.5),
        Vec2::new(w, h),
    );
    painter.rect_filled(rect, CornerRadius::same(10), bg);
    painter.galley(
        Pos2::new(
            rect.center().x - galley.size().x * 0.5,
            rect.center().y - galley.size().y * 0.5,
        ),
        galley,
        fg,
    );
    w
}

/// Crisp vector icon button with rounded hover state and optional tooltip.
pub fn icon_button(
    ui: &mut Ui,
    icon: Icon,
    icon_size: f32,
    btn_size: f32,
    tint: Color32,
    hover_bg: Color32,
    tooltip: &str,
) -> Response {
    let (rect, response) = ui.allocate_exact_size(Vec2::splat(btn_size), Sense::click());
    if response.hovered() || response.is_pointer_button_down_on() {
        ui.painter()
            .rect_filled(rect, CornerRadius::same(8), hover_bg);
    }
    let img_rect = Rect::from_center_size(rect.center(), Vec2::splat(icon_size));
    icon.image(tint, icon_size).paint_at(ui, img_rect);
    if !tooltip.is_empty() {
        response.on_hover_text(tooltip)
    } else {
        response
    }
}

/// Deterministic vibrant avatar color per peer ID.
#[must_use]
pub fn avatar_color(peer_id: i64) -> Color32 {
    const COLORS: [Color32; 8] = [
        Color32::from_rgb(235, 97, 85),
        Color32::from_rgb(240, 146, 53),
        Color32::from_rgb(138, 102, 224),
        Color32::from_rgb(76, 175, 118),
        Color32::from_rgb(59, 169, 196),
        Color32::from_rgb(75, 134, 224),
        Color32::from_rgb(224, 92, 149),
        Color32::from_rgb(184, 134, 65),
    ];
    let idx = (peer_id.unsigned_abs() as usize) % COLORS.len();
    COLORS[idx]
}

/// Deterministic topic icon color from Telegram's RGB integer.
#[must_use]
pub fn topic_color(icon_color: i32) -> Color32 {
    if icon_color == 0 {
        return Color32::from_rgb(245, 158, 11);
    }
    let r = ((icon_color >> 16) & 0xFF) as u8;
    let g = ((icon_color >> 8) & 0xFF) as u8;
    let b = (icon_color & 0xFF) as u8;
    Color32::from_rgb(r, g, b)
}

fn extract_initials(title: &str) -> String {
    let mut parts = title
        .split_whitespace()
        .filter_map(|w| w.chars().find(|c| c.is_alphanumeric()));
    let first = parts.next();
    let second = parts.next();
    match (first, second) {
        (Some(a), Some(b)) => format!("{}{}", a.to_uppercase(), b.to_uppercase()),
        (Some(a), None) => a.to_uppercase().to_string(),
        _ => title.chars().next().map_or_else(|| "?".to_owned(), |c| c.to_string()),
    }
}

/// Format a message timestamp in local timezone (`HH:MM` or `h:mm AM/PM`).
#[must_use]
pub fn format_time_hm(unix_secs: i64, use_24h: bool) -> String {
    if unix_secs <= 0 {
        return String::new();
    }
    let Ok(ts) = Timestamp::from_second(unix_secs) else {
        return String::new();
    };
    let zoned = ts.to_zoned(TimeZone::system());
    format_clock(zoned.hour(), zoned.minute(), use_24h)
}

fn format_clock(hour: i8, minute: i8, use_24h: bool) -> String {
    if use_24h {
        format!("{hour:02}:{minute:02}")
    } else {
        let suffix = if hour >= 12 { "PM" } else { "AM" };
        let h12 = match hour % 12 {
            0 => 12,
            h => h,
        };
        format!("{h12}:{minute:02} {suffix}")
    }
}

/// Format a chat list timestamp (`HH:MM` / `h:mm PM`, weekday, or `DD/MM/YY`).
#[must_use]
pub fn format_dialog_time(unix_secs: i64, use_24h: bool) -> String {
    if unix_secs <= 0 {
        return String::new();
    }
    let Ok(ts) = Timestamp::from_second(unix_secs) else {
        return String::new();
    };
    let tz = TimeZone::system();
    let z = ts.to_zoned(tz.clone());
    let now = Timestamp::now().to_zoned(tz);
    if z.date() == now.date() {
        return format_clock(z.hour(), z.minute(), use_24h);
    }
    let delta_days = now.date().since(z.date()).map_or(999, |span| span.get_days());
    if (1..7).contains(&delta_days) {
        return match z.weekday() {
            jiff::civil::Weekday::Monday => "Mon",
            jiff::civil::Weekday::Tuesday => "Tue",
            jiff::civil::Weekday::Wednesday => "Wed",
            jiff::civil::Weekday::Thursday => "Thu",
            jiff::civil::Weekday::Friday => "Fri",
            jiff::civil::Weekday::Saturday => "Sat",
            jiff::civil::Weekday::Sunday => "Sun",
        }
        .to_owned();
    }
    format!("{:02}/{:02}/{:02}", z.day(), z.month(), z.year() % 100)
}

/// Format a compact conversation date separator (`Today`, `Yesterday`, `29 Dec`, or `29 Dec 2025`).
#[must_use]
pub fn format_date_separator(unix_secs: i64) -> String {
    let Ok(ts) = Timestamp::from_second(unix_secs) else {
        return String::new();
    };
    let tz = TimeZone::system();
    let z = ts.to_zoned(tz.clone());
    let now = Timestamp::now().to_zoned(tz);
    if z.date() == now.date() {
        return "Today".to_owned();
    }
    if now.date().since(z.date()).is_ok_and(|s| s.get_days() == 1) {
        return "Yesterday".to_owned();
    }
    let month = match z.month() {
        1 => "Jan",
        2 => "Feb",
        3 => "Mar",
        4 => "Apr",
        5 => "May",
        6 => "Jun",
        7 => "Jul",
        8 => "Aug",
        9 => "Sep",
        10 => "Oct",
        11 => "Nov",
        _ => "Dec",
    };
    if z.year() == now.year() {
        format!("{} {month}", z.day())
    } else {
        format!("{} {month} {}", z.day(), z.year())
    }
}

/// Return local `(year, month, day)` key for grouping messages by calendar day.
#[must_use]
pub fn local_day_key(unix_secs: i64) -> (i16, i8, i8) {
    let Ok(ts) = Timestamp::from_second(unix_secs) else {
        return (0, 0, 0);
    };
    let z = ts.to_zoned(TimeZone::system());
    (z.year(), z.month(), z.day())
}

/// Human-readable file size formatter.
#[must_use]
pub fn format_bytes(bytes: u64) -> String {
    const KB: f64 = 1024.0;
    const MB: f64 = KB * 1024.0;
    const GB: f64 = MB * 1024.0;
    let b = bytes as f64;
    if b >= GB {
        format!("{:.2} GB", b / GB)
    } else if b >= MB {
        format!("{:.1} MB", b / MB)
    } else if b >= KB {
        format!("{:.0} KB", b / KB)
    } else {
        format!("{bytes} B")
    }
}

/// Truncate a string cleanly at UTF-8 character boundaries with an ellipsis.
#[must_use]
pub fn truncate_chars(text: &str, max_chars: usize) -> String {
    let mut chars = text.chars();
    let taken: String = chars.by_ref().take(max_chars).collect();
    if chars.next().is_some() {
        format!("{taken}…")
    } else {
        taken
    }
}

/// Reusable bold font helper.
#[must_use]
pub fn font_bold(size: f32) -> FontId {
    Weight::Bold.font_id(size)
}

/// Reusable semibold font helper.
#[must_use]
pub fn font_semibold(size: f32) -> FontId {
    Weight::SemiBold.font_id(size)
}

/// Reusable medium font helper.
#[must_use]
pub fn font_medium(size: f32) -> FontId {
    Weight::Medium.font_id(size)
}

/// Reusable regular font helper.
#[must_use]
pub fn font_regular(size: f32) -> FontId {
    Weight::Regular.font_id(size)
}
