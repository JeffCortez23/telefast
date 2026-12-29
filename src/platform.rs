use std::path::{Path, PathBuf};

/// Converts a local filesystem path into a `file://` URI compatible with
/// `egui_extras`'s `FileLoader` on Linux, macOS, and Windows.
///
/// Note: `egui_extras`'s `FileLoader` does NOT percent-decode `file://` URIs,
/// so spaces and Unicode characters are preserved verbatim while backslashes
/// are normalized to forward slashes and Windows drive letters receive the
/// leading triple slash (`file:///C:/...`).
#[must_use]
pub fn file_uri(path: &Path) -> String {
    format_file_uri(&path.to_string_lossy())
}

/// Pure string implementation of [`file_uri`] so both Unix and Windows path
/// formats can be unit-tested on every OS.
#[must_use]
pub fn format_file_uri(raw: &str) -> String {
    // Strip Windows verbatim prefix `\\?\` or `\\?\UNC\` if present.
    if let Some(unc) = raw.strip_prefix(r"\\?\UNC\") {
        let normalized = unc.replace('\\', "/");
        return format!("file://{normalized}");
    }
    let cleaned = raw.strip_prefix(r"\\?\").unwrap_or(raw);

    // Standard Windows UNC path: `\\server\share\file` -> `file://server/share/file`
    if let Some(unc) = cleaned.strip_prefix(r"\\") {
        let normalized = unc.replace('\\', "/");
        return format!("file://{normalized}");
    }

    let normalized = cleaned.replace('\\', "/");
    if normalized.starts_with('/') {
        // POSIX absolute path: `/home/user/pic.jpg` -> `file:///home/user/pic.jpg`
        format!("file://{normalized}")
    } else if has_windows_drive_prefix(&normalized) {
        // Windows drive path: `C:/Users/...` -> `file:///C:/Users/...`
        format!("file:///{normalized}")
    } else {
        // Relative or fallback path
        format!("file:///{normalized}")
    }
}

fn has_windows_drive_prefix(s: &str) -> bool {
    let bytes = s.as_bytes();
    bytes.len() >= 2 && bytes[0].is_ascii_alphabetic() && bytes[1] == b':'
}

/// Open a URL or local file using the OS default handler, detached so it
/// never blocks the UI or outlives the parent unexpectedly.
pub fn open_detached(target: impl AsRef<std::ffi::OsStr>) {
    if let Err(err) = open::that_detached(target.as_ref()) {
        tracing::warn!("Failed to open target with OS handler: {err}");
    }
}

/// Open a native OS file picker for sending an attachment.
/// Intended to be invoked on a background thread so the UI never blocks.
#[must_use]
pub fn pick_attachment_file() -> Option<PathBuf> {
    rfd::FileDialog::new()
        .set_title("Attach file to send")
        .pick_file()
}

/// Open a native OS save-file dialog starting in `default_dir` with `default_name`.
#[must_use]
pub fn pick_save_file(default_name: &str, default_dir: &Path) -> Option<PathBuf> {
    let mut dialog = rfd::FileDialog::new()
        .set_title("Save file as")
        .set_file_name(default_name);
    if default_dir.is_dir() {
        dialog = dialog.set_directory(default_dir);
    }
    dialog.save_file()
}

/// Locate the `ffmpeg` binary if installed on the user's system.
///
/// On macOS, GUI apps launched from Finder often omit Homebrew paths from `PATH`,
/// so `/opt/homebrew/bin/ffmpeg` and `/usr/local/bin/ffmpeg` are checked explicitly.
#[must_use]
pub fn find_ffmpeg() -> Option<PathBuf> {
    let binary_name = if cfg!(windows) {
        "ffmpeg.exe"
    } else {
        "ffmpeg"
    };

    if let Some(path_var) = std::env::var_os("PATH") {
        for dir in std::env::split_paths(&path_var) {
            let candidate = dir.join(binary_name);
            if candidate.is_file() {
                return Some(candidate);
            }
        }
    }

    #[cfg(target_os = "macos")]
    {
        for extra in ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"] {
            let candidate = PathBuf::from(extra);
            if candidate.is_file() {
                return Some(candidate);
            }
        }
    }

    None
}

/// Configure a background child process so Windows never flashes a console window
/// (`CREATE_NO_WINDOW = 0x0800_0000` via `std::os::windows::process::CommandExt`).
pub fn configure_tokio_background_command(cmd: &mut tokio::process::Command) {
    #[cfg(windows)]
    {
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        cmd.creation_flags(CREATE_NO_WINDOW);
    }
    #[cfg(not(windows))]
    {
        let _ = cmd;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn formats_unix_paths_including_spaces_and_unicode() {
        assert_eq!(
            format_file_uri("/home/user/.cache/telefast/media/c1_m2.jpg"),
            "file:///home/user/.cache/telefast/media/c1_m2.jpg"
        );
        assert_eq!(
            format_file_uri("/Users/Ana María/Library/Caches/telefast/foto 01.png"),
            "file:///Users/Ana María/Library/Caches/telefast/foto 01.png"
        );
    }

    #[test]
    fn formats_windows_drive_and_unc_paths() {
        assert_eq!(
            format_file_uri(r"C:\Users\Eliezer\AppData\Local\telefast\cache\pic.png"),
            "file:///C:/Users/Eliezer/AppData/Local/telefast/cache/pic.png"
        );
        assert_eq!(
            format_file_uri(r"D:\Mis Fotos\vacaciones 2026\playa ñ.webp"),
            "file:///D:/Mis Fotos/vacaciones 2026/playa ñ.webp"
        );
        assert_eq!(
            format_file_uri(r"\\?\C:\Users\Test\file.jpg"),
            "file:///C:/Users/Test/file.jpg"
        );
        assert_eq!(
            format_file_uri(r"\\fileserver\media\sticker.png"),
            "file://fileserver/media/sticker.png"
        );
        assert_eq!(
            format_file_uri(r"\\?\UNC\fileserver\media\sticker.png"),
            "file://fileserver/media/sticker.png"
        );
    }
}
