import 'log_masker.dart';

// The user's last steps (screens opened, API calls, key buttons), kept in
// memory only. Copied into a log entry when a problem happens, so the entry
// shows what the user was doing. Never saved or sent on its own.
abstract final class Breadcrumbs {
  static const int max = 15;
  static final List<String> _steps = [];

  /// The screen open right now (route name), set by LogRouteObserver.
  static String? currentScreen;

  static void add(String step) {
    try {
      final now = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final time = '${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
      _steps.add('$time ${LogMasker.text(step, max: 120)}');
      if (_steps.length > max) _steps.removeRange(0, _steps.length - max);
    } catch (_) {
      // a breadcrumb must never break the app
    }
  }

  static List<String> snapshot() => List.unmodifiable(_steps);

  static void clear() {
    _steps.clear();
    currentScreen = null;
  }
}
