import 'package:flutter_test/flutter_test.dart';
import 'package:telefast_mobile/data/repositories/telefast_repository.dart';
import 'package:telefast_mobile/domain/models/telefast_models.dart';
import 'package:telefast_mobile/main.dart';
import 'package:telefast_mobile/ui/core/widgets/avatar_view.dart';

void main() {
  test('parses Rust AuthState and DialogSummary JSON payloads accurately', () {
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
      'is_forum': false,
      'is_contact': false,
      'is_bot': false,
      'is_verified': true,
      'online': false,
    });
    expect(dialog.peerId, 12345);
    expect(dialog.peerKind, PeerKind.group);
    expect(dialog.isVerified, isTrue);
    expect(avatarInitials(dialog.title), 'TT');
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

  testWidgets('renders TeleFast login screen cleanly without native library', (
    tester,
  ) async {
    final repo = TeleFastRepository();
    await tester.pumpWidget(TeleFastMobileApp(repository: repo));
    expect(find.text('TeleFast'), findsOneWidget);
    expect(find.text('Connecting to Telegram MTProto...'), findsOneWidget);
  });
}
