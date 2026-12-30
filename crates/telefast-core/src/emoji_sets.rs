use anyhow::{Context, Result};

use crate::model::{BackendEvent, EmojiSet, EventSender};
use crate::paths::AppPaths;

const EMOJI_INDEX_URL: &str =
    "https://cdn.jsdelivr.net/npm/emoji-datasource@15.1.2/emoji.json";

/// Four iconic emoji hex codepoints rendered as a 2x2 preview grid in Settings,
/// matching Telegram Desktop's "Choose emoji set" selector (`😀 😉 😔 😨`).
pub const PREVIEW_HEXES: [&str; 4] = ["1f600", "1f609", "1f614", "1f628"];

/// Returns `true` if `set` is immediately ready to activate without downloading a sprite sheet.
#[must_use]
pub fn is_set_downloaded(set: EmojiSet, paths: &AppPaths) -> bool {
    match set {
        EmojiSet::System | EmojiSet::JoyPixels => true,
        _ => {
            let idx = paths.emoji_index_path();
            let sheet = paths.emoji_sheet_path(set.slug());
            idx.exists()
                && sheet.exists()
                && std::fs::metadata(&sheet).is_ok_and(|m| m.len() > 100_000)
        }
    }
}

/// Download the shared `emoji.json` index (if needed) and the chosen emoji set's
/// 64px sprite sheet with real streaming progress updates.
pub async fn download_emoji_set(
    set: EmojiSet,
    paths: AppPaths,
    events: EventSender,
) -> Result<()> {
    let client = reqwest::Client::builder()
        .user_agent(concat!("TeleFast/", env!("CARGO_PKG_VERSION")))
        .build()?;

    if !set.is_sprite_sheet() {
        events.send(BackendEvent::EmojiSetReady { set });
        return Ok(());
    }

    tokio::fs::create_dir_all(&paths.emoji_sets_dir).await?;

    // 1. Download shared Unicode -> (sheet_x, sheet_y) index once.
    let index_path = paths.emoji_index_path();
    if !index_path.exists() || std::fs::metadata(&index_path).is_ok_and(|m| m.len() < 10_000) {
        events.send(BackendEvent::EmojiSetDownloadProgress {
            set,
            progress: 0.05,
        });
        let resp = client
            .get(EMOJI_INDEX_URL)
            .send()
            .await
            .context("Failed to fetch emoji index")?
            .error_for_status()
            .context("Emoji index HTTP error")?;
        let bytes = resp.bytes().await?;
        let tmp = index_path.with_extension("json.part");
        tokio::fs::write(&tmp, &bytes).await?;
        std::fs::rename(&tmp, &index_path)?;
    }

    // 2. Stream sprite sheet PNG to disk with live progress percentage.
    let sheet_url = sprite_sheet_url(set).context("No sprite sheet URL for set")?;
    let sheet_path = paths.emoji_sheet_path(set.slug());
    let mut resp = client
        .get(sheet_url)
        .send()
        .await
        .with_context(|| format!("Failed to download {} emoji set", set.label()))?
        .error_for_status()
        .with_context(|| format!("HTTP error downloading {} emoji set", set.label()))?;

    let total_len = resp.content_length().unwrap_or(4_000_000).max(1);
    let mut received: u64 = 0;
    let mut buf = Vec::with_capacity(total_len as usize);
    let mut last_pct: u32 = 0;

    while let Some(chunk) = resp.chunk().await? {
        buf.extend_from_slice(&chunk);
        received = received.saturating_add(chunk.len() as u64);
        let pct = ((received as f64 / total_len as f64) * 100.0).min(99.0) as u32;
        if pct >= last_pct + 4 {
            last_pct = pct;
            events.send(BackendEvent::EmojiSetDownloadProgress {
                set,
                progress: 0.1 + 0.88 * (pct as f32 / 100.0),
            });
        }
    }

    let tmp = sheet_path.with_extension("png.part");
    tokio::fs::write(&tmp, &buf).await?;
    std::fs::rename(&tmp, &sheet_path)?;

    events.send(BackendEvent::EmojiSetDownloadProgress { set, progress: 1.0 });
    events.send(BackendEvent::EmojiSetReady { set });
    Ok(())
}

/// Download the tiny 4-emoji preview thumbnails (`😀 😉 😔 😨`) for every built-in set
/// so the Settings "Choose emoji set" UI shows authentic live previews before downloading.
pub async fn download_emoji_previews(paths: AppPaths, events: EventSender) {
    let Ok(client) = reqwest::Client::builder()
        .user_agent(concat!("TeleFast/", env!("CARGO_PKG_VERSION")))
        .build()
    else {
        return;
    };

    let mut handles = Vec::new();
    for set in [
        EmojiSet::Apple,
        EmojiSet::Android,
        EmojiSet::Twemoji,
        EmojiSet::JoyPixels,
        EmojiSet::Facebook,
    ] {
        for hex in PREVIEW_HEXES {
            let dest = paths.emoji_preview_path(set.slug(), hex);
            if dest.exists() && std::fs::metadata(&dest).is_ok_and(|m| m.len() > 100) {
                continue;
            }
            let Some(url) = preview_emoji_url(set, hex) else {
                continue;
            };
            let cli = client.clone();
            handles.push(tokio::spawn(async move {
                if let Some(parent) = dest.parent() {
                    let _ = tokio::fs::create_dir_all(parent).await;
                }
                if let Ok(resp) = cli.get(&url).send().await
                    && resp.status().is_success()
                    && let Ok(bytes) = resp.bytes().await
                    && !bytes.is_empty()
                {
                    let tmp = dest.with_extension("png.part");
                    if tokio::fs::write(&tmp, &bytes).await.is_ok() {
                        let _ = std::fs::rename(&tmp, &dest);
                    }
                }
            }));
        }
    }

    for h in handles {
        let _ = h.await;
    }
    events.send(BackendEvent::EmojiPreviewsReady);
}

#[must_use]
pub fn sprite_sheet_url(set: EmojiSet) -> Option<&'static str> {
    match set {
        EmojiSet::Apple => Some(
            "https://cdn.jsdelivr.net/npm/emoji-datasource-apple@15.1.2/img/apple/sheets-256/64.png",
        ),
        EmojiSet::Android => Some(
            "https://cdn.jsdelivr.net/npm/emoji-datasource-google@15.1.2/img/google/sheets-256/64.png",
        ),
        EmojiSet::Twemoji => Some(
            "https://cdn.jsdelivr.net/npm/emoji-datasource-twitter@15.1.2/img/twitter/sheets-256/64.png",
        ),
        EmojiSet::Facebook => Some(
            "https://cdn.jsdelivr.net/npm/emoji-datasource-facebook@15.1.2/img/facebook/sheets-256/64.png",
        ),
        EmojiSet::System | EmojiSet::JoyPixels => None,
    }
}

#[must_use]
pub fn preview_emoji_url(set: EmojiSet, hex: &str) -> Option<String> {
    match set {
        EmojiSet::Apple => Some(format!(
            "https://cdn.jsdelivr.net/npm/emoji-datasource-apple@15.1.2/img/apple/64/{hex}.png"
        )),
        EmojiSet::Android => Some(format!(
            "https://cdn.jsdelivr.net/npm/emoji-datasource-google@15.1.2/img/google/64/{hex}.png"
        )),
        EmojiSet::Twemoji => Some(format!(
            "https://cdn.jsdelivr.net/npm/emoji-datasource-twitter@15.1.2/img/twitter/64/{hex}.png"
        )),
        EmojiSet::JoyPixels => Some(format!(
            "https://cdn.jsdelivr.net/gh/joypixels/emoji-assets@v8.0.0/png/64/{hex}.png"
        )),
        EmojiSet::Facebook => Some(format!(
            "https://cdn.jsdelivr.net/npm/emoji-datasource-facebook@15.1.2/img/facebook/64/{hex}.png"
        )),
        EmojiSet::System => None,
    }
}

/// Convert an emoji cluster (e.g. `"❤️"`, `"👍🏽"`, `"🇵🇪"`) into candidate hex lookup keys
/// (uppercase for `emoji-datasource`, lowercase for JoyPixels URLs/filenames).
#[must_use]
pub fn cluster_to_hex_candidates(cluster: &str) -> Vec<String> {
    let exact: Vec<String> = cluster
        .chars()
        .map(|c| format!("{:04X}", u32::from(c)))
        .collect();
    let stripped: Vec<String> = cluster
        .chars()
        .filter(|&c| c != '\u{FE0F}')
        .map(|c| format!("{:04X}", u32::from(c)))
        .collect();

    let mut out = Vec::with_capacity(3);
    if !exact.is_empty() {
        out.push(exact.join("-"));
    }
    if !stripped.is_empty() {
        let s = stripped.join("-");
        if !out.contains(&s) {
            out.push(s);
        }
    }
    // Also try without leading zeros on short keycaps/BMP chars (e.g. `2764` vs `0023`).
    let trimmed: Vec<String> = cluster
        .chars()
        .filter(|&c| c != '\u{FE0F}')
        .map(|c| format!("{:x}", u32::from(c)))
        .collect();
    if !trimmed.is_empty() {
        let t = trimmed.join("-").to_ascii_uppercase();
        if !out.contains(&t) {
            out.push(t);
        }
    }
    out
}

/// Auto-replace classic ASCII emoticons when the user presses Space
/// (e.g. `":) "` → `"😊 "`, `"<3 "` → `"❤️ "`), matching Telegram Desktop!
#[must_use]
pub fn apply_emoji_auto_replace(text: &str) -> Option<String> {
    if !text.ends_with(' ') {
        return None;
    }
    let without_space = &text[..text.len() - 1];
    let token_start = without_space
        .rfind(char::is_whitespace)
        .map_or(0, |i| i + 1);
    let token = &without_space[token_start..];
    let replacement = match token {
        ":)" | ":-)" => "😊",
        ":D" | ":-D" => "😃",
        "xD" | "XD" => "😆",
        ";)" | ";-)" => "😉",
        ":(" | ":-(" => "😞",
        ":'(" | ":'-(" => "😢",
        ":P" | ":-P" | ":p" | ":-p" => "😛",
        ";P" | ";p" => "😜",
        ":O" | ":-O" | ":o" | ":-o" => "😮",
        ":/" | ":-/" => "😕",
        ":|" | ":-|" => "😐",
        "B)" | "B-)" | "8)" => "😎",
        ":*" | ":-*" => "😘",
        "<3" => "❤️",
        "</3" => "💔",
        ":3" => "😺",
        "^_^" | "^^" => "😁",
        "(y)" | "(Y)" => "👍",
        "(n)" | "(N)" => "👎",
        "o_O" | "O_o" => "🤨",
        ">.<" => "😣",
        "-_-" => "😑",
        _ => return None,
    };
    let mut out = String::with_capacity(text.len() + 4);
    out.push_str(&text[..token_start]);
    out.push_str(replacement);
    out.push(' ');
    Some(out)
}

/// If the composer ends with a `:keyword` trigger (at least 2 ASCII letters/digits),
/// returns `(colon_byte_index, keyword_without_colon)`.
#[must_use]
pub fn extract_emoji_keyword_query(text: &str) -> Option<(usize, &str)> {
    let colon_idx = text.rfind(':')?;
    if colon_idx > 0 {
        let prev = text[..colon_idx].chars().next_back()?;
        if !prev.is_whitespace() {
            return None;
        }
    }
    let query = &text[colon_idx + 1..];
    if query.len() < 2
        || query.len() > 24
        || !query
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-')
    {
        return None;
    }
    Some((colon_idx, query))
}

/// Fast local emoji keyword autocomplete matching both English & Spanish terms (`:fire`, `:amor`, `:risa`, etc.).
#[must_use]
pub fn suggest_emojis_for_keyword(query: &str) -> Vec<(&'static str, &'static str)> {
    let q = query.to_ascii_lowercase();
    let mut results = Vec::new();
    for &(emoji, kw) in KEYWORD_TABLE {
        if kw.starts_with(&q) || kw.contains(&q) {
            results.push((emoji, kw));
            if results.len() >= 10 {
                break;
            }
        }
    }
    results
}

const KEYWORD_TABLE: &[(&str, &str)] = &[
    ("🔥", "fire"),
    ("🔥", "fuego"),
    ("❤️", "heart"),
    ("❤️", "amor"),
    ("❤️", "corazon"),
    ("❤️‍🔥", "heart_on_fire"),
    ("💕", "two_hearts"),
    ("💔", "broken_heart"),
    ("😀", "grin"),
    ("😊", "smile"),
    ("😊", "feliz"),
    ("😂", "joy"),
    ("😂", "laugh"),
    ("😂", "risa"),
    ("🤣", "rofl"),
    ("😉", "wink"),
    ("😍", "heart_eyes"),
    ("🥰", "love"),
    ("😘", "kiss"),
    ("😘", "beso"),
    ("😎", "cool"),
    ("😎", "sunglasses"),
    ("🤔", "thinking"),
    ("🤔", "pensando"),
    ("🥺", "pleading"),
    ("🥹", "tears"),
    ("😢", "cry"),
    ("😢", "llorar"),
    ("😭", "sob"),
    ("😱", "scream"),
    ("😡", "angry"),
    ("😡", "enojado"),
    ("🤯", "mindblown"),
    ("🥳", "party"),
    ("🥳", "fiesta"),
    ("😴", "sleep"),
    ("😴", "dormir"),
    ("💀", "skull"),
    ("💀", "calavera"),
    ("👍", "thumbsup"),
    ("👍", "ok"),
    ("👎", "thumbsdown"),
    ("👏", "clap"),
    ("👏", "aplauso"),
    ("🙏", "pray"),
    ("🙏", "gracias"),
    ("🤝", "handshake"),
    ("💪", "muscle"),
    ("✌️", "peace"),
    ("👋", "wave"),
    ("👋", "hola"),
    ("🫶", "heart_hands"),
    ("✨", "sparkles"),
    ("🌟", "star"),
    ("⚡", "zap"),
    ("⚡", "rayo"),
    ("🚀", "rocket"),
    ("🚀", "cohete"),
    ("🎉", "tada"),
    ("🎉", "celebrate"),
    ("🏆", "trophy"),
    ("💯", "100"),
    ("✅", "check"),
    ("❌", "cross"),
    ("⚠️", "warning"),
    ("🦀", "rust"),
    ("🦀", "crab"),
    ("💻", "laptop"),
    ("📱", "phone"),
    ("📷", "camera"),
    ("🎵", "music"),
    ("🎮", "game"),
    ("☕", "coffee"),
    ("☕", "cafe"),
    ("🍕", "pizza"),
    ("🍔", "burger"),
    ("🌮", "taco"),
    ("🍺", "beer"),
    ("🍺", "cerveza"),
    ("🎂", "cake"),
    ("🐶", "dog"),
    ("🐶", "perro"),
    ("🐱", "cat"),
    ("🐱", "gato"),
    ("🌹", "rose"),
    ("🌹", "rosa"),
    ("🌻", "sunflower"),
    ("☀️", "sun"),
    ("☀️", "sol"),
    ("🌙", "moon"),
    ("🌙", "luna"),
    ("🇵🇪", "peru"),
    ("🇪🇸", "spain"),
    ("🇲🇽", "mexico"),
    ("🇺🇸", "usa"),
    ("🇦🇷", "argentina"),
    ("🇨🇴", "colombia"),
    ("🇨🇱", "chile"),
    ("🇧🇷", "brazil"),
];

/// Quick reaction emojis shown on hover / message context menu / quick reaction setting.
pub const QUICK_REACTIONS: &[&str] = &["❤️", "👍", "🔥", "😂", "😮", "😢", "🎉", "🙏"];

pub struct EmojiCategory {
    pub name: &'static str,
    pub icon: &'static str,
    pub emojis: &'static [&'static str],
}

pub const CATEGORIES: &[EmojiCategory] = &[
    EmojiCategory {
        name: "Smileys",
        icon: "😀",
        emojis: &[
            "😀", "😃", "😄", "😁", "😆", "😅", "🤣", "😂", "🙂", "😉", "😊", "😇",
            "🥰", "😍", "🤩", "😘", "😋", "😛", "😜", "🤪", "😝", "🤗", "🤭", "🤫",
            "🤔", "🫡", "🤐", "🤨", "😐", "😑", "😶", "😏", "😒", "🙄", "😬", "😌",
            "😔", "😪", "😴", "😷", "🤒", "🤕", "🤢", "🤮", "🥵", "🥶", "🥴", "😵",
            "🤯", "🤠", "🥳", "🥸", "😎", "🤓", "🧐", "😕", "😟", "🙁", "😮", "😯",
            "😲", "😳", "🥺", "🥹", "😦", "😧", "😨", "😰", "😥", "😢", "😭", "😱",
            "😖", "😣", "😞", "😓", "😩", "😫", "🥱", "😤", "😡", "😠", "🤬", "💀",
        ],
    },
    EmojiCategory {
        name: "Gestures",
        icon: "👋",
        emojis: &[
            "👋", "🤚", "🖐️", "✋", "🖖", "👌", "🤌", "🤏", "✌️", "🤞", "🫰", "🤟",
            "🤘", "🤙", "👈", "👉", "👆", "👇", "☝️", "👍", "👎", "✊", "👊", "🤛",
            "🤜", "👏", "🙌", "🫶", "👐", "🤲", "🤝", "🙏", "✍️", "💅", "💪", "🫡",
        ],
    },
    EmojiCategory {
        name: "Hearts",
        icon: "❤️",
        emojis: &[
            "❤️", "🧡", "💛", "💚", "💙", "💜", "🖤", "🤍", "🤎", "💔", "❤️‍🔥", "💕",
            "💞", "💓", "💗", "💖", "💘", "💝", "✨", "🌟", "⭐", "🔥", "💥", "💯",
            "💢", "💬", "💭", "⚡", "🎉", "🎊", "🏆", "🥇", "✅", "❌", "⚠️", "🚀",
        ],
    },
    EmojiCategory {
        name: "Nature",
        icon: "🌿",
        emojis: &[
            "🐶", "🐱", "🐭", "🐹", "🐰", "🦊", "🐻", "🐼", "🐨", "🐯", "🦁", "🐸",
            "🐵", "🐧", "🐦", "🦋", "🐝", "🦀", "🐙", "🐬", "🐳", "🌸", "🌺", "🌻",
            "🌹", "🌷", "🌱", "🌲", "🌳", "🌴", "🌵", "🍀", "🍁", "🌍", "🌙", "☀️",
        ],
    },
    EmojiCategory {
        name: "Food",
        icon: "🍕",
        emojis: &[
            "🍎", "🍊", "🍋", "🍉", "🍇", "🍓", "🍒", "🍑", "🥭", "🍍", "🥑", "🌶️",
            "🥐", "🍔", "🍟", "🍕", "🌭", "🌮", "🌯", "🍣", "🍜", "🍝", "🍛", "🍩",
            "🍪", "🎂", "🍰", "🧁", "🍫", "🍿", "☕", "🍵", "🧋", "🍺", "🍷", "🥂",
        ],
    },
    EmojiCategory {
        name: "Objects",
        icon: "💻",
        emojis: &[
            "💻", "🖥️", "⌨️", "🖱️", "📱", "📷", "🎥", "🎧", "🎮", "🕹️", "🎵", "🎶",
            "📚", "📖", "📝", "✏️", "📌", "📎", "🔒", "🔑", "🛠️", "⚙️", "🧪", "🧬",
            "💡", "🔦", "📦", "🎁", "🎈", "🧭", "⏰", "📅", "📊", "📈", "💼", "✈️",
        ],
    },
    EmojiCategory {
        name: "Flags",
        icon: "🇵🇪",
        emojis: &[
            "🇵🇪", "🇺🇸", "🇪🇸", "🇲🇽", "🇦🇷", "🇨🇴", "🇨🇱", "🇧🇷", "🇬🇧", "🇫🇷", "🇩🇪", "🇮🇹",
            "🇯🇵", "🇰🇷", "🇨🇦", "🇦🇺", "🇺🇦", "🇵🇱", "🇳🇱", "🇸🇪", "🇨🇭", "🇵🇹", "🇺🇾", "🇪🇨",
        ],
    },
];

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalizes_emoji_clusters_to_hex_candidates() {
        let heart = cluster_to_hex_candidates("❤️");
        assert!(heart.contains(&"2764-FE0F".to_owned()));
        assert!(heart.contains(&"2764".to_owned()));
        let grin = cluster_to_hex_candidates("😀");
        assert!(grin.contains(&"1F600".to_owned()));
    }

    #[test]
    fn auto_replaces_classic_emoticons_on_space() {
        assert_eq!(
            apply_emoji_auto_replace("Hola :) "),
            Some("Hola 😊 ".to_owned())
        );
        assert_eq!(
            apply_emoji_auto_replace("Te quiero <3 "),
            Some("Te quiero ❤️ ".to_owned())
        );
        assert_eq!(apply_emoji_auto_replace("https://example.com "), None);
        assert_eq!(apply_emoji_auto_replace("Hola :)"), None);
    }

    #[test]
    fn suggests_emojis_for_colon_keywords() {
        assert_eq!(extract_emoji_keyword_query("vamos :fir"), Some((6, "fir")));
        assert_eq!(extract_emoji_keyword_query("http://foo"), None);
        let hits = suggest_emojis_for_keyword("fueg");
        assert!(hits.iter().any(|&(e, _)| e == "🔥"));
    }
}
