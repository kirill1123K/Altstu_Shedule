import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'parser.dart';

/// Выбор группы прямо на сайте altstu.ru: пользователь вводит группу в форме сайта,
/// а приложение ловит переход на страницу расписания и берёт номер группы из адреса.
class SitePickerPage extends StatefulWidget {
  const SitePickerPage({super.key});
  @override
  State<SitePickerPage> createState() => _SitePickerPageState();
}

class _SitePickerPageState extends State<SitePickerPage> {
  late final WebViewController _c;
  bool _loading = true;
  bool _done = false;

  Future<void> _check(String url) async {
    if (_done) return;
    final u = Uri.tryParse(url);
    if (u == null) return;
    final m = RegExp(r'/(?:main/schedule|m/s)/(\d{5,})').firstMatch(u.path);
    if (m == null) return;
    _done = true;
    var name = '';
    try {
      final t = await _c.runJavaScriptReturningResult('document.body.innerText');
      var txt = t.toString();
      try {
        final d = jsonDecode(txt);
        if (d is String) txt = d;
      } catch (_) {}
      final g = RegExp(r'Группа:?\s*([^\s"\\]+)').firstMatch(txt);
      if (g != null) name = g[1]!;
    } catch (_) {}
    if (mounted) Navigator.of(context).pop(Group(m[1]!, name.isEmpty ? 'Группа ${m[1]}' : name));
  }

  @override
  void initState() {
    super.initState();
    _c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onUrlChange: (ch) {
          if (ch.url != null) _check(ch.url!);
        },
        onNavigationRequest: (r) {
          _check(r.url);
          return NavigationDecision.navigate;
        },
        onPageStarted: (u) {
          if (mounted) setState(() => _loading = true);
        },
        onPageFinished: (u) {
          if (mounted) setState(() => _loading = false);
          _check(u);
        },
      ))
      ..loadRequest(Uri.parse('https://www.altstu.ru/main/schedule/'));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Выберите группу на сайте',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
        actions: [IconButton(onPressed: () => _c.reload(), icon: const Icon(Icons.refresh))],
      ),
      body: Stack(children: [
        WebViewWidget(controller: _c),
        if (_loading) const LinearProgressIndicator(minHeight: 3),
      ]),
    );
  }
}
