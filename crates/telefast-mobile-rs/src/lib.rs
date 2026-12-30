pub mod app;

#[cfg(target_os = "android")]
use std::path::PathBuf;
use std::sync::mpsc;

use telefast_core::backend;
use telefast_core::config::AppConfig;
use telefast_core::model::EventSender;
use telefast_core::paths::AppPaths;

use crate::app::TeleFastMobileApp;

/// Launch the 100% pure Rust mobile UI inside a phone-sized desktop window for
/// rapid local testing and verification on Linux, macOS, and Windows.
#[cfg(not(target_os = "android"))]
pub fn run_desktop_preview() -> anyhow::Result<()> {
    let _ = tracing_subscriber::fmt()
        .with_max_level(tracing::Level::INFO)
        .try_init();

    let config = AppConfig::load()?;
    let paths = AppPaths::resolve()?;

    let rt = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(4)
        .enable_all()
        .build()?;
    let (evt_tx, evt_rx) = mpsc::channel();
    let event_sender = EventSender::new(evt_tx);
    let cmd_tx = backend::spawn_backend(rt.handle(), config, paths, event_sender.clone());

    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default()
            .with_title("TeleFast Mobile (100% Rust)")
            .with_inner_size([412.0, 892.0])
            .with_min_inner_size([360.0, 640.0]),
        ..Default::default()
    };

    eframe::run_native(
        "TeleFast Mobile",
        options,
        Box::new(move |cc| {
            egui_extras::install_image_loaders(&cc.egui_ctx);
            let ctx = cc.egui_ctx.clone();
            event_sender.bind_waker(move || ctx.request_repaint());
            Ok(Box::new(TeleFastMobileApp::new(
                &cc.egui_ctx,
                cmd_tx,
                evt_rx,
                rt,
                false,
            )))
        }),
    )
    .map_err(|e| anyhow::anyhow!("eframe failed: {e}"))
}

/// Native Android entry point (`NativeActivity`) — 100% pure Rust binary (0 Flutter, 0 Dart, 0 Java).
#[cfg(target_os = "android")]
#[unsafe(no_mangle)]
pub fn android_main(app: android_activity::AndroidApp) {
    let _ = tracing_subscriber::fmt()
        .with_max_level(tracing::Level::INFO)
        .try_init();

    let base_dir: PathBuf = app
        .internal_data_path()
        .unwrap_or_else(|| PathBuf::from("/data/local/tmp/telefast"));
    let paths = AppPaths::from_roots(
        base_dir.join("config"),
        base_dir.join("data"),
        base_dir.join("cache"),
        base_dir.join("downloads"),
    );
    let _ = paths.ensure_dirs();

    let config = match AppConfig::load() {
        Ok(c) => c,
        Err(err) => {
            tracing::error!("TeleFast Rust mobile config error: {err:#}");
            return;
        }
    };

    let rt = match tokio::runtime::Builder::new_multi_thread()
        .worker_threads(4)
        .enable_all()
        .build()
    {
        Ok(r) => r,
        Err(err) => {
            tracing::error!("Tokio runtime failed: {err:#}");
            return;
        }
    };

    let (evt_tx, evt_rx) = mpsc::channel();
    let event_sender = EventSender::new(evt_tx);
    let cmd_tx = backend::spawn_backend(rt.handle(), config, paths, event_sender.clone());

    let mut options = eframe::NativeOptions::default();
    options.android_app = Some(app);

    let _ = eframe::run_native(
        "TeleFast",
        options,
        Box::new(move |cc| {
            egui_extras::install_image_loaders(&cc.egui_ctx);
            let ctx = cc.egui_ctx.clone();
            event_sender.bind_waker(move || ctx.request_repaint());
            Ok(Box::new(TeleFastMobileApp::new(
                &cc.egui_ctx,
                cmd_tx,
                evt_rx,
                rt,
                true,
            )))
        }),
    );
}
