#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod archive;
mod backend;
mod config;
mod emoji;
mod image_cache;
mod model;
mod paths;
mod platform;
mod qr;
mod theme;
mod ui;
mod wallpaper;

use std::sync::{Arc, OnceLock};

use anyhow::Result;

use crate::config::AppConfig;
use crate::model::EventSender;
use crate::paths::AppPaths;
use crate::ui::{DemoScreen, TeleFastApp};

fn parse_demo_arg() -> Option<DemoScreen> {
    let mut args = std::env::args().skip(1);
    while let Some(arg) = args.next() {
        if arg == "--demo-screen"
            && let Some(val) = args.next()
        {
            return match val.to_ascii_lowercase().as_str() {
                "login" => Some(DemoScreen::Login),
                "chat" => Some(DemoScreen::Chat),
                "settings" => Some(DemoScreen::Settings),
                _ => None,
            };
        }
    }
    None
}

fn main() -> Result<()> {
    tracing_subscriber::fmt()
        .with_max_level(tracing::Level::INFO)
        .init();

    let paths = AppPaths::resolve()?;
    let demo = parse_demo_arg();

    let (event_tx, event_rx) = std::sync::mpsc::channel();
    let ctx_lock = Arc::new(OnceLock::new());
    let event_sender = EventSender::new(event_tx, ctx_lock);

    // Always start lightweight Tokio runtime (powers live MTProto + on-demand emoji sets).
    let rt = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(4)
        .enable_all()
        .build()?;
    let rt_handle = rt.handle().clone();

    let cmd_tx = if demo.is_some() {
        None
    } else {
        let cfg = AppConfig::load()?;
        Some(backend::spawn_backend(
            rt.handle(),
            cfg,
            paths.clone(),
            event_sender.clone(),
        ))
    };

    let mut viewport = egui::ViewportBuilder::default()
        .with_title("TeleFast")
        .with_app_id("telefast")
        .with_inner_size([1240.0, 800.0])
        .with_min_inner_size([860.0, 580.0]);

    if let Some((rgba, width, height)) = theme::render_emblem_rgba(64) {
        viewport = viewport.with_icon(Arc::new(egui::IconData {
            rgba,
            width,
            height,
        }));
    }

    let options = eframe::NativeOptions {
        viewport,
        ..Default::default()
    };

    eframe::run_native(
        "TeleFast",
        options,
        Box::new(move |cc| {
            Ok(Box::new(TeleFastApp::new(
                cc,
                cmd_tx,
                event_rx,
                event_sender,
                paths,
                rt_handle,
                demo,
            )))
        }),
    )
    .map_err(|err| anyhow::anyhow!("eframe failed: {err}"))?;

    drop(rt);

    Ok(())
}
