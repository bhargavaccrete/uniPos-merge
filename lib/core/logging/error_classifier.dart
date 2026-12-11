import 'dart:async' show TimeoutException;
import 'dart:io' show FileSystemException, SocketException, HttpException;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive_ce/hive.dart' show HiveError;
import 'package:http/http.dart' as http;

import 'log_level.dart';

/// What a caught error means, in plain words: which category, whose side,
/// why, a hint, and whether it is EXPECTED (never saved as a problem).
class Classification {
  const Classification({
    required this.category,
    required this.side,
    required this.level,
    required this.reason,
    required this.hint,
    this.expected = false,
  });

  final String category;
  final String side; // app | phone | printer | network | user | unknown
  final LogLevel level; // suggested level
  final String reason;
  final String hint;
  final bool expected;
}

/// Turns a caught error into a category for a POS that works offline: the
/// app's own data (Hive), the phone's storage, the printer, the network
/// (licence and OTP calls only) or a bug in our code.
abstract final class ErrorClassifier {
  static const _hints = {
    'APP_BUG': 'Bug in the app code. Fix at the "where" line.',
    'UI_LAYOUT': 'Screen layout problem (text or widget did not fit).',
    'STORAGE':
        'Could not read or write data on the phone (storage full, damaged, or a closed box).',
    'DATA':
        'Saved data was missing a field or had the wrong type. Check the model / adapter at "where".',
    'PRINTER':
        'Printer problem: off, out of paper, not paired, or wrong printer selected.',
    'NETWORK':
        'No internet or the server did not answer. Not a bug unless it keeps happening with a good signal.',
    'LICENCE': 'Licence check or activation problem. Check the licence server and key.',
    'DATA_MISMATCH':
        'Numbers did not add up (totals, payments, stock). Compare "expected" and "actual" in extra.',
    'VALIDATION': 'User input was not accepted. Expected, not a bug.',
    'EXPECTED': 'Expected by the app. Not a bug.',
    'UNKNOWN': 'Unclassified error. Read the error and stack trace.',
  };

  static String hintFor(String category) =>
      _hints[category] ?? _hints['UNKNOWN']!;

  /// Default side for a category given by the caller.
  static String sideFor(String category) => switch (category) {
        'STORAGE' => 'phone',
        'PRINTER' => 'printer',
        'NETWORK' || 'LICENCE' => 'network',
        'VALIDATION' || 'EXPECTED' => 'user',
        'UNKNOWN' => 'unknown',
        _ => 'app',
      };

  static Classification classify(Object? error, {StackTrace? stack}) {
    try {
      return _classify(error, stack);
    } catch (_) {
      return _c('UNKNOWN', 'unknown', LogLevel.error, _firstLine(error));
    }
  }

  static Classification _classify(Object? e, StackTrace? stack) {
    if (e is SocketException ||
        e is http.ClientException ||
        e is HttpException) {
      return _c('NETWORK', 'network', LogLevel.warning,
          'No connection: ${_firstLine(e)}');
    }
    if (e is TimeoutException) {
      return _c('NETWORK', 'network', LogLevel.warning,
          'Timed out: ${_firstLine(e)}');
    }
    if (e is HiveError) {
      return _c('STORAGE', 'phone', LogLevel.error,
          'App data: ${_firstLine(e)}');
    }
    if (e is FileSystemException) {
      return _c('STORAGE', 'phone', LogLevel.warning,
          'Phone storage: ${e.message}${e.path == null ? '' : ' (${_fileName(e.path!)})'}');
    }
    if (e is FlutterError || e is FlutterErrorDetails) {
      final text = _firstLine(e);
      if (text.contains('overflowed') || text.contains('RenderFlex')) {
        return _c('UI_LAYOUT', 'app', LogLevel.warning, 'Screen layout: $text');
      }
      return _c('APP_BUG', 'app', LogLevel.error, 'App error: $text');
    }
    if (_inPrinting(stack) && (e is PlatformException || e is StateError)) {
      return _c('PRINTER', 'printer', LogLevel.warning,
          'Printer: ${_firstLine(e)}');
    }
    if (e is TypeError || e is FormatException || e is NoSuchMethodError) {
      final text = _firstLine(e);
      // Null check / wrong type inside a model or adapter = saved data was
      // missing a field or not in the expected shape.
      if (_inDataLayer(stack)) {
        return _c('DATA', 'app', LogLevel.error,
            'Could not read saved data: $text');
      }
      return _c('APP_BUG', 'app', LogLevel.error, 'App error: $text');
    }
    if (e is PlatformException) {
      return _c('UNKNOWN', 'phone', LogLevel.error,
          'Phone feature failed: ${e.code}${e.message == null ? '' : ' – ${e.message}'}');
    }
    if (e is RangeError ||
        e is StateError ||
        e is ArgumentError ||
        e is UnsupportedError) {
      return _c('APP_BUG', 'app', LogLevel.error, 'App error: ${_firstLine(e)}');
    }
    final ours = whereIn(stack);
    if (ours != null && ours != 'unknown') {
      return _c('APP_BUG', 'app', LogLevel.error, 'App error: ${_firstLine(e)}');
    }
    return _c('UNKNOWN', 'unknown', LogLevel.error, _firstLine(e));
  }

  static final _ourFrame =
      RegExp(r'package:billberrylite/[^\s)]+?\.dart(?::\d+)?');

  /// The first line of OUR code in [stack], skipping the logging code itself
  /// ("package:billberrylite/…/sale_store.dart:212"); "unknown" when the trace
  /// has none (e.g. an obfuscated release trace), null when there is no trace.
  static String? whereIn(StackTrace? stack) {
    if (stack == null) return null;
    final text = stack.toString();
    if (text.trim().isEmpty) return null;
    for (final m in _ourFrame.allMatches(text)) {
      final frame = m.group(0)!;
      if (frame.contains('/core/logging/') ||
          frame.contains('/services/common/notification_service.dart')) {
        continue;
      }
      return frame;
    }
    return 'unknown';
  }

  static bool _inDataLayer(StackTrace? stack) {
    final where = whereIn(stack);
    if (where == null) return false;
    return where.contains('/data/models/') ||
        where.contains('.g.dart') ||
        where.contains('adapter');
  }

  static bool _inPrinting(StackTrace? stack) {
    final where = whereIn(stack)?.toLowerCase();
    if (where == null) return false;
    return where.contains('print') || where.contains('esc_pos');
  }

  static String _fileName(String path) =>
      path.split(RegExp(r'[\\/]')).last;

  static String _firstLine(Object? e) {
    final s = (e is FlutterErrorDetails ? e.exceptionAsString() : '$e').trim();
    final line = s.split('\n').first;
    return line.length > 300 ? '${line.substring(0, 300)}…' : line;
  }

  static Classification _c(
    String category,
    String side,
    LogLevel level,
    String reason, {
    bool expected = false,
  }) =>
      Classification(
        category: category,
        side: side,
        level: level,
        reason: reason,
        hint: hintFor(category),
        expected: expected,
      );
}
