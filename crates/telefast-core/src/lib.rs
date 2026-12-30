//! UI-agnostic TeleFast core engine.
//!
//! Contains all MTProto networking, SQLite WAL WarmBoot persistence, media
//! decoding helpers, emoji set downloads, configuration, and shared data models
//! so both the desktop (`telefast-desktop`) and future mobile (Flutter via
//! `flutter_rust_bridge`) frontends share the exact same Rust core.

pub mod archive;
pub mod backend;
pub mod config;
pub mod emoji_sets;
pub mod ffmpeg;
pub mod model;
pub mod paths;
