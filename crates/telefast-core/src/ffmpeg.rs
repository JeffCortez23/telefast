use std::path::PathBuf;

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
