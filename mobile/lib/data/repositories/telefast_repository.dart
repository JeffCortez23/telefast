import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../domain/models/telefast_models.dart';
import '../services/telefast_ffi_service.dart';

/// Single source of truth for TeleFast Mobile state, consuming events from
/// `telefast-core` over `dart:ffi` and exposing clean reactive state to Views.
class TeleFastRepository extends ChangeNotifier {
  TeleFastRepository({TeleFastFfiService? ffiService})
      : _ffi = ffiService ?? TeleFastFfiService();

  final TeleFastFfiService _ffi;
  StreamSubscription<Map<String, dynamic>>? _sub;

  bool _initialized = false;
  bool get initialized => _initialized;

  String? _bootError;
  String? get bootError => _bootError;

  String _coreVersion = '0.2.1';
  String get coreVersion => _coreVersion;

  AuthState _authState = const AuthConnecting();
  AuthState get authState => _authState;

  AccountInfo? _account;
  AccountInfo? get account => _account;

  TeleFastThemeMode _themeMode = TeleFastThemeMode.zapFastDark;
  TeleFastThemeMode get themeMode => _themeMode;

  bool _autoDownloadMedia = true;
  bool get autoDownloadMedia => _autoDownloadMedia;

  final List<DialogSummary> _dialogs = [];
  List<DialogSummary> get dialogs => List.unmodifiable(_dialogs);

  final List<ChatFolder> _folders = [];
  List<ChatFolder> get folders => List.unmodifiable(_folders);

  final Map<int, List<ChatMessage>> _messagesByChat = {};
  final Map<int, bool> _hasMoreByChat = {};
  final Map<int, ChatMessage?> _pinnedByChat = {};
  final Set<int> _requestedAvatars = {};

  int? _activeChatId;
  int? get activeChatId => _activeChatId;

  final StreamController<ToastNotice> _toastController =
      StreamController<ToastNotice>.broadcast();
  Stream<ToastNotice> get toasts => _toastController.stream;

  List<ChatMessage> messagesFor(int chatId) =>
      List.unmodifiable(_messagesByChat[chatId] ?? const []);

  bool hasMoreMessages(int chatId) => _hasMoreByChat[chatId] ?? true;

  ChatMessage? pinnedMessageFor(int chatId) => _pinnedByChat[chatId];

  DialogSummary? dialogById(int peerId) {
    for (final d in _dialogs) {
      if (d.peerId == peerId) return d;
    }
    return null;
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

  void setThemeMode(TeleFastThemeMode mode) {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
  }

  void setAutoDownloadMedia(bool value) {
    if (_autoDownloadMedia == value) return;
    _autoDownloadMedia = value;
    notifyListeners();
  }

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
    _messagesByChat.clear();
    _pinnedByChat.clear();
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
      'auto_download': _autoDownloadMedia,
    });
    _safeSend('MarkAsRead', {'chat_id': chatId});
    notifyListeners();
  }

  void clearActiveChat() {
    _activeChatId = null;
    _safeSend('ClearActiveChat');
    notifyListeners();
  }

  void loadMoreMessages(int chatId, {int? topicId}) {
    final list = _messagesByChat[chatId];
    if (list == null || list.isEmpty) return;
    if (!hasMoreMessages(chatId)) return;
    final oldestId = list.first.id;
    _safeSend('LoadMoreMessages', {
      'chat_id': chatId,
      'topic_id': topicId,
      'offset_id': oldestId,
      'auto_download': _autoDownloadMedia,
    });
  }

  void sendText(int chatId, String text, {int? replyTo, int? topicId}) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    _safeSend('SendText', {
      'chat_id': chatId,
      'topic_id': topicId,
      'text': trimmed,
      'reply_to': replyTo,
    });
  }

  void deleteMessage(int chatId, int msgId) {
    _safeSend('DeleteMessage', {'chat_id': chatId, 'msg_id': msgId});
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

  void downloadMedia(int chatId, int msgId) {
    _safeSend('DownloadMedia', {
      'chat_id': chatId,
      'msg_id': msgId,
      'save_to': null,
    });
  }

  void requestAvatarIfNeeded(int peerId, String? existingPath) {
    if (existingPath != null &&
        existingPath.isNotEmpty &&
        File(existingPath).existsSync()) {
      return;
    }
    if (_requestedAvatars.add(peerId)) {
      _safeSend('FetchAvatar', {'peer_id': peerId});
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

  void _handleBackendEvent(Map<String, dynamic> raw) {
    final type = raw['type'] as String? ?? '';
    final data = raw['data'];

    switch (type) {
      case 'WarmBoot':
        final map = data as Map<String, dynamic>;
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

      case 'MessagesLoaded':
        final map = data as Map<String, dynamic>;
        final chatId = (map['chat_id'] as num).toInt();
        final prepend = (map['prepend'] as bool?) ?? false;
        final hasMore = (map['has_more'] as bool?) ?? false;
        final incoming = (map['messages'] as List<dynamic>? ?? const [])
            .map((e) => ChatMessage.fromJson(e as Map<String, dynamic>))
            .toList();
        _hasMoreByChat[chatId] = hasMore;

        final existing = List<ChatMessage>.from(_messagesByChat[chatId] ?? const []);
        final byId = <int, ChatMessage>{};
        if (prepend) {
          for (final m in incoming) {
            byId[m.id] = m;
          }
          for (final m in existing) {
            byId[m.id] = m;
          }
        } else {
          // Preserve locally downloaded media paths when refreshing from server.
          final mediaById = {
            for (final m in existing)
              if (m.media.localPath != null) m.id: m.media,
          };
          for (final m in incoming) {
            final prevMedia = mediaById[m.id];
            byId[m.id] = (m.media.localPath == null && prevMedia != null)
                ? m.copyWith(media: prevMedia)
                : m;
          }
        }
        final merged = byId.values.toList()..sort((a, b) => a.id.compareTo(b.id));
        _messagesByChat[chatId] = merged;
        notifyListeners();

      case 'NewMessage':
        final map = data as Map<String, dynamic>;
        final chatId = (map['chat_id'] as num).toInt();
        final msg = ChatMessage.fromJson(map['message'] as Map<String, dynamic>);
        final list = List<ChatMessage>.from(_messagesByChat[chatId] ?? const []);
        final idx = list.indexWhere((m) => m.id == msg.id);
        if (idx >= 0) {
          list[idx] = msg;
        } else {
          list.add(msg);
          list.sort((a, b) => a.id.compareTo(b.id));
        }
        _messagesByChat[chatId] = list;
        _updateDialogPreview(chatId, msg);
        notifyListeners();

      case 'MessageEdited':
        final map = data as Map<String, dynamic>;
        final chatId = (map['chat_id'] as num).toInt();
        final msg = ChatMessage.fromJson(map['message'] as Map<String, dynamic>);
        final list = List<ChatMessage>.from(_messagesByChat[chatId] ?? const []);
        final idx = list.indexWhere((m) => m.id == msg.id);
        if (idx >= 0) {
          list[idx] = msg;
          _messagesByChat[chatId] = list;
          notifyListeners();
        }

      case 'MessagesDeleted':
        final map = data as Map<String, dynamic>;
        final chatId = (map['chat_id'] as num?)?.toInt();
        final ids = (map['message_ids'] as List<dynamic>? ?? const [])
            .map((e) => (e as num).toInt())
            .toSet();
        if (chatId != null) {
          _messagesByChat[chatId]?.removeWhere((m) => ids.contains(m.id));
        } else {
          for (final list in _messagesByChat.values) {
            list.removeWhere((m) => ids.contains(m.id));
          }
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

      case 'AvatarReady':
        final map = data as Map<String, dynamic>;
        final peerId = (map['peer_id'] as num).toInt();
        final path = (map['path'] as String?) ?? '';
        var changed = false;
        for (var i = 0; i < _dialogs.length; i++) {
          if (_dialogs[i].peerId == peerId) {
            _dialogs[i] = _dialogs[i].copyWith(avatarPath: path);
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
        if (changed) notifyListeners();

      case 'MediaDownloaded':
        final map = data as Map<String, dynamic>;
        final chatId = (map['chat_id'] as num).toInt();
        final msgId = (map['msg_id'] as num).toInt();
        final path = (map['path'] as String?) ?? '';
        final width = (map['width'] as num?)?.toInt();
        final height = (map['height'] as num?)?.toInt();
        final list = _messagesByChat[chatId];
        if (list != null) {
          final idx = list.indexWhere((m) => m.id == msgId);
          if (idx >= 0) {
            list[idx] = list[idx].copyWith(
              media: list[idx].media.copyWith(
                localPath: path,
                width: width,
                height: height,
              ),
            );
            notifyListeners();
          }
        }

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
    final nextUnread =
        (!msg.outgoing && _activeChatId != chatId) ? current.unreadCount + 1 : current.unreadCount;
    final updated = current.copyWith(
      lastMessageText: preview,
      lastMessageId: msg.id,
      lastMessageDate: msg.date,
      unreadCount: nextUnread,
    );
    _dialogs.removeAt(idx);
    // Keep pinned dialogs at top; otherwise bubble to top of unpinned list.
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
    _sub?.cancel();
    _toastController.close();
    _ffi.dispose();
    super.dispose();
  }
}
