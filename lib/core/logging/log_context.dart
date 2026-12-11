/// Who is logged in and on what the app runs; stamped on every log entry.
/// IDs only: never names, phone numbers or PINs.
///
/// [set] on login, [clear] on logout. Device and app facts are filled once by
/// `AppLogger.init`; [businessMode], [plan] and [deviceId] are read live when
/// an entry is made, so the logging code does not import app stores.
abstract final class LogContext {
  /// 'admin' or the staff member's id. Null before login / after logout.
  static String? userId;

  /// 'admin' or the staff role.
  static String? role;

  static String? Function()? businessModeProvider;
  static String? Function()? planProvider;
  static Future<String?> Function()? deviceIdProvider;

  static String? appVersion;
  static String? buildNumber;
  static String? device;

  static void set({required String userId, String? role}) {
    LogContext.userId = userId;
    LogContext.role = role;
  }

  static void clear() {
    userId = null;
    role = null;
  }

  static String? get businessMode => _read(businessModeProvider);
  static String? get plan => _read(planProvider);

  static Future<String?> deviceId() async {
    try {
      return await deviceIdProvider?.call();
    } catch (_) {
      return null;
    }
  }

  static String? _read(String? Function()? provider) {
    try {
      return provider?.call();
    } catch (_) {
      return null; // a context read must never break logging
    }
  }
}
