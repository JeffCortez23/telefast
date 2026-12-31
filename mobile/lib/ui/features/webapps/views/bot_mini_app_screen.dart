import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../core/theme.dart';

/// Native in-app Telegram Bot Mini App WebView (`messages.requestWebView`)
/// implementing the official `window.TelegramWebviewProxy.postEvent` JS bridge
/// with live header/background theming, haptics, and external link handling.
class BotMiniAppScreen extends StatefulWidget {
  const BotMiniAppScreen({
    super.key,
    required this.title,
    required this.url,
  });

  final String title;
  final String url;

  @override
  State<BotMiniAppScreen> createState() => _BotMiniAppScreenState();
}

class _BotMiniAppScreenState extends State<BotMiniAppScreen> {
  late final WebViewController _controller;
  double _progress = 0.0;
  Color? _headerColor;
  Color? _bgColor;

  static const _bridgeBootstrapJs = '''
    (function() {
      if (!window.TelegramWebviewProxy) {
        window.TelegramWebviewProxy = {
          postEvent: function(eventType, eventData) {
            try {
              TelegramBridge.postMessage(JSON.stringify({
                eventType: String(eventType || ''),
                eventData: eventData
              }));
            } catch (e) {}
          }
        };
      }
    })();
  ''';

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'TelegramBridge',
        onMessageReceived: (msg) => _handleWebAppEvent(msg.message),
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p / 100.0);
          },
          onPageStarted: (_) {
            _controller.runJavaScript(_bridgeBootstrapJs).ignore();
          },
          onPageFinished: (_) {
            _controller.runJavaScript(_bridgeBootstrapJs).ignore();
            if (mounted) setState(() => _progress = 1.0);
          },
        ),
      );
    final uri = Uri.tryParse(widget.url);
    if (uri != null) {
      _controller.loadRequest(uri);
    }
  }

  void _handleWebAppEvent(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return;
      final type = (decoded['eventType'] as String?) ?? '';
      final rawData = decoded['eventData'];
      Map<String, dynamic> data = const {};
      if (rawData is Map<String, dynamic>) {
        data = rawData;
      } else if (rawData is String && rawData.startsWith('{')) {
        final inner = jsonDecode(rawData);
        if (inner is Map<String, dynamic>) data = inner;
      }

      switch (type) {
        case 'web_app_close':
          if (mounted) Navigator.of(context).pop();
        case 'web_app_set_header_color':
          final parsed = _parseCssHex(data['color'] as String?);
          if (parsed != null && mounted) setState(() => _headerColor = parsed);
        case 'web_app_set_background_color':
          final parsed = _parseCssHex(data['color'] as String?);
          if (parsed != null && mounted) setState(() => _bgColor = parsed);
        case 'web_app_trigger_haptic_feedback':
          final style = (data['impact_style'] as String?) ??
              (data['type'] as String?) ??
              'light';
          if (style == 'heavy' || style == 'rigid') {
            HapticFeedback.heavyImpact();
          } else if (style == 'medium') {
            HapticFeedback.mediumImpact();
          } else if (style == 'selection_change') {
            HapticFeedback.selectionClick();
          } else {
            HapticFeedback.lightImpact();
          }
        case 'web_app_open_link':
          final link = data['url'] as String?;
          final uri = link != null ? Uri.tryParse(link) : null;
          if (uri != null) {
            launchUrl(uri, mode: LaunchMode.externalApplication);
          }
      }
    } catch (_) {}
  }

  Color? _parseCssHex(String? raw) {
    if (raw == null) return null;
    final clean = raw.trim().replaceFirst('#', '');
    if (clean.length == 6) {
      final v = int.tryParse('FF$clean', radix: 16);
      if (v != null) return Color(v);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<TeleFastColors>()!;
    final barBg = _headerColor ?? colors.iosBarBg;

    return Scaffold(
      backgroundColor: _bgColor ?? theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: barBg,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(CupertinoIcons.xmark, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            Text(
              'Mini App',
              style: TextStyle(fontSize: 11.5, color: colors.secondaryText),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Reload',
            icon: const Icon(CupertinoIcons.refresh, size: 19),
            onPressed: () => _controller.reload(),
          ),
          IconButton(
            tooltip: 'Open in Browser',
            icon: const Icon(CupertinoIcons.compass, size: 20),
            onPressed: () {
              final uri = Uri.tryParse(widget.url);
              if (uri != null) {
                launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
          ),
        ],
        bottom: _progress < 1.0
            ? PreferredSize(
                preferredSize: const Size.fromHeight(2.5),
                child: LinearProgressIndicator(
                  value: _progress > 0 ? _progress : null,
                  minHeight: 2.5,
                ),
              )
            : null,
      ),
      body: WebViewWidget(controller: _controller),
    );
  }
}
