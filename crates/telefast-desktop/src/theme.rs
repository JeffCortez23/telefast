use std::collections::BTreeSet;

use egui::{Color32, CornerRadius, Stroke, Style, Visuals};
use fastframe_text::TextRendering;
use fastframe_theme::{Base, Catalog, DesktopThemes, Palette, PaletteBase};

use crate::model::{AccentOverride, ThemeMode};

/// Embedded TeleFast brand SVG rendered crisply with `resvg`.
pub const LOGO_SVG: &[u8] = include_bytes!("../../../assets/telefast-logo.svg");

fastframe_icons::icons! {
    /// Every vector icon used throughout TeleFast.
    ///
    /// IMPORTANT: `fastframe_icons::install::<theme::Icon>(&cc.egui_ctx)` MUST be called
    /// at startup right after `egui_extras::install_image_loaders(&cc.egui_ctx)`.
    pub enum Icon {
        prefix: "telefast-icon-",
        directory: "../../../assets/icons/",
        ArrowLeft => lucide "arrow-left",
        Check => lucide "check",
        ChevronDown => lucide "chevron-down",
        ChevronRight => lucide "chevron-right",
        ChevronUp => lucide "chevron-up",
        CircleAlert => lucide "circle-alert",
        CircleCheck => lucide "circle-check",
        CircleX => lucide "circle-x",
        Clock => lucide "clock",
        Copy => lucide "copy",
        Ellipsis => lucide "ellipsis",
        ExternalLink => lucide "external-link",
        Eye => lucide "eye",
        EyeOff => lucide "eye-off",
        Info => lucide "info",
        Lock => lucide "lock",
        LogOut => lucide "log-out",
        Minus => lucide "minus",
        Monitor => lucide "monitor",
        Moon => lucide "moon",
        Pencil => lucide "pencil",
        Pin => lucide "pin",
        PinOff => lucide "pin-off",
        Plus => lucide "plus",
        RefreshCw => lucide "refresh-cw",
        Search => lucide "search",
        Settings => lucide "settings",
        Smartphone => lucide "smartphone",
        Sun => lucide "sun",
        Trash => lucide "trash-2",
        User => lucide "user",
        Users => lucide "users",
        VolumeOn => lucide "volume-2",
        VolumeOff => lucide "volume-x",
        X => lucide "x",
        // Custom TeleFast icons (24x24 white stroke outlines)
        Send => "send",
        Paperclip => "paperclip",
        Smile => "smile",
        Sticker => "sticker",
        Reply => "reply",
        Forward => "forward",
        Archive => "archive",
        Folder => "folder",
        Menu => "menu",
        MessageCircle => "message-circle",
        CheckCheck => "check-check",
        Download => "download",
        Hash => "hash",
        Megaphone => "megaphone",
        Bookmark => "bookmark",
        File => "file",
        Phone => "phone",
        UserCircle => "user-circle",
    }
}

/// Complete TeleFast visual color tokens supporting ZapFast Dark, Telegram Night,
/// Light, and live desktop Omarchy palettes.
#[derive(Clone, Debug, PartialEq)]
pub struct TeleFastPalette {
    pub dark: bool,
    pub window: Color32,
    pub panel: Color32,
    pub rail: Color32,
    pub surface: Color32,
    pub surface_hover: Color32,
    pub surface_active: Color32,
    pub outline: Color32,
    pub text: Color32,
    pub secondary: Color32,
    pub dim: Color32,
    pub accent: Color32,
    pub accent_hover: Color32,
    pub on_accent: Color32,
    pub danger: Color32,
    pub warning: Color32,
    pub overlay: Color32,
    pub shadow: Color32,
    // Chat-specific derived or explicit tokens
    pub chat_bg: Color32,
    pub bubble_out: Color32,
    pub bubble_in: Color32,
    pub bubble_out_text: Color32,
    pub bubble_in_text: Color32,
    pub badge_muted: Color32,
}

impl TeleFastPalette {
    /// Sleek obsidian dark palette inspired 1:1 by ZapFast with warm amber accents.
    #[must_use]
    pub fn zapfast_dark() -> Self {
        Self {
            dark: true,
            window: Color32::from_rgb(17, 18, 21),
            panel: Color32::from_rgb(23, 25, 29),
            rail: Color32::from_rgb(15, 16, 19),
            surface: Color32::from_rgb(30, 33, 39),
            surface_hover: Color32::from_rgb(39, 43, 51),
            surface_active: Color32::from_rgb(47, 52, 63),
            outline: Color32::from_rgb(46, 50, 60),
            text: Color32::from_rgb(242, 244, 248),
            secondary: Color32::from_rgb(165, 173, 186),
            dim: Color32::from_rgb(112, 121, 136),
            accent: Color32::from_rgb(245, 158, 11),
            accent_hover: Color32::from_rgb(251, 191, 36),
            on_accent: Color32::from_rgb(18, 14, 7),
            danger: Color32::from_rgb(239, 68, 68),
            warning: Color32::from_rgb(245, 158, 11),
            overlay: Color32::from_rgba_unmultiplied(8, 9, 12, 185),
            shadow: Color32::from_rgba_unmultiplied(0, 0, 0, 110),
            chat_bg: Color32::from_rgb(14, 15, 18),
            bubble_out: Color32::from_rgb(56, 44, 24),
            bubble_in: Color32::from_rgb(30, 33, 40),
            bubble_out_text: Color32::from_rgb(252, 248, 240),
            bubble_in_text: Color32::from_rgb(240, 242, 246),
            badge_muted: Color32::from_rgb(68, 74, 86),
        }
    }

    /// Classic Telegram Desktop Night palette.
    #[must_use]
    pub fn telegram_night() -> Self {
        Self {
            dark: true,
            window: Color32::from_rgb(14, 22, 33),
            panel: Color32::from_rgb(23, 33, 43),
            rail: Color32::from_rgb(15, 22, 30),
            surface: Color32::from_rgb(32, 43, 54),
            surface_hover: Color32::from_rgb(38, 52, 67),
            surface_active: Color32::from_rgb(43, 82, 120),
            outline: Color32::from_rgb(36, 48, 61),
            text: Color32::from_rgb(245, 247, 250),
            secondary: Color32::from_rgb(145, 163, 181),
            dim: Color32::from_rgb(108, 124, 140),
            accent: Color32::from_rgb(82, 136, 193),
            accent_hover: Color32::from_rgb(103, 158, 214),
            on_accent: Color32::WHITE,
            danger: Color32::from_rgb(229, 83, 75),
            warning: Color32::from_rgb(245, 158, 11),
            overlay: Color32::from_rgba_unmultiplied(8, 13, 20, 185),
            shadow: Color32::from_rgba_unmultiplied(0, 0, 0, 120),
            chat_bg: Color32::from_rgb(14, 22, 33),
            bubble_out: Color32::from_rgb(43, 82, 120),
            bubble_in: Color32::from_rgb(24, 37, 51),
            bubble_out_text: Color32::from_rgb(245, 249, 255),
            bubble_in_text: Color32::from_rgb(240, 245, 250),
            badge_muted: Color32::from_rgb(63, 82, 102),
        }
    }

    /// Clean daylight palette combining ZapFast minimalism with Telegram Light warmth.
    #[must_use]
    pub fn light() -> Self {
        Self {
            dark: false,
            window: Color32::from_rgb(245, 246, 248),
            panel: Color32::from_rgb(255, 255, 255),
            rail: Color32::from_rgb(239, 241, 245),
            surface: Color32::from_rgb(241, 243, 247),
            surface_hover: Color32::from_rgb(231, 234, 240),
            surface_active: Color32::from_rgb(254, 243, 199),
            outline: Color32::from_rgb(222, 226, 233),
            text: Color32::from_rgb(24, 27, 33),
            secondary: Color32::from_rgb(95, 104, 118),
            dim: Color32::from_rgb(138, 146, 158),
            accent: Color32::from_rgb(217, 119, 6),
            accent_hover: Color32::from_rgb(245, 158, 11),
            on_accent: Color32::WHITE,
            danger: Color32::from_rgb(220, 38, 38),
            warning: Color32::from_rgb(217, 119, 6),
            overlay: Color32::from_rgba_unmultiplied(15, 23, 42, 115),
            shadow: Color32::from_rgba_unmultiplied(15, 23, 42, 32),
            chat_bg: Color32::from_rgb(233, 238, 244),
            bubble_out: Color32::from_rgb(254, 243, 199),
            bubble_in: Color32::from_rgb(255, 255, 255),
            bubble_out_text: Color32::from_rgb(30, 25, 16),
            bubble_in_text: Color32::from_rgb(24, 27, 33),
            badge_muted: Color32::from_rgb(184, 191, 204),
        }
    }

    /// Resolve active palette from `ThemeMode`, optional custom/preset palette filename,
    /// optional accent color override, OS dark mode, and live `fastframe-theme` catalog.
    #[must_use]
    pub fn resolve(
        mode: ThemeMode,
        custom_theme: Option<&str>,
        accent_override: AccentOverride,
        system_dark: bool,
        catalog: &Catalog<Self>,
    ) -> Self {
        let mut palette = if let Some(filename) = custom_theme
            && let Some(found) = catalog.find(filename)
        {
            found.palette.clone()
        } else {
            match mode {
                ThemeMode::FollowSystem => {
                    if let Some(omarchy) = catalog.system_theme() {
                        omarchy.palette.clone()
                    } else if system_dark {
                        Self::zapfast_dark()
                    } else {
                        Self::light()
                    }
                }
                ThemeMode::ZapFastDark => Self::zapfast_dark(),
                ThemeMode::TelegramNight => Self::telegram_night(),
                ThemeMode::Light => Self::light(),
            }
        };

        if let Some((r, g, b)) = accent_override.rgb() {
            let accent = Color32::from_rgb(r, g, b);
            palette.accent = accent;
            palette.accent_hover = mix_color(accent, Color32::WHITE, 0.16);
            let luma = 0.299 * f32::from(r) + 0.587 * f32::from(g) + 0.114 * f32::from(b);
            palette.on_accent = if luma > 165.0 {
                Color32::from_rgb(18, 20, 24)
            } else {
                Color32::WHITE
            };
            palette.bubble_out = if palette.dark {
                mix_color(palette.panel, accent, 0.28)
            } else {
                mix_color(Color32::WHITE, accent, 0.18)
            };
            palette.surface_active = if palette.dark {
                mix_color(palette.surface, accent, 0.22)
            } else {
                mix_color(Color32::WHITE, accent, 0.15)
            };
        }

        palette
    }

    /// Apply this palette and desktop text rendering preferences to an `egui::Context`.
    pub fn apply(&self, ctx: &egui::Context, text_rendering: TextRendering) {
        let mut visuals = if self.dark {
            Visuals::dark()
        } else {
            Visuals::light()
        };

        visuals.dark_mode = self.dark;
        visuals.override_text_color = Some(self.text);
        visuals.panel_fill = self.panel;
        visuals.window_fill = self.panel;
        visuals.extreme_bg_color = self.surface;
        visuals.faint_bg_color = self.surface;
        visuals.window_stroke = Stroke::new(1.0, self.outline);
        visuals.window_corner_radius = CornerRadius::same(14);
        visuals.menu_corner_radius = CornerRadius::same(10);
        visuals.selection.bg_fill = self.accent.gamma_multiply(0.28);
        visuals.selection.stroke = Stroke::new(1.0, self.accent);
        visuals.hyperlink_color = self.accent;
        visuals.warn_fg_color = self.warning;
        visuals.error_fg_color = self.danger;

        visuals.widgets.noninteractive.bg_fill = self.panel;
        visuals.widgets.noninteractive.weak_bg_fill = self.surface;
        visuals.widgets.noninteractive.bg_stroke = Stroke::new(1.0, self.outline);
        visuals.widgets.noninteractive.fg_stroke = Stroke::new(1.0, self.text);
        visuals.widgets.noninteractive.corner_radius = CornerRadius::same(8);

        visuals.widgets.inactive.bg_fill = self.surface;
        visuals.widgets.inactive.weak_bg_fill = self.surface;
        visuals.widgets.inactive.bg_stroke = Stroke::new(1.0, self.outline);
        visuals.widgets.inactive.fg_stroke = Stroke::new(1.0, self.text);
        visuals.widgets.inactive.corner_radius = CornerRadius::same(8);

        visuals.widgets.hovered.bg_fill = self.surface_hover;
        visuals.widgets.hovered.weak_bg_fill = self.surface_hover;
        visuals.widgets.hovered.bg_stroke = Stroke::new(1.0, self.accent.gamma_multiply(0.6));
        visuals.widgets.hovered.fg_stroke = Stroke::new(1.2, self.text);
        visuals.widgets.hovered.corner_radius = CornerRadius::same(8);

        visuals.widgets.active.bg_fill = self.surface_active;
        visuals.widgets.active.weak_bg_fill = self.surface_active;
        visuals.widgets.active.bg_stroke = Stroke::new(1.0, self.accent);
        visuals.widgets.active.fg_stroke = Stroke::new(1.5, self.text);
        visuals.widgets.active.corner_radius = CornerRadius::same(8);

        text_rendering.apply_to_visuals(&mut visuals);

        ctx.all_styles_mut(|style: &mut Style| {
            style.visuals = visuals.clone();
            style.spacing.item_spacing = egui::vec2(8.0, 6.0);
            style.spacing.button_padding = egui::vec2(10.0, 6.0);
            style.spacing.scroll = egui::style::ScrollStyle::floating();
        });
    }
}

impl Palette for TeleFastPalette {
    fn base(base: Base) -> Self {
        match base {
            Base::Dark => Self::zapfast_dark(),
            Base::Light => Self::light(),
        }
    }

    fn set(&mut self, name: &str, color: Color32) -> bool {
        match name {
            "window" => self.window = color,
            "panel" => self.panel = color,
            "rail" => self.rail = color,
            "surface" => self.surface = color,
            "surface_hover" => self.surface_hover = color,
            "surface_active" => self.surface_active = color,
            "outline" => self.outline = color,
            "text" => self.text = color,
            "secondary" => self.secondary = color,
            "dim" => self.dim = color,
            "accent" => self.accent = color,
            "accent_hover" => self.accent_hover = color,
            "on_accent" => self.on_accent = color,
            "danger" => self.danger = color,
            "warning" => self.warning = color,
            "overlay" => self.overlay = color,
            "shadow" => self.shadow = color,
            "chat_bg" => self.chat_bg = color,
            "bubble_out" => self.bubble_out = color,
            "bubble_in" => self.bubble_in = color,
            _ => return false,
        }
        true
    }

    fn derive(&mut self, given: &BTreeSet<&str>) {
        if !given.contains("rail") {
            self.rail = mix_color(self.window, self.panel, 0.45);
        }
        if !given.contains("chat_bg") {
            self.chat_bg = self.window;
        }
        if !given.contains("bubble_in") {
            self.bubble_in = self.surface;
        }
        if !given.contains("bubble_out") {
            let weight = if self.dark { 0.24 } else { 0.16 };
            self.bubble_out = mix_color(self.surface, self.accent, weight);
        }
        self.bubble_in_text = self.text;
        self.bubble_out_text = self.text;
        self.badge_muted = mix_color(self.surface, self.dim, 0.45);
    }
}

impl PaletteBase for TeleFastPalette {
    fn palette_base(&self) -> Base {
        Base::from_dark(self.dark)
    }
}

/// Create the `fastframe-theme` catalog configured for live desktop Omarchy tracking
/// on Linux AND all built-in ZapFast color presets (Catppuccin, Nord, Rosé Pine, Tokyo Night, etc.).
#[must_use]
pub fn create_theme_catalog() -> Catalog<TeleFastPalette> {
    let mut catalog = Catalog::default();
    catalog.enable_desktop_themes(DesktopThemes {
        slug: "telefast",
        omarchy_template: fastframe_theme::omarchy::BASE_TEMPLATE,
        omarchy_previous_templates: &[],
        presets: true,
    });
    catalog
}

/// Blend `a` toward `b` by `t` in `0.0..=1.0`.
#[must_use]
pub fn mix_color(a: Color32, b: Color32, t: f32) -> Color32 {
    let t = t.clamp(0.0, 1.0);
    let inv = 1.0 - t;
    Color32::from_rgb(
        (a.r() as f32 * inv + b.r() as f32 * t).round() as u8,
        (a.g() as f32 * inv + b.g() as f32 * t).round() as u8,
        (a.b() as f32 * inv + b.b() as f32 * t).round() as u8,
    )
}

/// Rasterize the embedded TeleFast SVG emblem via `resvg` into RGBA8888 bytes.
#[must_use]
pub fn render_emblem_rgba(size: u32) -> Option<(Vec<u8>, u32, u32)> {
    let opts = resvg::usvg::Options::default();
    let tree = resvg::usvg::Tree::from_data(LOGO_SVG, &opts).ok()?;
    let mut pixmap = resvg::tiny_skia::Pixmap::new(size, size)?;
    let tree_size = tree.size();
    let sx = size as f32 / tree_size.width();
    let sy = size as f32 / tree_size.height();
    let transform = resvg::tiny_skia::Transform::from_scale(sx, sy);
    resvg::render(&tree, transform, &mut pixmap.as_mut());

    // Convert premultiplied RGBA from tiny-skia into straight RGBA for egui::ColorImage / IconData.
    let mut rgba = pixmap.take();
    for px in rgba.as_chunks_mut::<4>().0 {
        let a = px[3];
        if a > 0 && a < 255 {
            let af = f32::from(a) / 255.0;
            px[0] = ((f32::from(px[0]) / af).round() as u32).min(255) as u8;
            px[1] = ((f32::from(px[1]) / af).round() as u32).min(255) as u8;
            px[2] = ((f32::from(px[2]) / af).round() as u32).min(255) as u8;
        }
    }
    Some((rgba, size, size))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn emblem_renders_at_64x64_via_resvg() {
        let (rgba, w, h) = render_emblem_rgba(64).expect("render emblem");
        assert_eq!((w, h), (64, 64));
        assert_eq!(rgba.len(), 64 * 64 * 4);
        assert!(rgba.iter().any(|&b| b > 0));
    }

    #[test]
    fn fastframe_theme_parses_base_palette() {
        let palette: TeleFastPalette =
            fastframe_theme::parse_palette(r##"{"base":"dark","colors":{"accent":"#38bdf8"}}"##)
                .expect("parse custom palette");
        assert!(palette.dark);
        assert_eq!(palette.accent, Color32::from_rgb(0x38, 0xbd, 0xf8));
    }
}
