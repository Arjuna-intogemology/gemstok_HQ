import 'package:flutter/material.dart';

import '../actions/action_log.dart';
import '../app_theme.dart';
import '../blogs/blog_drafts.dart';
import 'mini_alerts.dart';
import 'mini_home.dart';
import 'mini_lock.dart';
import 'mini_store.dart';

/// HQ Mini — the Android phone version of Gemstok HQ: Today · Messages · Blogs · Leads · Find a person.
/// Same code as the Mac for the parts it shares (db/, blogs/, messages/). Build:
///   flutter build apk --release -t lib/mobile/main_mobile.dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final base = await MiniStore.base();
  BlogDrafts.baseOverride = base; // drafts + action log live in the phone's private app folder
  ActionLog.baseOverride = base;
  try {
    await MiniAlerts.setUp();
  } catch (_) {} // alerts are a help; the app must open without them
  runApp(MiniApp(lock: MiniLock()));
}

class MiniApp extends StatelessWidget {
  const MiniApp({super.key, required this.lock});
  final MiniLock lock;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'HQ Mini',
      navigatorKey: MiniLock.navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: hqTheme(),
      builder: (context, child) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => lock.activity(),
        onPointerMove: (_) => lock.activity(),
        child: child,
      ),
      home: ListenableBuilder(
        listenable: lock,
        // Locked → only the lock screen. Unlocking builds everything fresh; locking throws it away.
        builder: (context, _) => lock.locked ? _LockScreen(lock: lock) : MiniHome(lock: lock),
      ),
    );
  }
}

class _LockScreen extends StatefulWidget {
  const _LockScreen({required this.lock});
  final MiniLock lock;
  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> with WidgetsBindingObserver {
  bool _asked = false; // fingerprint already offered by itself since the app came to the front

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _auto());
  }

  /// Ask once by itself when the app is in front. Cancel → it waits for the Unlock button (no nagging).
  void _auto() {
    if (_asked || widget.lock.busy) return;
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    _asked = true;
    widget.lock.unlock();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _asked = false;
    if (state == AppLifecycleState.resumed) _auto();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lock;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Image.asset('assets/logo/hq_logo.png', height: 72),
              const SizedBox(height: 16),
              Text('HQ Mini', style: jost(26, weight: 600)),
              const SizedBox(height: 6),
              Text('Locked', style: jost(14, color: HqColors.muted)),
              const SizedBox(height: 28),
              FilledButton.icon(
                onPressed: l.busy ? null : l.unlock,
                icon: const Icon(Icons.fingerprint),
                label: const Text('Unlock'),
              ),
              if (l.message != null) ...[
                const SizedBox(height: 14),
                Text(l.message!, textAlign: TextAlign.center, style: jost(13, color: HqColors.bad)),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
