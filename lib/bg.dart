import 'dart:convert';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';
import 'api.dart';
import 'parser.dart';

/// Фоновое обновление кэша (Android, минимальный интервал WorkManager - 15 минут).
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, input) async {
    try {
      final p = await SharedPreferences.getInstance();
      final s = p.getString('group');
      if (s != null) await Repo.sync(Group.fromJson(jsonDecode(s)));
    } catch (_) {}
    return true;
  });
}

Future<void> setupBackground() async {
  if (!Platform.isAndroid) return;
  try {
    await Workmanager().initialize(callbackDispatcher);
    await Workmanager().registerPeriodicTask('altstu-sync', 'altstu-sync',
        frequency: refreshEvery,
        constraints: Constraints(networkType: NetworkType.connected));
  } catch (_) {}
}
