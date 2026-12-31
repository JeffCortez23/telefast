use std::sync::Arc;

use grammers_tl_types as tl;

use crate::backend::{BackendState, handle_session_invalid, is_session_invalid};
use crate::model::BackendEvent;

/// Launch an official Telegram Bot Mini App (`messages.requestWebView` or
/// `messages.requestSimpleWebView`) with live TeleFast `theme_params` JSON.
#[allow(clippy::too_many_arguments)]
pub async fn open_bot_web_app(
    state: Arc<BackendState>,
    bot_peer_id: i64,
    chat_peer_id: Option<i64>,
    url: Option<String>,
    start_param: Option<String>,
    is_dark: bool,
    bg_hex: String,
    text_hex: String,
    accent_hex: String,
) {
    let Some(bot_ref) = state.resolve_peer_ref(bot_peer_id).await else {
        state.toast("Bot peer not resolved yet", true);
        return;
    };
    let bot_title = state
        .peer_objects
        .read()
        .await
        .get(&bot_peer_id)
        .and_then(|p| p.name())
        .map(str::to_owned)
        .unwrap_or_else(|| "Telegram Mini App".to_owned());

    let bg = if bg_hex.is_empty() {
        if is_dark { "#1C1C1E" } else { "#FFFFFF" }.to_owned()
    } else {
        bg_hex
    };
    let text = if text_hex.is_empty() {
        if is_dark { "#FFFFFF" } else { "#111111" }.to_owned()
    } else {
        text_hex
    };
    let accent = if accent_hex.is_empty() {
        "#007AFF".to_owned()
    } else {
        accent_hex
    };
    let secondary_bg = if is_dark { "#2C2C2E" } else { "#F2F2F7" };
    let hint = if is_dark { "#8E8E93" } else { "#6E6E73" };

    let theme_json = serde_json::json!({
        "bg_color": bg,
        "text_color": text,
        "hint_color": hint,
        "link_color": accent,
        "button_color": accent,
        "button_text_color": "#FFFFFF",
        "secondary_bg_color": secondary_bg,
        "header_bg_color": bg,
    })
    .to_string();
    let theme_params = Some(tl::enums::DataJson::Json(tl::types::DataJson {
        data: theme_json,
    }));

    let input_bot = tl::enums::InputUser::User(tl::types::InputUser {
        user_id: bot_ref.id.bare_id_unchecked(),
        access_hash: bot_ref.auth.hash(),
    });

    let target_peer_id = chat_peer_id.unwrap_or(bot_peer_id);
    let peer_ref = state
        .resolve_peer_ref(target_peer_id)
        .await
        .unwrap_or(bot_ref);

    let req = tl::functions::messages::RequestWebView {
        from_bot_menu: url.is_none(),
        silent: false,
        compact: false,
        fullscreen: false,
        peer: peer_ref.into(),
        bot: input_bot.clone(),
        url: url.clone(),
        start_param: start_param.clone(),
        theme_params: theme_params.clone(),
        platform: "android".to_owned(),
        reply_to: None,
        send_as: None,
    };

    match state.client.invoke(&req).await {
        Ok(tl::enums::WebViewResult::Url(res)) => {
            state.events.send(BackendEvent::WebAppOpened {
                query_id: res.query_id,
                url: res.url,
                bot_title,
                bot_peer_id,
            });
        }
        Err(err) => {
            if is_session_invalid(&err) {
                handle_session_invalid(&state).await;
                return;
            }
            // Fallback to `messages.requestSimpleWebView` (works for standalone bot links & non-menu bots).
            let simple_req = tl::functions::messages::RequestSimpleWebView {
                from_switch_webview: false,
                from_side_menu: false,
                compact: false,
                fullscreen: false,
                bot: input_bot,
                url: url.clone(),
                start_param,
                theme_params,
                platform: "android".to_owned(),
            };
            match state.client.invoke(&simple_req).await {
                Ok(tl::enums::WebViewResult::Url(res)) => {
                    state.events.send(BackendEvent::WebAppOpened {
                        query_id: res.query_id,
                        url: res.url,
                        bot_title,
                        bot_peer_id,
                    });
                }
                Err(fallback_err) => {
                    // If the caller supplied a direct HTTPS web app URL, still allow opening inside WebView!
                    if let Some(direct_url) = url
                        && (direct_url.starts_with("https://")
                            || direct_url.starts_with("http://"))
                    {
                        state.events.send(BackendEvent::WebAppOpened {
                            query_id: None,
                            url: direct_url,
                            bot_title,
                            bot_peer_id,
                        });
                    } else {
                        state.toast(
                            format!("Could not open Mini App: {fallback_err}"),
                            true,
                        );
                    }
                }
            }
        }
    }
}
