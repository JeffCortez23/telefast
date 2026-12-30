# Changelog

All notable changes to **TeleFast** are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- **iOS 26 Liquid Glass Mobile UI:** Redesigned TeleFast Mobile with floating sculpted glass capsules (`BackdropFilter` Gaussian blur, luminous sheen gradients, and specular rim borders), morphing floating 4-tab Liquid Glass bottom bar, floating top navigation pills (`< [unread]`, title capsule, avatar ring, `Edit`/`Chats`/compose, `Search` capsule, folder pills), floating Liquid Glass message composer, Liquid Glass date pills, and Liquid Glass Settings headers &amp; subpages.
- **Mobile Documentation Screenshots:** Added retina iOS 26 Liquid Glass screenshots (`mobile-chats.png`, `mobile-chat.png`, `mobile-settings.png`) and full Mobile documentation to `README.md`.

### Performance &amp; Fixed
- **Lock-free SQLite WAL concurrent reads:** Added a dedicated read connection in `Archive` so opening chats and `WarmBoot` never stall behind background `upsert_dialogs`/`upsert_messages` writes.
- **Eliminated Mobile message-loading lag:** Reordered `select_chat` to prioritize `messages.getHistory` ahead of pinned-message and delayed `MarkAsRead` RPCs, emitted messages immediately before spawning background SQLite persistence, lowered startup avatar bursts (`120 -> 24`), tuned media/avatar semaphores, started top-8 chat prefetching after the first 20 dialogs, and increased the mobile FFI Tokio runtime to 4 worker threads.
- **Fixed Flutter unmount assertion:** Removed synchronous `notifyListeners()` from `TeleFastRepository.clearActiveChat()` called during `ConversationScreen.dispose()`.

## [0.3.0] - 2026-12-29

### Added
- **Cargo Workspace Architecture:** Split into UI-agnostic `telefast-core`, `telefast-desktop`, and C ABI `telefast-mobile-ffi` so desktop and mobile share the exact same Rust MTProto + SQLite WAL core.
- **TeleFast Mobile (Android & iOS):** Flutter client featuring iOS 26 Liquid Glass UI (floating translucent 4-tab bar, OLED Night / Night Blue / iOS Day themes, curved bubbles, blurred context menus, swipe-to-reply, per-chat drafts, Forum Topics, Emoji/Sticker picker, Contacts, Calls, Active Devices) and built-in **TeleFast Tweaks** power settings.
- **Video & Image Document Previews (Desktop & Mobile):** Instant video thumbnail previews (`video_cover` / `Document::thumbs` in `64 KiB` chunks) with circular Play button, duration/size badges, image-document previews with Lightbox, and on-demand history preview loading.
- **Automated Mobile Releases:** GitHub Actions now builds and publishes `android-arm64.apk` and `ios-arm64-unsigned.ipa` alongside Linux, macOS (ARM64 & x86_64), Windows, and `SHA256SUMS.txt`.

## [0.2.1] - 2026-12-29

### Fixed
- **ZapFast-style bubble shrink-wrapping:** Every message bubble (incoming, outgoing, photos, replies, and short messages) now measures and hugs its exact content width instead of stretching to `560 px`.
- **Compact photo framing:** Photo bubbles now use tight `5 px` padding with captions fitted neatly to the image width.
- **Inline timestamps:** Short single-line messages render time + read checkmarks inline beside the text instead of adding an extra empty line underneath.

## [0.2.0] - 2026-12-29

### Added
- **Cross-platform foundation:** Rust Edition 2024 native client supporting Linux (X11/Wayland/Hyprland), macOS (Apple Silicon & Intel), and Windows (10/11) via `directories`, `rfd`, `open::that_detached`, cross-platform `file_uri()`, and `CREATE_NO_WINDOW` / `windows_subsystem`.
- **MTProto authentication:** QR login (`auth.exportLoginToken`) with DC migration (`303` `MigrateTo` + `ImportLoginToken`) and 2FA password handling, plus phone number + code + 2FA login.
- **Instant WarmBoot & performance:** SQLite WAL (`libsql`) local archive with schema migration v2, reactive `EventSender` (`Arc<OnceLock<egui::Context>>`) for 0% idle CPU, virtualized `show_rows` chat list, and LRU GPU texture cache (128 URI cap).
- **Dialogs, folders, and forums:** Progressive uncapped sync of all dialogs, real Telegram folders (`GetDialogFilters`) with color emojis and unread badges, Archive view, Forum Topics/Threads (`GetForumTopics` / `GetReplies`), and on-demand viewport-driven avatar downloading (`64 KiB` chunks + explicit `dc_id`).
- **Complete messaging:** Replies, double-click to reply, edit, delete (with optional confirmation), native forwarding modal, pin/unpin banner, quick reactions, typing indicator (`messages.setTyping`), infinite scroll-up pagination, floating scroll-to-bottom button with unread badge, and lightbox viewer preserving exact aspect ratios.
- **Service message pills:** Full `MessageAction` formatting (group join/leave/add/remove, Telegram sign-up, photo/title edits, pins, calls, topics, auto-delete) rendered as centered pills.
- **Telegram Desktop navigation drawer:** Full-height slide-over drawer with profile banner, expandable account card, My Profile, New Group (`messages.createChat`), New Channel (`channels.createChannel`), Contacts (`contacts.getContacts`), Recent Calls (`InputMessagesFilterPhoneCalls`), Saved Messages, Archived Chats, Settings, Night Mode inline switch, and version footer.
- **Live hot-swappable emoji sets:** Switch without restarting between System Default, Mac (Apple), Android (Noto), Twemoji, JoyPixels, and Facebook with 2×2 previews, jumbo emojis, ASCII auto-replace on Space, `:keyword` autocomplete (`Tab`), and quick reaction picker.
- **8-tab Settings suite:** Chat Settings (theme modes, Omarchy live sync, ZapFast presets, accent colors, fonts, 12h/24h clock, message corners, zoom, layout), Stickers & Emoji, Messaging, Privacy & Devices (`account.getAuthorizations` + terminate session), Chat Folders, Data & Storage breakdown, Shortcuts, and Account diagnostics.
- **CI & Automated Releases:** GitHub Actions workflows for Clippy/Tests (`ci.yml`) and cross-platform Release packaging (`release.yml`) for `linux-x86_64`, `macos-arm64`, `macos-x86_64`, `windows-x86_64`, and `SHA256SUMS.txt`.

### Fixed
- Migrated legacy SQLite archives lacking `date`/`topic_id` columns cleanly via `PRAGMA user_version = 2`.
- Fixed avatar downloads failing with `LIMIT_INVALID` by using `chunk_size(64 * 1024)` and explicit `dc_id`.
- Fixed missing avatars in filtered folders (such as personal chats ranked beyond top 120) via on-demand `FetchAvatar`.
- Fixed live updates stalling behind stale channel difference queues by switching to `catch_up: false`, increasing `updates_channel_capacity` to `1024`, and adding a self-healing reconnect loop.
- Fixed photo click handling, `Esc` cascade to exit active chats, theme quick-toggle application, and infinite scroll-up pagination.
- Fixed GitHub Actions macOS release runner by replacing deprecated `macos-14` with `macos-latest`.
