import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'yadisk.dart';

/// Вход в Яндекс внутри приложения (WebView). Возвращает OAuth-токен или null.
class YandexLoginPage extends StatefulWidget {
  final String clientId;
  const YandexLoginPage({super.key, required this.clientId});
  @override
  State<YandexLoginPage> createState() => _YandexLoginPageState();
}

class _YandexLoginPageState extends State<YandexLoginPage> {
  late final WebViewController _c;
  bool _loading = true;
  bool _done = false;
  String? _error;

  void _check(String url) {
    if (_done) return;
    final t = tokenFromUrl(url);
    if (t != null) {
      _done = true;
      if (mounted) Navigator.of(context).pop(t);
    }
  }

  @override
  void initState() {
    super.initState();
    final url = Uri.https('oauth.yandex.ru', '/authorize', {
      'response_type': 'token',
      'client_id': widget.clientId,
      'redirect_uri': yaRedirect,
      'force_confirm': 'yes',
    });
    _c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (r) {
          _check(r.url);
          return _done ? NavigationDecision.prevent : NavigationDecision.navigate;
        },
        onUrlChange: (ch) {
          final u = ch.url;
          if (u != null) _check(u);
        },
        onPageStarted: (u) {
          _check(u);
          if (mounted && !_done) setState(() => _loading = true);
        },
        onPageFinished: (u) {
          _check(u);
          if (mounted && !_done) setState(() => _loading = false);
        },
        onWebResourceError: (e) {
          if (e.isForMainFrame ?? true) {
            if (mounted && !_done) setState(() => _error = e.description);
          }
        },
      ));
    // чистим куки, чтобы можно было выбрать другой аккаунт
    WebViewCookieManager().clearCookies().whenComplete(() => _c.loadRequest(url));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Вход в Яндекс', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
              tooltip: 'Обновить',
              onPressed: () {
                setState(() => _error = null);
                _c.reload();
              },
              icon: const Icon(Icons.refresh)),
        ],
      ),
      body: Stack(children: [
        if (_error == null)
          WebViewWidget(controller: _c)
        else
          Center(
              child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Не удалось загрузить страницу входа:\n$_error',
                textAlign: TextAlign.center),
          )),
        if (_loading && _error == null) const LinearProgressIndicator(minHeight: 3),
      ]),
    );
  }
}
