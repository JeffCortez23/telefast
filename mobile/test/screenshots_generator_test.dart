import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:telefast_mobile/data/repositories/telefast_repository.dart';
import 'package:telefast_mobile/domain/models/telefast_models.dart';
import 'package:telefast_mobile/ui/core/theme.dart';
import 'package:telefast_mobile/ui/features/conversation/views/chat_info_screen.dart';
import 'package:telefast_mobile/ui/features/conversation/views/conversation_screen.dart';
import 'package:telefast_mobile/ui/features/shell/ios_tab_shell.dart';

const _generateScreenshots = bool.fromEnvironment('TELEFAST_GEN_SCREENSHOTS');

Future<void> _loadRealFonts() async {
  Future<void> loadFamily(String family, List<String> paths) async {
    final loader = FontLoader(family);
    var loadedAny = false;
    for (final p in paths) {
      final f = File(p);
      if (await f.exists()) {
        final bytes = await f.readAsBytes();
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
        loadedAny = true;
      }
    }
    if (loadedAny) {
      await loader.load();
    }
  }

  final home = Platform.environment['HOME'] ?? '/home/elyefris';
  final matDir =
      '$home/.local/share/flutter/bin/cache/artifacts/material_fonts';

  await loadFamily('Roboto', [
    '$matDir/Roboto-Regular.ttf',
    '$matDir/Roboto-Medium.ttf',
    '$matDir/Roboto-Bold.ttf',
    '$matDir/Roboto-Light.ttf',
  ]);
  await loadFamily('MaterialIcons', ['$matDir/MaterialIcons-Regular.otf']);

  // Locate CupertinoIcons.ttf in pub cache
  final pubHosted = Directory('$home/.pub-cache/hosted/pub.dev');
  if (await pubHosted.exists()) {
    for (final entity in pubHosted.listSync()) {
      if (entity is Directory &&
          entity.path.split('/').last.startsWith('cupertino_icons-')) {
        final ttf = '${entity.path}/assets/CupertinoIcons.ttf';
        if (await File(ttf).exists()) {
          await loadFamily('packages/cupertino_icons/CupertinoIcons', [ttf]);
          await loadFamily('CupertinoIcons', [ttf]);
          break;
        }
      }
    }
  }

  await loadFamily('NotoColorEmoji', [
    '/usr/share/fonts/noto/NotoColorEmoji.ttf',
  ]);
}

TeleFastRepository _buildDemoRepository() {
  final repo = TeleFastRepository();
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

  repo.debugHandleBackendEvent({
    'type': 'WarmBoot',
    'data': {
      'settings': {
        'theme_mode': 'IosOled',
        'accent_override': 'Default',
        'large_emoji': true,
        'replace_emoji_automatically': true,
        'suggest_emoji_by_keyword': true,
        'quick_reaction': '❤️',
        'message_font_size': 15.0,
        'bubble_corner_radius': 18.0,
        'show_wallpaper': true,
        'use_24h_time': true,
        'compact_chat_list': false,
        'show_unread_badges': true,
        'auto_download_media': true,
        'auto_mark_read': false,
      },
      'account': {
        'id': 100001,
        'first_name': 'Jeff',
        'last_name': 'Cortez',
        'username': 'telefast_dev',
        'phone': '51999000123',
      },
      'folders': [
        {
          'id': 2,
          'title': 'Work',
          'emoticon': '💼',
          'include_peers': [201, 202, 204],
          'pinned_peers': [201],
          'exclude_peers': [],
          'contacts': false,
          'non_contacts': false,
          'groups': true,
          'broadcasts': false,
          'bots': false,
          'exclude_muted': false,
          'exclude_read': false,
          'exclude_archived': true,
        },
        {
          'id': 3,
          'title': 'Rust',
          'emoticon': '🦀',
          'include_peers': [202, 203, 206],
          'pinned_peers': [],
          'exclude_peers': [],
          'contacts': false,
          'non_contacts': false,
          'groups': true,
          'broadcasts': true,
          'bots': false,
          'exclude_muted': false,
          'exclude_read': false,
          'exclude_archived': true,
        },
        {
          'id': 4,
          'title': 'Channels',
          'emoticon': '📢',
          'include_peers': [203, 205],
          'pinned_peers': [],
          'exclude_peers': [],
          'contacts': false,
          'non_contacts': false,
          'groups': false,
          'broadcasts': true,
          'bots': false,
          'exclude_muted': false,
          'exclude_read': false,
          'exclude_archived': true,
        },
      ],
      'dialogs': [
        {
          'peer_id': 100001,
          'peer_kind': 'User',
          'title': 'Saved Messages',
          'username': 'telefast_dev',
          'last_message_id': 500,
          'last_message_text': 'TeleFast v0.3.0 Liquid Glass build notes ⚡',
          'last_message_date': now - 120,
          'unread_count': 0,
          'pinned': true,
          'muted': false,
          'archived': false,
          'is_verified': false,
          'is_forum': false,
          'online': true,
        },
        {
          'peer_id': 201,
          'peer_kind': 'User',
          'title': 'Antonella ✨',
          'username': 'antonella',
          'last_message_id': 14,
          'last_message_text': 'Nos vemos a las 7 en Yanahuara ☕🔥',
          'last_message_date': now - 240,
          'unread_count': 2,
          'pinned': true,
          'muted': false,
          'archived': false,
          'is_verified': false,
          'is_forum': false,
          'online': true,
        },
        {
          'peer_id': 202,
          'peer_kind': 'Group',
          'title': 'Rust Systems Lab 🦀',
          'username': 'rust_systems_lab',
          'last_message_id': 890,
          'last_message_text': 'Zero clippy warnings & SQLite WAL lock-free reads!',
          'last_message_date': now - 900,
          'unread_count': 14,
          'pinned': false,
          'muted': false,
          'archived': false,
          'is_verified': false,
          'is_forum': true,
          'online': false,
          'members_count': 428,
        },
        {
          'peer_id': 203,
          'peer_kind': 'Channel',
          'title': 'Telegram Engineering',
          'username': 'tg_engineering',
          'last_message_id': 412,
          'last_message_text': 'MTProto layer update & instant media thumbnails',
          'last_message_date': now - 2100,
          'unread_count': 3,
          'pinned': false,
          'muted': true,
          'archived': false,
          'is_verified': true,
          'is_forum': false,
          'online': false,
          'members_count': 184200,
        },
        {
          'peer_id': 204,
          'peer_kind': 'User',
          'title': 'Diego',
          'username': 'diego_rs',
          'last_message_id': 302,
          'last_message_text': 'Te pasé el archivo del build Android & iOS IPA 📦',
          'last_message_date': now - 5400,
          'unread_count': 0,
          'pinned': false,
          'muted': false,
          'archived': false,
          'is_verified': false,
          'is_forum': false,
          'online': true,
        },
        {
          'peer_id': 205,
          'peer_kind': 'Channel',
          'title': 'Design & Liquid Glass',
          'username': 'liquid_glass_ui',
          'last_message_id': 221,
          'last_message_text': 'Specular rim highlights + optical BackdropFilter',
          'last_message_date': now - 9800,
          'unread_count': 5,
          'pinned': false,
          'muted': false,
          'archived': false,
          'is_verified': true,
          'is_forum': false,
          'online': false,
          'members_count': 31200,
        },
        {
          'peer_id': 206,
          'peer_kind': 'Group',
          'title': 'TeleFast Power Users',
          'username': 'telefast_power',
          'last_message_id': 611,
          'last_message_text': 'Hide Phone + Show IDs + Inline Translate enabled',
          'last_message_date': now - 16000,
          'unread_count': 1,
          'pinned': false,
          'muted': true,
          'archived': false,
          'is_verified': false,
          'is_forum': false,
          'online': false,
          'members_count': 912,
        },
        {
          'peer_id': 207,
          'peer_kind': 'User',
          'title': 'Camila',
          'username': 'cami_design',
          'last_message_id': 115,
          'last_message_text': 'El modo oscuro con cristal líquido se ve increíble',
          'last_message_date': now - 28000,
          'unread_count': 0,
          'pinned': false,
          'muted': false,
          'archived': false,
          'is_verified': false,
          'is_forum': false,
          'online': false,
        },
        {
          'peer_id': 208,
          'peer_kind': 'Channel',
          'title': 'Open Source Rust',
          'username': 'oss_rust',
          'last_message_id': 77,
          'last_message_text': 'libsql WAL concurrent readers benchmarked at <1ms',
          'last_message_date': now - 42000,
          'unread_count': 8,
          'pinned': false,
          'muted': true,
          'archived': false,
          'is_verified': true,
          'is_forum': false,
          'online': false,
          'members_count': 56400,
        },
      ],
    },
  });

  // Hide phone number in demo Settings screenshot via TeleFast privacy toggle!
  repo.updateTweaks(
    const TeleFastTweaks(hidePhoneNumber: true, showIds: false),
  );

  repo.debugHandleBackendEvent({
    'type': 'PinnedMessageLoaded',
    'data': {
      'chat_id': 201,
      'message': {
        'id': 10,
        'chat_id': 201,
        'sender_id': 201,
        'sender_name': 'Antonella ✨',
        'outgoing': false,
        'text': 'Reunión de lanzamiento TeleFast Mobile — Viernes 19:00 🚀',
        'date': now - 3600,
        'edited': false,
        'media': 'None',
        'reactions': [],
      },
    },
  });

  repo.debugHandleBackendEvent({
    'type': 'MessagesLoaded',
    'data': {
      'chat_id': 201,
      'topic_id': null,
      'prepend': false,
      'has_more': false,
      'messages': [
        {
          'id': 10,
          'chat_id': 201,
          'sender_id': 201,
          'sender_name': 'Antonella ✨',
          'outgoing': false,
          'text': 'Reunión de lanzamiento TeleFast Mobile — Viernes 19:00 🚀',
          'date': now - 3600,
          'edited': false,
          'media': 'None',
          'reactions': [],
        },
        {
          'id': 11,
          'chat_id': 201,
          'sender_id': 100001,
          'sender_name': 'Jeff',
          'outgoing': true,
          'text':
              'Acabo de compilar TeleFast Mobile con núcleo Rust MTProto + SQLite WAL (<1ms al abrir chats) y la nueva interfaz iOS 26 Liquid Glass ⚡',
          'date': now - 2800,
          'edited': false,
          'media': 'None',
          'reactions': [
            {'emoji': '🔥', 'count': 2, 'chosen': true},
            {'emoji': '❤️', 'count': 1, 'chosen': false},
          ],
        },
        {
          'id': 12,
          'chat_id': 201,
          'sender_id': 201,
          'sender_name': 'Antonella ✨',
          'outgoing': false,
          'reply_to': 11,
          'reply_preview':
              'Jeff: Acabo de compilar TeleFast Mobile con núcleo Rust MTProto...',
          'text':
              'Qué brutal se ven las barras flotantes con efecto de cristal líquido y los ajustes avanzados de TeleFast 😍',
          'date': now - 1600,
          'edited': false,
          'media': 'None',
          'reactions': [
            {'emoji': '⚡', 'count': 1, 'chosen': true},
          ],
        },
        {
          'id': 13,
          'chat_id': 201,
          'sender_id': 201,
          'sender_name': 'Antonella ✨',
          'outgoing': false,
          'text': 'Nos vemos a las 7 en Yanahuara ☕🔥',
          'date': now - 600,
          'edited': false,
          'media': 'None',
          'reactions': [],
        },
        {
          'id': 14,
          'chat_id': 201,
          'sender_id': 100001,
          'sender_name': 'Jeff',
          'outgoing': true,
          'text': '🚀🔥',
          'date': now - 240,
          'edited': false,
          'media': 'None',
          'reactions': [],
        },
      ],
    },
  });

  return repo;
}

TextTheme _applyFonts(TextTheme base) {
  TextStyle? patch(TextStyle? s) => s?.copyWith(
        fontFamily: 'Roboto',
        fontFamilyFallback: const ['NotoColorEmoji'],
      );
  return base.copyWith(
    displayLarge: patch(base.displayLarge),
    displayMedium: patch(base.displayMedium),
    displaySmall: patch(base.displaySmall),
    headlineLarge: patch(base.headlineLarge),
    headlineMedium: patch(base.headlineMedium),
    headlineSmall: patch(base.headlineSmall),
    titleLarge: patch(base.titleLarge),
    titleMedium: patch(base.titleMedium),
    titleSmall: patch(base.titleSmall),
    bodyLarge: patch(base.bodyLarge),
    bodyMedium: patch(base.bodyMedium),
    bodySmall: patch(base.bodySmall),
    labelLarge: patch(base.labelLarge),
    labelMedium: patch(base.labelMedium),
    labelSmall: patch(base.labelSmall),
  );
}

Future<void> _captureToFile(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String outputPath,
) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));

  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.5);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    final bytes = byteData!.buffer.asUint8List();
    final outFile = File(outputPath);
    await outFile.parent.create(recursive: true);
    await outFile.writeAsBytes(bytes, flush: true);
  });
}

void main() {
  testWidgets(
    'generates TeleFast Mobile iOS 26 Liquid Glass documentation screenshots',
    (tester) async {
      await tester.runAsync(_loadRealFonts);

      const logicalSize = Size(412, 892);
      tester.view.physicalSize = logicalSize * 2.5;
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);

      final repo = _buildDemoRepository();
      final baseTheme = buildTeleFastTheme(
        TeleFastThemeMode.iosOled,
        accentOverride: AccentOverrideChoice.themeDefault,
        platformBrightness: Brightness.dark,
      );
      final theme = baseTheme.copyWith(textTheme: _applyFonts(baseTheme.textTheme));

      Widget wrap(GlobalKey key, Widget child) {
        return RepaintBoundary(
          key: key,
          child: MediaQuery(
            data: const MediaQueryData(
              size: logicalSize,
              devicePixelRatio: 2.5,
              padding: EdgeInsets.only(top: 18, bottom: 12),
            ),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme,
              home: DefaultTextStyle.merge(
                style: const TextStyle(
                  fontFamily: 'Roboto',
                  fontFamilyFallback: ['NotoColorEmoji'],
                ),
                child: child,
              ),
            ),
          ),
        );
      }

      // 1) Chats Screen (iOS 26 Liquid Glass Shell)
      final chatsKey = GlobalKey();
      await tester.pumpWidget(
        wrap(chatsKey, IosTabShell(repository: repo)),
      );
      await _captureToFile(
        tester,
        chatsKey,
        '../docs/screenshots/mobile-chats.png',
      );

      // 2) Active Conversation Screen (iOS 26 Liquid Glass Header + Bubbles + Composer)
      final chatKey = GlobalKey();
      await tester.pumpWidget(
        wrap(chatKey, ConversationScreen(repository: repo, chatId: 201)),
      );
      await _captureToFile(
        tester,
        chatKey,
        '../docs/screenshots/mobile-chat.png',
      );

      // 3) Active Conversation Screen — iOS Day (Light Liquid Glass matching Figma iOS 26 kit)
      final lightBase = buildTeleFastTheme(
        TeleFastThemeMode.light,
        accentOverride: AccentOverrideChoice.themeDefault,
        platformBrightness: Brightness.light,
      );
      final lightTheme = lightBase.copyWith(
        textTheme: _applyFonts(lightBase.textTheme),
      );
      final lightChatKey = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: lightChatKey,
          child: MediaQuery(
            data: const MediaQueryData(
              size: logicalSize,
              devicePixelRatio: 2.5,
              padding: EdgeInsets.only(top: 18, bottom: 12),
            ),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: lightTheme,
              home: DefaultTextStyle.merge(
                style: const TextStyle(
                  fontFamily: 'Roboto',
                  fontFamilyFallback: ['NotoColorEmoji'],
                ),
                child: ConversationScreen(repository: repo, chatId: 201),
              ),
            ),
          ),
        ),
      );
      await _captureToFile(
        tester,
        lightChatKey,
        '../docs/screenshots/mobile-chat-light.png',
      );

      // 4) Full-Bleed Hero Contact Profile Screen (1:1 to iOS 26 Mockup)
      final profileKey = GlobalKey();
      await tester.pumpWidget(
        wrap(profileKey, ChatInfoScreen(repository: repo, chatId: 201)),
      );
      await _captureToFile(
        tester,
        profileKey,
        '../docs/screenshots/mobile-profile.png',
      );

      // 5) Settings Screen inside IosTabShell (with Liquid Glass Tab Bar morphed onto Settings!)
      final settingsKey = GlobalKey();
      await tester.pumpWidget(
        wrap(settingsKey, IosTabShell(repository: repo)),
      );
      await tester.pump();
      await tester.tap(find.text('Settings'));
      await tester.pump(const Duration(milliseconds: 350));
      await _captureToFile(
        tester,
        settingsKey,
        '../docs/screenshots/mobile-settings.png',
      );
    },
    skip: !_generateScreenshots,
  );
}
