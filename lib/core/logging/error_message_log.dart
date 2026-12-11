import 'app_logger.dart';
import 'breadcrumbs.dart';
import 'error_classifier.dart';
import 'log_module.dart';

/// Records the red error messages the user is shown
/// (`NotificationService.showError`), so a failure a screen caught and only
/// displayed still reaches the log.
///
/// Every message becomes a breadcrumb step. Only messages that read like a
/// failure ("Failed to…", "Error…", "Could not…") are saved, as WARNING
/// `USER_SAW_ERROR`; form checks such as "Please enter an amount" stay steps.
/// The module and `where` come from the screen file that showed the message.
abstract final class ErrorMessageLog {
  static final _failure = RegExp(
    r"error|fail|exception|could ?n[o']t|unable|not saved|went wrong",
    caseSensitive: false,
  );

  static bool looksLikeFailure(String message) => _failure.hasMatch(message);

  static void record(String message) {
    try {
      Breadcrumbs.add('saw error: $message');
      if (!looksLikeFailure(message)) return;
      final last = AppLogger.lastErrorAt;
      if (last != null &&
          AppLogger.now().difference(last) < const Duration(seconds: 3)) {
        return; // the screen is showing an error that was just logged
      }
      final stack = StackTrace.current;
      AppLogger.warning(
        module: moduleFor(ErrorClassifier.whereIn(stack)),
        event: 'USER_SAW_ERROR',
        title: message,
        stack: stack,
        category: categoryFor(message),
      );
    } catch (_) {
      // logging must never break showing the message
    }
  }

  /// A category from the message text, which often carries the error ($e).
  static String categoryFor(String message) {
    final m = message.toLowerCase();
    if (m.contains('hiveerror') || m.contains('box has already been closed')) {
      return 'STORAGE';
    }
    if (m.contains('filesystemexception') || m.contains('storage')) {
      return 'STORAGE';
    }
    if (m.contains('print')) return 'PRINTER';
    if (m.contains('socketexception') ||
        m.contains('clientexception') ||
        m.contains('timeout') ||
        m.contains('internet') ||
        m.contains('network')) {
      return 'NETWORK';
    }
    if (m.contains('licen')) return 'LICENCE';
    return 'UNKNOWN';
  }

  // Order matters: the first match wins ("sale_return" before "sale").
  static const _paths = <(String, LogModule)>[
    ('checkout', LogModule.checkout),
    ('return', LogModule.saleReturn),
    ('exchange', LogModule.exchange),
    ('eod', LogModule.eod),
    ('end day', LogModule.eod),
    ('endday', LogModule.eod),
    ('end_of_day', LogModule.eod),
    ('cash_drawer', LogModule.cashDrawer),
    ('drawer', LogModule.cashDrawer),
    ('print', LogModule.print),
    ('receipt', LogModule.print),
    ('label', LogModule.print),
    ('barcode', LogModule.print),
    ('import', LogModule.import),
    ('backup', LogModule.backup),
    ('restore', LogModule.backup),
    ('recovery', LogModule.backup),
    ('licen', LogModule.licence),
    ('otp', LogModule.licence),
    ('login', LogModule.auth),
    ('auth', LogModule.auth),
    ('_pin', LogModule.auth),
    ('pin_', LogModule.auth),
    ('purchase', LogModule.purchase),
    ('supplier', LogModule.purchase),
    ('grn', LogModule.purchase),
    ('damaged', LogModule.purchase),
    ('stock', LogModule.inventory),
    ('inventory', LogModule.inventory),
    ('expiry', LogModule.inventory),
    ('customer', LogModule.customer),
    ('credit', LogModule.customer),
    ('loyalty', LogModule.customer),
    ('staff', LogModule.staff),
    ('attendance', LogModule.staff),
    ('shift', LogModule.staff),
    ('report', LogModule.report),
    ('product', LogModule.product),
    ('attribute', LogModule.product),
    ('categor', LogModule.product),
    ('variant', LogModule.product),
    ('tax', LogModule.product),
    ('item', LogModule.product),
    ('menu', LogModule.product),
    ('setting', LogModule.settings),
    ('printer', LogModule.settings),
    ('cart', LogModule.billing),
    ('posscreen', LogModule.billing),
    ('pos_', LogModule.billing),
    ('/pos/', LogModule.billing),
    ('billing', LogModule.billing),
    ('hold', LogModule.billing),
    ('order', LogModule.billing),
    ('sale', LogModule.checkout),
  ];

  /// The module a source file belongs to, from its path; [LogModule.app]
  /// when nothing matches.
  static LogModule moduleFor(String? where) {
    if (where == null) return LogModule.app;
    final file = where.toLowerCase();
    for (final (key, module) in _paths) {
      if (file.contains(key)) return module;
    }
    return LogModule.app;
  }
}
