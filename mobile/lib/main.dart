import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'data/repositories/telefast_repository.dart';
import 'domain/models/telefast_models.dart';
import 'ui/core/theme.dart';
import 'ui/features/auth/views/login_screen.dart';
import 'ui/features/calls/views/call_screen.dart';
import 'ui/features/shell/ios_tab_shell.dart';
import 'ui/features/webapps/views/bot_mini_app_screen.dart';

const int _envApiId = int.fromEnvironment('API_ID', defaultValue: 0);
const String _envApiHash = String.fromEnvironment('API_HASH', defaultValue: '');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TeleFastMobileApp());
}

class TeleFastMobileApp extends StatefulWidget {
  const TeleFastMobileApp({super.key, this.repository});

  final TeleFastRepository? repository;

  @override
  State<TeleFastMobileApp> createState() => _TeleFastMobileAppState();
}

class _TeleFastMobileAppState extends State<TeleFastMobileApp> {
  late final TeleFastRepository _repo;
  late final bool _ownsRepo;
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  final _navKey = GlobalKey<NavigatorState>();
  StreamSubscription<ToastNotice>? _toastSub;
  StreamSubscription<WebAppOpenedNotice>? _webAppSub;
  int? _presentedIncomingCallId;

  @override
  void initState() {
    super.initState();
    _ownsRepo = widget.repository == null;
    _repo = widget.repository ?? TeleFastRepository();
    _toastSub = _repo.toasts.listen((notice) {
      _messengerKey.currentState?.showSnackBar(
        SnackBar(
          content: Text(notice.message),
          backgroundColor: notice.isError ? const Color(0xFFFF3B30) : null,
          behavior: SnackBarBehavior.floating,
        ),
      );
    });
    _webAppSub = _repo.webAppsOpened.listen((notice) {
      if (notice.url.isEmpty) return;
      _navKey.currentState?.push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => BotMiniAppScreen(
            title: notice.botTitle,
            url: notice.url,
          ),
        ),
      );
    });
    _repo.addListener(_checkIncomingCall);
    if (_ownsRepo) {
      _repo.bootstrap(apiId: _envApiId, apiHash: _envApiHash);
    }
  }

  void _checkIncomingCall() {
    final call = _repo.activeCall;
    if (call == null || !call.isIncomingRinging) {
      if (call == null || call.isEnded) {
        _presentedIncomingCallId = null;
      }
      return;
    }
    if (_presentedIncomingCallId == call.callId) return;
    _presentedIncomingCallId = call.callId;
    final dlg = _repo.dialogById(call.peerId);
    _navKey.currentState?.push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => CallScreen(
          repository: _repo,
          peerId: call.peerId,
          peerTitle: call.peerTitle,
          video: call.video,
          avatarPath: dlg?.avatarPath,
          incoming: true,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _repo.removeListener(_checkIncomingCall);
    _toastSub?.cancel();
    _webAppSub?.cancel();
    if (_ownsRepo) {
      _repo.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final platformBrightness = MediaQuery.platformBrightnessOf(context);
    return ListenableBuilder(
      listenable: _repo,
      builder: (context, _) {
        final isAuthorized = _repo.authState is AuthAuthorized ||
            (_repo.authState is AuthConnecting &&
                _repo.account != null &&
                _repo.dialogs.isNotEmpty);

        return MaterialApp(
          title: 'TeleFast',
          debugShowCheckedModeBanner: false,
          navigatorKey: _navKey,
          scaffoldMessengerKey: _messengerKey,
          theme: buildTeleFastTheme(
            _repo.themeMode,
            accentOverride: _repo.accentOverride,
            platformBrightness: platformBrightness,
          ),
          home: isAuthorized
              ? IosTabShell(repository: _repo)
              : LoginScreen(repository: _repo),
        );
      },
    );
  }
}
