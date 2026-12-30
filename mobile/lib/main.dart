import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'data/repositories/telefast_repository.dart';
import 'domain/models/telefast_models.dart';
import 'ui/core/theme.dart';
import 'ui/features/auth/views/login_screen.dart';
import 'ui/features/shell/ios_tab_shell.dart';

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
  StreamSubscription<ToastNotice>? _toastSub;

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
    if (_ownsRepo) {
      _repo.bootstrap(apiId: _envApiId, apiHash: _envApiHash);
    }
  }

  @override
  void dispose() {
    _toastSub?.cancel();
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
