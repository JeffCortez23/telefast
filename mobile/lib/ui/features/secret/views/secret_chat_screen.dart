import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../../domain/models/telefast_models.dart';
import '../../../core/liquid_glass.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/avatar_view.dart';

/// List of all E2EE Secret Chats with "+ New Secret Chat" picker.
class SecretChatsListScreen extends StatefulWidget {
  const SecretChatsListScreen({super.key, required this.repository});

  final TeleFastRepository repository;

  @override
  State<SecretChatsListScreen> createState() => _SecretChatsListScreenState();
}

class _SecretChatsListScreenState extends State<SecretChatsListScreen> {
  @override
  void initState() {
    super.initState();
    widget.repository.loadSecretChats();
  }

  Future<void> _pickPeerForSecretChat() async {
    final users = widget.repository.dialogs
        .where(
          (d) =>
              d.peerKind == PeerKind.user &&
              !d.isBot &&
              d.peerId != widget.repository.account?.id,
        )
        .toList();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final picked = await showModalBottomSheet<DialogSummary>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        height: MediaQuery.of(ctx).size.height * 0.7,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                'Start E2EE Secret Chat',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: users.length,
                itemBuilder: (_, i) {
                  final u = users[i];
                  return ListTile(
                    leading: AvatarView(
                      peerId: u.peerId,
                      title: u.title,
                      avatarPath: u.avatarPath,
                      radius: 20,
                    ),
                    title: Text(u.title),
                    subtitle: u.username != null ? Text('@${u.username}') : null,
                    trailing: const Icon(
                      CupertinoIcons.lock_fill,
                      size: 16,
                      color: Color(0xFF34C759),
                    ),
                    onTap: () => Navigator.of(ctx).pop(u),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) {
      HapticFeedback.mediumImpact();
      widget.repository.startSecretChat(picked.peerId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<TeleFastColors>()!;
    return Scaffold(
      backgroundColor: colors.iosGroupedBg,
      appBar: AppBar(
        backgroundColor: colors.iosGroupedBg,
        surfaceTintColor: Colors.transparent,
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              CupertinoIcons.lock_shield_fill,
              size: 19,
              color: Color(0xFF34C759),
            ),
            SizedBox(width: 8),
            Text(
              'Secret Chats',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'New Secret Chat',
            icon: const Icon(CupertinoIcons.add, size: 22),
            onPressed: _pickPeerForSecretChat,
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.repository,
        builder: (context, _) {
          final chats = widget.repository.secretChats;
          if (chats.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      CupertinoIcons.lock_shield_fill,
                      size: 52,
                      color: Color(0xFF34C759),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'End-to-End Encrypted Chats',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '2048-bit Diffie-Hellman + MTProto 2.0 AES-256-IGE encryption. Messages stay strictly on this device.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: colors.secondaryText,
                      ),
                    ),
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF34C759),
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                      ),
                      onPressed: _pickPeerForSecretChat,
                      icon: const Icon(
                        CupertinoIcons.lock_fill,
                        size: 16,
                        color: Colors.white,
                      ),
                      label: const Text(
                        'New Secret Chat',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(14),
            itemCount: chats.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, idx) {
              final sc = chats[idx];
              return Material(
                color: colors.iosCardBg,
                borderRadius: BorderRadius.circular(18),
                child: ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  leading: AvatarView(
                    peerId: sc.peerId,
                    title: sc.peerTitle,
                    avatarPath: sc.avatarPath,
                    radius: 22,
                  ),
                  title: Row(
                    children: [
                      const Icon(
                        CupertinoIcons.lock_fill,
                        size: 14,
                        color: Color(0xFF34C759),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          sc.peerTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF34C759),
                          ),
                        ),
                      ),
                    ],
                  ),
                  subtitle: Text(
                    sc.lastMessageText.isNotEmpty
                        ? sc.lastMessageText
                        : 'Status: ${sc.state}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.secondaryText),
                  ),
                  trailing: sc.isRequested
                      ? FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF34C759),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          onPressed: () =>
                              widget.repository.acceptSecretChat(sc.id),
                          child: const Text(
                            'Accept',
                            style: TextStyle(color: Colors.white, fontSize: 12.5),
                          ),
                        )
                      : Icon(
                          CupertinoIcons.chevron_forward,
                          size: 16,
                          color: colors.secondaryText,
                        ),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => SecretChatScreen(
                          repository: widget.repository,
                          secretChatId: sc.id,
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// Full E2EE Secret Chat conversation view with visual SHA-256 identicon
/// verification and self-destruct timer control.
class SecretChatScreen extends StatefulWidget {
  const SecretChatScreen({
    super.key,
    required this.repository,
    required this.secretChatId,
  });

  final TeleFastRepository repository;
  final int secretChatId;

  @override
  State<SecretChatScreen> createState() => _SecretChatScreenState();
}

class _SecretChatScreenState extends State<SecretChatScreen> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _send() {
    final text = _ctrl.text.trim();
    if (text.isEmpty) return;
    HapticFeedback.lightImpact();
    widget.repository.sendSecretMessage(widget.secretChatId, text);
    _ctrl.clear();
  }

  void _showTtlPicker(int currentTtl) {
    const options = <(int, String)>[
      (0, 'Off'),
      (5, '5 seconds'),
      (30, '30 seconds'),
      (60, '1 minute'),
      (3600, '1 hour'),
      (86400, '1 day'),
      (604800, '1 week'),
    ];
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Self-Destruct Timer'),
        message: const Text(
          'Messages will disappear after being read on both devices.',
        ),
        actions: [
          for (final (secs, label) in options)
            CupertinoActionSheetAction(
              isDefaultAction: secs == currentTtl,
              onPressed: () {
                Navigator.pop(ctx);
                widget.repository.setSecretChatTtl(widget.secretChatId, secs);
              },
              child: Text(label),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
      ),
    );
  }

  void _showEncryptionKeyModal(SecretChatSummary chat) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: isDark ? const Color(0xFF1C1C1E) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    CupertinoIcons.lock_shield_fill,
                    color: Color(0xFF34C759),
                    size: 20,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Encryption Key',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (chat.keyVisualHex.isNotEmpty) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    width: 176,
                    height: 176,
                    child: CustomPaint(
                      painter: _KeyIdenticonPainter(chat.keyVisualHex),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                if (chat.keyEmojis.isNotEmpty)
                  Text(
                    chat.keyEmojis.join('  '),
                    style: const TextStyle(fontSize: 28),
                  ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.06)
                        : Colors.black.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SelectableText(
                    _formatHexBlocks(chat.keyVisualHex),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                      height: 1.4,
                    ),
                  ),
                ),
              ] else
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'Waiting for peer to complete Diffie-Hellman key exchange…',
                    textAlign: TextAlign.center,
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                'If this image & emojis match on ${chat.peerTitle}\'s device, your chat is 100% end-to-end encrypted.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: Theme.of(context)
                      .extension<TeleFastColors>()!
                      .secondaryText,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Done'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatHexBlocks(String hex) {
    final buf = StringBuffer();
    for (var i = 0; i < hex.length; i += 4) {
      if (i > 0) buf.write(i % 16 == 0 ? '\n' : ' ');
      buf.write(hex.substring(i, (i + 4).clamp(0, hex.length)).toUpperCase());
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) {
        final theme = Theme.of(context);
        final colors = theme.extension<TeleFastColors>()!;
        final chat = widget.repository.secretChatById(widget.secretChatId);
        final messages =
            widget.repository.secretMessagesFor(widget.secretChatId);

        if (chat == null) {
          return Scaffold(
            backgroundColor: colors.chatBackground,
            appBar: AppBar(title: const Text('Secret Chat')),
            body: const Center(child: Text('Secret Chat was deleted')),
          );
        }

        return Scaffold(
          backgroundColor: colors.chatBackground,
          appBar: AppBar(
            backgroundColor: colors.iosBarBg,
            surfaceTintColor: Colors.transparent,
            title: GestureDetector(
              onTap: () => _showEncryptionKeyModal(chat),
              child: Row(
                children: [
                  AvatarView(
                    peerId: chat.peerId,
                    title: chat.peerTitle,
                    avatarPath: chat.avatarPath,
                    radius: 17,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              CupertinoIcons.lock_fill,
                              size: 13.5,
                              color: Color(0xFF34C759),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                chat.peerTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF34C759),
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          chat.isActive
                              ? 'E2EE Active${chat.ttlSecs > 0 ? ' · TTL ${chat.ttlSecs}s' : ''} · Tap for Key'
                              : 'State: ${chat.state}',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: colors.secondaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              IconButton(
                tooltip: 'Self-Destruct Timer',
                icon: Icon(
                  CupertinoIcons.timer,
                  size: 20,
                  color: chat.ttlSecs > 0
                      ? const Color(0xFF34C759)
                      : theme.colorScheme.onSurface,
                ),
                onPressed: () => _showTtlPicker(chat.ttlSecs),
              ),
              IconButton(
                tooltip: 'Delete Secret Chat',
                icon: const Icon(
                  CupertinoIcons.trash,
                  size: 19,
                  color: Color(0xFFFF3B30),
                ),
                onPressed: () {
                  widget.repository.discardSecretChat(chat.id);
                  Navigator.of(context).pop();
                },
              ),
            ],
          ),
          body: Column(
            children: [
              if (chat.isRequested)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  color: const Color(0xFF34C759).withValues(alpha: 0.16),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Accept E2EE Secret Chat invitation?',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF34C759),
                        ),
                        onPressed: () =>
                            widget.repository.acceptSecretChat(chat.id),
                        child: const Text(
                          'Accept',
                          style: TextStyle(color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
                  itemCount: messages.length,
                  itemBuilder: (context, idx) {
                    final m = messages[idx];
                    if (m.isService) {
                      return Center(
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: colors.servicePillBg,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            m.text,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      );
                    }
                    final bg = m.outgoing
                        ? colors.bubbleOutgoing
                        : colors.bubbleIncoming;
                    final fg = m.outgoing
                        ? colors.bubbleTextOutgoing
                        : colors.bubbleTextIncoming;
                    return Align(
                      alignment: m.outgoing
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.of(context).size.width * 0.76,
                        ),
                        decoration: BoxDecoration(
                          color: bg,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(
                          m.text,
                          style: TextStyle(fontSize: 15, color: fg),
                        ),
                      ),
                    );
                  },
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
                  child: LiquidGlassSurface(
                    enabled: widget.repository.tweaks.transparentBars,
                    useBackdrop: true,
                    blurSigma: 10,
                    borderRadius: BorderRadius.circular(24),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          CupertinoIcons.lock_fill,
                          size: 16,
                          color: Color(0xFF34C759),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _ctrl,
                            enabled: chat.isActive,
                            decoration: InputDecoration(
                              hintText: chat.isActive
                                  ? 'Encrypted message…'
                                  : 'Waiting for key exchange…',
                              border: InputBorder.none,
                              isDense: true,
                            ),
                            onSubmitted: (_) => _send(),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(
                            CupertinoIcons.arrow_up_circle_fill,
                            color: Color(0xFF34C759),
                            size: 30,
                          ),
                          onPressed: chat.isActive ? _send : null,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Official Telegram-style 12×12 4-color visual key identicon derived from
/// `SHA1(auth_key)[0..16] || SHA256(auth_key)[0..20]`.
class _KeyIdenticonPainter extends CustomPainter {
  const _KeyIdenticonPainter(this.hex);

  final String hex;

  static const _palette = [
    Color(0xFFFFFFFF),
    Color(0xFFD5E6F3),
    Color(0xFF2D5775),
    Color(0xFF2F99C9),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final bytes = <int>[];
    for (var i = 0; i + 1 < hex.length; i += 2) {
      bytes.add(int.tryParse(hex.substring(i, i + 2), radix: 16) ?? 0);
    }
    if (bytes.isEmpty) return;

    const grid = 12;
    final cellW = size.width / grid;
    final cellH = size.height / grid;
    final paint = Paint()..style = PaintingStyle.fill;

    var bitIdx = 0;
    for (var row = 0; row < grid; row++) {
      for (var col = 0; col < grid; col++) {
        final bytePos = (bitIdx ~/ 8) % bytes.length;
        final shift = bitIdx % 8;
        final colorIdx = (bytes[bytePos] >> shift) & 0x03;
        bitIdx += 2;
        paint.color = _palette[colorIdx];
        canvas.drawRect(
          Rect.fromLTWH(col * cellW, row * cellH, cellW + 0.5, cellH + 0.5),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _KeyIdenticonPainter oldDelegate) =>
      oldDelegate.hex != hex;
}
