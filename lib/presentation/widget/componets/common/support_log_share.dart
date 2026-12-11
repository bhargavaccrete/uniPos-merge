import 'package:flutter/material.dart';

import 'package:billberrylite/core/logging/log_share_service.dart';
import 'package:billberrylite/domain/services/common/notification_service.dart';
import 'package:billberrylite/presentation/widget/componets/common/triple_tap_detector.dart';

/// Shares the device's error log (see LogShareService) and tells the user
/// what happened. Used by the hidden 3-tap on the login logo and the Settings
/// title, and by the visible button on the startup error screens.
abstract final class SupportLogShare {
  /// [useSnackBar] for screens outside the main app (startup error screens),
  /// where the NotificationService overlay is not mounted.
  static Future<void> run(BuildContext context,
      {bool useSnackBar = false}) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final box = context.findRenderObject() as RenderBox?;
    final origin = box == null || !box.hasSize
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    final (outcome, count, path) = await LogShareService.share(origin: origin);
    final logs = '$count error ${count == 1 ? 'log' : 'logs'}';
    final (String? text, bool isError) = switch (outcome) {
      LogShareOutcome.shared => ('$logs ready to share', false),
      LogShareOutcome.savedToFile => ('$logs saved to $path', false),
      LogShareOutcome.empty => ('No errors recorded', false),
      LogShareOutcome.failed => ('Could not share the logs. Try again.', true),
      LogShareOutcome.busy => (null, false),
    };
    if (text == null) return;
    if (useSnackBar) {
      messenger?.showSnackBar(SnackBar(content: Text(text)));
    } else if (isError) {
      NotificationService.instance.showError(text);
    } else {
      NotificationService.instance.showInfo(text);
    }
  }
}

/// Wraps [child] (a logo or title) with the hidden 3-tap log share. Looks
/// exactly like [child].
class SupportLogTapTarget extends StatelessWidget {
  const SupportLogTapTarget({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TripleTapDetector(
        onTripleTap: () => SupportLogShare.run(context),
        child: child,
      );
}
