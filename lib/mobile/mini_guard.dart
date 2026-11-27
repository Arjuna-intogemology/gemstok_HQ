import 'package:flutter/material.dart';

import '../actions/action_log.dart';
import '../app_theme.dart';
import 'mini_lock.dart';

/// Every change from the phone goes through here: a screen that says exactly what happens →
/// fingerprint → run → a line in the action log (on the phone). true = done.
/// Errors come back as the thrown text so the screen can show them.
Future<bool> miniGuarded(BuildContext context, String title, List<String> what, String action,
    Map<String, Object?> details, Future<void> Function() run,
    {String? showText}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title, style: jost(18, weight: 600)),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final w in what) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('• $w', style: jost(14))),
          if (showText != null)
            Container(
              margin: const EdgeInsets.only(top: 4),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: HqColors.background, borderRadius: BorderRadius.circular(6)),
              child: Text(showText, style: jost(14)),
            ),
          const SizedBox(height: 8),
          Text('Fingerprint comes next. This is written to the HQ Mini action log.', style: jost(12, color: HqColors.muted)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Continue')),
      ],
    ),
  );
  if (ok != true) return false;
  if (!await MiniLock.instance.confirm(title.toLowerCase())) {
    throw const GuardStop('Fingerprint not confirmed — nothing changed.');
  }
  try {
    await run();
    await ActionLog.write(action, {...details, 'from': 'phone'}, ok: true);
    return true;
  } catch (e) {
    await ActionLog.write(action, {...details, 'from': 'phone'}, ok: false, error: '$e');
    rethrow;
  }
}

class GuardStop implements Exception {
  const GuardStop(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Small coloured note (green = done, red = problem, yellow = heads-up).
class MiniNote extends StatelessWidget {
  const MiniNote(this.text, {super.key, this.color = HqColors.warn});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          border: Border.all(color: color.withValues(alpha: 0.5)),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(text, style: jost(13)),
      );
}

/// White box with a title, used for every section on the phone.
class MiniCard extends StatelessWidget {
  const MiniCard({super.key, this.title, required this.children, this.onTap});
  final String? title;
  final List<Widget> children;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        color: HqColors.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(side: const BorderSide(color: HqColors.line), borderRadius: BorderRadius.circular(10)),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (title != null) ...[Text(title!, style: jost(15, weight: 600)), const SizedBox(height: 8)],
              ...children,
            ]),
          ),
        ),
      );
}
