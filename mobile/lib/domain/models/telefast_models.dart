import 'dart:io';

enum PeerKind { user, group, channel }

enum TeleFastThemeMode {
  followSystem('System', 'FollowSystem'),
  iosOled('iOS Night (OLED)', 'ZapFastDark'),
  telegramNight('Telegram Night', 'TelegramNight'),
  light('iOS Day', 'Light');

  const TeleFastThemeMode(this.label, this.rustValue);
  final String label;
  final String rustValue;

  static TeleFastThemeMode fromRust(String? raw) {
    return switch (raw) {
      'FollowSystem' => TeleFastThemeMode.followSystem,
      'TelegramNight' => TeleFastThemeMode.telegramNight,
      'Light' => TeleFastThemeMode.light,
      _ => TeleFastThemeMode.iosOled,
    };
  }
}

enum AccentOverrideChoice {
  themeDefault('iOS Blue', 'ThemeDefault', null),
  telegramBlue('Ocean', 'TelegramBlue', 0xFF007AFF),
  amber('ZapFast Amber', 'Amber', 0xFFF59E0B),
  emerald('Emerald', 'Emerald', 0xFF34C759),
  violet('Indigo', 'Violet', 0xFF5856D6),
  rose('Pink', 'Rose', 0xFFFF2D55),
  cyan('Teal', 'Cyan', 0xFF32ADE6);

  const AccentOverrideChoice(this.label, this.rustValue, this.argb);
  final String label;
  final String rustValue;
  final int? argb;

  static AccentOverrideChoice fromRust(String? raw) {
    for (final v in AccentOverrideChoice.values) {
      if (v.rustValue == raw) return v;
    }
    return AccentOverrideChoice.themeDefault;
  }
}

/// Customizable double-tap gesture on any message bubble.
enum MessageDoubleTapAction {
  reaction('Quick Reaction'),
  reply('Reply'),
  copy('Copy Text'),
  edit('Edit Message'),
  forward('Forward'),
  none('Disabled');

  const MessageDoubleTapAction(this.label);
  final String label;

  static MessageDoubleTapAction fromName(String? raw) {
    for (final v in MessageDoubleTapAction.values) {
      if (v.name == raw) return v;
    }
    return MessageDoubleTapAction.reaction;
  }
}

/// TeleFast advanced power-user tweaks persisted locally alongside SQLite WAL.
class TeleFastTweaks {
  const TeleFastTweaks({
    this.hidePhoneNumber = false,
    this.showIds = true,
    this.confirmBeforeSendingSticker = false,
    this.confirmBeforeAvMessage = false,
    this.askBeforeCall = true,
    this.swipeToReply = true,
    this.ignoreMutedCount = true,
    this.doubleTapAction = MessageDoubleTapAction.reaction,
    this.showFoldersOnTop = true,
    this.hideAllChatsFolder = false,
    this.showSecondsInTime = false,
    this.disableBubbleTails = false,
    this.transparentBars = true,
    this.hideKeyboardOnScroll = true,
    this.hideTimeOnSticker = false,
    this.stickerSize = 160.0,
    this.disableNumberRounding = false,
    this.showNoQuoteForward = true,
    this.showSaveToSaved = true,
    this.showRepeatMessage = true,
    this.showMessageDetails = true,
    this.showTranslate = true,
  });

  final bool hidePhoneNumber;
  final bool showIds;
  final bool confirmBeforeSendingSticker;
  final bool confirmBeforeAvMessage;
  final bool askBeforeCall;
  final bool swipeToReply;
  final bool ignoreMutedCount;
  final MessageDoubleTapAction doubleTapAction;
  final bool showFoldersOnTop;
  final bool hideAllChatsFolder;
  final bool showSecondsInTime;
  final bool disableBubbleTails;
  final bool transparentBars;
  final bool hideKeyboardOnScroll;
  final bool hideTimeOnSticker;
  final double stickerSize;
  final bool disableNumberRounding;
  final bool showNoQuoteForward;
  final bool showSaveToSaved;
  final bool showRepeatMessage;
  final bool showMessageDetails;
  final bool showTranslate;

  TeleFastTweaks copyWith({
    bool? hidePhoneNumber,
    bool? showIds,
    bool? confirmBeforeSendingSticker,
    bool? confirmBeforeAvMessage,
    bool? askBeforeCall,
    bool? swipeToReply,
    bool? ignoreMutedCount,
    MessageDoubleTapAction? doubleTapAction,
    bool? showFoldersOnTop,
    bool? hideAllChatsFolder,
    bool? showSecondsInTime,
    bool? disableBubbleTails,
    bool? transparentBars,
    bool? hideKeyboardOnScroll,
    bool? hideTimeOnSticker,
    double? stickerSize,
    bool? disableNumberRounding,
    bool? showNoQuoteForward,
    bool? showSaveToSaved,
    bool? showRepeatMessage,
    bool? showMessageDetails,
    bool? showTranslate,
  }) {
    return TeleFastTweaks(
      hidePhoneNumber: hidePhoneNumber ?? this.hidePhoneNumber,
      showIds: showIds ?? this.showIds,
      confirmBeforeSendingSticker:
          confirmBeforeSendingSticker ?? this.confirmBeforeSendingSticker,
      confirmBeforeAvMessage:
          confirmBeforeAvMessage ?? this.confirmBeforeAvMessage,
      askBeforeCall: askBeforeCall ?? this.askBeforeCall,
      swipeToReply: swipeToReply ?? this.swipeToReply,
      ignoreMutedCount: ignoreMutedCount ?? this.ignoreMutedCount,
      doubleTapAction: doubleTapAction ?? this.doubleTapAction,
      showFoldersOnTop: showFoldersOnTop ?? this.showFoldersOnTop,
      hideAllChatsFolder: hideAllChatsFolder ?? this.hideAllChatsFolder,
      showSecondsInTime: showSecondsInTime ?? this.showSecondsInTime,
      disableBubbleTails: disableBubbleTails ?? this.disableBubbleTails,
      transparentBars: transparentBars ?? this.transparentBars,
      hideKeyboardOnScroll: hideKeyboardOnScroll ?? this.hideKeyboardOnScroll,
      hideTimeOnSticker: hideTimeOnSticker ?? this.hideTimeOnSticker,
      stickerSize: stickerSize ?? this.stickerSize,
      disableNumberRounding:
          disableNumberRounding ?? this.disableNumberRounding,
      showNoQuoteForward: showNoQuoteForward ?? this.showNoQuoteForward,
      showSaveToSaved: showSaveToSaved ?? this.showSaveToSaved,
      showRepeatMessage: showRepeatMessage ?? this.showRepeatMessage,
      showMessageDetails: showMessageDetails ?? this.showMessageDetails,
      showTranslate: showTranslate ?? this.showTranslate,
    );
  }

  Map<String, dynamic> toJson() => {
        'hide_phone_number': hidePhoneNumber,
        'show_ids': showIds,
        'confirm_before_sending_sticker': confirmBeforeSendingSticker,
        'confirm_before_av_message': confirmBeforeAvMessage,
        'ask_before_call': askBeforeCall,
        'swipe_to_reply': swipeToReply,
        'ignore_muted_count': ignoreMutedCount,
        'double_tap_action': doubleTapAction.name,
        'show_folders_on_top': showFoldersOnTop,
        'hide_all_chats_folder': hideAllChatsFolder,
        'show_seconds_in_time': showSecondsInTime,
        'disable_bubble_tails': disableBubbleTails,
        'transparent_bars': transparentBars,
        'hide_keyboard_on_scroll': hideKeyboardOnScroll,
        'hide_time_on_sticker': hideTimeOnSticker,
        'sticker_size': stickerSize,
        'disable_number_rounding': disableNumberRounding,
        'show_no_quote_forward': showNoQuoteForward,
        'show_save_to_saved': showSaveToSaved,
        'show_repeat_message': showRepeatMessage,
        'show_message_details': showMessageDetails,
        'show_translate': showTranslate,
      };

  factory TeleFastTweaks.fromJson(Map<String, dynamic> json) {
    return TeleFastTweaks(
      hidePhoneNumber: (json['hide_phone_number'] as bool?) ?? false,
      showIds: (json['show_ids'] as bool?) ?? true,
      confirmBeforeSendingSticker:
          (json['confirm_before_sending_sticker'] as bool?) ?? false,
      confirmBeforeAvMessage:
          (json['confirm_before_av_message'] as bool?) ?? false,
      askBeforeCall: (json['ask_before_call'] as bool?) ?? true,
      swipeToReply: (json['swipe_to_reply'] as bool?) ?? true,
      ignoreMutedCount: (json['ignore_muted_count'] as bool?) ?? true,
      doubleTapAction: MessageDoubleTapAction.fromName(
        json['double_tap_action'] as String?,
      ),
      showFoldersOnTop: (json['show_folders_on_top'] as bool?) ?? true,
      hideAllChatsFolder: (json['hide_all_chats_folder'] as bool?) ?? false,
      showSecondsInTime: (json['show_seconds_in_time'] as bool?) ?? false,
      disableBubbleTails: (json['disable_bubble_tails'] as bool?) ?? false,
      transparentBars: (json['transparent_bars'] as bool?) ?? true,
      hideKeyboardOnScroll: (json['hide_keyboard_on_scroll'] as bool?) ?? true,
      hideTimeOnSticker: (json['hide_time_on_sticker'] as bool?) ?? false,
      stickerSize:
          ((json['sticker_size'] as num?)?.toDouble() ?? 160.0).clamp(100, 220),
      disableNumberRounding:
          (json['disable_number_rounding'] as bool?) ?? false,
      showNoQuoteForward: (json['show_no_quote_forward'] as bool?) ?? true,
      showSaveToSaved: (json['show_save_to_saved'] as bool?) ?? true,
      showRepeatMessage: (json['show_repeat_message'] as bool?) ?? true,
      showMessageDetails: (json['show_message_details'] as bool?) ?? true,
      showTranslate: (json['show_translate'] as bool?) ?? true,
    );
  }
}

class UserSettings {
  const UserSettings({
    this.themeMode = TeleFastThemeMode.iosOled,
    this.accentOverride = AccentOverrideChoice.themeDefault,
    this.messageFontSize = 15.5,
    this.bubbleCornerRadius = 18.0,
    this.use24hTime = true,
    this.compactChatList = false,
    this.showUnreadBadges = true,
    this.confirmDeleteMessage = true,
    this.sendTypingStatus = true,
    this.autoDownloadMedia = true,
    this.autoMarkRead = true,
    this.showWallpaper = true,
    this.largeEmoji = true,
    this.replaceEmojiAutomatically = true,
    this.suggestEmojiByKeyword = true,
    this.quickReaction = '❤️',
  });

  final TeleFastThemeMode themeMode;
  final AccentOverrideChoice accentOverride;
  final double messageFontSize;
  final double bubbleCornerRadius;
  final bool use24hTime;
  final bool compactChatList;
  final bool showUnreadBadges;
  final bool confirmDeleteMessage;
  final bool sendTypingStatus;
  final bool autoDownloadMedia;
  final bool autoMarkRead;
  final bool showWallpaper;
  final bool largeEmoji;
  final bool replaceEmojiAutomatically;
  final bool suggestEmojiByKeyword;
  final String quickReaction;

  UserSettings copyWith({
    TeleFastThemeMode? themeMode,
    AccentOverrideChoice? accentOverride,
    double? messageFontSize,
    double? bubbleCornerRadius,
    bool? use24hTime,
    bool? compactChatList,
    bool? showUnreadBadges,
    bool? confirmDeleteMessage,
    bool? sendTypingStatus,
    bool? autoDownloadMedia,
    bool? autoMarkRead,
    bool? showWallpaper,
    bool? largeEmoji,
    bool? replaceEmojiAutomatically,
    bool? suggestEmojiByKeyword,
    String? quickReaction,
  }) {
    return UserSettings(
      themeMode: themeMode ?? this.themeMode,
      accentOverride: accentOverride ?? this.accentOverride,
      messageFontSize: messageFontSize ?? this.messageFontSize,
      bubbleCornerRadius: bubbleCornerRadius ?? this.bubbleCornerRadius,
      use24hTime: use24hTime ?? this.use24hTime,
      compactChatList: compactChatList ?? this.compactChatList,
      showUnreadBadges: showUnreadBadges ?? this.showUnreadBadges,
      confirmDeleteMessage: confirmDeleteMessage ?? this.confirmDeleteMessage,
      sendTypingStatus: sendTypingStatus ?? this.sendTypingStatus,
      autoDownloadMedia: autoDownloadMedia ?? this.autoDownloadMedia,
      autoMarkRead: autoMarkRead ?? this.autoMarkRead,
      showWallpaper: showWallpaper ?? this.showWallpaper,
      largeEmoji: largeEmoji ?? this.largeEmoji,
      replaceEmojiAutomatically:
          replaceEmojiAutomatically ?? this.replaceEmojiAutomatically,
      suggestEmojiByKeyword:
          suggestEmojiByKeyword ?? this.suggestEmojiByKeyword,
      quickReaction: quickReaction ?? this.quickReaction,
    );
  }

  factory UserSettings.fromJson(Map<String, dynamic> json) {
    return UserSettings(
      themeMode: TeleFastThemeMode.fromRust(json['theme_mode'] as String?),
      accentOverride: AccentOverrideChoice.fromRust(
        json['accent_override'] as String?,
      ),
      messageFontSize:
          ((json['message_font_size'] as num?)?.toDouble() ?? 15.5)
              .clamp(12.0, 20.0),
      bubbleCornerRadius:
          ((json['bubble_corner_radius'] as num?)?.toDouble() ?? 18.0)
              .clamp(8.0, 22.0),
      use24hTime: (json['use_24h_time'] as bool?) ?? true,
      compactChatList: (json['compact_chat_list'] as bool?) ?? false,
      showUnreadBadges: (json['show_unread_badges'] as bool?) ?? true,
      confirmDeleteMessage: (json['confirm_delete_message'] as bool?) ?? false,
      sendTypingStatus: (json['send_typing_status'] as bool?) ?? true,
      autoDownloadMedia: (json['auto_download_media'] as bool?) ?? true,
      autoMarkRead: (json['auto_mark_read'] as bool?) ?? true,
      showWallpaper: (json['show_wallpaper'] as bool?) ?? true,
      largeEmoji: (json['large_emoji'] as bool?) ?? true,
      replaceEmojiAutomatically:
          (json['replace_emoji_automatically'] as bool?) ?? true,
      suggestEmojiByKeyword:
          (json['suggest_emoji_by_keyword'] as bool?) ?? true,
      quickReaction: (json['quick_reaction'] as String?) ?? '❤️',
    );
  }

  Map<String, dynamic> toRustJson() {
    return {
      'theme_mode': themeMode.rustValue,
      'custom_theme': null,
      'accent_override': accentOverride.rustValue,
      'font_choice': 'Inter',
      'message_font_size': messageFontSize,
      'bubble_corner_radius': bubbleCornerRadius,
      'use_24h_time': use24hTime,
      'zoom': 1.0,
      'compact_chat_list': compactChatList,
      'show_unread_badges': showUnreadBadges,
      'show_archived_in_rail': true,
      'enter_sends': true,
      'double_click_to_reply': true,
      'confirm_delete_message': confirmDeleteMessage,
      'show_link_previews': true,
      'send_typing_status': sendTypingStatus,
      'auto_download_media': autoDownloadMedia,
      'auto_download_limit': 28,
      'auto_mark_read': autoMarkRead,
      'show_wallpaper': showWallpaper,
      'emoji_set': 'System',
      'large_emoji': largeEmoji,
      'replace_emoji_automatically': replaceEmojiAutomatically,
      'suggest_emoji_by_keyword': suggestEmojiByKeyword,
      'quick_reaction': quickReaction,
    };
  }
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
      avatarPath != null &&
      avatarPath!.isNotEmpty &&
      File(avatarPath!).existsSync();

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

  Map<String, dynamic> toJson() {
    return {
      'peer_id': peerId,
      'peer_kind': switch (peerKind) {
        PeerKind.group => 'Group',
        PeerKind.channel => 'Channel',
        PeerKind.user => 'User',
      },
      'title': title,
      'username': username,
      'last_message_text': lastMessageText,
      'last_message_id': lastMessageId,
      'last_message_date': lastMessageDate,
      'unread_count': unreadCount,
      'pinned': pinned,
      'archived': archived,
      'muted': muted,
      'is_forum': isForum,
      'is_contact': isContact,
      'is_bot': isBot,
      'is_verified': isVerified,
      'online': online,
      'members_count': membersCount,
      'avatar_path': avatarPath,
    };
  }
}

class JumpToMessageNotice {
  const JumpToMessageNotice({
    required this.chatId,
    required this.messageId,
    this.topicId,
  });
  final int chatId;
  final int messageId;
  final int? topicId;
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

class ForumTopic {
  const ForumTopic({
    required this.id,
    required this.title,
    required this.iconColor,
    required this.topMessage,
    required this.unreadCount,
    required this.pinned,
    required this.closed,
    required this.lastMessageText,
    required this.lastMessageDate,
  });

  final int id;
  final String title;
  final int iconColor;
  final int topMessage;
  final int unreadCount;
  final bool pinned;
  final bool closed;
  final String lastMessageText;
  final int lastMessageDate;

  factory ForumTopic.fromJson(Map<String, dynamic> json) {
    return ForumTopic(
      id: (json['id'] as num?)?.toInt() ?? 0,
      title: (json['title'] as String?) ?? 'Topic',
      iconColor: (json['icon_color'] as num?)?.toInt() ?? 0x6FB9F0,
      topMessage: (json['top_message'] as num?)?.toInt() ?? 0,
      unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
      pinned: (json['pinned'] as bool?) ?? false,
      closed: (json['closed'] as bool?) ?? false,
      lastMessageText: (json['last_message_text'] as String?) ?? '',
      lastMessageDate: (json['last_message_date'] as num?)?.toInt() ?? 0,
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

class TextEntity {
  const TextEntity({
    required this.kind,
    required this.offset,
    required this.length,
    this.url,
    this.customEmojiId,
  });

  final String kind;
  final int offset;
  final int length;
  final String? url;
  final int? customEmojiId;

  factory TextEntity.fromJson(Map<String, dynamic> json) {
    return TextEntity(
      kind: (json['kind'] as String?) ?? '',
      offset: (json['offset'] as num?)?.toInt() ?? 0,
      length: (json['length'] as num?)?.toInt() ?? 0,
      url: json['url'] as String?,
      customEmojiId: (json['custom_emoji_id'] as num?)?.toInt(),
    );
  }
}

class InlineButton {
  const InlineButton({
    required this.text,
    this.url,
    this.callbackDataB64,
    this.isWebApp = false,
  });

  final String text;
  final String? url;
  final String? callbackDataB64;
  final bool isWebApp;

  factory InlineButton.fromJson(Map<String, dynamic> json) {
    return InlineButton(
      text: (json['text'] as String?) ?? '',
      url: json['url'] as String?,
      callbackDataB64: json['callback_data_b64'] as String?,
      isWebApp: (json['is_web_app'] as bool?) ?? false,
    );
  }
}

class PollOption {
  const PollOption({
    required this.text,
    required this.optionB64,
    required this.voters,
    required this.chosen,
    required this.correct,
  });

  final String text;
  final String optionB64;
  final int voters;
  final bool chosen;
  final bool correct;

  factory PollOption.fromJson(Map<String, dynamic> json) {
    return PollOption(
      text: (json['text'] as String?) ?? '',
      optionB64: (json['option_b64'] as String?) ?? '',
      voters: (json['voters'] as num?)?.toInt() ?? 0,
      chosen: (json['chosen'] as bool?) ?? false,
      correct: (json['correct'] as bool?) ?? false,
    );
  }
}

class PeerFullInfo {
  const PeerFullInfo({
    required this.peerId,
    this.bio,
    this.membersCount,
    this.onlineCount,
    this.commonChatsCount,
    this.canPin = false,
  });

  final int peerId;
  final String? bio;
  final int? membersCount;
  final int? onlineCount;
  final int? commonChatsCount;
  final bool canPin;

  factory PeerFullInfo.fromJson(Map<String, dynamic> json) {
    return PeerFullInfo(
      peerId: (json['peer_id'] as num?)?.toInt() ?? 0,
      bio: json['bio'] as String?,
      membersCount: (json['members_count'] as num?)?.toInt(),
      onlineCount: (json['online_count'] as num?)?.toInt(),
      commonChatsCount: (json['common_chats_count'] as num?)?.toInt(),
      canPin: (json['can_pin'] as bool?) ?? false,
    );
  }
}

class BotCallbackNotice {
  const BotCallbackNotice({this.message, this.alert = false, this.url});
  final String? message;
  final bool alert;
  final String? url;
}

class MessageMedia {
  const MessageMedia({
    required this.kind,
    this.docId,
    this.localPath,
    this.animPath,
    this.thumbPath,
    this.fileName,
    this.mimeType,
    this.emoji,
    this.isAnimated = false,
    this.isVideoSticker = false,
    this.width,
    this.height,
    this.sizeBytes,
    this.durationSecs,
    this.url,
    this.title,
    this.roundMessage = false,
    this.isVoice = false,
    this.pollQuestion,
    this.pollOptions = const [],
    this.pollTotalVoters = 0,
    this.pollClosed = false,
    this.pollQuiz = false,
    this.pollMultipleChoice = false,
    this.pollSolution,
    this.contactPhone,
    this.contactName,
    this.contactUserId,
    this.lat,
    this.lon,
    this.geoAddress,
    this.diceEmoticon,
    this.diceValue,
  });

  final String kind;
  final int? docId;
  final String? localPath;
  final String? animPath;
  final String? thumbPath;
  final String? fileName;
  final String? mimeType;
  final String? emoji;
  final bool isAnimated;
  final bool isVideoSticker;
  final int? width;
  final int? height;
  final int? sizeBytes;
  final int? durationSecs;
  final String? url;
  final String? title;
  final bool roundMessage;
  final bool isVoice;
  final String? pollQuestion;
  final List<PollOption> pollOptions;
  final int pollTotalVoters;
  final bool pollClosed;
  final bool pollQuiz;
  final bool pollMultipleChoice;
  final String? pollSolution;
  final String? contactPhone;
  final String? contactName;
  final int? contactUserId;
  final double? lat;
  final double? lon;
  final String? geoAddress;
  final String? diceEmoticon;
  final int? diceValue;

  bool get isNone => kind == 'None';
  bool get isPhoto => kind == 'Photo';
  bool get isVideo => kind == 'Video';
  bool get isRoundVideo => kind == 'Video' && roundMessage;
  bool get isAudio => kind == 'Audio';
  bool get isVoiceNote => kind == 'Audio' && isVoice;
  bool get isSticker => kind == 'Sticker';
  bool get isWebPage => kind == 'WebPage';
  bool get isPoll => kind == 'Poll';
  bool get isContact => kind == 'Contact';
  bool get isGeo => kind == 'Geo';
  bool get isDice => kind == 'Dice';
  bool get isImageDocument =>
      kind == 'Document' && (mimeType?.startsWith('image/') ?? false);

  MessageMedia copyWith({
    String? localPath,
    String? animPath,
    String? thumbPath,
    int? width,
    int? height,
  }) {
    return MessageMedia(
      kind: kind,
      docId: docId,
      localPath: localPath ?? this.localPath,
      animPath: animPath ?? this.animPath,
      thumbPath: thumbPath ?? this.thumbPath,
      fileName: fileName,
      mimeType: mimeType,
      emoji: emoji,
      isAnimated: isAnimated,
      isVideoSticker: isVideoSticker,
      width: width ?? this.width,
      height: height ?? this.height,
      sizeBytes: sizeBytes,
      durationSecs: durationSecs,
      url: url,
      title: title,
      roundMessage: roundMessage,
      isVoice: isVoice,
      pollQuestion: pollQuestion,
      pollOptions: pollOptions,
      pollTotalVoters: pollTotalVoters,
      pollClosed: pollClosed,
      pollQuiz: pollQuiz,
      pollMultipleChoice: pollMultipleChoice,
      pollSolution: pollSolution,
      contactPhone: contactPhone,
      contactName: contactName,
      contactUserId: contactUserId,
      lat: lat,
      lon: lon,
      geoAddress: geoAddress,
      diceEmoticon: diceEmoticon,
      diceValue: diceValue,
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
      final first = (data['first_name'] as String?) ?? '';
      final last = (data['last_name'] as String?) ?? '';
      final fullName = '$first $last'.trim();
      final latE6 = (data['lat_e6'] as num?)?.toInt();
      final lonE6 = (data['lon_e6'] as num?)?.toInt();
      return MessageMedia(
        kind: kind,
        docId: (data['doc_id'] as num?)?.toInt(),
        localPath: data['local_path'] as String?,
        animPath: data['anim_path'] as String?,
        thumbPath: data['thumb_path'] as String?,
        fileName: data['file_name'] as String?,
        mimeType: data['mime_type'] as String?,
        emoji: data['emoji'] as String?,
        isAnimated: (data['is_animated'] as bool?) ?? false,
        isVideoSticker: (data['is_video'] as bool?) ?? false,
        width: (data['width'] as num?)?.toInt(),
        height: (data['height'] as num?)?.toInt(),
        sizeBytes: (data['size_bytes'] as num?)?.toInt(),
        durationSecs: (data['duration_secs'] as num?)?.toInt(),
        url: data['url'] as String?,
        title: data['title'] as String?,
        roundMessage: (data['round_message'] as bool?) ?? false,
        isVoice: (data['is_voice'] as bool?) ?? false,
        pollQuestion: data['question'] as String?,
        pollOptions: (data['options'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(PollOption.fromJson)
            .toList(),
        pollTotalVoters: (data['total_voters'] as num?)?.toInt() ?? 0,
        pollClosed: (data['closed'] as bool?) ?? false,
        pollQuiz: (data['quiz'] as bool?) ?? false,
        pollMultipleChoice: (data['multiple_choice'] as bool?) ?? false,
        pollSolution: data['solution'] as String?,
        contactPhone: data['phone'] as String?,
        contactName: fullName.isEmpty ? null : fullName,
        contactUserId: (data['user_id'] as num?)?.toInt(),
        lat: latE6 != null ? latE6 / 1000000.0 : null,
        lon: lonE6 != null ? lonE6 / 1000000.0 : null,
        geoAddress: data['address'] as String?,
        diceEmoticon: data['emoticon'] as String?,
        diceValue: (data['value'] as num?)?.toInt(),
      );
    }
    return const MessageMedia(kind: 'None');
  }
}

class CallEndpoint {
  const CallEndpoint({
    required this.id,
    required this.ip,
    required this.port,
    required this.isWebrtc,
    required this.turn,
    required this.stun,
    required this.username,
  });

  final int id;
  final String ip;
  final int port;
  final bool isWebrtc;
  final bool turn;
  final bool stun;
  final String username;

  factory CallEndpoint.fromJson(Map<String, dynamic> json) {
    return CallEndpoint(
      id: (json['id'] as num?)?.toInt() ?? 0,
      ip: (json['ip'] as String?) ?? '',
      port: (json['port'] as num?)?.toInt() ?? 0,
      isWebrtc: (json['is_webrtc'] as bool?) ?? false,
      turn: (json['turn'] as bool?) ?? false,
      stun: (json['stun'] as bool?) ?? false,
      username: (json['username'] as String?) ?? '',
    );
  }
}

class ActiveCallState {
  const ActiveCallState({
    required this.callId,
    required this.accessHash,
    required this.peerId,
    required this.peerTitle,
    required this.video,
    required this.phase,
    this.detail,
    this.incoming = false,
    this.emojis = const [],
    this.endpoints = const [],
  });

  final int callId;
  final int accessHash;
  final int peerId;
  final String peerTitle;
  final bool video;
  final String phase;
  final String? detail;
  final bool incoming;
  final List<String> emojis;
  final List<CallEndpoint> endpoints;

  bool get isEnded => phase == 'Ended' || phase == 'Failed';
  bool get isIncomingRinging => incoming && phase == 'Incoming';
}

class SecretChatSummary {
  const SecretChatSummary({
    required this.id,
    required this.accessHash,
    required this.peerId,
    required this.peerTitle,
    this.avatarPath,
    required this.state,
    required this.isCreator,
    required this.keyFingerprint,
    required this.keyVisualHex,
    required this.keyEmojis,
    required this.ttlSecs,
    required this.lastMessageText,
    required this.lastMessageDate,
  });

  final int id;
  final int accessHash;
  final int peerId;
  final String peerTitle;
  final String? avatarPath;
  final String state;
  final bool isCreator;
  final int keyFingerprint;
  final String keyVisualHex;
  final List<String> keyEmojis;
  final int ttlSecs;
  final String lastMessageText;
  final int lastMessageDate;

  bool get isActive => state == 'Active';
  bool get isRequested => state == 'Requested';
  bool get isWaiting => state == 'Waiting';
  bool get isDiscarded => state == 'Discarded';

  factory SecretChatSummary.fromJson(Map<String, dynamic> json) {
    return SecretChatSummary(
      id: (json['id'] as num?)?.toInt() ?? 0,
      accessHash: (json['access_hash'] as num?)?.toInt() ?? 0,
      peerId: (json['peer_id'] as num?)?.toInt() ?? 0,
      peerTitle: (json['peer_title'] as String?) ?? 'Secret Chat',
      avatarPath: json['avatar_path'] as String?,
      state: (json['state'] as String?) ?? 'Waiting',
      isCreator: (json['is_creator'] as bool?) ?? false,
      keyFingerprint: (json['key_fingerprint'] as num?)?.toInt() ?? 0,
      keyVisualHex: (json['key_visual_hex'] as String?) ?? '',
      keyEmojis: (json['key_emojis'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      ttlSecs: (json['ttl_secs'] as num?)?.toInt() ?? 0,
      lastMessageText: (json['last_message_text'] as String?) ?? '',
      lastMessageDate: (json['last_message_date'] as num?)?.toInt() ?? 0,
    );
  }
}

class SecretMessage {
  const SecretMessage({
    required this.id,
    required this.secretChatId,
    required this.outgoing,
    required this.text,
    required this.date,
    required this.ttlSecs,
    required this.isService,
  });

  final int id;
  final int secretChatId;
  final bool outgoing;
  final String text;
  final int date;
  final int ttlSecs;
  final bool isService;

  factory SecretMessage.fromJson(Map<String, dynamic> json) {
    return SecretMessage(
      id: (json['id'] as num?)?.toInt() ?? 0,
      secretChatId: (json['secret_chat_id'] as num?)?.toInt() ?? 0,
      outgoing: (json['outgoing'] as bool?) ?? false,
      text: (json['text'] as String?) ?? '',
      date: (json['date'] as num?)?.toInt() ?? 0,
      ttlSecs: (json['ttl_secs'] as num?)?.toInt() ?? 0,
      isService: (json['is_service'] as bool?) ?? false,
    );
  }
}

class WebAppOpenedNotice {
  const WebAppOpenedNotice({
    this.queryId,
    required this.url,
    required this.botTitle,
    required this.botPeerId,
  });

  final int? queryId;
  final String url;
  final String botTitle;
  final int botPeerId;
}

class CloudThemeItem {
  const CloudThemeItem({
    required this.id,
    required this.slug,
    required this.title,
    this.emoticon,
    required this.isDark,
    required this.accentArgb,
    this.outboxAccentArgb,
    this.messageColors = const [],
    this.wallpaperColors = const [],
  });

  final int id;
  final String slug;
  final String title;
  final String? emoticon;
  final bool isDark;
  final int accentArgb;
  final int? outboxAccentArgb;
  final List<int> messageColors;
  final List<int> wallpaperColors;

  factory CloudThemeItem.fromJson(Map<String, dynamic> json) {
    return CloudThemeItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      slug: (json['slug'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'Theme',
      emoticon: json['emoticon'] as String?,
      isDark: (json['is_dark'] as bool?) ?? false,
      accentArgb: (json['accent_argb'] as num?)?.toInt() ?? 0xFF007AFF,
      outboxAccentArgb: (json['outbox_accent_argb'] as num?)?.toInt(),
      messageColors: (json['message_colors'] as List<dynamic>? ?? const [])
          .map((e) => (e as num).toInt())
          .toList(),
      wallpaperColors: (json['wallpaper_colors'] as List<dynamic>? ?? const [])
          .map((e) => (e as num).toInt())
          .toList(),
    );
  }
}

class CloudWallpaperItem {
  const CloudWallpaperItem({
    required this.id,
    required this.slug,
    required this.isDark,
    required this.colors,
    this.emoticon,
  });

  final int id;
  final String slug;
  final bool isDark;
  final List<int> colors;
  final String? emoticon;

  factory CloudWallpaperItem.fromJson(Map<String, dynamic> json) {
    return CloudWallpaperItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      slug: (json['slug'] as String?) ?? '',
      isDark: (json['is_dark'] as bool?) ?? false,
      colors: (json['colors'] as List<dynamic>? ?? const [])
          .map((e) => (e as num).toInt())
          .toList(),
      emoticon: json['emoticon'] as String?,
    );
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
    this.entities = const [],
    this.inlineKeyboard = const [],
    this.groupedId,
    this.scheduled = false,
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
  final List<TextEntity> entities;
  final List<List<InlineButton>> inlineKeyboard;
  final int? groupedId;
  final bool scheduled;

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
      entities: entities,
      inlineKeyboard: inlineKeyboard,
      groupedId: groupedId,
      scheduled: scheduled,
    );
  }

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final reactionsRaw = json['reactions'] as List<dynamic>? ?? const [];
    final entitiesRaw = json['entities'] as List<dynamic>? ?? const [];
    final kbRaw = json['inline_keyboard'] as List<dynamic>? ?? const [];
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
      entities: entitiesRaw
          .whereType<Map<String, dynamic>>()
          .map(TextEntity.fromJson)
          .toList(),
      inlineKeyboard: kbRaw
          .whereType<List<dynamic>>()
          .map(
            (row) => row
                .whereType<Map<String, dynamic>>()
                .map(InlineButton.fromJson)
                .toList(),
          )
          .where((row) => row.isNotEmpty)
          .toList(),
      groupedId: (json['grouped_id'] as num?)?.toInt(),
      scheduled: (json['scheduled'] as bool?) ?? false,
    );
  }
}

class StickerItem {
  const StickerItem({
    required this.docId,
    required this.accessHash,
    required this.fileReference,
    required this.emoji,
    required this.isAnimated,
    required this.isVideo,
    this.localPath,
    this.animPath,
  });

  final int docId;
  final int accessHash;
  final List<int> fileReference;
  final String emoji;
  final bool isAnimated;
  final bool isVideo;
  final String? localPath;
  final String? animPath;

  StickerItem copyWith({String? localPath, String? animPath}) {
    return StickerItem(
      docId: docId,
      accessHash: accessHash,
      fileReference: fileReference,
      emoji: emoji,
      isAnimated: isAnimated,
      isVideo: isVideo,
      localPath: localPath ?? this.localPath,
      animPath: animPath ?? this.animPath,
    );
  }

  Map<String, dynamic> toRustJson() => {
        'doc_id': docId,
        'access_hash': accessHash,
        'file_reference': fileReference,
        'emoji': emoji,
        'is_animated': isAnimated,
        'is_video': isVideo,
        'local_path': localPath,
        'anim_path': animPath,
      };

  factory StickerItem.fromJson(Map<String, dynamic> json) {
    final refRaw = json['file_reference'] as List<dynamic>? ?? const [];
    return StickerItem(
      docId: (json['doc_id'] as num?)?.toInt() ?? 0,
      accessHash: (json['access_hash'] as num?)?.toInt() ?? 0,
      fileReference: refRaw.map((e) => (e as num).toInt()).toList(),
      emoji: (json['emoji'] as String?) ?? '😊',
      isAnimated: (json['is_animated'] as bool?) ?? false,
      isVideo: (json['is_video'] as bool?) ?? false,
      localPath: json['local_path'] as String?,
      animPath: json['anim_path'] as String?,
    );
  }
}

class CustomEmojiAsset {
  const CustomEmojiAsset({
    required this.docId,
    this.pngPath,
    this.animPath,
    this.isAnimated = false,
    this.isVideo = false,
  });

  final int docId;
  final String? pngPath;
  final String? animPath;
  final bool isAnimated;
  final bool isVideo;

  factory CustomEmojiAsset.fromJson(Map<String, dynamic> json) {
    return CustomEmojiAsset(
      docId: (json['doc_id'] as num?)?.toInt() ?? 0,
      pngPath: json['png_path'] as String?,
      animPath: json['anim_path'] as String?,
      isAnimated: (json['is_animated'] as bool?) ?? false,
      isVideo: (json['is_video'] as bool?) ?? false,
    );
  }
}

class StoryItem {
  const StoryItem({
    required this.id,
    required this.peerId,
    required this.date,
    required this.expireDate,
    required this.caption,
    required this.isVideo,
    required this.durationSecs,
    this.mediaPath,
    this.thumbPath,
    required this.seen,
    required this.viewsCount,
    required this.reactionsCount,
    this.myReaction,
  });

  final int id;
  final int peerId;
  final int date;
  final int expireDate;
  final String caption;
  final bool isVideo;
  final int durationSecs;
  final String? mediaPath;
  final String? thumbPath;
  final bool seen;
  final int viewsCount;
  final int reactionsCount;
  final String? myReaction;

  StoryItem copyWith({
    String? mediaPath,
    bool? seen,
    String? myReaction,
    bool clearMyReaction = false,
  }) {
    return StoryItem(
      id: id,
      peerId: peerId,
      date: date,
      expireDate: expireDate,
      caption: caption,
      isVideo: isVideo,
      durationSecs: durationSecs,
      mediaPath: mediaPath ?? this.mediaPath,
      thumbPath: thumbPath,
      seen: seen ?? this.seen,
      viewsCount: viewsCount,
      reactionsCount: reactionsCount,
      myReaction: clearMyReaction ? null : (myReaction ?? this.myReaction),
    );
  }

  factory StoryItem.fromJson(Map<String, dynamic> json) {
    return StoryItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      peerId: (json['peer_id'] as num?)?.toInt() ?? 0,
      date: (json['date'] as num?)?.toInt() ?? 0,
      expireDate: (json['expire_date'] as num?)?.toInt() ?? 0,
      caption: (json['caption'] as String?) ?? '',
      isVideo: (json['is_video'] as bool?) ?? false,
      durationSecs: (json['duration_secs'] as num?)?.toInt() ?? 0,
      mediaPath: json['media_path'] as String?,
      thumbPath: json['thumb_path'] as String?,
      seen: (json['seen'] as bool?) ?? false,
      viewsCount: (json['views_count'] as num?)?.toInt() ?? 0,
      reactionsCount: (json['reactions_count'] as num?)?.toInt() ?? 0,
      myReaction: json['my_reaction'] as String?,
    );
  }
}

class PeerStoriesSummary {
  const PeerStoriesSummary({
    required this.peerId,
    required this.title,
    this.avatarPath,
    required this.maxReadId,
    required this.hasUnread,
    required this.stories,
  });

  final int peerId;
  final String title;
  final String? avatarPath;
  final int maxReadId;
  final bool hasUnread;
  final List<StoryItem> stories;

  PeerStoriesSummary copyWith({
    String? avatarPath,
    int? maxReadId,
    bool? hasUnread,
    List<StoryItem>? stories,
  }) {
    return PeerStoriesSummary(
      peerId: peerId,
      title: title,
      avatarPath: avatarPath ?? this.avatarPath,
      maxReadId: maxReadId ?? this.maxReadId,
      hasUnread: hasUnread ?? this.hasUnread,
      stories: stories ?? this.stories,
    );
  }

  factory PeerStoriesSummary.fromJson(Map<String, dynamic> json) {
    return PeerStoriesSummary(
      peerId: (json['peer_id'] as num?)?.toInt() ?? 0,
      title: (json['title'] as String?) ?? 'Story',
      avatarPath: json['avatar_path'] as String?,
      maxReadId: (json['max_read_id'] as num?)?.toInt() ?? 0,
      hasUnread: (json['has_unread'] as bool?) ?? false,
      stories: (json['stories'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(StoryItem.fromJson)
          .toList(),
    );
  }
}

class AccountSlot {
  const AccountSlot({
    required this.slotId,
    required this.userId,
    required this.name,
    this.username,
    this.phone,
    this.avatarPath,
    required this.active,
  });

  final int slotId;
  final int userId;
  final String name;
  final String? username;
  final String? phone;
  final String? avatarPath;
  final bool active;

  factory AccountSlot.fromJson(Map<String, dynamic> json) {
    return AccountSlot(
      slotId: (json['slot_id'] as num?)?.toInt() ?? 0,
      userId: (json['user_id'] as num?)?.toInt() ?? 0,
      name: (json['name'] as String?) ?? 'Account',
      username: json['username'] as String?,
      phone: json['phone'] as String?,
      avatarPath: json['avatar_path'] as String?,
      active: (json['active'] as bool?) ?? false,
    );
  }
}

class FolderEditRequest {
  const FolderEditRequest({
    this.id,
    required this.title,
    this.emoticon,
    this.contacts = false,
    this.nonContacts = false,
    this.groups = false,
    this.broadcasts = false,
    this.bots = false,
    this.excludeMuted = false,
    this.excludeRead = false,
    this.excludeArchived = false,
    this.includePeerIds = const [],
    this.excludePeerIds = const [],
    this.pinnedPeerIds = const [],
  });

  final int? id;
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
  final List<int> includePeerIds;
  final List<int> excludePeerIds;
  final List<int> pinnedPeerIds;

  Map<String, dynamic> toRustJson() => {
        'id': id,
        'title': title,
        'emoticon': emoticon,
        'contacts': contacts,
        'non_contacts': nonContacts,
        'groups': groups,
        'broadcasts': broadcasts,
        'bots': bots,
        'exclude_muted': excludeMuted,
        'exclude_read': excludeRead,
        'exclude_archived': excludeArchived,
        'include_peer_ids': includePeerIds,
        'exclude_peer_ids': excludePeerIds,
        'pinned_peer_ids': pinnedPeerIds,
      };
}

class StickerPack {
  const StickerPack({
    required this.id,
    required this.title,
    required this.shortName,
    required this.stickers,
  });

  final int id;
  final String title;
  final String shortName;
  final List<StickerItem> stickers;

  StickerPack copyWith({List<StickerItem>? stickers}) {
    return StickerPack(
      id: id,
      title: title,
      shortName: shortName,
      stickers: stickers ?? this.stickers,
    );
  }

  factory StickerPack.fromJson(Map<String, dynamic> json) {
    final raw = json['stickers'] as List<dynamic>? ?? const [];
    return StickerPack(
      id: (json['id'] as num?)?.toInt() ?? 0,
      title: (json['title'] as String?) ?? 'Stickers',
      shortName: (json['short_name'] as String?) ?? '',
      stickers: raw
          .map((e) => StickerItem.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class ContactItem {
  const ContactItem({
    required this.peerId,
    required this.title,
    this.username,
    this.phone,
    required this.online,
    this.avatarPath,
  });

  final int peerId;
  final String title;
  final String? username;
  final String? phone;
  final bool online;
  final String? avatarPath;

  ContactItem copyWith({String? avatarPath}) {
    return ContactItem(
      peerId: peerId,
      title: title,
      username: username,
      phone: phone,
      online: online,
      avatarPath: avatarPath ?? this.avatarPath,
    );
  }

  factory ContactItem.fromJson(Map<String, dynamic> json) {
    return ContactItem(
      peerId: (json['peer_id'] as num?)?.toInt() ?? 0,
      title: (json['title'] as String?) ?? 'Contact',
      username: json['username'] as String?,
      phone: json['phone'] as String?,
      online: (json['online'] as bool?) ?? false,
      avatarPath: json['avatar_path'] as String?,
    );
  }
}

class CallRecord {
  const CallRecord({
    required this.msgId,
    required this.peerId,
    required this.peerTitle,
    required this.outgoing,
    required this.video,
    required this.missed,
    this.durationSecs,
    required this.date,
  });

  final int msgId;
  final int peerId;
  final String peerTitle;
  final bool outgoing;
  final bool video;
  final bool missed;
  final int? durationSecs;
  final int date;

  factory CallRecord.fromJson(Map<String, dynamic> json) {
    return CallRecord(
      msgId: (json['msg_id'] as num?)?.toInt() ?? 0,
      peerId: (json['peer_id'] as num?)?.toInt() ?? 0,
      peerTitle: (json['peer_title'] as String?) ?? 'Call',
      outgoing: (json['outgoing'] as bool?) ?? false,
      video: (json['video'] as bool?) ?? false,
      missed: (json['missed'] as bool?) ?? false,
      durationSecs: (json['duration_secs'] as num?)?.toInt(),
      date: (json['date'] as num?)?.toInt() ?? 0,
    );
  }
}

class ActiveSessionInfo {
  const ActiveSessionInfo({
    required this.hash,
    required this.deviceModel,
    required this.platform,
    required this.systemVersion,
    required this.appName,
    required this.appVersion,
    required this.country,
    required this.ip,
    required this.dateActive,
    required this.current,
  });

  final int hash;
  final String deviceModel;
  final String platform;
  final String systemVersion;
  final String appName;
  final String appVersion;
  final String country;
  final String ip;
  final int dateActive;
  final bool current;

  factory ActiveSessionInfo.fromJson(Map<String, dynamic> json) {
    return ActiveSessionInfo(
      hash: (json['hash'] as num?)?.toInt() ?? 0,
      deviceModel: (json['device_model'] as String?) ?? 'Unknown device',
      platform: (json['platform'] as String?) ?? '',
      systemVersion: (json['system_version'] as String?) ?? '',
      appName: (json['app_name'] as String?) ?? 'Telegram',
      appVersion: (json['app_version'] as String?) ?? '',
      country: (json['country'] as String?) ?? '',
      ip: (json['ip'] as String?) ?? '',
      dateActive: (json['date_active'] as num?)?.toInt() ?? 0,
      current: (json['current'] as bool?) ?? false,
    );
  }
}

class SharedLink {
  const SharedLink({
    required this.msgId,
    required this.url,
    required this.snippet,
    required this.date,
  });

  final int msgId;
  final String url;
  final String snippet;
  final int date;

  factory SharedLink.fromJson(Map<String, dynamic> json) {
    return SharedLink(
      msgId: (json['msg_id'] as num?)?.toInt() ?? 0,
      url: (json['url'] as String?) ?? '',
      snippet: (json['snippet'] as String?) ?? '',
      date: (json['date'] as num?)?.toInt() ?? 0,
    );
  }
}

class CreatedChatNotice {
  const CreatedChatNotice({required this.chatId, required this.title});
  final int chatId;
  final String title;
}

class ToastNotice {
  const ToastNotice({required this.message, required this.isError});
  final String message;
  final bool isError;
}
