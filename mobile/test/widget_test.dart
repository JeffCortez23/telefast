import 'package:flutter_test/flutter_test.dart';
import 'package:telefast_mobile/data/repositories/telefast_repository.dart';
import 'package:telefast_mobile/domain/models/telefast_models.dart';
import 'package:telefast_mobile/main.dart';
import 'package:telefast_mobile/ui/core/emoji_catalog.dart';
import 'package:telefast_mobile/ui/core/widgets/avatar_view.dart';

void main() {
  test('parses Rust AuthState, DialogSummary, and UserSettings JSON payloads', () {
    final auth = AuthState.fromJson({
      'type': 'CodeInput',
      'data': {'phone': '+51999888777'},
    });
    expect(auth, isA<AuthCodeInput>());
    expect((auth as AuthCodeInput).phone, '+51999888777');

    final dialog = DialogSummary.fromJson({
      'peer_id': 12345,
      'peer_kind': 'Group',
      'title': 'TeleFast Team',
      'last_message_text': 'Hola Rust',
      'last_message_id': 9,
      'last_message_date': 1700000000,
      'unread_count': 3,
      'pinned': true,
      'archived': false,
      'muted': false,
      'is_forum': true,
      'is_contact': false,
      'is_bot': false,
      'is_verified': true,
      'online': false,
    });
    expect(dialog.peerId, 12345);
    expect(dialog.peerKind, PeerKind.group);
    expect(dialog.isForum, isTrue);
    expect(dialog.isVerified, isTrue);
    expect(avatarInitials(dialog.title), 'TT');

    final settings = UserSettings.fromJson({
      'theme_mode': 'TelegramNight',
      'accent_override': 'Emerald',
      'message_font_size': 16.0,
      'use_24h_time': false,
    });
    expect(settings.themeMode, TeleFastThemeMode.telegramNight);
    expect(settings.accentOverride, AccentOverrideChoice.emerald);
    expect(settings.use24hTime, isFalse);
    expect(settings.toRustJson()['accent_override'], 'Emerald');

    final tweaks = TeleFastTweaks.fromJson({
      'hide_phone_number': true,
      'confirm_before_sending_sticker': true,
      'double_tap_action': 'reply',
      'show_seconds_in_time': true,
      'show_translate': true,
    });
    expect(tweaks.hidePhoneNumber, isTrue);
    expect(tweaks.confirmBeforeSendingSticker, isTrue);
    expect(tweaks.doubleTapAction, MessageDoubleTapAction.reply);
    expect(tweaks.showSecondsInTime, isTrue);
    expect(tweaks.showTranslate, isTrue);
    expect(tweaks.toJson()['double_tap_action'], 'reply');
  });

  test('emoji auto-replace, keyword autocomplete, and jumbo emoji detection', () {
    expect(applyEmojiAutoReplace('Hola :) '), 'Hola 😊 ');
    expect(applyEmojiAutoReplace('Te quiero <3 '), 'Te quiero ❤️ ');
    expect(applyEmojiAutoReplace('Hola :)'), isNull);

    expect(extractEmojiKeywordQuery('vamos :fir'), (6, 'fir'));
    expect(extractEmojiKeywordQuery('https://example.com'), isNull);
    final hits = suggestEmojisForKeyword('fueg');
    expect(hits.any((e) => e.$1 == '🔥'), isTrue);

    expect(isJumboEmojiMessage('🔥'), isTrue);
    expect(isJumboEmojiMessage('😀 🚀'), isTrue);
    expect(isJumboEmojiMessage('hello 🔥'), isFalse);
    expect(isJumboEmojiMessage('😀 😀 😀 😀'), isFalse);
  });

  test('folder filter matches groups and respects exclusions', () {
    const folder = ChatFolder(
      id: 2,
      title: 'Groups',
      contacts: false,
      nonContacts: false,
      groups: true,
      broadcasts: false,
      bots: false,
      excludeMuted: false,
      excludeRead: false,
      excludeArchived: true,
      pinnedPeers: [],
      includePeers: [],
      excludePeers: [999],
    );

    const groupChat = DialogSummary(
      peerId: 10,
      peerKind: PeerKind.group,
      title: 'Rust Devs',
      lastMessageText: '',
      lastMessageId: 1,
      lastMessageDate: 1,
      unreadCount: 0,
      pinned: false,
      archived: false,
      muted: false,
      isForum: false,
      isContact: false,
      isBot: false,
      isVerified: false,
      online: false,
    );

    expect(folder.matches(groupChat), isTrue);
    expect(folder.matches(groupChat.copyWith(archived: true)), isFalse);
  });

  test('handles Phase 3 models and repository events cleanly', () {
    final repo = TeleFastRepository();

    repo.debugHandleBackendEvent({
      'type': 'AccountsUpdated',
      'data': {
        'active_slot_id': 1,
        'accounts': [
          {
            'slot_id': 0,
            'user_id': 100,
            'name': 'Primary',
            'active': false,
          },
          {
            'slot_id': 1,
            'user_id': 200,
            'name': 'Work',
            'username': 'work_acc',
            'active': true,
          },
        ],
      },
    });
    expect(repo.accounts.length, 2);
    expect(repo.activeSlotId, 1);

    repo.debugHandleBackendEvent({
      'type': 'StoriesLoaded',
      'data': [
        {
          'peer_id': 501,
          'title': 'Alice',
          'max_read_id': 0,
          'has_unread': true,
          'stories': [
            {
              'id': 10,
              'peer_id': 501,
              'date': 1700000000,
              'expire_date': 1700086400,
              'caption': 'Sunset!',
              'is_video': false,
              'duration_secs': 0,
              'seen': false,
              'views_count': 42,
              'reactions_count': 3,
            },
          ],
        },
      ],
    });
    expect(repo.stories.length, 1);
    expect(repo.stories.first.hasUnread, isTrue);

    repo.debugHandleBackendEvent({
      'type': 'CustomEmojisLoaded',
      'data': {
        'items': [
          {
            'doc_id': 77777,
            'png_path': '/tmp/ce_77777.png',
            'anim_path': '/tmp/st_77777.json',
            'is_animated': true,
            'is_video': false,
          },
        ],
      },
    });
    expect(repo.customEmojiFor(77777)?.isAnimated, isTrue);

    repo.debugHandleBackendEvent({
      'type': 'ScheduledMessagesLoaded',
      'data': {
        'chat_id': 42,
        'messages': [
          {
            'id': 9001,
            'chat_id': 42,
            'sender_name': 'You',
            'outgoing': true,
            'is_service': false,
            'text': 'Happy New Year!',
            'date': 1800000000,
            'edited': false,
            'pinned': false,
            'media': 'None',
            'reactions': [],
            'grouped_id': 55555,
            'scheduled': true,
          },
        ],
      },
    });
    final sched = repo.scheduledMessagesFor(42);
    expect(sched.length, 1);
    expect(sched.first.scheduled, isTrue);
    expect(sched.first.groupedId, 55555);

    const folderReq = FolderEditRequest(
      title: 'Work',
      emoticon: '💼',
      groups: true,
      excludeMuted: true,
    );
    expect(folderReq.toRustJson()['title'], 'Work');
    expect(folderReq.toRustJson()['groups'], isTrue);
  });

  testWidgets('renders TeleFast login screen cleanly without native library', (
    tester,
  ) async {
    final repo = TeleFastRepository();
    await tester.pumpWidget(TeleFastMobileApp(repository: repo));
    expect(find.text('TeleFast'), findsOneWidget);
    expect(find.text('Connecting to Telegram MTProto...'), findsOneWidget);
  });
}
