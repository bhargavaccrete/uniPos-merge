import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../init/crash_reporting.dart';
import 'breadcrumbs.dart';
import 'error_classifier.dart';
import 'log_context.dart';
import 'log_event.dart';
import 'log_level.dart';
import 'log_masker.dart';
import 'log_module.dart';
import 'log_storage.dart';

/// The one entry point for recording problems. See docs/modules/logging.md.
///
///   AppLogger.error(module: LogModule.checkout, event: 'SALE_SAVE_FAILED',
///       title: 'Sale could not be saved', error: e, stack: s);
///   AppLogger.step('Complete sale pressed');
///
/// Rules this class keeps, so logging never gets in the way of the app:
///  - every method returns void (init / flush / entries excepted) and never
///    throws; business code never awaits logging;
///  - only WARNING / ERROR / FATAL are saved; DEBUG / INFO go to the debug
///    console (INFO also becomes a breadcrumb step);
///  - the same problem again within 60 s raises `count`, at most 30 new
///    entries a minute, at most 500 entries / 7 days on the device;
///  - every text is masked (LogMasker) before it is printed or saved;
///  - ERROR entries are also sent to Crashlytics as non-fatal (release
///    Android only; FATAL ones already reach it through main.dart).
///
/// Kill switch: --dart-define=LOGGING_ENABLED=false.
abstract final class AppLogger {
  static LogStorage? _storage;
  static bool _ready = false;
  static bool _busy = false; // re-entrancy guard
  static List<LogEvent> _logs = [];
  static final List<LogEvent> _beforeInit = [];
  static Future<void> _writes = Future.value();
  static Timer? _saveTimer;
  static int _minuteStart = 0;
  static int _minuteCount = 0;
  static int suppressed = 0;

  /// When the last ERROR / FATAL was recorded. A red message shown right
  /// after it is the same problem, so ErrorMessageLog does not save it again.
  static DateTime? lastErrorAt;

  static const Duration dedupWindow = Duration(seconds: 60);
  static const int perMinuteCap = 30;
  static const Duration saveDelay = Duration(seconds: 1);

  // Tests replace the clock.
  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  static const bool _enabled =
      bool.fromEnvironment('LOGGING_ENABLED', defaultValue: true);

  /// Where ERROR entries are mirrored as non-fatal reports. Tests replace it.
  @visibleForTesting
  static void Function(Object error, StackTrace? stack, String reason)
      crashSink = _crashlytics;

  static void _crashlytics(Object error, StackTrace? stack, String reason) =>
      CrashReporting.recordError(error, stack, fatal: false, reason: reason);

  /// Loads saved entries and reads app / device info. Gives up after
  /// [timeout] and goes on without saving, so app start is never blocked.
  static Future<void> init({
    LogStorage? storage,
    Duration timeout = const Duration(seconds: 2),
    bool readPlatformInfo = true,
  }) async {
    if (!_enabled) return;
    try {
      await _init(
        storage ?? FileLogStorage(),
        readPlatformInfo,
      ).timeout(timeout);
    } catch (e) {
      if (kDebugMode) debugPrint('AppLogger: init failed ($e); saving is off');
    }
  }

  static Future<void> _init(LogStorage storage, bool readPlatformInfo) async {
    if (readPlatformInfo) await _readPlatformInfo();
    final saved = await storage.load();
    _storage = storage;
    _logs = applyLogLimits([...saved, ..._beforeInit], now: now());
    _beforeInit.clear();
    _ready = true;
    if (_logs.length != saved.length) _scheduleSave(immediate: true);
  }

  static Future<void> _readPlatformInfo() async {
    try {
      final info = await PackageInfo.fromPlatform();
      LogContext.appVersion = info.version;
      LogContext.buildNumber = info.buildNumber;
    } catch (_) {}
    try {
      if (kIsWeb) {
        LogContext.device = 'Web';
      } else if (Platform.isAndroid) {
        final a = await DeviceInfoPlugin().androidInfo;
        final abi = a.supportedAbis.isEmpty
            ? ''
            : ' · ${a.supportedAbis.first}';
        LogContext.device =
            'Android ${a.version.release} · ${a.manufacturer} ${a.model}$abi';
      } else if (Platform.isIOS) {
        final i = await DeviceInfoPlugin().iosInfo;
        LogContext.device = 'iOS ${i.systemVersion} · ${i.utsname.machine}';
      } else {
        LogContext.device = Platform.operatingSystem;
      }
    } catch (_) {}
  }

  // ─── Public API ─────────────────────────────────────────────────────────

  /// A user step for the breadcrumb trail (console in debug too).
  static void step(String text) {
    if (!_enabled) return;
    Breadcrumbs.add(text);
  }

  static void debug(LogModule module, String event, String title) {
    if (kDebugMode && _enabled) debugPrint('[${module.label}] $event: $title');
  }

  static void info(LogModule module, String event, String title) {
    if (!_enabled) return;
    if (kDebugMode) debugPrint('[${module.label}] $event: $title');
    Breadcrumbs.add('$event: $title');
  }

  static void warning({
    required LogModule module,
    required String event,
    required String title,
    Object? error,
    StackTrace? stack,
    String? category,
    String? side,
    String? reason,
    Map<String, Object?>? extra,
  }) => log(
    LogLevel.warning,
    module: module,
    event: event,
    title: title,
    error: error,
    stack: stack,
    category: category,
    side: side,
    reason: reason,
    extra: extra,
  );

  static void error({
    required LogModule module,
    required String event,
    required String title,
    Object? error,
    StackTrace? stack,
    String? category,
    String? side,
    String? reason,
    Map<String, Object?>? extra,
    bool toCrashlytics = true,
  }) => log(
    LogLevel.error,
    module: module,
    event: event,
    title: title,
    error: error,
    stack: stack,
    category: category,
    side: side,
    reason: reason,
    extra: extra,
    toCrashlytics: toCrashlytics,
  );

  static void fatal({
    required LogModule module,
    required String event,
    required String title,
    Object? error,
    StackTrace? stack,
    Map<String, Object?>? extra,
  }) => log(
    LogLevel.fatal,
    module: module,
    event: event,
    title: title,
    error: error,
    stack: stack,
    extra: extra,
  );

  /// Records [error] at [level] unless the classifier says it is expected.
  /// [classification] lets the API layer pass what it already worked out.
  static void log(
    LogLevel level, {
    required LogModule module,
    required String event,
    required String title,
    Object? error,
    StackTrace? stack,
    String? category,
    String? side,
    String? reason,
    Map<String, Object?>? extra,
    bool toCrashlytics = true,
  }) {
    if (!_enabled || _busy) {
      if (_busy && kDebugMode) {
        debugPrint('AppLogger: error while logging ($event)');
      }
      return;
    }
    _busy = true;
    try {
      final c = error == null
          ? null
          : ErrorClassifier.classify(error, stack: stack);
      if (c != null && c.expected) {
        info(module, event, c.reason);
        return;
      }
      final cat = category ?? c?.category ?? 'UNKNOWN';
      final trace = stack ?? (error is Error ? error.stackTrace : null);
      final entry = LogEvent(
        id: _newId(),
        timestamp: now().toUtc(),
        level: level,
        category: cat,
        side: side ??
            (category != null
                ? ErrorClassifier.sideFor(category)
                : c?.side ?? 'unknown'),
        module: module.label,
        event: event,
        title: LogMasker.text(title, max: LogMasker.titleMax) ?? '',
        reason: LogMasker.text(reason ?? c?.reason),
        hint: ErrorClassifier.hintFor(cat),
        where: ErrorClassifier.whereIn(trace ?? StackTrace.current),
        screen: Breadcrumbs.currentScreen,
        steps: Breadcrumbs.snapshot(),
        error: LogMasker.describe(error),
        stackTrace: LogMasker.stack(trace),
        ownerUserId: LogContext.userId,
        role: LogContext.role,
        businessMode: LogContext.businessMode,
        appVersion: LogContext.appVersion,
        buildNumber: LogContext.buildNumber,
        buildMode: kReleaseMode
            ? 'release'
            : (kProfileMode ? 'profile' : 'debug'),
        device: LogContext.device,
        extra: LogMasker.extra(extra),
      );
      _print(entry);
      if (level.persisted) _keep(entry);
      if (level.isAtLeast(LogLevel.error)) lastErrorAt = now();
      if (toCrashlytics && level == LogLevel.error) {
        crashSink(error ?? entry.title, trace, '${entry.module}/$event');
      }
    } catch (e) {
      if (kDebugMode) debugPrint('AppLogger: could not log $event ($e)');
    } finally {
      _busy = false;
    }
  }

  /// Saved entries of the user logged in now, plus entries made before any
  /// login. Another user's entries on the same phone are never included.
  static Future<List<LogEvent>> entriesForCurrentOwner() async {
    await flush();
    // One shop per device: admin sees every entry; staff see their own plus
    // entries made before any login.
    final user = LogContext.userId;
    return [
      for (final l in _ready ? _logs : _beforeInit)
        if (user == 'admin' || !l.hasOwner || l.ownerUserId == user) l,
    ];
  }

  /// Every saved entry (tests, debugging).
  static List<LogEvent> get all =>
      List.unmodifiable(_ready ? _logs : _beforeInit);

  /// Waits for pending saves.
  static Future<void> flush() async {
    if (_saveTimer?.isActive ?? false) {
      _saveTimer!.cancel();
      _save();
    }
    await _writes;
  }

  @visibleForTesting
  static void resetForTest() {
    _saveTimer?.cancel();
    _storage = null;
    _ready = false;
    _busy = false;
    _logs = [];
    _beforeInit.clear();
    _writes = Future.value();
    _minuteStart = 0;
    _minuteCount = 0;
    suppressed = 0;
    lastErrorAt = null;
    now = DateTime.now;
    crashSink = _crashlytics;
    Breadcrumbs.clear();
  }

  // ─── Internals ──────────────────────────────────────────────────────────

  static void _keep(LogEvent entry) {
    final list = _ready ? _logs : _beforeInit;
    final at = entry.timestamp;
    final i = list.lastIndexWhere((l) => _sameProblem(l, entry, at));
    if (i >= 0) {
      list[i] = list[i].repeated(at);
    } else {
      final minute = at.millisecondsSinceEpoch ~/ 60000;
      if (minute != _minuteStart) {
        _minuteStart = minute;
        _minuteCount = 0;
      }
      if (_minuteCount >= perMinuteCap) {
        suppressed++;
        return;
      }
      _minuteCount++;
      list.add(entry);
      if (!_ready && list.length > 50) list.removeAt(0);
    }
    if (_ready) {
      _logs = applyLogLimits(_logs, now: at);
      _scheduleSave(immediate: entry.level == LogLevel.fatal);
    }
  }

  static bool _sameProblem(LogEvent a, LogEvent b, DateTime at) =>
      a.module == b.module &&
      a.event == b.event &&
      a.category == b.category &&
      a.where == b.where &&
      a.reason == b.reason &&
      a.ownerUserId == b.ownerUserId &&
      a.title == b.title &&
      at.difference(a.lastAt ?? a.timestamp) <= dedupWindow;

  static void _scheduleSave({bool immediate = false}) {
    if (_storage == null) return;
    _saveTimer?.cancel();
    if (immediate) {
      _save();
    } else {
      _saveTimer = Timer(saveDelay, _save);
    }
  }

  static void _save() {
    final storage = _storage;
    if (storage == null) return;
    final snapshot = List<LogEvent>.of(_logs);
    _writes = _writes.then((_) async {
      try {
        await storage.saveAll(snapshot);
      } catch (e) {
        // Never log from here (it could loop); console only.
        if (kDebugMode) debugPrint('AppLogger: could not save logs ($e)');
      }
    });
  }

  static final Random _random = Random();

  static String _newId() {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final suffix =
        List.generate(12, (_) => chars[_random.nextInt(chars.length)]).join();
    return 'log_${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}$suffix';
  }

  static void _print(LogEvent e) {
    if (!kDebugMode) return;
    final b = StringBuffer(
      '[${e.level.label}] ${e.module}/${e.event}: ${e.title}',
    );
    if (e.reason != null) b.write('\n  why:   ${e.reason}');
    if (e.where != null) b.write('\n  where: ${e.where}');
    if (e.screen != null) b.write('\n  screen: ${e.screen}');
    debugPrint(b.toString());
  }
}
