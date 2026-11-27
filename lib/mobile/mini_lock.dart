import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:local_auth/local_auth.dart';

import '../blogs/blog_api.dart';
import '../settings/key_store.dart';

/// HQ Mini's lock (the phone).
/// Locked when: the app starts · you leave the app (home button, other app, screen off) ·
/// 5 minutes without a touch · you press Lock. Unlocked only by fingerprint / face (or the phone's PIN).
/// Locking forgets the keys in memory and the blog sign-in, and throws every loaded number away.
class MiniLock extends ChangeNotifier with WidgetsBindingObserver {
  MiniLock() {
    instance = this;
    WidgetsBinding.instance.addObserver(this);
    _ticker = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!_locked && DateTime.now().difference(_last) >= idleLimit) lock();
    });
  }

  static late MiniLock instance;
  /// The app's navigator — locking closes every open page and dialog (editor, settings, camera) first.
  static final navigatorKey = GlobalKey<NavigatorState>();
  static const idleLimit = Duration(minutes: 5);

  final _auth = LocalAuthentication();
  Timer? _ticker;
  DateTime _last = DateTime.now();
  bool _locked = true;
  bool _busy = false;
  int _away = 0; // > 0 while the gallery, camera or the fingerprint sheet is open — leaving for those doesn't lock
  String? message;

  bool get locked => _locked;
  bool get busy => _busy;

  void activity() => _last = DateTime.now();

  /// Run [f] while the phone shows something outside HQ Mini (gallery, camera, fingerprint sheet).
  Future<T> whileAway<T>(Future<T> Function() f) async {
    _away++;
    try {
      return await f();
    } finally {
      _away--;
      _last = DateTime.now();
    }
  }

  /// Fingerprint / face (or PIN). true = it's you.
  Future<bool> confirm(String reason) => whileAway(() async {
        try {
          return await _auth.authenticate(localizedReason: reason);
        } catch (e) {
          message = 'Fingerprint could not run: $e';
          return false;
        }
      });

  Future<void> unlock() async {
    if (_busy) return;
    _busy = true;
    message = null;
    notifyListeners();
    final ok = await confirm('unlock HQ Mini');
    if (ok) {
      _locked = false;
      _last = DateTime.now();
    } else {
      message ??= 'Not unlocked. Try again.';
    }
    _busy = false;
    notifyListeners();
  }

  void lock() {
    if (_locked) return;
    _locked = true;
    navigatorKey.currentState?.popUntil((r) => r.isFirst); // nothing stays on screen behind the lock
    KeyStore.forget();
    BlogApi.forget();
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.paused || state == AppLifecycleState.hidden) && _away == 0) lock();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
