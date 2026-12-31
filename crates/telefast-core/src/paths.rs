use std::path::{Path, PathBuf};

use anyhow::{Context, Result};
use directories::{ProjectDirs, UserDirs};

/// Cross-platform standard application directories powered by `directories::ProjectDirs`.
///
/// - Linux: `$XDG_CONFIG_HOME/telefast`, `$XDG_DATA_HOME/telefast`, `$XDG_CACHE_HOME/telefast`
/// - macOS: `~/Library/Application Support/telefast`, `~/Library/Caches/telefast`
/// - Windows: `%APPDATA%\telefast`, `%LOCALAPPDATA%\telefast\cache`
#[derive(Clone, Debug)]
pub struct AppPaths {
    pub config_dir: PathBuf,
    pub data_dir: PathBuf,
    pub cache_dir: PathBuf,
    pub themes_dir: PathBuf,
    pub avatars_dir: PathBuf,
    pub media_dir: PathBuf,
    pub stickers_dir: PathBuf,
    pub emoji_sets_dir: PathBuf,
    pub downloads_dir: PathBuf,
}

impl AppPaths {
    /// Resolve standard OS directories and ensure required folders exist.
    pub fn resolve() -> Result<Self> {
        let project = ProjectDirs::from("io", "telefast", "telefast")
            .context("Could not determine OS application directories")?;

        let config_dir = project.config_dir().to_path_buf();
        let data_dir = project.data_dir().to_path_buf();
        let cache_dir = project.cache_dir().to_path_buf();

        let downloads_dir = UserDirs::new()
            .and_then(|u| u.download_dir().map(Path::to_path_buf))
            .unwrap_or_else(|| data_dir.join("downloads"));

        let paths = Self::from_roots(config_dir, data_dir, cache_dir, downloads_dir);
        paths.ensure_dirs()?;
        Ok(paths)
    }

    /// Construct paths from explicit roots (useful for tests and isolated instances).
    #[must_use]
    pub fn from_roots(
        config_dir: PathBuf,
        data_dir: PathBuf,
        cache_dir: PathBuf,
        downloads_dir: PathBuf,
    ) -> Self {
        let themes_dir = config_dir.join("themes");
        let avatars_dir = cache_dir.join("avatars");
        let media_dir = cache_dir.join("media");
        let stickers_dir = cache_dir.join("stickers");
        let emoji_sets_dir = cache_dir.join("emoji_sets");
        Self {
            config_dir,
            data_dir,
            cache_dir,
            themes_dir,
            avatars_dir,
            media_dir,
            stickers_dir,
            emoji_sets_dir,
            downloads_dir,
        }
    }

    /// Create all directories if they do not exist yet.
    pub fn ensure_dirs(&self) -> Result<()> {
        for dir in [
            &self.config_dir,
            &self.data_dir,
            &self.cache_dir,
            &self.themes_dir,
            &self.avatars_dir,
            &self.media_dir,
            &self.stickers_dir,
            &self.emoji_sets_dir,
        ] {
            std::fs::create_dir_all(dir)
                .with_context(|| format!("Failed to create directory {}", dir.display()))?;
        }
        Ok(())
    }

    /// Path to the persistent MTProto SQLite session file for the default slot (0).
    #[must_use]
    pub fn session_file(&self) -> PathBuf {
        self.session_file_for(0)
    }

    /// Path to the persistent MTProto SQLite session file for a specific account slot.
    /// Slot 0 uses the legacy `telefast.session` path so existing accounts migrate seamlessly.
    #[must_use]
    pub fn session_file_for(&self, slot_id: u32) -> PathBuf {
        if slot_id == 0 {
            self.data_dir.join("telefast.session")
        } else {
            self.account_dir(slot_id).join("telefast.session")
        }
    }

    /// Path to the local SQLite WAL archive for the default slot (0).
    #[must_use]
    pub fn archive_db(&self) -> PathBuf {
        self.archive_db_for(0)
    }

    /// Path to the local SQLite WAL archive for a specific account slot.
    #[must_use]
    pub fn archive_db_for(&self, slot_id: u32) -> PathBuf {
        if slot_id == 0 {
            self.data_dir.join("archive.db")
        } else {
            self.account_dir(slot_id).join("archive.db")
        }
    }

    /// Subdirectory storing an auxiliary account's session and archive database.
    #[must_use]
    pub fn account_dir(&self, slot_id: u32) -> PathBuf {
        self.data_dir.join("accounts").join(format!("acc_{slot_id}"))
    }

    /// JSON registry tracking configured multi-account slots and the active slot ID.
    #[must_use]
    pub fn accounts_file(&self) -> PathBuf {
        self.data_dir.join("accounts.json")
    }

    /// Persistent local store for E2EE Secret Chats & keys for a given account slot.
    #[must_use]
    pub fn secret_chats_file_for(&self, slot_id: u32) -> PathBuf {
        if slot_id == 0 {
            self.data_dir.join("secret_chats.json")
        } else {
            self.account_dir(slot_id).join("secret_chats.json")
        }
    }

    /// Cached avatar image path for a peer.
    #[must_use]
    pub fn avatar_path(&self, peer_id: i64) -> PathBuf {
        self.avatars_dir.join(format!("peer_{peer_id}.jpg"))
    }

    /// Cached photo/media path for a message.
    #[must_use]
    pub fn media_path(&self, chat_id: i64, msg_id: i32, ext: &str) -> PathBuf {
        let clean_ext = ext.trim_start_matches('.');
        let safe_ext = if clean_ext.is_empty() {
            "bin"
        } else {
            clean_ext
        };
        self.media_dir
            .join(format!("c{chat_id}_m{msg_id}.{safe_ext}"))
    }

    /// Cached JPEG/PNG preview thumbnail path for a video or image document message.
    #[must_use]
    pub fn media_thumb_path(&self, chat_id: i64, msg_id: i32) -> PathBuf {
        self.media_dir.join(format!("c{chat_id}_m{msg_id}_thumb.jpg"))
    }

    /// Cached sticker PNG path by Telegram document ID.
    #[must_use]
    pub fn sticker_png_path(&self, doc_id: i64) -> PathBuf {
        self.stickers_dir.join(format!("st_{doc_id}.png"))
    }

    /// Cached decompressed Lottie JSON path for an animated `.tgs` sticker.
    #[must_use]
    pub fn sticker_lottie_path(&self, doc_id: i64) -> PathBuf {
        self.stickers_dir.join(format!("st_{doc_id}.json"))
    }

    /// Cached WebM video path for a video sticker.
    #[must_use]
    pub fn sticker_video_path(&self, doc_id: i64) -> PathBuf {
        self.stickers_dir.join(format!("st_{doc_id}.webm"))
    }

    /// Cached custom emoji asset path (`.png`, `.json`, or `.webm`) by document ID.
    #[must_use]
    pub fn custom_emoji_path(&self, doc_id: i64, ext: &str) -> PathBuf {
        let clean = ext.trim_start_matches('.');
        self.stickers_dir.join(format!("ce_{doc_id}.{clean}"))
    }

    /// Cached media path for a Telegram Story item (photo `.jpg` or video `.mp4`).
    #[must_use]
    pub fn story_media_path(&self, peer_id: i64, story_id: i32, ext: &str) -> PathBuf {
        let clean = ext.trim_start_matches('.');
        self.media_dir
            .join(format!("story_{peer_id}_{story_id}.{clean}"))
    }

    /// Temporary raw sticker download path before decoding/conversion.
    #[must_use]
    pub fn sticker_temp_path(&self, doc_id: i64, ext: &str) -> PathBuf {
        let clean_ext = ext.trim_start_matches('.');
        self.stickers_dir
            .join(format!("st_{doc_id}_raw.{clean_ext}"))
    }

    /// Shared Unicode -> `(sheet_x, sheet_y)` index for sprite-based emoji sets.
    #[must_use]
    pub fn emoji_index_path(&self) -> PathBuf {
        self.emoji_sets_dir.join("emoji_index.json")
    }

    /// Cached 64px sprite sheet PNG for a sprite-based emoji set (`apple`, `google`, `twitter`, `facebook`).
    #[must_use]
    pub fn emoji_sheet_path(&self, set_slug: &str) -> PathBuf {
        self.emoji_sets_dir.join(format!("sheet_{set_slug}_64.png"))
    }

    /// Cached 2x2 preview PNG for an emoji set option in Settings.
    #[must_use]
    pub fn emoji_preview_path(&self, set_slug: &str, codepoint_hex: &str) -> PathBuf {
        self.emoji_sets_dir
            .join("previews")
            .join(set_slug)
            .join(format!("{codepoint_hex}.png"))
    }

    /// Cached on-demand 64px PNG for a JoyPixels emoji cluster.
    #[must_use]
    pub fn joypixels_emoji_path(&self, codepoint_hex: &str) -> PathBuf {
        self.emoji_sets_dir
            .join("joypixels")
            .join(format!("{codepoint_hex}.png"))
    }

    /// Returns `true` if `path` resides inside our internal cache directory.
    #[must_use]
    pub fn is_inside_cache(&self, path: &Path) -> bool {
        path.starts_with(&self.cache_dir)
    }

    /// Calculate total bytes stored inside the media, avatar, and sticker cache directories.
    #[must_use]
    pub fn cache_size_bytes(&self) -> u64 {
        dir_size_bytes(&self.cache_dir)
    }

    /// Detailed breakdown of local disk usage in bytes: `(avatars, media, stickers, emoji_sets, archive_db)`.
    #[must_use]
    pub fn storage_breakdown(&self) -> (u64, u64, u64, u64, u64) {
        let avatars = dir_size_bytes(&self.avatars_dir);
        let media = dir_size_bytes(&self.media_dir);
        let stickers = dir_size_bytes(&self.stickers_dir);
        let emoji_sets = dir_size_bytes(&self.emoji_sets_dir);
        let db = std::fs::metadata(self.archive_db()).map_or(0, |m| m.len());
        (avatars, media, stickers, emoji_sets, db)
    }

    /// Remove cached media, avatars, and stickers, recreating empty subdirectories.
    /// Keeps downloaded emoji sets intact so clearing chat cache doesn't wipe emoji packs.
    pub fn clear_cache(&self) -> Result<u64> {
        let freed = dir_size_bytes(&self.avatars_dir)
            + dir_size_bytes(&self.media_dir)
            + dir_size_bytes(&self.stickers_dir);
        for dir in [&self.avatars_dir, &self.media_dir, &self.stickers_dir] {
            if dir.exists() {
                let _ = std::fs::remove_dir_all(dir);
            }
            std::fs::create_dir_all(dir)?;
        }
        Ok(freed)
    }

    /// Remove downloaded emoji sets & previews cache.
    pub fn clear_emoji_sets_cache(&self) -> Result<u64> {
        let freed = dir_size_bytes(&self.emoji_sets_dir);
        if self.emoji_sets_dir.exists() {
            let _ = std::fs::remove_dir_all(&self.emoji_sets_dir);
        }
        std::fs::create_dir_all(&self.emoji_sets_dir)?;
        Ok(freed)
    }
}

fn dir_size_bytes(path: &Path) -> u64 {
    let Ok(entries) = std::fs::read_dir(path) else {
        return 0;
    };
    let mut total = 0u64;
    for entry in entries.flatten() {
        let p = entry.path();
        if let Ok(meta) = entry.metadata() {
            if meta.is_dir() {
                total = total.saturating_add(dir_size_bytes(&p));
            } else {
                total = total.saturating_add(meta.len());
            }
        }
    }
    total
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn resolve_produces_valid_non_empty_paths() {
        let paths = AppPaths::resolve().expect("resolve OS paths");
        assert!(!paths.config_dir.as_os_str().is_empty());
        assert!(!paths.data_dir.as_os_str().is_empty());
        assert!(!paths.cache_dir.as_os_str().is_empty());
        assert!(paths.session_file().ends_with("telefast.session"));
        assert!(paths.archive_db().ends_with("archive.db"));
        assert!(paths.is_inside_cache(&paths.avatar_path(42)));
        assert!(paths.is_inside_cache(&paths.sticker_png_path(999)));
        assert!(!paths.is_inside_cache(&paths.downloads_dir));
    }

    #[test]
    fn handles_unicode_and_spaces_in_roots() {
        let base = std::env::temp_dir().join(format!(
            "telefast path test café {}",
            std::process::id()
        ));
        let paths = AppPaths::from_roots(
            base.join("config dir"),
            base.join("data dir"),
            base.join("cache dir"),
            base.join("downloads dir"),
        );
        paths.ensure_dirs().expect("create unicode dirs");
        assert!(paths.avatars_dir.is_dir());
        assert!(paths.media_dir.is_dir());
        assert!(paths.stickers_dir.is_dir());

        let sample = paths.media_path(-100123456, 77, ".jpg");
        std::fs::write(&sample, b"hello world").expect("write media file");
        assert_eq!(paths.cache_size_bytes(), 11);

        let freed = paths.clear_cache().expect("clear cache");
        assert_eq!(freed, 11);
        assert_eq!(paths.cache_size_bytes(), 0);

        let _ = std::fs::remove_dir_all(&base);
    }
}
