import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../../data/repositories/telefast_repository.dart';
import '../../../../domain/models/telefast_models.dart';
import '../../../core/theme.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.repository});

  final TeleFastRepository repository;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _phoneController = TextEditingController();
  final _codeController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _phoneController.dispose();
    _codeController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<TeleFastColors>()!;
    final repo = widget.repository;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: colors.subtleBorder),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Icon(
                        Icons.bolt_rounded,
                        size: 38,
                        color: theme.colorScheme.onPrimary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'TeleFast',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Native Rust MTProto · Fast & Lightweight',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.secondaryText,
                      ),
                    ),
                    const SizedBox(height: 24),
                    _buildAuthBody(context, repo, colors),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAuthBody(
    BuildContext context,
    TeleFastRepository repo,
    TeleFastColors colors,
  ) {
    if (repo.bootError != null) {
      return Column(
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 40,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(height: 12),
          Text(
            repo.bootError!,
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
      );
    }

    final auth = repo.authState;
    return switch (auth) {
      AuthConnecting() || AuthQrMigrating() => Column(
          children: [
            const SizedBox(
              width: 36,
              height: 36,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            const SizedBox(height: 16),
            Text(
              auth is AuthQrMigrating
                  ? 'Switching Telegram datacenter...'
                  : 'Connecting to Telegram MTProto...',
              style: TextStyle(color: colors.secondaryText),
            ),
            const SizedBox(height: 20),
            TextButton(
              onPressed: repo.switchToPhoneLogin,
              child: const Text('Sign in with phone number'),
            ),
          ],
        ),
      AuthQrReady(:final url) => Column(
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
              ),
              child: QrImageView(
                data: url,
                version: QrVersions.auto,
                size: 200,
                backgroundColor: Colors.white,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Open Telegram → Settings → Devices → Link Desktop Device',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.secondaryText, fontSize: 13),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: repo.switchToPhoneLogin,
                icon: const Icon(Icons.phone_android_rounded),
                label: const Text('Sign in with phone number'),
              ),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: repo.refreshQr,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Refresh QR code'),
            ),
          ],
        ),
      AuthPhoneInput() => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: 'Phone number',
                hintText: '+51 999 888 777',
                prefixIcon: Icon(Icons.phone_rounded),
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => repo.requestPhoneCode(_phoneController.text),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => repo.requestPhoneCode(_phoneController.text),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('Send Verification Code'),
              ),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: repo.switchToQrLogin,
              icon: const Icon(Icons.qr_code_rounded, size: 18),
              label: const Text('Link via QR code instead'),
            ),
          ],
        ),
      AuthCodeInput(:final phone) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Enter the code sent to $phone',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.secondaryText),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _codeController,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22, letterSpacing: 6),
              decoration: const InputDecoration(
                labelText: 'Login Code',
                hintText: '12345',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => repo.submitPhoneCode(_codeController.text),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => repo.submitPhoneCode(_codeController.text),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('Verify Code'),
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: repo.switchToPhoneLogin,
              child: const Text('Change phone number'),
            ),
          ],
        ),
      AuthPasswordInput(:final hint) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Two-Step Verification',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (hint != null && hint.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Hint: $hint',
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.secondaryText),
              ),
            ],
            const SizedBox(height: 14),
            TextField(
              controller: _passwordController,
              obscureText: _obscurePassword,
              decoration: InputDecoration(
                labelText: 'Cloud Password',
                prefixIcon: const Icon(Icons.lock_rounded),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_rounded,
                  ),
                  onPressed: () {
                    setState(() => _obscurePassword = !_obscurePassword);
                  },
                ),
              ),
              onSubmitted: (_) =>
                  repo.submit2FaPassword(_passwordController.text),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => repo.submit2FaPassword(_passwordController.text),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('Unlock Account'),
              ),
            ),
          ],
        ),
      AuthAuthorized() => const SizedBox.shrink(),
    };
  }
}
