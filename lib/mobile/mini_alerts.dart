import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:postgres/postgres.dart';
import 'package:workmanager/workmanager.dart';

import '../db/hq_db.dart';
import '../db/projects.dart';
import '../settings/key_store.dart';
import 'mini_store.dart';

/// Phone alerts: about every 15 minutes Android wakes HQ Mini in the background (even when it's closed
/// and locked). It COUNTS what's new since the last check — new sign-ups, new restore requests, new reports —
/// with the same read-only hq_reader logins, and shows one notification like
///   "2 new sign-ups · 1 restore request". No names in the notification; open HQ Mini (fingerprint) to see who.
/// The time "since" comes from the database clock, so the phone's clock can't make it miss or repeat.
class MiniAlerts {
  static const task = 'hq-mini-check';
  static final _notes = FlutterLocalNotificationsPlugin();

  /// Called at app start (main_mobile.dart).
  static Future<void> setUp() async {
    await Workmanager().initialize(miniCallbackDispatcher);
    await _initNotes();
    if (await isOn()) await _schedule();
  }

  static Future<void> _initNotes() async {
    await _notes.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
    );
  }

  static Future<void> _schedule() => Workmanager().registerPeriodicTask(
        task,
        task,
        frequency: const Duration(minutes: 15), // Android's shortest
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      );

  static Future<bool> isOn() async => (await MiniStore.read('alerts.json'))['on'] != false; // on unless turned off

  static Future<void> turn(bool on) async {
    final s = await MiniStore.read('alerts.json');
    await MiniStore.write('alerts.json', {...s, 'on': on});
    if (on) {
      await askPermission();
      await _schedule();
    } else {
      await Workmanager().cancelByUniqueName(task);
    }
  }

  /// Android 13+ asks "Allow notifications?" once.
  static Future<bool?> askPermission() => _notes
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
      ?.requestNotificationsPermission() ?? Future.value(true);

  /// Last check for Settings: "27 Nov 14:05 · 2 new sign-ups" (or the problem).
  static Future<Map<String, dynamic>> lastCheck() => MiniStore.read('alerts.json');

  /// One check (background every ~15 min, or "Check now" in Settings). Returns what it found, in words.
  static Future<String> checkNow({bool notify = true}) async {
    final state = await MiniStore.read('alerts.json');
    final since = DateTime.tryParse('${state['since'] ?? ''}');
    final counts = <String, int>{};
    DateTime? dbNow;
    var allRead = true;
    var anyConnected = false;

    Future<void> count(String projectId, String sql, List<String> labels) async {
      if (!await KeyStore.isSet(projectId)) return; // not connected on the phone → nothing to count
      anyConnected = true;
      Connection? conn;
      try {
        conn = await HqDb.open(hqProjects.firstWhere((p) => p.id == projectId));
        final r = (await conn.execute(sql, parameters: [since ?? DateTime.now().toUtc()])).first.toColumnMap();
        dbNow ??= r['now'] as DateTime?;
        if (since == null) return; // first check: only remember "from now on"
        for (final l in labels) {
          // every kind of report (people · stones · posts) adds up to one "reports" number
          final key = l.endsWith('reports') ? 'reports' : l;
          counts[key] = (counts[key] ?? 0) + ((r[l] as int?) ?? 0);
        }
      } catch (_) {
        allRead = false;
      } finally {
        await conn?.close();
      }
    }

    await count('gemstok', _gemstokSql, const ['signups', 'restores', 'reports']);
    await count('mkv', _mkvSql, const ['stone_reports']);
    await count('gemmit', _gemmitSql, const ['post_reports']);
    final parts = [
      for (final l in const ['restores', 'reports', 'signups'])
        if ((counts[l] ?? 0) > 0) _words(l, counts[l]!),
    ];

    final text = !anyConnected
        ? 'No database connected yet — Settings → Databases.'
        : since == null
        ? 'First check — alerts count from now on.'
        : parts.isEmpty
            ? (allRead ? 'Nothing new.' : 'Couldn\'t read every database — will try again.')
            : parts.join(' · ');
    await MiniStore.write('alerts.json', {
      ...state,
      // move "since" forward only when every connected database was read, so nothing is skipped
      if (allRead && dbNow != null) 'since': dbNow!.toUtc().toIso8601String(),
      'checked_at': DateTime.now().toIso8601String(),
      'result': text,
    });
    if (notify && parts.isNotEmpty) {
      await _initNotes();
      await _notes.show(
        id: 1,
        title: 'Gemstok HQ',
        body: '${parts.join(' · ')} — open HQ Mini, or the Mac for details',
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails('hq_alerts', 'HQ alerts',
              channelDescription: 'New sign-ups, restore requests and reports',
              importance: Importance.high,
              priority: Priority.high,
              visibility: NotificationVisibility.private), // lock screen shows "Gemstok HQ" only
        ),
      );
    }
    return text;
  }

  static String _words(String l, int n) => switch (l) {
        'signups' => '$n new sign-up${n == 1 ? '' : 's'}',
        'restores' => '$n restore request${n == 1 ? '' : 's'}',
        _ => '$n new report${n == 1 ? '' : 's'}',
      };

  // Counts only. The same tables and columns HQ on the Mac already reads.
  static const _gemstokSql = r'''
select now() as now,
  (select count(*) from public.members
     where created_at > $1::timestamptz and coalesce(is_deleted, false) = false)::int        as signups,
  (select count(*) from public.restore_requests
     where created_at > $1::timestamptz and status = 'pending')::int                         as restores,
  (select count(*) from public.trader_reports where created_at > $1::timestamptz)::int       as reports
''';
  static const _mkvSql = r'''
select now() as now, (select count(*) from public.stone_reports where created_at > $1::timestamptz)::int as stone_reports
''';
  static const _gemmitSql = r'''
select now() as now, (select count(*) from public.post_reports where created_at > $1::timestamptz)::int as post_reports
''';
}

/// Android starts this in the background (no screen). It must stay a top-level function.
@pragma('vm:entry-point')
void miniCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized(); // for the SSL certificate file
    try {
      if (await MiniAlerts.isOn()) await MiniAlerts.checkNow();
    } catch (_) {}
    KeyStore.forget(); // nothing stays in memory after the check
    return true;
  });
}
