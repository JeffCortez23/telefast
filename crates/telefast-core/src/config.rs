use anyhow::{Context, Result};

/// Telegram MTProto API credentials loaded from `.env`, environment variables,
/// or optional compile-time values (`option_env!`) for packaged builds.
#[derive(Clone, Debug)]
pub struct AppConfig {
    pub api_id: i32,
    pub api_hash: String,
}

impl AppConfig {
    /// Load credentials from `.env` (if present), process environment, or
    /// compile-time environment fallback.
    pub fn load() -> Result<Self> {
        // Load `.env` from current directory or executable parent directory without failing
        // if the file is absent (e.g. packaged binary using env vars or build-time values).
        let _ = dotenvy::dotenv();
        if std::env::var("API_ID").is_err()
            && let Ok(exe) = std::env::current_exe()
            && let Some(dir) = exe.parent()
        {
            let _ = dotenvy::from_path(dir.join(".env"));
        }

        let api_id_raw = std::env::var("API_ID")
            .ok()
            .or_else(|| option_env!("API_ID").map(str::to_owned))
            .context("API_ID is missing. Set API_ID in .env or environment variables.")?;

        let api_id: i32 = api_id_raw
            .trim()
            .parse()
            .context("API_ID must be a valid 32-bit integer")?;

        let api_hash = std::env::var("API_HASH")
            .ok()
            .or_else(|| option_env!("API_HASH").map(str::to_owned))
            .map(|s| s.trim().to_owned())
            .filter(|s| !s.is_empty())
            .context("API_HASH is missing. Set API_HASH in .env or environment variables.")?;

        Ok(Self { api_id, api_hash })
    }

    /// Resolve credentials for mobile builds where explicit values may be supplied
    /// from Flutter (`--dart-define`) or embedded at Rust build time via `option_env!`.
    pub fn from_mobile_or_build(api_id: i32, api_hash: Option<&str>) -> Result<Self> {
        let resolved_id = if api_id > 0 {
            api_id
        } else {
            option_env!("API_ID")
                .context("API_ID is missing. Pass API_ID via --dart-define or compile-time env.")?
                .trim()
                .parse()
                .context("Compile-time API_ID must be a valid 32-bit integer")?
        };

        let resolved_hash = api_hash
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_owned)
            .or_else(|| {
                option_env!("API_HASH")
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(str::to_owned)
            })
            .context("API_HASH is missing. Pass API_HASH via --dart-define or compile-time env.")?;

        Ok(Self {
            api_id: resolved_id,
            api_hash: resolved_hash,
        })
    }
}
