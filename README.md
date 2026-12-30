<div align="center">
  <img src="assets/telefast-logo.svg" alt="TeleFast Logo" width="84" height="84" />
  <h1>TeleFast</h1>
  <p>
    <strong>Fast, native, cross-platform Telegram client powered by a shared Rust (Edition 2024) MTProto &amp; SQLite WAL core</strong>
  </p>
  <p>
    0% idle CPU &bull; Lock-free SQLite WAL WarmBoot &bull; &lt;1 ms chat switching &bull; Official MTProto &bull; iOS 26 Liquid Glass Mobile
  </p>
  <p>
    <a href="https://github.com/JeffCortez23/telefast/releases/latest"><img src="https://img.shields.io/github/v/release/JeffCortez23/telefast?style=flat-square&color=f59e0b" alt="Latest Release" /></a>
    <a href="https://github.com/JeffCortez23/telefast/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/JeffCortez23/telefast/ci.yml?style=flat-square&label=CI" alt="CI Status" /></a>
    <img src="https://img.shields.io/badge/Rust-2024-orange?style=flat-square&logo=rust" alt="Rust Edition 2024" />
    <img src="https://img.shields.io/badge/Platform-Linux%20%7C%20macOS%20%7C%20Windows%20%7C%20Android%20%7C%20iOS-blue?style=flat-square" alt="Cross-Platform" />
    <img src="https://img.shields.io/badge/Protocol-MTProto-26A5E4?style=flat-square&logo=telegram" alt="MTProto" />
  </p>
</div>

---

TeleFast combines a **shared Rust (`telefast-core`) MTProto + SQLite WAL engine** with two native-feeling frontends:

- **Desktop (Linux, macOS, Windows):** Native `eframe`/`egui` + `fastframe` UI blending the visual minimalism of [**ZapFast**](https://github.com/crmne/zapfast) with the day-to-day ergonomics of **Telegram Desktop**.
- **Mobile (Android & iOS):** Flutter UI wired directly to `telefast-mobile-ffi` (`dart:ffi`) featuring **Apple iOS 26 Liquid Glass** floating translucent navigation bars, specular rim highlights, optical Gaussian blur, and built-in **TeleFast Tweaks**.

## Screenshots

### Desktop (Linux &bull; macOS &bull; Windows)

| QR Login | Active Conversation | Settings & Themes |
| :---: | :---: | :---: |
| ![TeleFast QR Login](docs/screenshots/login.png) | ![TeleFast Chat View](docs/screenshots/chat.png) | ![TeleFast Settings](docs/screenshots/settings.png) |

### Mobile (Android &amp; iOS &mdash; iOS 26 Liquid Glass)

<table>
  <tr>
    <td align="center"><strong>Chats &amp; Folders</strong></td>
    <td align="center"><strong>Chat (Day Liquid Glass)</strong></td>
    <td align="center"><strong>Hero Profile</strong></td>
    <td align="center"><strong>Settings &amp; Tweaks</strong></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/mobile-chats.png" alt="TeleFast Mobile Chats Liquid Glass" width="210" /></td>
    <td align="center"><img src="docs/screenshots/mobile-chat-light.png" alt="TeleFast Mobile Conversation Day Liquid Glass" width="210" /></td>
    <td align="center"><img src="docs/screenshots/mobile-profile.png" alt="TeleFast Mobile Hero Contact Profile" width="210" /></td>
    <td align="center"><img src="docs/screenshots/mobile-settings.png" alt="TeleFast Mobile Settings Liquid Glass" width="210" /></td>
  </tr>
</table>

## Workspace Architecture

```text
telefast/
├── crates/
│   ├── telefast-core/        # UI-agnostic Rust MTProto client, lock-free SQLite WAL archive, media & emoji engine
│   ├── telefast-desktop/     # Native Desktop GUI (eframe/egui, fastframe, LRU GPU texture cache)
│   └── telefast-mobile-ffi/  # Panic-safe C ABI cdylib/staticlib bridge for Android & iOS
├── mobile/                   # Flutter iOS 26 Liquid Glass mobile client (Android APK & iOS IPA)
└── scripts/                  # Cross-compilation scripts for Android NDK & iOS (xcframework / staticlib)
```

## Features

### Performance & Engine (`telefast-core`)
- **Reactive wakeups (0% CPU idle):** `EventSender` notifies the UI only when a Tokio/MTProto event arrives — zero polling loops.
- **Lock-free concurrent SQLite WAL (`libsql`):** Dedicated reader connection allows instant `WarmBoot` and `<1 ms` chat switches even while background sync writes batches of dialogs or messages.
- **Zero-contention cold message loading:** `messages.getHistory` runs immediately before pinned-message or read-receipt RPCs, emits messages to the UI prior to background SQLite persistence, and uses tuned media/avatar semaphores + eager top-8 chat prefetching so opening any chat feels instantaneous.
- **Virtualized zero-clone chat list & bounded LRU GPU cache:** Handles 600+ dialogs smoothly with flat RAM/VRAM usage.

### TeleFast Mobile — iOS 26 Liquid Glass &amp; Power Tweaks
- **Authentic iOS 26 Liquid Glass UI:** Floating sculpted glass capsules (`BackdropFilter` Gaussian refraction + specular rim borders + floating ambient shadows), morphing 4-tab Liquid Glass bottom bar (`Contacts`, `Calls`, `Chats`, `Settings`), floating header pills, unified floating Liquid Glass composer, full-bleed hero contact profiles, and blurred iOS context menus.
- **Native Telegram Media &amp; Calling:** Camera photo/video capture, gallery picker, native Voice Note recording &amp; waveform playback, circular Video Notes (`round_message`), native video player lightbox, file sharing &amp; opening, and MTProto voice/video call signaling with full-screen Liquid Glass call UI.
- **TeleFast Tweaks:** Hide Phone Number, Show Peer &amp; Message IDs, Ignore Muted Count in Badges, Ask Before Calling, Confirm Voice/Video Notes, Hide Keyboard on Scroll, Swipe-to-Reply, Confirm Before Sending Sticker, Sticker Size slider, Hide Time on Stickers, customizable Double-Tap Action, Inline Message Translation, Forward Without Quote, Save to Saved Messages, Repeat (+1), Message Details Inspector, Hide "All Chats" tab, Disable Number Rounding, and JSON config export.
- **Full MTProto parity:** QR + phone/code/2FA login, real Telegram folders, Forum Topics, Contacts, Recent Calls, Active Devices session termination, multi-select forward/delete, per-chat drafts, inline video &amp; image-document previews with Lightbox, and Emoji/Sticker picker.

### Authentication &amp; Navigation
- **Full MTProto login:** QR code authentication (including DC migration `303` and 2FA password) plus phone number + verification code + 2FA password with hints.
- **Full-height Telegram Desktop drawer (Desktop):** Slide-over menu with profile banner, expandable account card (`Sign Out`), **My Profile**, **New Group** (`messages.createChat`), **New Channel** (`channels.createChannel`), **Contacts** (`contacts.getContacts`), **Recent Calls** (`InputMessagesFilterPhoneCalls`), **Saved Messages**, **Archived Chats**, **Settings**, inline **Night Mode** switch, and version footer.
- **Real Telegram folders &amp; Forum Topics:** Syncs `GetDialogFilters` with unread badges, color emojis, Archive view, and nested Forum Topics/Threads (`GetForumTopics` / `GetReplies`).
- **On-demand avatars:** Automatically fetches visible profile photos across all folders, search results, modals, and conversation headers.

### Messaging, Media &amp; Previews
- **Self-healing live update stream:** Handles `NewMessage`, `MessageEdited`, `MessageDeleted`, and cross-device `ReadHistoryInbox` / `ReadChannelInbox` updates with automatic reconnection and a 1024-item MTProto buffer.
- **Complete message actions:** Replies, double-click/swipe to reply, edit own messages, delete (with optional confirmation), native forwarding modal with destination search, pin/unpin with top banner, quick reactions, typing status (`messages.setTyping`), and infinite scroll-up pagination.
- **Video &amp; image-document previews (Desktop &amp; Mobile):** Instant video thumbnail previews (`video_cover` / `Document::thumbs` in `64 KiB` chunks + explicit `dc_id`) with circular Play button, duration/size badges, uncompressed image-document previews, and Lightbox viewer preserving true aspect ratio.
- **Service message pills:** Centered Telegram-style pills for group joins/leaves/adds/removals, Telegram sign-ups, pins, calls, topic updates, and auto-delete timers.

### Hot-Swappable Emoji Sets &amp; Stickers
- **Live emoji set switching (Desktop, no restart):** Switch instantly across **System Default**, **Mac (Apple)**, **Android (Noto)**, **Twemoji**, **JoyPixels**, and **Facebook** with 2×2 real previews and download progress bars.
- **Smart emoji ergonomics:** Borderless jumbo emojis (1–3 emojis), classic ASCII auto-replacement on Space (`:)`, `:D`, `<3`, `;)`, `xD`, ...), `:keyword` autocomplete suggestions above the composer (`Tab` to accept), and configurable default quick reaction.
- **Sticker picker &amp; packs:** Favorites, Recent, and installed sticker packs with unified `cache_sticker_to_png` decoding (`image` + optional `ffmpeg` fallback for extended WebP and `video/webm` stickers).

## Cross-Platform Compatibility

| Area | Linux (X11 / Wayland / Hyprland) | macOS (Intel / Apple Silicon) | Windows (10 / 11) | Android &amp; iOS (Mobile) |
| :--- | :--- | :--- | :--- | :--- |
| **Config &amp; Data** | `$XDG_CONFIG_HOME/telefast`<br>`$XDG_DATA_HOME/telefast` | `~/Library/Application Support/telefast` | `%APPDATA%\telefast` | App Support (`path_provider`) |
| **Cache** | `$XDG_CACHE_HOME/telefast` | `~/Library/Caches/telefast` | `%LOCALAPPDATA%\telefast\cache` | App Cache (`path_provider`) |
| **File Picker** | XDG Desktop Portal / Wayland (`rfd`) | Native `NSOpenPanel` / `NSSavePanel` | Native `IFileOpenDialog` / `IFileSaveDialog` | Native `file_picker` / `image_picker` |
| **Open Links / Files** | `open::that_detached` | `open::that_detached` | `open::that_detached` | `open_filex` / `url_launcher` |
| **Theme** | Live Omarchy sync / OS dark-light | Native macOS dark/light | Native Windows dark/light | iOS OLED Night / Night Blue / iOS Day + Liquid Glass |

## Installation

### Option 1: Prebuilt Binaries (Recommended)
Download the package for your platform from the [Releases](https://github.com/JeffCortez23/telefast/releases/latest) page:
- **Linux:** `telefast-v*-linux-x86_64.tar.gz`
- **macOS (Apple Silicon):** `telefast-v*-macos-arm64.tar.gz`
- **macOS (Intel):** `telefast-v*-macos-x86_64.tar.gz`
- **Windows:** `telefast-v*-windows-x86_64.zip`
- **Android (ARM64):** `telefast-v*-android-arm64.apk`
- **iOS (ARM64, unsigned for AltStore / SideStore / Sideloadly / TrollStore):** `telefast-v*-ios-arm64-unsigned.ipa`
- **Checksums:** `SHA256SUMS.txt`

> Release binaries embed API credentials at build time via GitHub Actions Secrets so they launch directly without manual `.env` setup.

### Option 2: Build from Source

1. Obtain your Telegram API credentials from <https://my.telegram.org/apps> and create `.env`:
   ```bash
   cp .env.example .env
   ```
   ```env
   API_ID=12345678
   API_HASH=0123456789abcdef0123456789abcdef
   ```

#### Desktop (Linux / macOS / Windows)
```bash
# Debian/Ubuntu GUI dependencies:
sudo apt-get install -y pkg-config libxkbcommon-dev libwayland-dev libxcb-shape0-dev libxcb-xfixes0-dev libgtk-3-dev

cargo run --release -p telefast-desktop
```
> Preview Desktop UI screens without logging in using `--demo-screen login`, `--demo-screen chat`, or `--demo-screen settings`.

#### Mobile — Android APK
```bash
# Requires Flutter SDK, Android NDK (28.2.13676358), cargo-ndk, and aarch64-linux-android target
set -a && source .env && set +a
./scripts/build-android-rust.sh arm64-v8a
cd mobile && flutter build apk --release --target-platform android-arm64
```

#### Mobile — iOS IPA (macOS with Xcode)
```bash
set -a && source .env && set +a
./scripts/build-ios-rust.sh device
cd mobile && flutter build ios --release --no-codesign
```

## Keyboard &amp; Mouse Shortcuts (Desktop)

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

## Verification &amp; Development

```bash
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace --locked
cd mobile && flutter analyze && flutter test
```

## Changelog

See [CHANGELOG.md](CHANGELOG.md) for the full release history.

## Security &amp; Privacy
- `.env`, `*.session`, and `*.db` files are strictly gitignored and never committed.
- All session data and message archives live solely on your local machine in standard OS application directories.

## License

MIT
