import 'dart:io';

enum PeerKind { user, group, channel }

enum TeleFastThemeMode {
  zapFastDark('ZapFast Dark'),
  telegramNight('Telegram Night'),
  light('Light');

  const TeleFastThemeMode(this.label);
  final String label;
}

class AccountInfo {
  const AccountInfo({
    required this.id,
    required this.firstName,
    required this.lastName,
    this.username,
    this.phone,
    this.avatarPath,
  });

  final int id;
  final String firstName;
  final String lastName;
  final String? username;
  final String? phone;
  final String? avatarPath;

  String get displayName {
    final full = '$firstName $lastName'.trim();
    if (full.isNotEmpty) return full;
    if (username != null && username!.isNotEmpty) return '@$username';
    return 'Telegram User';
  }

  factory AccountInfo.fromJson(Map<String, dynamic> json) {
    return AccountInfo(
      id: (json['id'] as num?)?.toInt() ?? 0,
      firstName: (json['first_name'] as String?) ?? '',
      lastName: (json['last_name'] as String?) ?? '',
      username: json['username'] as String?,
      phone: json['phone'] as String?,
      avatarPath: json['avatar_path'] as String?,
    );
  }
}

sealed class AuthState {
  const AuthState();

  factory AuthState.fromJson(Map<String, dynamic> json) {
    final type = json['type'] as String? ?? 'Connecting';
    final data = json['data'];
    switch (type) {
      case 'QrReady':
        final map = data as Map<String, dynamic>;
        return AuthQrReady(
          url: (map['url'] as String?) ?? '',
          expiresAt: (map['expires_at'] as num?)?.toInt() ?? 0,
        );
      case 'QrMigrating':
        return const AuthQrMigrating();
      case 'PhoneInput':
        return const AuthPhoneInput();
      case 'CodeInput':
        final map = data as Map<String, dynamic>;
        return AuthCodeInput(phone: (map['phone'] as String?) ?? '');
      case 'PasswordInput':
        final map = data as Map<String, dynamic>;
        return AuthPasswordInput(hint: map['hint'] as String?);
      case 'Authorized':
        return AuthAuthorized(
          AccountInfo.fromJson(data as Map<String, dynamic>),
        );
      default:
        return const AuthConnecting();
    }
  }
}

class AuthConnecting extends AuthState {
  const AuthConnecting();
}

class AuthQrReady extends AuthState {
  const AuthQrReady({required this.url, required this.expiresAt});
  final String url;
  final int expiresAt;
}

class AuthQrMigrating extends AuthState {
  const AuthQrMigrating();
}

class AuthPhoneInput extends AuthState {
  const AuthPhoneInput();
}

class AuthCodeInput extends AuthState {
  const AuthCodeInput({required this.phone});
  final String phone;
}

class AuthPasswordInput extends AuthState {
  const AuthPasswordInput({this.hint});
  final String? hint;
}

class AuthAuthorized extends AuthState {
  const AuthAuthorized(this.account);
  final AccountInfo account;
}

class DialogSummary {
  const DialogSummary({
    required this.peerId,
    required this.peerKind,
    required this.title,
    this.username,
    required this.lastMessageText,
    required this.lastMessageId,
    required this.lastMessageDate,
    required this.unreadCount,
    required this.pinned,
    required this.archived,
    required this.muted,
    required this.isForum,
    required this.isContact,
    required this.isBot,
    required this.isVerified,
    required this.online,
    this.membersCount,
    this.avatarPath,
  });

  final int peerId;
  final PeerKind peerKind;
  final String title;
  final String? username;
  final String lastMessageText;
  final int lastMessageId;
  final int lastMessageDate;
  final int unreadCount;
  final bool pinned;
  final bool archived;
  final bool muted;
  final bool isForum;
  final bool isContact;
  final bool isBot;
  final bool isVerified;
  final bool online;
  final int? membersCount;
  final String? avatarPath;

  bool get hasExistingAvatar =>
      avatarPath != null && avatarPath!.isNotEmpty && File(avatarPath!).existsSync();

  DialogSummary copyWith({
    String? lastMessageText,
    int? lastMessageId,
    int? lastMessageDate,
    int? unreadCount,
    bool? pinned,
    bool? archived,
    bool? muted,
    String? avatarPath,
  }) {
    return DialogSummary(
      peerId: peerId,
      peerKind: peerKind,
      title: title,
      username: username,
      lastMessageText: lastMessageText ?? this.lastMessageText,
      lastMessageId: lastMessageId ?? this.lastMessageId,
      lastMessageDate: lastMessageDate ?? this.lastMessageDate,
      unreadCount: unreadCount ?? this.unreadCount,
      pinned: pinned ?? this.pinned,
      archived: archived ?? this.archived,
      muted: muted ?? this.muted,
      isForum: isForum,
      isContact: isContact,
      isBot: isBot,
      isVerified: isVerified,
      online: online,
      membersCount: membersCount,
      avatarPath: avatarPath ?? this.avatarPath,
    );
  }

  factory DialogSummary.fromJson(Map<String, dynamic> json) {
    final kindRaw = (json['peer_kind'] as String?) ?? 'User';
    final kind = switch (kindRaw) {
      'Group' => PeerKind.group,
      'Channel' => PeerKind.channel,
      _ => PeerKind.user,
    };
    return DialogSummary(
      peerId: (json['peer_id'] as num?)?.toInt() ?? 0,
      peerKind: kind,
      title: (json['title'] as String?) ?? 'Chat',
      username: json['username'] as String?,
      lastMessageText: (json['last_message_text'] as String?) ?? '',
      lastMessageId: (json['last_message_id'] as num?)?.toInt() ?? 0,
      lastMessageDate: (json['last_message_date'] as num?)?.toInt() ?? 0,
      unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
      pinned: (json['pinned'] as bool?) ?? false,
      archived: (json['archived'] as bool?) ?? false,
      muted: (json['muted'] as bool?) ?? false,
      isForum: (json['is_forum'] as bool?) ?? false,
      isContact: (json['is_contact'] as bool?) ?? false,
      isBot: (json['is_bot'] as bool?) ?? false,
      isVerified: (json['is_verified'] as bool?) ?? false,
      online: (json['online'] as bool?) ?? false,
      membersCount: (json['members_count'] as num?)?.toInt(),
      avatarPath: json['avatar_path'] as String?,
    );
  }
}

class ChatFolder {
  const ChatFolder({
    required this.id,
    required this.title,
    this.emoticon,
    required this.contacts,
    required this.nonContacts,
    required this.groups,
    required this.broadcasts,
    required this.bots,
    required this.excludeMuted,
    required this.excludeRead,
    required this.excludeArchived,
    required this.pinnedPeers,
    required this.includePeers,
    required this.excludePeers,
  });

  final int id;
  final String title;
  final String? emoticon;
  final bool contacts;
  final bool nonContacts;
  final bool groups;
  final bool broadcasts;
  final bool bots;
  final bool excludeMuted;
  final bool excludeRead;
  final bool excludeArchived;
  final List<int> pinnedPeers;
  final List<int> includePeers;
  final List<int> excludePeers;

  bool matches(DialogSummary d) {
    if (excludePeers.contains(d.peerId)) return false;
    if (pinnedPeers.contains(d.peerId) || includePeers.contains(d.peerId)) {
      return true;
    }
    if (excludeArchived && d.archived) return false;
    if (excludeMuted && d.muted) return false;
    if (excludeRead && d.unreadCount == 0) return false;
    return switch (d.peerKind) {
      PeerKind.user => d.isBot ? bots : (d.isContact ? contacts : nonContacts),
      PeerKind.group => groups,
      PeerKind.channel => broadcasts,
    };
  }

  factory ChatFolder.fromJson(Map<String, dynamic> json) {
    List<int> intList(dynamic raw) =>
        (raw as List<dynamic>? ?? const []).map((e) => (e as num).toInt()).toList();
    return ChatFolder(
      id: (json['id'] as num?)?.toInt() ?? 0,
      title: (json['title'] as String?) ?? 'Folder',
      emoticon: json['emoticon'] as String?,
      contacts: (json['contacts'] as bool?) ?? false,
      nonContacts: (json['non_contacts'] as bool?) ?? false,
      groups: (json['groups'] as bool?) ?? false,
      broadcasts: (json['broadcasts'] as bool?) ?? false,
      bots: (json['bots'] as bool?) ?? false,
      excludeMuted: (json['exclude_muted'] as bool?) ?? false,
      excludeRead: (json['exclude_read'] as bool?) ?? false,
      excludeArchived: (json['exclude_archived'] as bool?) ?? false,
      pinnedPeers: intList(json['pinned_peers']),
      includePeers: intList(json['include_peers']),
      excludePeers: intList(json['exclude_peers']),
    );
  }
}

class ReactionItem {
  const ReactionItem({
    required this.emoji,
    required this.count,
    required this.chosen,
  });

  final String emoji;
  final int count;
  final bool chosen;

  factory ReactionItem.fromJson(Map<String, dynamic> json) {
    return ReactionItem(
      emoji: (json['emoji'] as String?) ?? '❤️',
      count: (json['count'] as num?)?.toInt() ?? 1,
      chosen: (json['chosen'] as bool?) ?? false,
    );
  }
}

class MessageMedia {
  const MessageMedia({
    required this.kind,
    this.localPath,
    this.fileName,
    this.emoji,
    this.width,
    this.height,
    this.sizeBytes,
    this.url,
    this.title,
  });

  final String kind; // None, Photo, Sticker, Video, Audio, Document, WebPage
  final String? localPath;
  final String? fileName;
  final String? emoji;
  final int? width;
  final int? height;
  final int? sizeBytes;
  final String? url;
  final String? title;

  bool get isNone => kind == 'None';
  bool get isPhoto => kind == 'Photo';
  bool get isSticker => kind == 'Sticker';

  MessageMedia copyWith({String? localPath, int? width, int? height}) {
    return MessageMedia(
      kind: kind,
      localPath: localPath ?? this.localPath,
      fileName: fileName,
      emoji: emoji,
      width: width ?? this.width,
      height: height ?? this.height,
      sizeBytes: sizeBytes,
      url: url,
      title: title,
    );
  }

  factory MessageMedia.fromJson(dynamic raw) {
    if (raw == null || raw == 'None') {
      return const MessageMedia(kind: 'None');
    }
    if (raw is Map<String, dynamic> && raw.isNotEmpty) {
      final entry = raw.entries.first;
      final kind = entry.key;
      final data = entry.value is Map<String, dynamic>
          ? entry.value as Map<String, dynamic>
          : const <String, dynamic>{};
      return MessageMedia(
        kind: kind,
        localPath: data['local_path'] as String?,
        fileName: data['file_name'] as String?,
        emoji: data['emoji'] as String?,
        width: (data['width'] as num?)?.toInt(),
        height: (data['height'] as num?)?.toInt(),
        sizeBytes: (data['size_bytes'] as num?)?.toInt(),
        url: data['url'] as String?,
        title: data['title'] as String?,
      );
    }
    return const MessageMedia(kind: 'None');
  }
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.chatId,
    this.topicId,
    this.senderId,
    required this.senderName,
    required this.outgoing,
    required this.isService,
    required this.text,
    required this.date,
    required this.edited,
    required this.pinned,
    this.replyToId,
    this.replyPreview,
    this.forwardedFrom,
    required this.media,
    required this.reactions,
    this.views,
  });

  final int id;
  final int chatId;
  final int? topicId;
  final int? senderId;
  final String senderName;
  final bool outgoing;
  final bool isService;
  final String text;
  final int date;
  final bool edited;
  final bool pinned;
  final int? replyToId;
  final String? replyPreview;
  final String? forwardedFrom;
  final MessageMedia media;
  final List<ReactionItem> reactions;
  final int? views;

  ChatMessage copyWith({MessageMedia? media, bool? pinned}) {
    return ChatMessage(
      id: id,
      chatId: chatId,
      topicId: topicId,
      senderId: senderId,
      senderName: senderName,
      outgoing: outgoing,
      isService: isService,
      text: text,
      date: date,
      edited: edited,
      pinned: pinned ?? this.pinned,
      replyToId: replyToId,
      replyPreview: replyPreview,
      forwardedFrom: forwardedFrom,
      media: media ?? this.media,
      reactions: reactions,
      views: views,
    );
  }

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final reactionsRaw = json['reactions'] as List<dynamic>? ?? const [];
    return ChatMessage(
      id: (json['id'] as num?)?.toInt() ?? 0,
      chatId: (json['chat_id'] as num?)?.toInt() ?? 0,
      topicId: (json['topic_id'] as num?)?.toInt(),
      senderId: (json['sender_id'] as num?)?.toInt(),
      senderName: (json['sender_name'] as String?) ?? '',
      outgoing: (json['outgoing'] as bool?) ?? false,
      isService: (json['is_service'] as bool?) ?? false,
      text: (json['text'] as String?) ?? '',
      date: (json['date'] as num?)?.toInt() ?? 0,
      edited: (json['edited'] as bool?) ?? false,
      pinned: (json['pinned'] as bool?) ?? false,
      replyToId: (json['reply_to_id'] as num?)?.toInt(),
      replyPreview: json['reply_preview'] as String?,
      forwardedFrom: json['forwarded_from'] as String?,
      media: MessageMedia.fromJson(json['media']),
      reactions: reactionsRaw
          .map((e) => ReactionItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      views: (json['views'] as num?)?.toInt(),
    );
  }
}

class ToastNotice {
  const ToastNotice({required this.message, required this.isError});
  final String message;
  final bool isError;
}
