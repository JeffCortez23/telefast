use std::sync::Arc;

use grammers_tl_types as tl;

use crate::backend::{BackendState, handle_session_invalid, is_session_invalid};
use crate::model::{BackendEvent, CloudThemeItem, CloudWallpaperItem};

fn rgb_i32_to_argb(rgb: i32) -> u32 {
    0xFF00_0000 | ((rgb as u32) & 0x00FF_FFFF)
}

/// Fetch official Telegram Cloud Themes (`account.getThemes`) and Cloud Wallpapers
/// (`account.getWallPapers`) so both Mobile and Desktop synchronize themes from Telegram Cloud.
pub async fn load_cloud_themes(state: Arc<BackendState>) {
    let mut themes = Vec::new();
    let themes_req = tl::functions::account::GetThemes {
        format: "android".to_owned(),
        hash: 0,
    };
    match state.client.invoke(&themes_req).await {
        Ok(tl::enums::account::Themes::Themes(res)) => {
            for raw_theme in res.themes {
                let tl::enums::Theme::Theme(t) = raw_theme;
                let settings_list = t.settings.unwrap_or_default();
                if settings_list.is_empty() {
                    themes.push(CloudThemeItem {
                        id: t.id,
                        slug: t.slug,
                        title: t.title,
                        emoticon: t.emoticon,
                        is_dark: false,
                        accent_argb: 0xFF00_7AFF,
                        outbox_accent_argb: None,
                        message_colors: Vec::new(),
                        wallpaper_colors: Vec::new(),
                    });
                } else {
                    for s_enum in settings_list {
                        let tl::enums::ThemeSettings::Settings(s) = s_enum;
                        let is_dark = matches!(
                            s.base_theme,
                            tl::enums::BaseTheme::Night | tl::enums::BaseTheme::Tinted
                        );
                        let wp_colors = extract_wallpaper_colors(s.wallpaper.as_ref());
                        let msg_colors = s
                            .message_colors
                            .unwrap_or_default()
                            .into_iter()
                            .map(rgb_i32_to_argb)
                            .collect();
                        themes.push(CloudThemeItem {
                            id: t.id,
                            slug: t.slug.clone(),
                            title: if is_dark && !t.title.to_lowercase().contains("dark")
                                && !t.title.to_lowercase().contains("night")
                            {
                                format!("{} Dark", t.title)
                            } else {
                                t.title.clone()
                            },
                            emoticon: t.emoticon.clone(),
                            is_dark,
                            accent_argb: rgb_i32_to_argb(s.accent_color),
                            outbox_accent_argb: s.outbox_accent_color.map(rgb_i32_to_argb),
                            message_colors: msg_colors,
                            wallpaper_colors: wp_colors,
                        });
                    }
                }
            }
        }
        Ok(tl::enums::account::Themes::NotModified) => {}
        Err(err) => {
            if is_session_invalid(&err) {
                handle_session_invalid(&state).await;
                return;
            }
            tracing::debug!("account.getThemes failed: {err}");
        }
    }

    let mut wallpapers = Vec::new();
    let wp_req = tl::functions::account::GetWallPapers { hash: 0 };
    if let Ok(tl::enums::account::WallPapers::Papers(res)) = state.client.invoke(&wp_req).await {
        for wp in res.wallpapers {
            let colors = extract_wallpaper_colors(Some(&wp));
            if colors.is_empty() {
                continue;
            }
            let (id, slug, is_dark, emoticon) = match wp {
                tl::enums::WallPaper::Paper(p) => {
                    let em = p.settings.and_then(|s| {
                        let tl::enums::WallPaperSettings::Settings(st) = s;
                        st.emoticon
                    });
                    (p.id, p.slug, p.dark, em)
                }
                tl::enums::WallPaper::NoFile(nf) => {
                    let em = nf.settings.and_then(|s| {
                        let tl::enums::WallPaperSettings::Settings(st) = s;
                        st.emoticon
                    });
                    (nf.id, format!("wp_{}", nf.id), nf.dark, em)
                }
            };
            wallpapers.push(CloudWallpaperItem {
                id,
                slug,
                is_dark,
                colors,
                emoticon,
            });
        }
    }

    state.events.send(BackendEvent::CloudThemesLoaded {
        themes,
        wallpapers,
    });
}

fn extract_wallpaper_colors(wp: Option<&tl::enums::WallPaper>) -> Vec<u32> {
    let settings = match wp {
        Some(tl::enums::WallPaper::Paper(p)) => p.settings.as_ref(),
        Some(tl::enums::WallPaper::NoFile(nf)) => nf.settings.as_ref(),
        None => None,
    };
    let Some(tl::enums::WallPaperSettings::Settings(st)) = settings else {
        return Vec::new();
    };
    let mut colors = Vec::new();
    for c in [
        st.background_color,
        st.second_background_color,
        st.third_background_color,
        st.fourth_background_color,
    ]
    .into_iter()
    .flatten()
    {
        colors.push(rgb_i32_to_argb(c));
    }
    colors
}

/// Set or clear a synced per-chat Telegram Cloud Theme (`messages.setChatTheme`)
/// using its official emoji identifier (e.g. `"❤️"`, `"🥑"`, `"❄️"`, `"🔮"`, `"🌈"`).
pub async fn set_chat_theme(state: Arc<BackendState>, chat_id: i64, emoticon: Option<String>) {
    let Some(peer_ref) = state.resolve_peer_ref(chat_id).await else {
        return;
    };
    let theme = match emoticon.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
        Some(em) => tl::enums::InputChatTheme::Theme(tl::types::InputChatTheme {
            emoticon: em.to_owned(),
        }),
        None => tl::enums::InputChatTheme::Empty,
    };
    let req = tl::functions::messages::SetChatTheme {
        peer: peer_ref.into(),
        theme,
    };
    match state.client.invoke(&req).await {
        Ok(_) => {
            let msg = match emoticon.as_deref().filter(|s| !s.trim().is_empty()) {
                Some(em) => format!("Chat theme set to {em}"),
                None => "Chat theme reset to default".to_owned(),
            };
            state.toast(msg, false);
        }
        Err(err) => {
            state.toast(format!("Could not set chat theme: {err}"), true);
        }
    }
}
