import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../../domain/models/telefast_models.dart';
import '../../../core/liquid_glass.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/avatar_view.dart';
import '../../calls/views/call_screen.dart';
import 'media_viewer_screen.dart';

/// Authentic Telegram iOS 26 Full-Bleed Hero Contact / Chat Profile Screen:
/// edge-to-edge hero avatar banner, floating Liquid Glass `<` & `Edit` pills,
/// 5 circular frosted-glass action orbs (`call`, `video`, `mute`, `search`, `more`),
/// rounded info card (`mobile`, `username`, `ID`), and tabbed Shared Media strip.
class ChatInfoScreen extends StatefulWidget {
  const ChatInfoScreen({
    super.key,
    required this.repository,
    required this.chatId,
    this.onStartSearch,
  });

  final TeleFastRepository repository;
  final int chatId;
  final VoidCallback? onStartSearch;

  @override
  State<ChatInfoScreen> createState() => _ChatInfoScreenState();
}

class _ChatInfoScreenState extends State<ChatInfoScreen> {
  int _selectedMediaTab = 0;

  static const _mediaTabs = ['Media', 'Files', 'Voice', 'Links', 'Stickers'];

  @override
  void initState() {
    super.initState();
    widget.repository.loadPeerLinks(widget.chatId);
    widget.repository.loadPeerFullInfo(widget.chatId);
  }

  Future<void> _openUrl(String raw) async {
    final normalized = raw.startsWith('http://') || raw.startsWith('https://')
        ? raw
        : 'https://$raw';
    final uri = Uri.tryParse(normalized);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _confirmAndCall(
    BuildContext context, {
    required String peerTitle,
    required bool video,
    String? avatarPath,
  }) async {
    if (widget.repository.tweaks.askBeforeCall) {
      final ok = await showCupertinoDialog<bool>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: Text(video ? 'Start Video Call?' : 'Start Voice Call?'),
          content: Text('Call $peerTitle via Telegram?'),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Call'),
            ),
          ],
        ),
      );
      if (ok != true || !context.mounted) return;
    }
    if (!context.mounted) return;
    await CallScreen.launch(
      context,
      repository: widget.repository,
      peerId: widget.chatId,
      peerTitle: peerTitle,
      video: video,
      avatarPath: avatarPath,
    );
  }

  void _showMoreActions(DialogSummary? d) {
    if (d == null) return;
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(d.title),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              widget.repository.togglePinDialog(d.peerId, !d.pinned);
            },
            child: Text(d.pinned ? 'Unpin Chat' : 'Pin Chat'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              widget.repository.toggleArchiveDialog(d.peerId, !d.archived);
            },
            child: Text(d.archived ? 'Unarchive Chat' : 'Archive Chat'),
          ),
          if (d.username != null && d.username!.isNotEmpty)
            CupertinoActionSheetAction(
              onPressed: () {
                Navigator.pop(ctx);
                Clipboard.setData(
                  ClipboardData(text: 'https://t.me/${d.username}'),
                );
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Profile link copied')),
                );
              },
              child: const Text('Copy Link'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) {
        final theme = Theme.of(context);
        final colors = theme.extension<TeleFastColors>()!;
        final glass = widget.repository.tweaks.transparentBars;
        final d = widget.repository.dialogById(widget.chatId);
        final links = widget.repository.sharedLinksFor(widget.chatId);
        final messages = widget.repository.messagesFor(widget.chatId);
        final showIds = widget.repository.tweaks.showIds;
        final topInset = MediaQuery.of(context).padding.top;

        final hasAvatar = d?.hasExistingAvatar ?? false;
        final baseColor = avatarColorForPeer(widget.chatId);

        final mediaItems = messages
            .where((m) =>
                m.media.isPhoto || m.media.isVideo || m.media.isImageDocument)
            .toList()
            .reversed
            .toList();
        final fileItems = messages
            .where(
              (m) =>
                  m.media.kind == 'Document' && !m.media.isImageDocument,
            )
            .toList()
            .reversed
            .toList();
        final voiceItems = messages
            .where(
              (m) =>
                  m.media.kind == 'Voice' || m.media.kind == 'Audio',
            )
            .toList()
            .reversed
            .toList();
        final stickerItems = messages
            .where((m) => m.media.isSticker)
            .toList()
            .reversed
            .toList();

        final subtitle = d?.online == true
            ? 'online'
            : d?.membersCount != null
                ? '${d!.membersCount} members'
                : 'last seen recently';

        return Scaffold(
          backgroundColor: colors.iosGroupedBg,
          body: CustomScrollView(
            slivers: [
              // Edge-to-edge Full-Bleed Hero Header with 5 Frosted Glass Action Orbs
              SliverToBoxAdapter(
                child: SizedBox(
                  height: topInset + 336,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (hasAvatar)
                        Image.file(
                          File(d!.avatarPath!),
                          fit: BoxFit.cover,
                        )
                      else
                        Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color.lerp(baseColor, Colors.white, 0.22)!,
                                baseColor,
                                Color.lerp(baseColor, Colors.black, 0.35)!,
                              ],
                            ),
                          ),
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 42),
                              child: Text(
                                avatarInitials(d?.title ?? 'Chat'),
                                style: TextStyle(
                                  fontSize: 88,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white.withValues(alpha: 0.92),
                                  letterSpacing: -2,
                                ),
                              ),
                            ),
                          ),
                        ),

                      // Soft bottom gradient scrim for legible white title & action orbs
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0x40000000),
                              Colors.transparent,
                              Color(0x22000000),
                              Color(0xC8000000),
                            ],
                            stops: [0.0, 0.26, 0.56, 1.0],
                          ),
                        ),
                      ),

                      // Floating Liquid Glass Top Nav (`<` & `Edit`)
                      Positioned(
                        top: topInset + 8,
                        left: 14,
                        right: 14,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            LiquidGlassButton(
                              enabled: glass,
                              height: 38,
                              minWidth: 38,
                              padding: EdgeInsets.zero,
                              tintColor: Colors.black.withValues(alpha: 0.28),
                              onTap: () => Navigator.of(context).pop(),
                              child: const Icon(
                                CupertinoIcons.back,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                            LiquidGlassButton(
                              enabled: glass,
                              height: 38,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              tintColor: Colors.black.withValues(alpha: 0.28),
                              onTap: () => _showMoreActions(d),
                              child: const Text(
                                'Edit',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Name + Subtitle + 5 Frosted Glass Action Orbs
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: 14,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    d?.title ?? 'Chat',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 23,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                ),
                                if (d?.isVerified == true) ...[
                                  const SizedBox(width: 6),
                                  const Icon(
                                    CupertinoIcons.checkmark_seal_fill,
                                    color: Color(0xFF38BDF8),
                                    size: 19,
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.85),
                                fontSize: 13.5,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                _HeroGlassActionOrb(
                                  icon: CupertinoIcons.phone_fill,
                                  label: 'call',
                                  glassEnabled: glass,
                                  onTap: () => _confirmAndCall(
                                    context,
                                    peerTitle: d?.title ?? 'Chat',
                                    video: false,
                                    avatarPath: d?.avatarPath,
                                  ),
                                ),
                                _HeroGlassActionOrb(
                                  icon: CupertinoIcons.videocam_fill,
                                  label: 'video',
                                  glassEnabled: glass,
                                  onTap: () => _confirmAndCall(
                                    context,
                                    peerTitle: d?.title ?? 'Chat',
                                    video: true,
                                    avatarPath: d?.avatarPath,
                                  ),
                                ),
                                _HeroGlassActionOrb(
                                  icon: d?.muted == true
                                      ? CupertinoIcons.bell_slash_fill
                                      : CupertinoIcons.bell_fill,
                                  label: d?.muted == true ? 'unmute' : 'mute',
                                  glassEnabled: glass,
                                  onTap: () {
                                    if (d != null) {
                                      widget.repository
                                          .toggleMuteDialog(d.peerId, !d.muted);
                                    }
                                  },
                                ),
                                _HeroGlassActionOrb(
                                  icon: CupertinoIcons.search,
                                  label: 'search',
                                  glassEnabled: glass,
                                  onTap: widget.onStartSearch ??
                                      () => Navigator.of(context).pop(),
                                ),
                                _HeroGlassActionOrb(
                                  icon: CupertinoIcons.ellipsis,
                                  label: 'more',
                                  glassEnabled: glass,
                                  onTap: () => _showMoreActions(d),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Rounded Metadata Card (`bio`, `username`, `members`, `ID`)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Builder(
                    builder: (_) {
                      final full = widget.repository.peerFullInfoFor(widget.chatId);
                      final bio = full?.bio?.trim();
                      final members = full?.membersCount ?? d?.membersCount;
                      final online = full?.onlineCount;
                      return Container(
                        decoration: BoxDecoration(
                          color: colors.iosCardBg,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Column(
                          children: [
                            if (bio != null && bio.isNotEmpty) ...[
                              _InfoMetaRow(
                                label: 'bio',
                                value: bio,
                                valueColor: theme.colorScheme.onSurface,
                                onTap: () {
                                  Clipboard.setData(ClipboardData(text: bio));
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('Bio copied')),
                                  );
                                },
                              ),
                              Divider(
                                height: 0.5,
                                indent: 16,
                                color: colors.subtleBorder.withValues(alpha: 0.6),
                              ),
                            ],
                            if (d?.username != null && d!.username!.isNotEmpty)
                              _InfoMetaRow(
                                label: 'username',
                                value: '@${d.username}',
                                valueColor: theme.colorScheme.primary,
                                onTap: () {
                                  Clipboard.setData(
                                    ClipboardData(text: '@${d.username}'),
                                  );
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Username copied'),
                                    ),
                                  );
                                },
                              ),
                            if (d?.username != null &&
                                d!.username!.isNotEmpty &&
                                (showIds || members != null))
                              Divider(
                                height: 0.5,
                                indent: 16,
                                color: colors.subtleBorder.withValues(alpha: 0.6),
                              ),
                            if (members != null)
                              _InfoMetaRow(
                                label: d?.peerKind == PeerKind.channel
                                    ? 'subscribers'
                                    : 'members',
                                value: online != null && online > 0
                                    ? '$members ($online online)'
                                    : '$members',
                                valueColor: theme.colorScheme.onSurface,
                              ),
                            if (full?.commonChatsCount != null &&
                                full!.commonChatsCount! > 0) ...[
                              Divider(
                                height: 0.5,
                                indent: 16,
                                color: colors.subtleBorder.withValues(alpha: 0.6),
                              ),
                              _InfoMetaRow(
                                label: 'groups in common',
                                value: '${full.commonChatsCount}',
                                valueColor: theme.colorScheme.onSurface,
                              ),
                            ],
                            if (members != null && showIds)
                              Divider(
                                height: 0.5,
                                indent: 16,
                                color: colors.subtleBorder.withValues(alpha: 0.6),
                              ),
                            if (showIds ||
                                (d?.username == null && members == null))
                              _InfoMetaRow(
                                label: 'peer ID',
                                value: '${widget.chatId}',
                                valueColor: theme.colorScheme.primary,
                                onTap: () {
                                  Clipboard.setData(
                                    ClipboardData(text: '${widget.chatId}'),
                                  );
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Peer ID copied'),
                                    ),
                                  );
                                },
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),

              // Shared Media Horizontal Tab Strip (`Media | Files | Voice | Links | Stickers`)
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    SizedBox(
                      height: 40,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: _mediaTabs.length,
                        itemBuilder: (_, i) {
                          final active = _selectedMediaTab == i;
                          return GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => setState(() => _selectedMediaTab = i),
                            child: Padding(
                              padding: const EdgeInsets.only(right: 22),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Text(
                                    _mediaTabs[i],
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: active
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: active
                                          ? theme.colorScheme.primary
                                          : colors.secondaryText,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  AnimatedContainer(
                                    duration: const Duration(milliseconds: 180),
                                    height: 2.5,
                                    width: active ? 42 : 0,
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.primary,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    Divider(
                      height: 0.5,
                      color: colors.subtleBorder.withValues(alpha: 0.5),
                    ),
                  ],
                ),
              ),

              // Tab Content
              if (_selectedMediaTab == 0)
                mediaItems.isEmpty
                    ? SliverToBoxAdapter(
                        child: _EmptyMediaHint(
                          icon: CupertinoIcons.photo_on_rectangle,
                          text: 'No cached media in this chat yet',
                          colors: colors,
                        ),
                      )
                    : SliverPadding(
                        padding: const EdgeInsets.all(2),
                        sliver: SliverGrid(
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisSpacing: 2,
                            crossAxisSpacing: 2,
                          ),
                          delegate: SliverChildBuilderDelegate(
                            (_, index) {
                              final msg = mediaItems[index];
                              final preview =
                                  msg.media.localPath ?? msg.media.thumbPath;
                              final exists = FileExistenceCache.exists(preview);
                              return GestureDetector(
                                onTap: () => InAppMediaViewer.open(
                                  context,
                                  repository: widget.repository,
                                  chatId: widget.chatId,
                                  initialMessageId: msg.id,
                                  fallbackItems: mediaItems,
                                ),
                                child: Container(
                                  color: colors.iosCardBg,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      if (exists)
                                        Image.file(
                                          File(preview!),
                                          fit: BoxFit.cover,
                                          cacheWidth: 320,
                                        )
                                    else
                                      Center(
                                        child: Icon(
                                          msg.media.isVideo
                                              ? CupertinoIcons.play_circle
                                              : CupertinoIcons.photo,
                                          color: colors.secondaryText,
                                          size: 28,
                                        ),
                                      ),
                                    if (msg.media.isVideo)
                                      Positioned(
                                        right: 6,
                                        bottom: 6,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 5,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.black
                                                .withValues(alpha: 0.65),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                CupertinoIcons.play_fill,
                                                color: Colors.white,
                                                size: 10,
                                              ),
                                              if (msg.media.durationSecs !=
                                                  null) ...[
                                                const SizedBox(width: 3),
                                                Text(
                                                  '${msg.media.durationSecs! ~/ 60}:${(msg.media.durationSecs! % 60).toString().padLeft(2, '0')}',
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              );
                            },
                            childCount: mediaItems.length,
                          ),
                        ),
                      )
              else if (_selectedMediaTab == 1)
                SliverToBoxAdapter(
                  child: fileItems.isEmpty
                      ? _EmptyMediaHint(
                          icon: CupertinoIcons.doc,
                          text: 'No shared files cached yet',
                          colors: colors,
                        )
                      : _SimpleMessageListCard(
                          items: fileItems,
                          icon: CupertinoIcons.doc_fill,
                          colors: colors,
                        ),
                )
              else if (_selectedMediaTab == 2)
                SliverToBoxAdapter(
                  child: voiceItems.isEmpty
                      ? _EmptyMediaHint(
                          icon: CupertinoIcons.mic,
                          text: 'No voice messages cached yet',
                          colors: colors,
                        )
                      : _SimpleMessageListCard(
                          items: voiceItems,
                          icon: CupertinoIcons.waveform,
                          colors: colors,
                        ),
                )
              else if (_selectedMediaTab == 3)
                SliverToBoxAdapter(
                  child: links.isEmpty
                      ? _EmptyMediaHint(
                          icon: CupertinoIcons.link,
                          text: 'No shared links in this chat yet',
                          colors: colors,
                        )
                      : Padding(
                          padding: const EdgeInsets.all(16),
                          child: Container(
                            decoration: BoxDecoration(
                              color: colors.iosCardBg,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Column(
                              children: [
                                for (var i = 0; i < links.length; i++) ...[
                                  ListTile(
                                    leading: Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        color: theme.colorScheme.primary
                                            .withValues(alpha: 0.16),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        CupertinoIcons.link,
                                        size: 17,
                                        color: theme.colorScheme.primary,
                                      ),
                                    ),
                                    title: Text(
                                      links[i].url,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: theme.colorScheme.primary,
                                        fontSize: 14,
                                      ),
                                    ),
                                    subtitle: links[i].snippet.isNotEmpty
                                        ? Text(
                                            links[i].snippet,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: colors.secondaryText,
                                              fontSize: 12,
                                            ),
                                          )
                                        : null,
                                    onTap: () => _openUrl(links[i].url),
                                  ),
                                  if (i + 1 < links.length)
                                    Divider(
                                      height: 0.5,
                                      indent: 62,
                                      color: colors.subtleBorder,
                                    ),
                                ],
                              ],
                            ),
                          ),
                        ),
                )
              else
                SliverToBoxAdapter(
                  child: stickerItems.isEmpty
                      ? _EmptyMediaHint(
                          icon: CupertinoIcons.sparkles,
                          text: 'No stickers in loaded messages',
                          colors: colors,
                        )
                      : Padding(
                          padding: const EdgeInsets.all(14),
                          child: Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              for (final s in stickerItems.take(24))
                                if (s.media.localPath != null &&
                                    File(s.media.localPath!).existsSync())
                                  Image.file(
                                    File(s.media.localPath!),
                                    width: 74,
                                    height: 74,
                                    fit: BoxFit.contain,
                                  )
                                else
                                  Text(
                                    s.media.emoji ?? '✨',
                                    style: const TextStyle(fontSize: 42),
                                  ),
                            ],
                          ),
                        ),
                ),

              const SliverToBoxAdapter(child: SizedBox(height: 36)),
            ],
          ),
        );
      },
    );
  }
}

class _HeroGlassActionOrb extends StatelessWidget {
  const _HeroGlassActionOrb({
    required this.icon,
    required this.label,
    required this.glassEnabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool glassEnabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LiquidGlassSurface(
            enabled: glassEnabled,
            borderRadius: BorderRadius.circular(25),
            blurSigma: 22,
            elevated: false,
            tintColor: Colors.black.withValues(alpha: 0.30),
            child: SizedBox(
              width: 50,
              height: 50,
              child: Icon(icon, color: Colors.white, size: 22),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoMetaRow extends StatelessWidget {
  const _InfoMetaRow({
    required this.label,
    required this.value,
    required this.valueColor,
    this.onTap,
  });

  final String label;
  final String value;
  final Color valueColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<TeleFastColors>()!;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colors.secondaryText,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 15.5,
                      color: valueColor,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyMediaHint extends StatelessWidget {
  const _EmptyMediaHint({
    required this.icon,
    required this.text,
    required this.colors,
  });

  final IconData icon;
  final String text;
  final TeleFastColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          Icon(icon, size: 36, color: colors.secondaryText),
          const SizedBox(height: 10),
          Text(
            text,
            style: TextStyle(color: colors.secondaryText, fontSize: 14),
          ),
        ],
      ),
    );
  }
}

class _SimpleMessageListCard extends StatelessWidget {
  const _SimpleMessageListCard({
    required this.items,
    required this.icon,
    required this.colors,
  });

  final List<ChatMessage> items;
  final IconData icon;
  final TeleFastColors colors;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Container(
        decoration: BoxDecoration(
          color: colors.iosCardBg,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              ListTile(
                leading: CircleAvatar(
                  radius: 18,
                  backgroundColor: primary.withValues(alpha: 0.16),
                  child: Icon(icon, size: 17, color: primary),
                ),
                title: Text(
                  items[i].media.fileName ?? items[i].media.kind,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14.5),
                ),
                subtitle: items[i].text.isNotEmpty
                    ? Text(
                        items[i].text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.secondaryText,
                        ),
                      )
                    : null,
              ),
              if (i + 1 < items.length)
                Divider(height: 0.5, indent: 62, color: colors.subtleBorder),
            ],
          ],
        ),
      ),
    );
  }
}
