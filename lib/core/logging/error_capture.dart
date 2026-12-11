import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'app_logger.dart';
import 'log_module.dart';

// Catches errors nobody handled and records them as FATAL entries:
//  - FlutterError.onError        build / layout / paint errors (red screen)
//  - PlatformDispatcher.onError  uncaught async errors (a Future that threw)
//  - ErrorWidget.builder         what shows in place of a broken widget
//
// Flutter's own behaviour is kept: the previous handlers still run after
// logging (console output, test failures), PlatformDispatcher keeps the
// previous handler's answer (false = default reporting), and the friendly
// error view is used in release / profile only — debug keeps the red screen.
//
// Not captured (outside Dart): native Android / iOS crashes, ANRs, the OS
// killing the app, errors in other isolates. See docs/modules/logging.md.
abstract final class ErrorCapture {
  static bool _installed = false;
  static FlutterExceptionHandler? _previousFlutter;
  static ErrorCallback? _previousPlatform;
  static ErrorWidgetBuilder? _previousBuilder;

  // Last error seen, to skip the same error reported twice in a row (Flutter
  // can report one build failure through more than one path).
  static String? _lastKey;
  static DateTime? _lastAt;

  static bool get installed => _installed;

  /// [errorView] replaces the broken widget in release / profile builds.
  /// [replaceErrorWidget] lets tests force or skip the replacement.
  static void install({
    Widget Function(FlutterErrorDetails details)? errorView,
    bool? replaceErrorWidget,
  }) {
    if (_installed) return;
    _installed = true;

    _previousFlutter = FlutterError.onError;
    FlutterError.onError = (details) {
      _record(details.exception, details.stack, flutter: details);
      final previous = _previousFlutter;
      if (previous != null) {
        previous(details);
      } else {
        FlutterError.presentError(details);
      }
    };

    final dispatcher = PlatformDispatcher.instance;
    _previousPlatform = dispatcher.onError;
    dispatcher.onError = (error, stack) {
      _record(error, stack);
      return _previousPlatform?.call(error, stack) ?? false;
    };

    if (errorView != null && (replaceErrorWidget ?? !kDebugMode)) {
      _previousBuilder = ErrorWidget.builder;
      ErrorWidget.builder = (details) {
        try {
          return errorView(details);
        } catch (_) {
          return _previousBuilder!(details);
        }
      };
    }
  }

  /// Puts back the handlers that were there before [install] (tests).
  static void uninstall() {
    if (!_installed) return;
    FlutterError.onError = _previousFlutter;
    PlatformDispatcher.instance.onError = _previousPlatform;
    if (_previousBuilder != null) ErrorWidget.builder = _previousBuilder!;
    _previousFlutter = null;
    _previousPlatform = null;
    _previousBuilder = null;
    _lastKey = null;
    _lastAt = null;
    _installed = false;
  }

  static void _record(
    Object error,
    StackTrace? stack, {
    FlutterErrorDetails? flutter,
  }) {
    try {
      final key = '${error.runtimeType}|$error';
      final now = DateTime.now();
      if (key == _lastKey &&
          _lastAt != null &&
          now.difference(_lastAt!).inSeconds < 2) {
        return;
      }
      _lastKey = key;
      _lastAt = now;

      final text = '$error';
      final layout =
          flutter != null &&
          (text.contains('overflowed') || text.contains('RenderFlex'));
      final what = flutter?.context?.toDescription();
      if (layout) {
        AppLogger.warning(
          module: LogModule.app,
          event: 'LAYOUT_ERROR',
          title: 'Screen layout problem${what == null ? '' : ' ($what)'}',
          error: error,
          stack: stack,
          category: 'UI_LAYOUT',
          side: 'app',
        );
      } else if (flutter != null && flutter.silent) {
        // Errors Flutter itself marks as unimportant (e.g. image load).
        AppLogger.warning(
          module: LogModule.app,
          event: 'FLUTTER_ERROR_SILENT',
          title: 'Minor screen error${what == null ? '' : ' ($what)'}',
          error: error,
          stack: stack,
        );
      } else {
        AppLogger.fatal(
          module: LogModule.app,
          event: flutter != null ? 'SCREEN_CRASHED' : 'UNCAUGHT_ASYNC_ERROR',
          title: flutter != null
              ? 'Screen stopped working${what == null ? '' : ' ($what)'}'
              : 'Unhandled error in background work',
          error: error,
          stack: stack,
        );
      }
    } catch (_) {
      // Capture must never throw.
    }
  }
}
