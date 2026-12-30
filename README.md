<div align="center">
  <img src="assets/telefast-logo.svg" alt="TeleFast Logo" width="84" height="84" />
  <h1>TeleFast</h1>
  <p>
    <strong>Fast, native, cross-platform Telegram client written in Rust (Edition 2024)</strong>
  </p>
  <p>
    0% idle CPU &bull; Instant SQLite WAL WarmBoot &bull; &lt;1 ms chat switching &bull; Official MTProto
  </p>
  <p>
    <a href="https://github.com/JeffCortez23/telefast/releases/latest"><img src="https://img.shields.io/github/v/release/JeffCortez23/telefast?style=flat-square&color=f59e0b" alt="Latest Release" /></a>
    <a href="https://github.com/JeffCortez23/telefast/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/JeffCortez23/telefast/ci.yml?style=flat-square&label=CI" alt="CI Status" /></a>
    <img src="https://img.shields.io/badge/Rust-2024-orange?style=flat-square&logo=rust" alt="Rust Edition 2024" />
    <img src="https://img.shields.io/badge/Platform-Linux%20%7C%20macOS%20%7C%20Windows-blue?style=flat-square" alt="Cross-Platform" />
    <img src="https://img.shields.io/badge/Protocol-MTProto-26A5E4?style=flat-square&logo=telegram" alt="MTProto" />
  </p>
</div>

---

TeleFast combines the native speed and visual minimalism of [**ZapFast**](https://github.com/crmne/zapfast) with the day-to-day ergonomics of **Telegram Desktop**. Built from scratch on top of `eframe`/`egui`, `fastframe`, `libsql` (SQLite WAL), and `grammers-client`.

## Screenshots

| QR Login | Active Conversation | Settings & Themes |
| :---: | :---: | :---: |
| ![TeleFast QR Login](docs/screenshots/login.png) | ![TeleFast Chat View](docs/screenshots/chat.png) | ![TeleFast Settings](docs/screenshots/settings.png) |

## Features

### Performance & Architecture
- **Reactive wakeups (0% CPU idle):** `EventSender` holds `Arc<OnceLock<egui::Context>>` and triggers `request_repaint()` only when a Tokio event arrives — zero polling loops.
- **Instant `WarmBoot` & `<1 ms` chat switching:** Loads dialogs, folders, account metadata, and settings directly from local SQLite WAL (`libsql`) before opening the network socket. Opening any chat paints cached messages immediately and refreshes via MTProto in the background.
- **Virtualized zero-clone chat list:** Uses `egui::ScrollArea::show_rows` so even accounts with 600+ dialogs scroll effortlessly.
- **Bounded LRU GPU texture cache:** Automatically evicts off-screen image textures beyond 128 resident URIs to keep RAM/VRAM flat.
- **Semaphore-bounded media concurrency:** Keeps avatar, photo, and sticker downloads responsive without contending for the MTProto socket.

### Authentication & Navigation
- **Full MTProto login:** QR code authentication (including DC migration `303` and 2FA password) plus phone number + verification code + 2FA password with hints.
- **Full-height Telegram Desktop drawer:** Slide-over menu with profile banner, expandable account card (`Sign Out`), **My Profile**, **New Group** (`messages.createChat`), **New Channel** (`channels.createChannel`), **Contacts** (`contacts.getContacts`), **Recent Calls** (`InputMessagesFilterPhoneCalls`), **Saved Messages**, **Archived Chats**, **Settings**, inline **Night Mode** switch, and version footer.
- **Real Telegram folders & Forum Topics:** Syncs `GetDialogFilters` with unread badges, color emojis, Archive view, and nested Forum Topics/Threads (`GetForumTopics` / `GetReplies`).
- **On-demand avatars:** Automatically fetches visible profile photos across all folders, search results, modals, and conversation headers.

### Messaging & Live Updates
- **Self-healing live update stream:** Handles `NewMessage`, `MessageEdited`, `MessageDeleted`, and cross-device `ReadHistoryInbox` / `ReadChannelInbox` updates with automatic reconnection and a 1024-item MTProto buffer.
- **Complete message actions:** Replies, double-click bubble to reply, edit own messages, delete (with optional confirmation modal), native forwarding modal with destination search, pin/unpin with top banner, quick reactions, typing status (`messages.setTyping`), and infinite scroll-up pagination.
- **Service message pills:** Centered Telegram-style pills for group joins/leaves/adds/removals, Telegram sign-ups, pins, calls, topic updates, and auto-delete timers.
- **Media & Lightbox:** Embedded photos preserving true aspect ratio, floating scroll-to-bottom button with unread badge, native OS file pickers (`rfd`), and lightbox viewer.

### Hot-Swappable Emoji Sets & Stickers
- **Live emoji set switching (no restart):** Switch instantly across **System Default**, **Mac (Apple)**, **Android (Noto)**, **Twemoji**, **JoyPixels**, and **Facebook** with 2×2 real previews and download progress bars.
- **Smart emoji ergonomics:** Borderless jumbo emojis (1–3 emojis), classic ASCII auto-replacement on Space (`:)`, `:D`, `<3`, `;)`, `xD`, ...), `:keyword` autocomplete suggestions above the composer (`Tab` to accept), and configurable default quick reaction.
- **Sticker picker & packs:** Favorites, Recent, and installed sticker packs with unified `cache_sticker_to_png` decoding (`image` + optional `ffmpeg` fallback for extended WebP and `video/webm` stickers).

### Settings Suite (8 Tabs)
- **Chat Settings:** Theme modes (`Follow system` / live Omarchy sync, `ZapFast Dark`, `Telegram Night`, `Light`), **Accent Color** overrides, all ZapFast color presets, font selector (`Inter` / `System`), 12h/24h clock format, text size slider, **Message Corners** slider (`6–18 px`), UI zoom (`Ctrl`/`Cmd` +/−), doodle wallpaper, compact list, unread badges, and rail archive toggle.
- **Stickers & Emoji:** Live emoji set selector, jumbo emoji, auto-replace, keyword suggestions, quick reaction picker, and installed sticker packs list.
- **Messaging:** `Enter sends`, double-click to reply, link previews, auto-download toggle, and per-chat preview cache limit (`12 / 28 / 50`).
- **Privacy & Devices:** Auto mark read, typing indicator, delete confirmation, and live **Active Devices** management (`account.getAuthorizations` + session termination).
- **Chat Folders:** Overview of synced Telegram folders with active filters and unread counts.
- **Data & Storage:** Breakdown of avatars, photos/media, stickers, downloaded emoji sets, and SQLite WAL archive with separate clear buttons and folder shortcuts.
- **Shortcuts & Account:** Complete hotkey reference, account info, copyable `@username`, and runtime diagnostics.

## Cross-Platform Compatibility

| Area | Linux (X11 / Wayland / Hyprland) | macOS (Intel / Apple Silicon) | Windows (10 / 11) |
| :--- | :--- | :--- | :--- |
| **Config & Data** | `$XDG_CONFIG_HOME/telefast`<br>`$XDG_DATA_HOME/telefast` | `~/Library/Application Support/telefast` | `%APPDATA%\telefast` |
| **Cache** | `$XDG_CACHE_HOME/telefast` | `~/Library/Caches/telefast` | `%LOCALAPPDATA%\telefast\cache` |
| **File Picker** | XDG Desktop Portal / Wayland (`rfd`) | Native `NSOpenPanel` / `NSSavePanel` | Native `IFileOpenDialog` / `IFileSaveDialog` |
| **Open Links / Files** | `open::that_detached` | `open::that_detached` | `open::that_detached` |
| **Subprocesses (`ffmpeg`)** | Standard spawn (graceful fallback if missing) | Standard spawn + Homebrew paths | `CREATE_NO_WINDOW` (`0x08000000`) |
| **Theme `Follow system`** | Live Omarchy theme sync / OS dark-light | Native macOS dark/light | Native Windows dark/light |
| **Shortcuts** | `Ctrl` | `Cmd` | `Ctrl` |

## Installation

### Option 1: Prebuilt Binaries (Recommended)
Download the archive for your platform from the [Releases](https://github.com/JeffCortez23/telefast/releases/latest) page:
- `telefast-v*-linux-x86_64.tar.gz`
- `telefast-v*-macos-arm64.tar.gz`
- `telefast-v*-macos-x86_64.tar.gz`
- `telefast-v*-windows-x86_64.zip`
- `SHA256SUMS.txt`

> Release binaries embed API credentials at build time via GitHub Actions Secrets so they launch directly without manual `.env` setup.

### Option 2: Build from Source

1. Install Linux GUI dependencies (Debian/Ubuntu):
   ```bash
   sudo apt-get install -y pkg-config libxkbcommon-dev libwayland-dev libxcb-shape0-dev libxcb-xfixes0-dev libgtk-3-dev
   ```
2. Obtain your Telegram API credentials from <https://my.telegram.org/apps> and create `.env`:
   ```bash
   cp .env.example .env
   ```
   ```env
   API_ID=12345678
   API_HASH=0123456789abcdef0123456789abcdef
   ```
3. Build and run:
   ```bash
   cargo run --release
   ```

> Preview UI screens without logging in using `--demo-screen login`, `--demo-screen chat`, or `--demo-screen settings`.

## Keyboard & Mouse Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `Ctrl/Cmd + K` or `F` | Focus chat search |
| `Ctrl/Cmd + ,` | Open / close Settings |
| `Ctrl/Cmd + +` / `=` | Zoom in interface |
| `Ctrl/Cmd + −` | Zoom out interface |
| `Ctrl/Cmd + 0` | Reset zoom to 100% |
| `Esc` | Close modal/drawer, cancel reply/edit, or exit active chat |
| `Tab` | Accept first `:keyword` emoji suggestion in composer |
| `Double-click` | Quick-reply to a message bubble |
| `Enter` / `Shift + Enter` | Send message / insert newline (configurable) |

## Verification & Development

```bash
cargo clippy --all-targets -- -D warnings
cargo test
cargo build --release
```

## Changelog

See [CHANGELOG.md](CHANGELOG.md) for the full release history.

### Highlights — `v0.2.0`
- Full native Rust (Edition 2024) TeleFast client for Linux, macOS, and Windows.
- Instant SQLite WAL `WarmBoot`, reactive `0% CPU` idle loop, and bounded LRU GPU image cache.
- QR (with DC 303 migration + 2FA) and phone authentication.
- Live hot-swappable emoji sets (System, Mac, Android, Twemoji, JoyPixels, Facebook) with 2×2 previews, auto-replace, and `:keyword` suggestions.
- Telegram Desktop-style navigation drawer with New Group, New Channel, Contacts, Recent Calls, and inline Night Mode toggle.
- Centered service message pills, floating scroll-to-bottom button, on-demand avatars, and 8-tab Settings suite with active MTProto session management.
- Automated GitHub Actions CI and cross-platform Release builds.

## Security & Privacy
- `.env`, `*.session`, and `*.db` files are strictly gitignored and never committed.
- All session data and message archives live solely on your local machine in standard OS application directories.

## License

MIT
