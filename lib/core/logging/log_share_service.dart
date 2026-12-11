import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'app_logger.dart';
import 'log_context.dart';
import 'log_module.dart';

enum LogShareOutcome { shared, savedToFile, empty, failed, busy }

typedef LogShareSink = Future<void> Function(File file, Rect? origin);

/// Support action: writes the saved entries to
/// billberry_logs_yyyyMMdd_HHmmss.json and opens the Share sheet (WhatsApp,
/// email, Drive…). Entries are already masked. No storage permission needed.
///
/// On Windows the file is kept in Documents/BillBerry/logs instead and its
/// path is returned, since a desktop share sheet is not reliable there.
abstract final class LogShareService {
  static bool _busy = false;

  @visibleForTesting
  static LogShareSink sink = _shareSheet;
  @visibleForTesting
  static Future<Directory> Function() directory = getTemporaryDirectory;
  @visibleForTesting
  static bool Function() saveInsteadOfShare =
      () => !kIsWeb && Platform.isWindows;

  /// What happened, how many entries were in the file, and (Windows) where
  /// the file was saved.
  static Future<(LogShareOutcome, int, String?)> share({Rect? origin}) async {
    if (_busy) return (LogShareOutcome.busy, 0, null);
    _busy = true;
    try {
      final logs = await AppLogger.entriesForCurrentOwner();
      if (logs.isEmpty) return (LogShareOutcome.empty, 0, null);
      final now = DateTime.now();
      final toFolder = saveInsteadOfShare();
      final dir = toFolder ? await _windowsFolder() : await directory();
      final file = File('${dir.path}${Platform.pathSeparator}${fileName(now)}');
      await file.writeAsString(
        const JsonEncoder.withIndent('  ').convert({
          'app': 'billberry',
          'appVersion': LogContext.appVersion,
          'buildNumber': LogContext.buildNumber,
          'device': LogContext.device,
          'deviceId': await LogContext.deviceId(),
          'businessMode': LogContext.businessMode,
          'plan': LogContext.plan,
          'exportedAt': now.toUtc().toIso8601String(),
          'exportedBy': LogContext.userId == null
              ? null
              : {'userId': LogContext.userId, 'role': LogContext.role},
          'suppressed': AppLogger.suppressed,
          'count': logs.length,
          'logs': [for (final l in logs) l.toJson()],
        }),
        flush: true,
      );
      if (toFolder) {
        AppLogger.info(LogModule.app, 'LOGS_SAVED', '${logs.length} entries');
        return (LogShareOutcome.savedToFile, logs.length, file.path);
      }
      await sink(file, origin);
      AppLogger.info(LogModule.app, 'LOGS_SHARED', '${logs.length} entries');
      return (LogShareOutcome.shared, logs.length, null);
    } catch (e, s) {
      AppLogger.warning(
        module: LogModule.app,
        event: 'LOGS_SHARE_FAILED',
        title: 'Could not share the log file',
        error: e,
        stack: s,
      );
      return (LogShareOutcome.failed, 0, null);
    } finally {
      _busy = false;
    }
  }

  static String fileName(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return 'billberry_logs_${t.year}${two(t.month)}${two(t.day)}_'
        '${two(t.hour)}${two(t.minute)}${two(t.second)}.json';
  }

  static Future<Directory> _windowsFolder() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}${Platform.pathSeparator}BillBerry'
        '${Platform.pathSeparator}logs');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static Future<void> _shareSheet(File file, Rect? origin) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/json')],
        subject: 'Bill Berry error logs',
        sharePositionOrigin: origin,
      ),
    );
  }
}
