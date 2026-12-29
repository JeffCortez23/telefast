# TeleFast

Fast, native, cross-platform Telegram client written from scratch in **Rust (Edition 2024)** using `eframe` / `egui`, `fastframe`, `libsql` (SQLite WAL), and official MTProto (`grammers-client`).

Designed for real native speed — **0% idle CPU** (reactive wakeups), instant **WarmBoot** from SQLite WAL, `<1 ms` chat switching, and a clean interface blending **ZapFast** minimalism with **Telegram Desktop** ergonomics.

## Features

- **100% Cross-Platform:** Linux (X11 / Wayland / Hyprland), macOS (Intel & Apple Silicon), and Windows (10 / 11) via `directories`, `rfd`, `open`, and native `CREATE_NO_WINDOW` / `windows_subsystem` handling.
- **Full MTProto Authentication:** QR code login (including DC migration `303` and 2FA password) and phone number + code + 2FA login with persistent sessions.
- **Dialogs, Folders & Forum Topics:** Progressive sync of all chats without artificial caps, real Telegram folders with unread badges, Archive view, Forum Topics/Threads, virtualized zero-clone chat list, and on-demand avatar fetching.
- **Complete Messaging & Live Updates:** Self-healing live MTProto stream (`NewMessage`, `MessageEdited`, `MessageDeleted`, cross-device `ReadHistoryInbox`), replies, double-click to reply, edit, delete (with optional confirmation), native forwarding modal, pinned message banner, quick reactions, typing indicator, infinite scroll-up pagination, floating jump-to-latest button, and lightbox viewer.
- **Live Hot-Swappable Emoji Sets & Stickers:** Switch live without restarting between **System Default**, **Mac (Apple)**, **Android (Noto)**, **Twemoji**, **JoyPixels**, and **Facebook** with 2×2 previews, jumbo emojis (1–3 emojis), `:)` / `<3` auto-replacement, `:keyword` autocomplete (`Tab`), and installed sticker packs with `image` + `ffmpeg` WebP/WebM fallback.
- **Complete Settings Suite:** Theme modes (`Follow system` / live Omarchy sync, `ZapFast Dark`, `Telegram Night`, `Light`), ZapFast presets, Accent Color overrides, Message Corners slider, 12h/24h clock, font/zoom/density controls, Active Devices management (`account.getAuthorizations` & session termination), Chat Folders overview, and granular local cache breakdown.

## Quick Start

1. Obtain Telegram API credentials from <https://my.telegram.org/apps>.
2. Copy `.env.example` to `.env` and fill in your credentials:

```bash
cp .env.example .env
```

3. Build and run:

```bash
cargo run
```

## Verification

```bash
cargo clippy --all-targets -- -D warnings
cargo test
cargo build --release
```

## License

MIT
