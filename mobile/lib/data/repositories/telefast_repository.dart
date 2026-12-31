import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../domain/models/telefast_models.dart';
import '../../ui/core/widgets/avatar_view.dart';
import '../services/telefast_ffi_service.dart';

/// Single source of truth for TeleFast Mobile state, consuming events from
/// `telefast-core` over `dart:ffi` and exposing clean reactive state to Views.
class TeleFastRepository extends ChangeNotifier {
  TeleFastRepository({TeleFastFfiService? ffiService})
      : _ffi = ffiService ?? TeleFastFfiService();

  final TeleFastFfiService _ffi;
  StreamSubscription<Map<String, dynamic>>? _sub;
  File? _tweaksPrefsFile;
  File? _recentSearchesFile;
  Timer? _notifyCoalescer;
  bool _disposed = false;

  bool _initialized = false;
  bool get initialized => _initialized;

  String? _bootError;
  String? get bootError => _bootError;

  String _coreVersion = '0.3.0';
  String get coreVersion => _coreVersion;

  AuthState _authState = const AuthConnecting();
  AuthState get authState => _authState;

  AccountInfo? _account;
  AccountInfo? get account => _account;

  UserSettings _settings = const UserSettings();
  UserSettings get settings => _settings;

  TeleFastTweaks _tweaks = const TeleFastTweaks();
  TeleFastTweaks get tweaks => _tweaks;

  TeleFastThemeMode get themeMode => _settings.themeMode;
  AccentOverrideChoice get accentOverride => _settings.accentOverride;
  bool get autoDownloadMedia => _settings.autoDownloadMedia;

  final List<DialogSummary> _dialogs = [];
  List<DialogSummary> get dialogs => List.unmodifiable(_dialogs);

  final List<ChatFolder> _folders = [];
  List<ChatFolder> get folders => List.unmodifiable(_folders);

  final Map<int, List<ForumTopic>> _topicsByChat = {};
  final Map<String, List<ChatMessage>> _messagesByThread = {};
  final Map<String, bool> _hasMoreByThread = {};
  final Map<int, ChatMessage?> _pinnedByChat = {};
  final Map<int, List<ChatMessage>> _pinnedListByChat = {};
  final Map<int, List<SharedLink>> _linksByChat = {};
  final Map<int, PeerFullInfo> _fullInfoByPeer = {};
  final Map<int, String> _draftsByChat = {};
  final Map<int, CustomEmojiAsset> _customEmojis = {};
  final Set<int> _requestedCustomEmojis = {};
  final Map<int, List<ChatMessage>> _scheduledByChat = {};
  final List<PeerStoriesSummary> _stories = [];
  final List<AccountSlot> _accounts = [];
  int _activeSlotId = 0;
  final List<SecretChatSummary> _secretChats = [];
  final Map<int, List<SecretMessage>> _secretMessagesByChat = {};
  final List<CloudThemeItem> _cloudThemes = [];
  final List<CloudWallpaperItem> _cloudWallpapers = [];
  CloudThemeItem? _activeCloudTheme;
  final Set<int> _requestedAvatars = {};
  final Set<String> _requestedPreviews = {};

  final List<StickerItem> _favoriteStickers = [];
  final List<StickerItem> _recentStickers = [];
  final List<StickerPack> _stickerPacks = [];

  List<StickerItem> get favoriteStickers => List.unmodifiable(_favoriteStickers);
  List<StickerItem> get recentStickers => List.unmodifiable(_recentStickers);
  List<StickerPack> get stickerPacks => List.unmodifiable(_stickerPacks);

  final List<ContactItem> _contacts = [];
  List<ContactItem> get contacts => List.unmodifiable(_contacts);
  bool _loadingContacts = false;
  bool get loadingContacts => _loadingContacts;

  final List<CallRecord> _calls = [];
  List<CallRecord> get calls => List.unmodifiable(_calls);
  bool _loadingCalls = false;
  bool get loadingCalls => _loadingCalls;

  final List<ActiveSessionInfo> _sessions = [];
  List<ActiveSessionInfo> get sessions => List.unmodifiable(_sessions);
  bool _loadingSessions = false;
  bool get loadingSessions => _loadingSessions;

  bool _pendingContactsLoad = false;
  bool _pendingCallsLoad = false;
  bool _pendingSessionsLoad = false;

  ActiveCallState? _activeCall;
  ActiveCallState? get activeCall => _activeCall;

  int? _activeChatId;
  int? get activeChatId => _activeChatId;

  DateTime? _lastTypingSent;

  final List<DialogSummary> _recentSearchedChats = [];
  List<DialogSummary> get recentSearchedChats =>
      List.unmodifiable(_recentSearchedChats);

  final Map<int, DialogSummary> _transientPeers = {};

  final List<DialogSummary> _globalSearchPeers = [];
  final List<ChatMessage> _globalSearchMessages = [];
  List<DialogSummary> get globalSearchPeers =>
      List.unmodifiable(_globalSearchPeers);
  List<ChatMessage> get globalSearchMessages =>
      List.unmodifiable(_globalSearchMessages);
  bool _globalSearchLoading = false;
  bool get globalSearchLoading => _globalSearchLoading;
  String _globalSearchQuery = '';
  String get globalSearchQuery => _globalSearchQuery;
  String _globalSearchFilter = 'all';
  String get globalSearchFilter => _globalSearchFilter;

  final StreamController<ToastNotice> _toastController =
      StreamController<ToastNotice>.broadcast();
  Stream<ToastNotice> get toasts => _toastController.stream;

  final StreamController<CreatedChatNotice> _chatCreatedController =
      StreamController<CreatedChatNotice>.broadcast();
  Stream<CreatedChatNotice> get chatCreated => _chatCreatedController.stream;

  final StreamController<JumpToMessageNotice> _jumpToMessageController =
      StreamController<JumpToMessageNotice>.broadcast();
  Stream<JumpToMessageNotice> get jumpToMessage =>
      _jumpToMessageController.stream;

  final StreamController<BotCallbackNotice> _botCallbackController =
      StreamController<BotCallbackNotice>.broadcast();
  Stream<BotCallbackNotice> get botCallbacks => _botCallbackController.stream;

  final StreamController<WebAppOpenedNotice> _webAppOpenedController =
      StreamController<WebAppOpenedNotice>.broadcast();
  Stream<WebAppOpenedNotice> get webAppsOpened =>
      _webAppOpenedController.stream;

  List<SecretChatSummary> get secretChats => List.unmodifiable(_secretChats);
  List<SecretMessage> secretMessagesFor(int secretChatId) =>
      List.unmodifiable(_secretMessagesByChat[secretChatId] ?? const []);
  SecretChatSummary? secretChatById(int secretChatId) {
    for (final c in _secretChats) {
      if (c.id == secretChatId) return c;
    }
    return null;
  }

  List<CloudThemeItem> get cloudThemes => List.unmodifiable(_cloudThemes);
  List<CloudWallpaperItem> get cloudWallpapers =>
      List.unmodifiable(_cloudWallpapers);
  CloudThemeItem? get activeCloudTheme => _activeCloudTheme;

  PeerFullInfo? peerFullInfoFor(int peerId) => _fullInfoByPeer[peerId];

  CustomEmojiAsset? customEmojiFor(int docId) => _customEmojis[docId];

  List<ChatMessage> scheduledMessagesFor(int chatId) =>
      List.unmodifiable(_scheduledByChat[chatId] ?? const []);

  List<PeerStoriesSummary> get stories => List.unmodifiable(_stories);

  List<AccountSlot> get accounts => List.unmodifiable(_accounts);
  int get activeSlotId => _activeSlotId;

  void requestCustomEmojis(Iterable<int> docIds) {
    final missing = <int>[];
    for (final id in docIds) {
      if (!_customEmojis.containsKey(id) && _requestedCustomEmojis.add(id)) {
        missing.add(id);
      }
    }
    if (missing.isNotEmpty) {
      _safeSend('LoadCustomEmojis', {'document_ids': missing});
    }
  }

  void _scheduleNotify() {
    if (_disposed) return;
    if (_notifyCoalescer?.isActive ?? false) return;
    _notifyCoalescer = Timer(const Duration(milliseconds: 24), () {
      if (!_disposed) notifyListeners();
    });
  }

  String _threadKey(int chatId, int? topicId) => '${chatId}_${topicId ?? 0}';

  List<ChatMessage> messagesFor(int chatId, {int? topicId}) =>
      List.unmodifiable(_messagesByThread[_threadKey(chatId, topicId)] ?? const []);

  bool hasMoreMessages(int chatId, {int? topicId}) =>
      _hasMoreByThread[_threadKey(chatId, topicId)] ?? true;

  List<ForumTopic> topicsFor(int chatId) =>
      List.unmodifiable(_topicsByChat[chatId] ?? const []);

  ChatMessage? pinnedMessageFor(int chatId) => _pinnedByChat[chatId];

  List<ChatMessage> pinnedMessagesFor(int chatId) {
    final list = _pinnedListByChat[chatId];
    if (list != null && list.isNotEmpty) return List.unmodifiable(list);
    final single = _pinnedByChat[chatId];
    return single != null ? List.unmodifiable([single]) : const [];
  }

  void loadPinnedMessages(int chatId) {
    _safeSend('LoadPinnedMessages', {'chat_id': chatId});
  }

  List<SharedLink> sharedLinksFor(int chatId) =>
      List.unmodifiable(_linksByChat[chatId] ?? const []);

  String draftFor(int chatId) => _draftsByChat[chatId] ?? '';

  void setDraft(int chatId, String text) {
    final trimmed = text.trim();
    final prev = _draftsByChat[chatId] ?? '';
    if (trimmed == prev) return;
    if (trimmed.isEmpty) {
      _draftsByChat.remove(chatId);
    } else {
      _draftsByChat[chatId] = text;
    }
    notifyListeners();
  }

  /// Total unread chats badge count for the bottom tab bar (respects ignoreMutedCount).
  int get totalUnreadBadgeCount {
    var count = 0;
    for (final d in _dialogs) {
      if (d.archived || d.unreadCount <= 0) continue;
      if (_tweaks.ignoreMutedCount && d.muted) continue;
      count += 1;
    }
    return count;
  }

  DialogSummary? dialogById(int peerId) {
    for (final d in _dialogs) {
      if (d.peerId == peerId) return d;
    }
    return _transientPeers[peerId];
  }

  Future<void> bootstrap({int apiId = 0, String apiHash = ''}) async {
    if (_initialized) return;
    try {
      final supportDir = await getApplicationSupportDirectory();
      final cacheDir = await getTemporaryDirectory();

      final configPath = '${supportDir.path}/config';
      final dataPath = '${supportDir.path}/data';
      final cachePath = '${cacheDir.path}/telefast_cache';
      final downloadsPath = '${supportDir.path}/downloads';

      for (final p in [configPath, dataPath, cachePath, downloadsPath]) {
        await Directory(p).create(recursive: true);
      }

      _tweaksPrefsFile = File('$configPath/telefast_tweaks.json');
      if (await _tweaksPrefsFile!.exists()) {
        try {
          final decoded = jsonDecode(await _tweaksPrefsFile!.readAsString());
          if (decoded is Map<String, dynamic>) {
            _tweaks = TeleFastTweaks.fromJson(decoded);
          }
        } catch (_) {
          // Keep default TeleFastTweaks on corrupt JSON.
        }
      }

      _recentSearchesFile = File('$configPath/recent_searches.json');
      if (await _recentSearchesFile!.exists()) {
        try {
          final decoded =
              jsonDecode(await _recentSearchesFile!.readAsString());
          if (decoded is List) {
            _recentSearchedChats
              ..clear()
              ..addAll(
                decoded
                    .whereType<Map<String, dynamic>>()
                    .map(DialogSummary.fromJson)
                    .take(15),
              );
          }
        } catch (_) {
          // Ignore corrupt recent searches cache.
        }
      }

      _coreVersion = _ffi.coreVersion();
      _sub = _ffi.events.listen(_handleBackendEvent);
      await _ffi.initialize(
        configDir: configPath,
        dataDir: dataPath,
        cacheDir: cachePath,
        downloadsDir: downloadsPath,
        apiId: apiId,
        apiHash: apiHash,
      );
      _initialized = true;
      _bootError = null;
      notifyListeners();
    } catch (err) {
      _bootError = err.toString();
      notifyListeners();
    }
  }

  void updateSettings(UserSettings next) {
    _settings = next;
    _safeSend('SaveSettings', next.toRustJson());
    notifyListeners();
  }

  void updateTweaks(TeleFastTweaks next) {
    _tweaks = next;
    final file = _tweaksPrefsFile;
    if (file != null) {
      file.writeAsString(jsonEncode(next.toJson())).ignore();
    }
    notifyListeners();
  }

  /// Send a message's content directly to [toChatId] without a "Forwarded from" header.
  void sendWithoutQuote(int toChatId, ChatMessage msg, {int? topicId}) {
    final path = msg.media.localPath;
    if (path != null && path.isNotEmpty && File(path).existsSync()) {
      if (msg.media.isVoiceNote) {
        sendVoiceNote(
          toChatId,
          path,
          durationSecs: msg.media.durationSecs ?? 1,
          topicId: topicId,
        );
      } else if (msg.media.isVideo) {
        sendVideoNote(
          toChatId,
          path,
          durationSecs: msg.media.durationSecs ?? 5,
          roundMessage: msg.media.isRoundVideo,
          caption: msg.text,
          topicId: topicId,
        );
      } else {
        sendAttachment(toChatId, path, caption: msg.text, topicId: topicId);
      }
      return;
    }
    if (msg.text.trim().isNotEmpty) {
      sendText(toChatId, msg.text, topicId: topicId);
    }
  }

  /// Lightweight inline message translator (no API key required).
  Future<String?> translateText(String text, {String targetLang = 'es'}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
        'client': 'gtx',
        'sl': 'auto',
        'tl': targetLang,
        'dt': 't',
        'q': trimmed,
      });
      final req = await client.getUrl(uri);
      final res = await req.close();
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is List && decoded.isNotEmpty && decoded[0] is List) {
        final buf = StringBuffer();
        for (final seg in decoded[0] as List<dynamic>) {
          if (seg is List && seg.isNotEmpty && seg[0] is String) {
            buf.write(seg[0] as String);
          }
        }
        final out = buf.toString().trim();
        return out.isEmpty ? null : out;
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  void setThemeMode(TeleFastThemeMode mode) =>
      updateSettings(_settings.copyWith(themeMode: mode));

  void setAccentOverride(AccentOverrideChoice accent) =>
      updateSettings(_settings.copyWith(accentOverride: accent));

  void setAutoDownloadMedia(bool value) =>
      updateSettings(_settings.copyWith(autoDownloadMedia: value));

  // --- Auth Commands ---

  void switchToPhoneLogin() => _safeSend('SwitchToPhoneLogin');
  void switchToQrLogin() => _safeSend('SwitchToQrLogin');
  void refreshQr() => _safeSend('RefreshQr');

  void requestPhoneCode(String phone) =>
      _safeSend('RequestPhoneCode', {'phone': phone.trim()});

  void submitPhoneCode(String code) =>
      _safeSend('SubmitPhoneCode', {'code': code.trim()});

  void submit2FaPassword(String password) =>
      _safeSend('Submit2FaPassword', {'password': password});

  void signOut() {
    _dialogs.clear();
    _folders.clear();
    _topicsByChat.clear();
    _messagesByThread.clear();
    _pinnedByChat.clear();
    _pinnedListByChat.clear();
    _linksByChat.clear();
    _draftsByChat.clear();
    _requestedAvatars.clear();
    _requestedPreviews.clear();
    _contacts.clear();
    _calls.clear();
    _sessions.clear();
    _favoriteStickers.clear();
    _recentStickers.clear();
    _stickerPacks.clear();
    _account = null;
    _activeChatId = null;
    _authState = const AuthConnecting();
    _safeSend('SignOut');
    notifyListeners();
  }

  // --- Chat & Messaging Commands ---

  void selectChat(int chatId, {int? topicId}) {
    _activeChatId = chatId;
    _safeSend('SelectChat', {
      'chat_id': chatId,
      'topic_id': topicId,
      'auto_download': _settings.autoDownloadMedia,
    });
    if (_settings.autoMarkRead) {
      // Delay MarkAsRead slightly so it never races ahead of messages.getHistory on the MTProto socket.
      Future<void>.delayed(const Duration(milliseconds: 500), () {
        if (_activeChatId == chatId) {
          _safeSend('MarkAsRead', {'chat_id': chatId});
        }
      });
    }
    notifyListeners();
  }

  void loadForumTopics(int chatId) {
    _safeSend('LoadForumTopics', {'chat_id': chatId});
  }

  void clearActiveChat() {
    _activeChatId = null;
    _safeSend('ClearActiveChat');
  }

  void loadMoreMessages(int chatId, {int? topicId}) {
    final key = _threadKey(chatId, topicId);
    final list = _messagesByThread[key];
    if (list == null || list.isEmpty) return;
    if (!hasMoreMessages(chatId, topicId: topicId)) return;
    final oldestId = list.first.id;
    _safeSend('LoadMoreMessages', {
      'chat_id': chatId,
      'topic_id': topicId,
      'offset_id': oldestId,
      'auto_download': _settings.autoDownloadMedia,
    });
  }

  /// Fetch a 50-message window centered on [messageId] (for jumping to pinned messages,
  /// reply targets, or global search message results).
  void loadAroundMessage(int chatId, int messageId, {int? topicId}) {
    _safeSend('LoadAroundMessage', {
      'chat_id': chatId,
      'topic_id': topicId,
      'message_id': messageId,
      'auto_download': _settings.autoDownloadMedia,
    });
  }

  /// Run real Telegram MTProto Global Search (`contacts.search` + `messages.searchGlobal`).
  void runGlobalSearch(String query, String filter) {
    final trimmed = query.trim();
    final f = filter.trim().toLowerCase();
    _globalSearchQuery = trimmed;
    _globalSearchFilter = f;
    final wantsServer = trimmed.isNotEmpty ||
        f == 'media' ||
        f == 'links' ||
        f == 'files' ||
        f == 'music' ||
        f == 'voice';
    if (!wantsServer) {
      _globalSearchLoading = false;
      _globalSearchPeers.clear();
      _globalSearchMessages.clear();
      notifyListeners();
      return;
    }
    _globalSearchLoading = true;
    notifyListeners();
    _safeSend('GlobalSearch', {'query': trimmed, 'filter': f});
  }

  /// Register a peer discovered via Global Search so ConversationScreen displays
  /// its real title/avatar immediately even before it enters `_dialogs`.
  void registerTransientPeer(DialogSummary peer) {
    _transientPeers[peer.peerId] = peer;
  }

  void _persistRecentSearches() {
    final file = _recentSearchesFile;
    if (file == null) return;
    final payload = jsonEncode(
      _recentSearchedChats.map((d) => d.toJson()).toList(),
    );
    file.writeAsString(payload).ignore();
  }

  void recordRecentSearch(DialogSummary dialog) {
    _transientPeers[dialog.peerId] = dialog;
    _recentSearchedChats.removeWhere((d) => d.peerId == dialog.peerId);
    _recentSearchedChats.insert(0, dialog);
    if (_recentSearchedChats.length > 15) {
      _recentSearchedChats.removeRange(15, _recentSearchedChats.length);
    }
    _persistRecentSearches();
    notifyListeners();
  }

  void removeRecentSearch(int peerId) {
    _recentSearchedChats.removeWhere((d) => d.peerId == peerId);
    _persistRecentSearches();
    notifyListeners();
  }

  void clearRecentSearches() {
    _recentSearchedChats.clear();
    _persistRecentSearches();
    notifyListeners();
  }

  void sendText(
    int chatId,
    String text, {
    int? replyTo,
    int? topicId,
    bool silent = false,
    int? scheduleDate,
  }) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    _draftsByChat.remove(chatId);
    _safeSend('SendText', {
      'chat_id': chatId,
      'topic_id': topicId,
      'text': trimmed,
      'reply_to': replyTo,
      'silent': silent,
      'schedule_date': scheduleDate,
    });
    notifyListeners();
  }

  void sendAttachment(
    int chatId,
    String filePath, {
    String caption = '',
    int? replyTo,
    int? topicId,
    bool silent = false,
    int? scheduleDate,
  }) {
    _draftsByChat.remove(chatId);
    _safeSend('SendAttachment', {
      'chat_id': chatId,
      'topic_id': topicId,
      'path': filePath,
      'caption': caption.trim(),
      'reply_to': replyTo,
      'silent': silent,
      'schedule_date': scheduleDate,
    });
    notifyListeners();
  }

  void sendVoiceNote(
    int chatId,
    String filePath, {
    required int durationSecs,
    int? replyTo,
    int? topicId,
  }) {
    _safeSend('SendVoiceNote', {
      'chat_id': chatId,
      'topic_id': topicId,
      'path': filePath,
      'duration_secs': durationSecs < 1 ? 1 : durationSecs,
      'reply_to': replyTo,
    });
  }

  void sendVideoNote(
    int chatId,
    String filePath, {
    int durationSecs = 5,
    int width = 480,
    int height = 480,
    bool roundMessage = true,
    String caption = '',
    int? replyTo,
    int? topicId,
  }) {
    _draftsByChat.remove(chatId);
    _safeSend('SendVideoNote', {
      'chat_id': chatId,
      'topic_id': topicId,
      'path': filePath,
      'duration_secs': durationSecs < 1 ? 1 : durationSecs,
      'width': width,
      'height': height,
      'round_message': roundMessage,
      'caption': caption.trim(),
      'reply_to': replyTo,
    });
    notifyListeners();
  }

  void startCall(int peerId, {required bool video}) {
    final dialog = dialogById(peerId);
    _activeCall = ActiveCallState(
      callId: 0,
      accessHash: 0,
      peerId: peerId,
      peerTitle: dialog?.title ?? 'User $peerId',
      video: video,
      phase: 'Requesting',
      detail: 'Connecting via Telegram MTProto…',
    );
    notifyListeners();
    _safeSend('StartCall', {'peer_id': peerId, 'video': video});
  }

  void discardCall({int durationSecs = 0}) {
    final current = _activeCall;
    if (current != null) {
      _safeSend('DiscardCall', {
        'call_id': current.callId,
        'access_hash': current.accessHash,
        'duration_secs': durationSecs,
        'video': current.video,
      });
    }
    _activeCall = null;
    notifyListeners();
  }

  void acceptCall() {
    final current = _activeCall;
    if (current == null || current.callId == 0) return;
    _safeSend('AcceptCall', {
      'call_id': current.callId,
      'access_hash': current.accessHash,
      'video': current.video,
    });
  }

  void rateCall(int callId, int accessHash, int rating, {String comment = ''}) {
    if (callId == 0) return;
    _safeSend('RateCall', {
      'call_id': callId,
      'access_hash': accessHash,
      'rating': rating,
      'comment': comment,
    });
  }

  void loadSecretChats() => _safeSend('LoadSecretChats');

  void startSecretChat(int peerId) =>
      _safeSend('StartSecretChat', {'peer_id': peerId});

  void acceptSecretChat(int secretChatId) =>
      _safeSend('AcceptSecretChat', {'secret_chat_id': secretChatId});

  void discardSecretChat(int secretChatId) =>
      _safeSend('DiscardSecretChat', {'secret_chat_id': secretChatId});

  void sendSecretMessage(int secretChatId, String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    _safeSend('SendSecretMessage', {
      'secret_chat_id': secretChatId,
      'text': trimmed,
    });
  }

  void setSecretChatTtl(int secretChatId, int ttlSecs) {
    _safeSend('SetSecretChatTtl', {
      'secret_chat_id': secretChatId,
      'ttl_secs': ttlSecs,
    });
  }

  void openBotWebApp({
    required int botPeerId,
    int? chatPeerId,
    String? url,
    String? startParam,
    required bool isDark,
    String bgHex = '',
    String textHex = '',
    String accentHex = '',
  }) {
    _safeSend('OpenBotWebApp', {
      'bot_peer_id': botPeerId,
      'chat_peer_id': chatPeerId,
      'url': url,
      'start_param': startParam,
      'is_dark': isDark,
      'bg_hex': bgHex,
      'text_hex': textHex,
      'accent_hex': accentHex,
    });
  }

  void loadCloudThemes() => _safeSend('LoadCloudThemes');

  void setChatTheme(int chatId, String? emoticon) {
    _safeSend('SetChatTheme', {
      'chat_id': chatId,
      'emoticon': emoticon,
    });
  }

  void applyCloudTheme(CloudThemeItem theme) {
    _activeCloudTheme = theme;
    final nextMode =
        theme.isDark ? TeleFastThemeMode.telegramNight : TeleFastThemeMode.light;
    updateSettings(_settings.copyWith(themeMode: nextMode));
  }

  void clearEndedCall() {
    _activeCall = null;
    notifyListeners();
  }

  void sendSticker(
    int chatId,
    StickerItem sticker, {
    int? replyTo,
    int? topicId,
    bool silent = false,
    int? scheduleDate,
  }) {
    _safeSend('SendSticker', {
      'chat_id': chatId,
      'topic_id': topicId,
      'sticker': sticker.toRustJson(),
      'reply_to': replyTo,
      'silent': silent,
      'schedule_date': scheduleDate,
    });
  }

  void loadScheduledMessages(int chatId) {
    _safeSend('LoadScheduledMessages', {'chat_id': chatId});
  }

  void deleteScheduledMessages(int chatId, List<int> msgIds) {
    if (msgIds.isEmpty) return;
    _safeSend('DeleteScheduledMessages', {
      'chat_id': chatId,
      'msg_ids': msgIds,
    });
  }

  void sendScheduledNow(int chatId, List<int> msgIds) {
    if (msgIds.isEmpty) return;
    _safeSend('SendScheduledNow', {
      'chat_id': chatId,
      'msg_ids': msgIds,
    });
  }

  void loadAllStories() {
    _safeSend('LoadAllStories');
  }

  void downloadStoryMedia(int peerId, int storyId) {
    _safeSend('DownloadStoryMedia', {
      'peer_id': peerId,
      'story_id': storyId,
    });
  }

  void readStories(int peerId, int maxId) {
    final idx = _stories.indexWhere((s) => s.peerId == peerId);
    if (idx >= 0) {
      final group = _stories[idx];
      final updatedItems = group.stories
          .map((item) => item.id <= maxId ? item.copyWith(seen: true) : item)
          .toList();
      final anyUnread = updatedItems.any((item) => !item.seen);
      _stories[idx] = group.copyWith(
        maxReadId: maxId > group.maxReadId ? maxId : group.maxReadId,
        hasUnread: anyUnread,
        stories: updatedItems,
      );
      notifyListeners();
    }
    _safeSend('ReadStories', {'peer_id': peerId, 'max_id': maxId});
  }

  void reactStory(int peerId, int storyId, String? emoji) {
    final idx = _stories.indexWhere((s) => s.peerId == peerId);
    if (idx >= 0) {
      final group = _stories[idx];
      final updatedItems = group.stories.map((item) {
        if (item.id == storyId) {
          return item.copyWith(
            myReaction: emoji,
            clearMyReaction: emoji == null,
          );
        }
        return item;
      }).toList();
      _stories[idx] = group.copyWith(stories: updatedItems);
      notifyListeners();
    }
    _safeSend('ReactStory', {
      'peer_id': peerId,
      'story_id': storyId,
      'emoji': emoji,
    });
  }

  void saveFolder(FolderEditRequest req) {
    _safeSend('SaveFolder', req.toRustJson());
  }

  void loadAccounts() {
    _safeSend('LoadAccounts');
  }

  void switchAccount(int slotId) {
    if (slotId == _activeSlotId) return;
    _clearSessionStateForSwitch();
    _safeSend('SwitchAccount', {'slot_id': slotId});
    notifyListeners();
  }

  void addAccount() {
    _clearSessionStateForSwitch();
    _safeSend('AddAccount');
    notifyListeners();
  }

  void removeAccount(int slotId) {
    _safeSend('RemoveAccount', {'slot_id': slotId});
  }

  void _clearSessionStateForSwitch() {
    _account = null;
    _authState = const AuthConnecting();
    _dialogs.clear();
    _folders.clear();
    _topicsByChat.clear();
    _messagesByThread.clear();
    _hasMoreByThread.clear();
    _pinnedByChat.clear();
    _pinnedListByChat.clear();
    _linksByChat.clear();
    _fullInfoByPeer.clear();
    _scheduledByChat.clear();
    _stories.clear();
    _secretChats.clear();
    _secretMessagesByChat.clear();
    _contacts.clear();
    _calls.clear();
    _sessions.clear();
    _activeChatId = null;
    _requestedAvatars.clear();
    _requestedPreviews.clear();
  }

  void editMessage(int chatId, int msgId, String newText) {
    final trimmed = newText.trim();
    if (trimmed.isEmpty) return;
    _safeSend('EditMessage', {
      'chat_id': chatId,
      'msg_id': msgId,
      'new_text': trimmed,
    });
  }

  void deleteMessage(int chatId, int msgId) {
    _safeSend('DeleteMessage', {'chat_id': chatId, 'msg_id': msgId});
  }

  void deleteMessages(int chatId, Iterable<int> msgIds) {
    for (final id in msgIds) {
      _safeSend('DeleteMessage', {'chat_id': chatId, 'msg_id': id});
    }
  }

  void forwardMessage(int fromChatId, int toChatId, int msgId) {
    _safeSend('ForwardMessage', {
      'from_chat_id': fromChatId,
      'to_chat_id': toChatId,
      'msg_id': msgId,
    });
  }

  void forwardMessages(int fromChatId, int toChatId, Iterable<int> msgIds) {
    for (final id in msgIds) {
      _safeSend('ForwardMessage', {
        'from_chat_id': fromChatId,
        'to_chat_id': toChatId,
        'msg_id': id,
      });
    }
  }

  void pinMessage(int chatId, int msgId) {
    _safeSend('PinMessage', {'chat_id': chatId, 'msg_id': msgId});
  }

  void unpinMessage(int chatId, int msgId) {
    _safeSend('UnpinMessage', {'chat_id': chatId, 'msg_id': msgId});
  }

  void sendReaction(int chatId, int msgId, String? emoji) {
    _safeSend('SendReaction', {
      'chat_id': chatId,
      'msg_id': msgId,
      'emoji': emoji,
    });
  }

  void votePoll(int chatId, int msgId, List<String> optionsB64) {
    _safeSend('VotePoll', {
      'chat_id': chatId,
      'msg_id': msgId,
      'options_b64': optionsB64,
    });
  }

  void pressInlineButton(int chatId, int msgId, String dataB64) {
    _safeSend('PressInlineButton', {
      'chat_id': chatId,
      'msg_id': msgId,
      'data_b64': dataB64,
    });
  }

  void saveCloudDraft(int chatId, String text, {int? replyTo}) {
    _safeSend('SaveDraft', {
      'chat_id': chatId,
      'text': text,
      'reply_to': replyTo,
    });
  }

  void loadPeerFullInfo(int chatId) {
    _safeSend('LoadPeerFullInfo', {'chat_id': chatId});
  }

  void updateProfile({
    required String firstName,
    required String lastName,
    required String bio,
  }) {
    _safeSend('UpdateProfile', {
      'first_name': firstName,
      'last_name': lastName,
      'bio': bio,
    });
  }

  void deleteFolder(int folderId) {
    _safeSend('DeleteFolder', {'folder_id': folderId});
  }

  void sendTypingThrottled(int chatId) {
    if (!_settings.sendTypingStatus) return;
    final now = DateTime.now();
    if (_lastTypingSent != null &&
        now.difference(_lastTypingSent!) < const Duration(seconds: 4)) {
      return;
    }
    _lastTypingSent = now;
    _safeSend('SendTyping', {'chat_id': chatId});
  }

  void markAsRead(int chatId) {
    final idx = _dialogs.indexWhere((d) => d.peerId == chatId);
    if (idx >= 0) {
      _dialogs[idx] = _dialogs[idx].copyWith(unreadCount: 0);
      notifyListeners();
    }
    _safeSend('MarkAsRead', {'chat_id': chatId});
  }

  void togglePinDialog(int chatId, bool pinned) {
    final idx = _dialogs.indexWhere((d) => d.peerId == chatId);
    if (idx >= 0) {
      _dialogs[idx] = _dialogs[idx].copyWith(pinned: pinned);
      notifyListeners();
    }
    _safeSend('TogglePinDialog', {'chat_id': chatId, 'pinned': pinned});
  }

  void toggleArchiveDialog(int chatId, bool archived) {
    final idx = _dialogs.indexWhere((d) => d.peerId == chatId);
    if (idx >= 0) {
      _dialogs[idx] = _dialogs[idx].copyWith(archived: archived);
      notifyListeners();
    }
    _safeSend('ToggleArchiveDialog', {'chat_id': chatId, 'archived': archived});
  }

  void toggleMuteDialog(int chatId, bool muted) {
    final idx = _dialogs.indexWhere((d) => d.peerId == chatId);
    if (idx >= 0) {
      _dialogs[idx] = _dialogs[idx].copyWith(muted: muted);
      notifyListeners();
    }
    _safeSend('ToggleMuteDialog', {'chat_id': chatId, 'muted': muted});
  }

  void downloadMedia(int chatId, int msgId) {
    _safeSend('DownloadMedia', {
      'chat_id': chatId,
      'msg_id': msgId,
      'save_to': null,
    });
  }

  void loadPeerLinks(int chatId) {
    _safeSend('LoadPeerLinks', {'chat_id': chatId});
  }

  void loadContacts() {
    if (_authState is! AuthAuthorized) {
      _pendingContactsLoad = true;
      _loadingContacts = true;
      notifyListeners();
      return;
    }
    _pendingContactsLoad = false;
    _loadingContacts = true;
    notifyListeners();
    _safeSend('LoadContacts');
  }

  void loadCallHistory() {
    if (_authState is! AuthAuthorized) {
      _pendingCallsLoad = true;
      _loadingCalls = true;
      notifyListeners();
      return;
    }
    _pendingCallsLoad = false;
    _loadingCalls = true;
    notifyListeners();
    _safeSend('LoadCallHistory');
  }

  void createGroup(String title, List<int> userIds) {
    _safeSend('CreateGroup', {'title': title.trim(), 'user_ids': userIds});
  }

  void createChannel(String title, String about) {
    _safeSend('CreateChannel', {'title': title.trim(), 'about': about.trim()});
  }

  void loadActiveSessions() {
    if (_authState is! AuthAuthorized) {
      _pendingSessionsLoad = true;
      _loadingSessions = true;
      notifyListeners();
      return;
    }
    _pendingSessionsLoad = false;
    _loadingSessions = true;
    notifyListeners();
    _safeSend('LoadActiveSessions');
  }

  void terminateSession(int hash) {
    _safeSend('TerminateSession', {'hash': hash});
  }

  void requestAvatarIfNeeded(int peerId, String? existingPath) {
    if (FileExistenceCache.exists(existingPath)) {
      return;
    }
    if (_requestedAvatars.add(peerId)) {
      _safeSend('FetchAvatar', {'peer_id': peerId});
    }
  }

  /// Auto-fetch missing photo, sticker, video thumbnail, or image-document preview
  /// when a message scrolls into view (even deep in old history).
  void requestMediaPreviewIfNeeded(int chatId, int msgId, MessageMedia media) {
    final key = '${chatId}_$msgId';
    if (media.isPhoto || media.isSticker) {
      final hasLocal = FileExistenceCache.exists(media.localPath);
      if (!hasLocal && _settings.autoDownloadMedia && _requestedPreviews.add(key)) {
        _safeSend('DownloadMedia', {
          'chat_id': chatId,
          'msg_id': msgId,
          'save_to': null,
        });
      }
    } else if (media.isVideo || media.isImageDocument) {
      final hasThumb = FileExistenceCache.exists(media.thumbPath);
      if (!hasThumb && _requestedPreviews.add(key)) {
        _safeSend('FetchMediaThumb', {
          'chat_id': chatId,
          'msg_id': msgId,
        });
      }
    }
  }

  void clearMediaCache() => _safeSend('ClearMediaCache');

  void _safeSend(String type, [Map<String, dynamic>? data]) {
    if (!_initialized) return;
    try {
      _ffi.sendCommand(type, data);
    } catch (err) {
      _toastController.add(ToastNotice(message: err.toString(), isError: true));
    }
  }

  // --- Backend Event Handling ---

  /// Allows widget tests and screenshot generators to drive repository state
  /// directly through the real Rust event pipeline without loading native FFI.
  @visibleForTesting
  void debugHandleBackendEvent(Map<String, dynamic> raw) =>
      _handleBackendEvent(raw);

  void _handleBackendEvent(Map<String, dynamic> raw) {
    final type = raw['type'] as String? ?? '';
    final data = raw['data'];

    switch (type) {
      case 'WarmBoot':
        final map = data as Map<String, dynamic>;
        if (map['settings'] is Map<String, dynamic>) {
          _settings = UserSettings.fromJson(
            map['settings'] as Map<String, dynamic>,
          );
        }
        if (map['account'] != null) {
          _account = AccountInfo.fromJson(map['account'] as Map<String, dynamic>);
          if (_authState is AuthConnecting) {
            _authState = AuthAuthorized(_account!);
          }
        }
        final warmDialogs = (map['dialogs'] as List<dynamic>? ?? const [])
            .map((e) => DialogSummary.fromJson(e as Map<String, dynamic>))
            .toList();
        if (warmDialogs.isNotEmpty) {
          _dialogs
            ..clear()
            ..addAll(warmDialogs);
        }
        final warmFolders = (map['folders'] as List<dynamic>? ?? const [])
            .map((e) => ChatFolder.fromJson(e as Map<String, dynamic>))
            .toList();
        if (warmFolders.isNotEmpty) {
          _folders
            ..clear()
            ..addAll(warmFolders);
        }
        notifyListeners();

      case 'AuthStateChanged':
        final next = AuthState.fromJson(data as Map<String, dynamic>);
        _authState = next;
        if (next is AuthAuthorized) {
          _account = next.account;
          if (_pendingContactsLoad) {
            _pendingContactsLoad = false;
            _safeSend('LoadContacts');
          }
          if (_pendingCallsLoad) {
            _pendingCallsLoad = false;
            _safeSend('LoadCallHistory');
          }
          if (_pendingSessionsLoad) {
            _pendingSessionsLoad = false;
            _safeSend('LoadActiveSessions');
          }
        } else if (next is! AuthConnecting) {
          _loadingContacts = false;
          _loadingCalls = false;
          _loadingSessions = false;
          _pendingContactsLoad = false;
          _pendingCallsLoad = false;
          _pendingSessionsLoad = false;
        }
        notifyListeners();

      case 'DialogsBatch':
        final map = data as Map<String, dynamic>;
        final batch = (map['dialogs'] as List<dynamic>? ?? const [])
            .map((e) => DialogSummary.fromJson(e as Map<String, dynamic>))
            .toList();
        final avatarByPeer = <int, String>{
          for (final d in _dialogs)
            if (d.avatarPath != null) d.peerId: d.avatarPath!,
        };
        _dialogs
          ..clear()
          ..addAll(batch.map((d) {
            final prevAvatar = d.avatarPath ?? avatarByPeer[d.peerId];
            return prevAvatar != null ? d.copyWith(avatarPath: prevAvatar) : d;
          }));
        notifyListeners();

      case 'FoldersLoaded':
        final list = (data as List<dynamic>? ?? const [])
            .map((e) => ChatFolder.fromJson(e as Map<String, dynamic>))
            .toList();
        _folders
          ..clear()
          ..addAll(list);
        notifyListeners();

      case 'ForumTopicsLoaded':
        final map = data as Map<String, dynamic>;
        final chatId = (map['chat_id'] as num).toInt();
        final topics = (map['topics'] as List<dynamic>? ?? const [])
            .map((e) => ForumTopic.fromJson(e as Map<String, dynamic>))
            .toList();
        _topicsByChat[chatId] = topics;
        notifyListeners();

      case 'MessagesLoaded':
        final map = data as Map<String, dynamic>;
        final chatId = (map['chat_id'] as num).toInt();
        final topicId = (map['topic_id'] as num?)?.toInt();
        final key = _threadKey(chatId, topicId);
        final prepend = (map['prepend'] as bool?) ?? false;
        final hasMore = (map['has_more'] as bool?) ?? false;
        final incoming = (map['messages'] as List<dynamic>? ?? const [])
            .map((e) => ChatMessage.fromJson(e as Map<String, dynamic>))
            .toList();
        _hasMoreByThread[key] = hasMore;

        final existing = List<ChatMessage>.from(_messagesByThread[key] ?? const []);
        final byId = <int, ChatMessage>{};
        if (prepend) {
          for (final m in incoming) {
            byId[m.id] = m;
          }
          for (final m in existing) {
            byId[m.id] = m;
          }
        } else {
          final mediaById = {
            for (final m in existing)
              if (m.media.localPath != null || m.media.thumbPath != null)
                m.id: m.media,
          };
          for (final m in incoming) {
            final prevMedia = mediaById[m.id];
            if (prevMedia != null) {
              byId[m.id] = m.copyWith(
                media: m.media.copyWith(
                  localPath: m.media.localPath ?? prevMedia.localPath,
                  thumbPath: m.media.thumbPath ?? prevMedia.thumbPath,
                ),
              );
            } else {
              byId[m.id] = m;
            }
          }
        }
        final merged = byId.values.toList()..sort((a, b) => a.id.compareTo(b.id));
        _messagesByThread[key] = merged;
        notifyListeners();

      case 'NewMessage':
        final map = data as Map<String, dynamic>;
        final chatId = (map['chat_id'] as num).toInt();
        final msg = ChatMessage.fromJson(map['message'] as Map<String, dynamic>);
        _upsertMessageIntoThread(_threadKey(chatId, null), msg);
        if (msg.topicId != null) {
          _upsertMessageIntoThread(_threadKey(chatId, msg.topicId), msg);
        }
        _updateDialogPreview(chatId, msg);
        notifyListeners();

      case 'MessageEdited':
        final map = data as Map<String, dynamic>;
        final chatId = (map['chat_id'] as num).toInt();
        final msg = ChatMessage.fromJson(map['message'] as Map<String, dynamic>);
        var updated = false;
        for (final entry in _messagesByThread.entries) {
          if (!entry.key.startsWith('${chatId}_')) continue;
          final idx = entry.value.indexWhere((m) => m.id == msg.id);
          if (idx >= 0) {
            entry.value[idx] = msg;
            updated = true;
          }
        }
        if (updated) notifyListeners();

      case 'MessagesDeleted':
        final map = data as Map<String, dynamic>;
        final chatId = (map['chat_id'] as num?)?.toInt();
        final ids = (map['message_ids'] as List<dynamic>? ?? const [])
            .map((e) => (e as num).toInt())
            .toSet();
        for (final entry in _messagesByThread.entries) {
          if (chatId != null && !entry.key.startsWith('${chatId}_')) continue;
          entry.value.removeWhere((m) => ids.contains(m.id));
        }
        notifyListeners();

      case 'DialogRead':
        final map = data as Map<String, dynamic>;
        final chatId = (map['chat_id'] as num).toInt();
        final unread = (map['unread_count'] as num).toInt();
        final idx = _dialogs.indexWhere((d) => d.peerId == chatId);
        if (idx >= 0) {
          _dialogs[idx] = _dialogs[idx].copyWith(unreadCount: unread);
          notifyListeners();
        }

      case 'PinnedMessageLoaded':
        final map = data as Map<String, dynamic>;
        final chatId = (map['chat_id'] as num).toInt();
        final msgJson = map['message'];
        _pinnedByChat[chatId] = msgJson == null
            ? null
            : ChatMessage.fromJson(msgJson as Map<String, dynamic>);
        notifyListeners();

      case 'PinnedMessagesLoaded':
        final map = data as Map<String, dynamic>;
        final chatId = (map['chat_id'] as num).toInt();
        final list = (map['messages'] as List<dynamic>? ?? const [])
            .map((e) => ChatMessage.fromJson(e as Map<String, dynamic>))
            .toList();
        _pinnedListByChat[chatId] = list;
        _pinnedByChat[chatId] = list.isNotEmpty ? list.first : null;
        notifyListeners();

      case 'JumpToMessageReady':
        final map = data as Map<String, dynamic>;
        _jumpToMessageController.add(
          JumpToMessageNotice(
            chatId: (map['chat_id'] as num).toInt(),
            topicId: (map['topic_id'] as num?)?.toInt(),
            messageId: (map['message_id'] as num).toInt(),
          ),
        );

      case 'GlobalSearchResults':
        final map = data as Map<String, dynamic>;
        final respQuery = (map['query'] as String?) ?? '';
        final respFilter = (map['filter'] as String?) ?? 'all';
        if (respQuery != _globalSearchQuery ||
            respFilter != _globalSearchFilter) {
          break;
        }
        _globalSearchLoading = false;
        final peers = (map['peers'] as List<dynamic>? ?? const [])
            .map((e) => DialogSummary.fromJson(e as Map<String, dynamic>))
            .toList();
        for (final p in peers) {
          _transientPeers[p.peerId] = p;
          if (p.avatarPath != null) FileExistenceCache.markExists(p.avatarPath);
        }
        final msgs = (map['messages'] as List<dynamic>? ?? const [])
            .map((e) => ChatMessage.fromJson(e as Map<String, dynamic>))
            .toList();
        _globalSearchPeers
          ..clear()
          ..addAll(peers);
        _globalSearchMessages
          ..clear()
          ..addAll(msgs);
        notifyListeners();

      case 'AvatarReady':
        final map = data as Map<String, dynamic>;
        final peerId = (map['peer_id'] as num).toInt();
        final path = (map['path'] as String?) ?? '';
        FileExistenceCache.markExists(path);
        var changed = false;
        for (var i = 0; i < _dialogs.length; i++) {
          if (_dialogs[i].peerId == peerId) {
            _dialogs[i] = _dialogs[i].copyWith(avatarPath: path);
            changed = true;
          }
        }
        for (var i = 0; i < _recentSearchedChats.length; i++) {
          if (_recentSearchedChats[i].peerId == peerId) {
            _recentSearchedChats[i] =
                _recentSearchedChats[i].copyWith(avatarPath: path);
            changed = true;
          }
        }
        for (var i = 0; i < _globalSearchPeers.length; i++) {
          if (_globalSearchPeers[i].peerId == peerId) {
            _globalSearchPeers[i] =
                _globalSearchPeers[i].copyWith(avatarPath: path);
            changed = true;
          }
        }
        for (var i = 0; i < _contacts.length; i++) {
          if (_contacts[i].peerId == peerId) {
            _contacts[i] = _contacts[i].copyWith(avatarPath: path);
            changed = true;
          }
        }
        for (var i = 0; i < _stories.length; i++) {
          if (_stories[i].peerId == peerId) {
            _stories[i] = _stories[i].copyWith(avatarPath: path);
            changed = true;
          }
        }
        if (_account != null && _account!.id == peerId) {
          _account = AccountInfo(
            id: _account!.id,
            firstName: _account!.firstName,
            lastName: _account!.lastName,
            username: _account!.username,
            phone: _account!.phone,
            avatarPath: path,
          );
          changed = true;
        }
        if (changed) _scheduleNotify();

      case 'MediaDownloaded':
        final map = data as Map<String, dynamic>;
        final chatId = (map['chat_id'] as num).toInt();
        final msgId = (map['msg_id'] as num).toInt();
        final path = (map['path'] as String?) ?? '';
        final width = (map['width'] as num?)?.toInt();
        final height = (map['height'] as num?)?.toInt();
        FileExistenceCache.markExists(path);
        var changed = false;
        for (final entry in _messagesByThread.entries) {
          if (!entry.key.startsWith('${chatId}_')) continue;
          final idx = entry.value.indexWhere((m) => m.id == msgId);
          if (idx >= 0) {
            entry.value[idx] = entry.value[idx].copyWith(
              media: entry.value[idx].media.copyWith(
                localPath: path,
                width: width,
                height: height,
              ),
            );
            changed = true;
          }
        }
        if (changed) _scheduleNotify();

      case 'MediaThumbReady':
        final map = data as Map<String, dynamic>;
        final chatId = (map['chat_id'] as num).toInt();
        final msgId = (map['msg_id'] as num).toInt();
        final path = (map['path'] as String?) ?? '';
        final width = (map['width'] as num?)?.toInt();
        final height = (map['height'] as num?)?.toInt();
        FileExistenceCache.markExists(path);
        var changed = false;
        for (final entry in _messagesByThread.entries) {
          if (!entry.key.startsWith('${chatId}_')) continue;
          final idx = entry.value.indexWhere((m) => m.id == msgId);
          if (idx >= 0) {
            final cur = entry.value[idx].media;
            entry.value[idx] = entry.value[idx].copyWith(
              media: cur.copyWith(
                thumbPath: path,
                width: (cur.width == null || cur.width == 320) ? width : null,
                height: (cur.height == null || cur.height == 240) ? height : null,
              ),
            );
            changed = true;
          }
        }
        if (changed) _scheduleNotify();

      case 'StickersLoaded':
        final map = data as Map<String, dynamic>;
        _favoriteStickers
          ..clear()
          ..addAll(
            (map['favorites'] as List<dynamic>? ?? const [])
                .map((e) => StickerItem.fromJson(e as Map<String, dynamic>)),
          );
        _recentStickers
          ..clear()
          ..addAll(
            (map['recent'] as List<dynamic>? ?? const [])
                .map((e) => StickerItem.fromJson(e as Map<String, dynamic>)),
          );
        _stickerPacks
          ..clear()
          ..addAll(
            (map['packs'] as List<dynamic>? ?? const [])
                .map((e) => StickerPack.fromJson(e as Map<String, dynamic>)),
          );
        notifyListeners();

      case 'StickerThumbReady':
        final map = data as Map<String, dynamic>;
        final docId = (map['doc_id'] as num).toInt();
        final path = (map['path'] as String?) ?? '';
        FileExistenceCache.markExists(path);
        var changed = false;
        for (var i = 0; i < _favoriteStickers.length; i++) {
          if (_favoriteStickers[i].docId == docId) {
            _favoriteStickers[i] = _favoriteStickers[i].copyWith(localPath: path);
            changed = true;
          }
        }
        for (var i = 0; i < _recentStickers.length; i++) {
          if (_recentStickers[i].docId == docId) {
            _recentStickers[i] = _recentStickers[i].copyWith(localPath: path);
            changed = true;
          }
        }
        for (var p = 0; p < _stickerPacks.length; p++) {
          final pack = _stickerPacks[p];
          var packChanged = false;
          final updatedStickers = pack.stickers.map((s) {
            if (s.docId == docId) {
              packChanged = true;
              return s.copyWith(localPath: path);
            }
            return s;
          }).toList();
          if (packChanged) {
            _stickerPacks[p] = pack.copyWith(stickers: updatedStickers);
            changed = true;
          }
        }
        if (changed) _scheduleNotify();

      case 'StickerAnimReady':
        final map = data as Map<String, dynamic>;
        final docId = (map['doc_id'] as num).toInt();
        final path = (map['path'] as String?) ?? '';
        FileExistenceCache.markExists(path);
        var changed = false;
        for (final entry in _messagesByThread.entries) {
          for (var i = 0; i < entry.value.length; i++) {
            final m = entry.value[i];
            if (m.media.isSticker && m.media.docId == docId) {
              entry.value[i] = m.copyWith(
                media: m.media.copyWith(animPath: path),
              );
              changed = true;
            }
          }
        }
        for (var i = 0; i < _favoriteStickers.length; i++) {
          if (_favoriteStickers[i].docId == docId) {
            _favoriteStickers[i] = _favoriteStickers[i].copyWith(animPath: path);
            changed = true;
          }
        }
        for (var i = 0; i < _recentStickers.length; i++) {
          if (_recentStickers[i].docId == docId) {
            _recentStickers[i] = _recentStickers[i].copyWith(animPath: path);
            changed = true;
          }
        }
        for (var p = 0; p < _stickerPacks.length; p++) {
          final pack = _stickerPacks[p];
          var packChanged = false;
          final updatedStickers = pack.stickers.map((s) {
            if (s.docId == docId) {
              packChanged = true;
              return s.copyWith(animPath: path);
            }
            return s;
          }).toList();
          if (packChanged) {
            _stickerPacks[p] = pack.copyWith(stickers: updatedStickers);
            changed = true;
          }
        }
        if (changed) _scheduleNotify();

      case 'CustomEmojisLoaded':
        final map = data as Map<String, dynamic>;
        final items = (map['items'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(CustomEmojiAsset.fromJson);
        var changed = false;
        for (final item in items) {
          if (item.pngPath != null) FileExistenceCache.markExists(item.pngPath);
          if (item.animPath != null) FileExistenceCache.markExists(item.animPath);
          _customEmojis[item.docId] = item;
          changed = true;
        }
        if (changed) _scheduleNotify();

      case 'ScheduledMessagesLoaded':
        final map = data as Map<String, dynamic>;
        final chatId = (map['chat_id'] as num).toInt();
        final msgs = (map['messages'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ChatMessage.fromJson)
            .toList();
        _scheduledByChat[chatId] = msgs;
        notifyListeners();

      case 'StoriesLoaded':
        final list = (data as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(PeerStoriesSummary.fromJson)
            .toList();
        for (final s in list) {
          if (s.avatarPath != null) FileExistenceCache.markExists(s.avatarPath);
          for (final item in s.stories) {
            if (item.mediaPath != null) FileExistenceCache.markExists(item.mediaPath);
          }
        }
        _stories
          ..clear()
          ..addAll(list);
        notifyListeners();

      case 'StoryMediaReady':
        final map = data as Map<String, dynamic>;
        final peerId = (map['peer_id'] as num).toInt();
        final storyId = (map['story_id'] as num).toInt();
        final path = (map['path'] as String?) ?? '';
        FileExistenceCache.markExists(path);
        var changed = false;
        for (var i = 0; i < _stories.length; i++) {
          if (_stories[i].peerId != peerId) continue;
          final updated = _stories[i].stories.map((item) {
            if (item.id == storyId) {
              changed = true;
              return item.copyWith(mediaPath: path);
            }
            return item;
          }).toList();
          if (changed) {
            _stories[i] = _stories[i].copyWith(stories: updated);
            break;
          }
        }
        if (changed) notifyListeners();

      case 'AccountsUpdated':
        final map = data as Map<String, dynamic>;
        _activeSlotId = (map['active_slot_id'] as num?)?.toInt() ?? 0;
        final list = (map['accounts'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(AccountSlot.fromJson)
            .toList();
        for (final a in list) {
          if (a.avatarPath != null) FileExistenceCache.markExists(a.avatarPath);
        }
        _accounts
          ..clear()
          ..addAll(list);
        notifyListeners();

      case 'PeerLinksLoaded':
        final map = data as Map<String, dynamic>;
        final chatId = (map['chat_id'] as num).toInt();
        final links = (map['links'] as List<dynamic>? ?? const [])
            .map((e) => SharedLink.fromJson(e as Map<String, dynamic>))
            .toList();
        _linksByChat[chatId] = links;
        notifyListeners();

      case 'ContactsLoaded':
        _loadingContacts = false;
        _contacts
          ..clear()
          ..addAll(
            (data as List<dynamic>? ?? const [])
                .map((e) => ContactItem.fromJson(e as Map<String, dynamic>)),
          );
        notifyListeners();

      case 'CallHistoryLoaded':
        _loadingCalls = false;
        _calls
          ..clear()
          ..addAll(
            (data as List<dynamic>? ?? const [])
                .map((e) => CallRecord.fromJson(e as Map<String, dynamic>)),
          );
        notifyListeners();

      case 'CallStateChanged':
        final map = data as Map<String, dynamic>;
        final phase = (map['phase'] as String?) ?? 'Ended';
        final incomingPeerId = (map['peer_id'] as num?)?.toInt() ?? 0;
        final prev = _activeCall;
        final emojis = (map['emojis'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList();
        final endpoints = (map['endpoints'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(CallEndpoint.fromJson)
            .toList();
        _activeCall = ActiveCallState(
          callId: (map['call_id'] as num?)?.toInt() ?? (prev?.callId ?? 0),
          accessHash:
              (map['access_hash'] as num?)?.toInt() ?? (prev?.accessHash ?? 0),
          peerId: incomingPeerId != 0 ? incomingPeerId : (prev?.peerId ?? 0),
          peerTitle: ((map['peer_title'] as String?)?.isNotEmpty ?? false)
              ? map['peer_title'] as String
              : (prev?.peerTitle ?? 'Call'),
          video: (map['video'] as bool?) ?? (prev?.video ?? false),
          phase: phase,
          detail: map['detail'] as String?,
          incoming: (map['incoming'] as bool?) ?? (prev?.incoming ?? false),
          emojis: emojis.isNotEmpty ? emojis : (prev?.emojis ?? const []),
          endpoints:
              endpoints.isNotEmpty ? endpoints : (prev?.endpoints ?? const []),
        );
        notifyListeners();

      case 'SecretChatsLoaded':
        final map = data as Map<String, dynamic>;
        final chats = (map['chats'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(SecretChatSummary.fromJson)
            .toList();
        final msgsRaw =
            map['messages_by_chat'] as Map<String, dynamic>? ?? const {};
        _secretChats
          ..clear()
          ..addAll(chats);
        _secretMessagesByChat.clear();
        for (final entry in msgsRaw.entries) {
          final cid = int.tryParse(entry.key);
          if (cid == null) continue;
          final list = (entry.value as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(SecretMessage.fromJson)
              .toList();
          _secretMessagesByChat[cid] = list;
        }
        notifyListeners();

      case 'SecretChatUpdated':
        final summary =
            SecretChatSummary.fromJson(data as Map<String, dynamic>);
        final idx = _secretChats.indexWhere((c) => c.id == summary.id);
        if (idx >= 0) {
          _secretChats[idx] = summary;
        } else {
          _secretChats.insert(0, summary);
        }
        notifyListeners();

      case 'SecretMessageReceived':
        final msg = SecretMessage.fromJson(data as Map<String, dynamic>);
        final list = List<SecretMessage>.from(
          _secretMessagesByChat[msg.secretChatId] ?? const [],
        );
        if (!list.any((m) => m.id == msg.id)) {
          list.add(msg);
        }
        _secretMessagesByChat[msg.secretChatId] = list;
        notifyListeners();

      case 'WebAppOpened':
        final map = data as Map<String, dynamic>;
        _webAppOpenedController.add(
          WebAppOpenedNotice(
            queryId: (map['query_id'] as num?)?.toInt(),
            url: (map['url'] as String?) ?? '',
            botTitle: (map['bot_title'] as String?) ?? 'Telegram Mini App',
            botPeerId: (map['bot_peer_id'] as num?)?.toInt() ?? 0,
          ),
        );

      case 'CloudThemesLoaded':
        final map = data as Map<String, dynamic>;
        _cloudThemes
          ..clear()
          ..addAll(
            (map['themes'] as List<dynamic>? ?? const [])
                .whereType<Map<String, dynamic>>()
                .map(CloudThemeItem.fromJson),
          );
        _cloudWallpapers
          ..clear()
          ..addAll(
            (map['wallpapers'] as List<dynamic>? ?? const [])
                .whereType<Map<String, dynamic>>()
                .map(CloudWallpaperItem.fromJson),
          );
        notifyListeners();

      case 'ActiveSessionsLoaded':
        _loadingSessions = false;
        _sessions
          ..clear()
          ..addAll(
            (data as List<dynamic>? ?? const [])
                .map((e) => ActiveSessionInfo.fromJson(e as Map<String, dynamic>)),
          );
        notifyListeners();

      case 'SessionTerminated':
        final map = data as Map<String, dynamic>;
        final hash = (map['hash'] as num).toInt();
        _sessions.removeWhere((s) => s.hash == hash);
        notifyListeners();

      case 'ChatCreated':
        final map = data as Map<String, dynamic>;
        final chatId = (map['chat_id'] as num).toInt();
        final title = (map['title'] as String?) ?? 'New Chat';
        _chatCreatedController.add(CreatedChatNotice(chatId: chatId, title: title));

      case 'CacheCleared':
        _requestedAvatars.clear();
        _requestedPreviews.clear();
        FileExistenceCache.clear();
        final map = data as Map<String, dynamic>;
        final freedBytes = (map['freed_bytes'] as num?)?.toInt() ?? 0;
        final mb = (freedBytes / (1024 * 1024)).toStringAsFixed(1);
        _toastController.add(
          ToastNotice(message: 'Cleared $mb MB of media cache', isError: false),
        );

      case 'PeerFullInfoLoaded':
        final info = PeerFullInfo.fromJson(data as Map<String, dynamic>);
        _fullInfoByPeer[info.peerId] = info;
        notifyListeners();

      case 'BotCallbackResult':
        final map = data as Map<String, dynamic>;
        _botCallbackController.add(
          BotCallbackNotice(
            message: map['message'] as String?,
            alert: (map['alert'] as bool?) ?? false,
            url: map['url'] as String?,
          ),
        );

      case 'Toast':
        final map = data as Map<String, dynamic>;
        _toastController.add(
          ToastNotice(
            message: (map['message'] as String?) ?? '',
            isError: (map['is_error'] as bool?) ?? false,
          ),
        );
    }
  }

  void _upsertMessageIntoThread(String key, ChatMessage msg) {
    final list = List<ChatMessage>.from(_messagesByThread[key] ?? const []);
    final idx = list.indexWhere((m) => m.id == msg.id);
    if (idx >= 0) {
      list[idx] = msg;
    } else {
      list.add(msg);
      list.sort((a, b) => a.id.compareTo(b.id));
    }
    _messagesByThread[key] = list;
  }

  void _updateDialogPreview(int chatId, ChatMessage msg) {
    final idx = _dialogs.indexWhere((d) => d.peerId == chatId);
    if (idx < 0) return;
    final current = _dialogs[idx];
    final preview = msg.text.isNotEmpty
        ? msg.text
        : switch (msg.media.kind) {
            'Photo' => '📷 Photo',
            'Sticker' => '${msg.media.emoji ?? '😊'} Sticker',
            'Video' => '🎥 Video',
            'Audio' => '🎵 Audio',
            'Document' => '📎 ${msg.media.fileName ?? 'Document'}',
            _ => current.lastMessageText,
          };
    final nextUnread = (!msg.outgoing && _activeChatId != chatId)
        ? current.unreadCount + 1
        : current.unreadCount;
    final updated = current.copyWith(
      lastMessageText: preview,
      lastMessageId: msg.id,
      lastMessageDate: msg.date,
      unreadCount: nextUnread,
    );
    _dialogs.removeAt(idx);
    if (updated.pinned) {
      _dialogs.insert(0, updated);
    } else {
      final firstUnpinned = _dialogs.indexWhere((d) => !d.pinned);
      if (firstUnpinned < 0) {
        _dialogs.add(updated);
      } else {
        _dialogs.insert(firstUnpinned, updated);
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _notifyCoalescer?.cancel();
    _sub?.cancel();
    _toastController.close();
    _chatCreatedController.close();
    _jumpToMessageController.close();
    _botCallbackController.close();
    _webAppOpenedController.close();
    _ffi.dispose();
    super.dispose();
  }
}
