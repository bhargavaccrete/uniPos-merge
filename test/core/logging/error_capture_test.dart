import 'dart:ui';

import 'package:billberrylite/core/logging/app_logger.dart';
import 'package:billberrylite/core/logging/error_capture.dart';
import 'package:billberrylite/core/logging/log_level.dart';
import 'package:billberrylite/core/logging/log_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MemoryLogStorage storage;

  setUp(() async {
    AppLogger.resetForTest();
    storage = MemoryLogStorage();
    await AppLogger.init(storage: storage, readPlatformInfo: false);
  });

  test('keeps and calls the previous handlers, then restores them', () async {
    final savedFlutter = FlutterError.onError;
    final savedPlatform = PlatformDispatcher.instance.onError;
    final savedBuilder = ErrorWidget.builder;
    var flutterCalls = 0;
    var platformCalls = 0;
    FlutterError.onError = (_) => flutterCalls++;
    PlatformDispatcher.instance.onError = (e, s) {
      platformCalls++;
      return true;
    };
    try {
      ErrorCapture.install(
        errorView: (_) => const SizedBox(),
        replaceErrorWidget: true,
      );
      expect(ErrorWidget.builder, isNot(same(savedBuilder)));

      FlutterError.onError!(
        FlutterErrorDetails(
          exception: StateError('build'),
          stack: StackTrace.current,
        ),
      );
      final handled = PlatformDispatcher.instance.onError!(
        StateError('async'),
        StackTrace.current,
      );

      expect(flutterCalls, 1);
      expect(platformCalls, 1);
      expect(handled, isTrue, reason: 'previous answer is returned');

      await AppLogger.flush();
      expect(storage.saved.map((e) => e.event), [
        'SCREEN_CRASHED',
        'UNCAUGHT_ASYNC_ERROR',
      ]);
      expect(storage.saved.every((e) => e.level == LogLevel.fatal), isTrue);

      ErrorCapture.uninstall();
      expect(ErrorCapture.installed, isFalse);
      expect(ErrorWidget.builder, same(savedBuilder));
      FlutterError.onError!(FlutterErrorDetails(exception: StateError('x')));
      expect(flutterCalls, 2);
    } finally {
      ErrorCapture.uninstall();
      FlutterError.onError = savedFlutter;
      PlatformDispatcher.instance.onError = savedPlatform;
      ErrorWidget.builder = savedBuilder;
    }
  });

  test(
    'with no previous platform handler it returns false (default reporting)',
    () {
      final savedFlutter = FlutterError.onError;
      final savedPlatform = PlatformDispatcher.instance.onError;
      PlatformDispatcher.instance.onError = null;
      FlutterError.onError = (_) {};
      try {
        ErrorCapture.install();
        expect(
          PlatformDispatcher.instance.onError!(
            StateError('x'),
            StackTrace.current,
          ),
          isFalse,
        );
      } finally {
        ErrorCapture.uninstall();
        FlutterError.onError = savedFlutter;
        PlatformDispatcher.instance.onError = savedPlatform;
      }
    },
  );

  test('layout overflow is a warning, not fatal', () async {
    final savedFlutter = FlutterError.onError;
    FlutterError.onError = (_) {};
    try {
      ErrorCapture.install();
      FlutterError.onError!(
        FlutterErrorDetails(
          exception: FlutterError(
            'A RenderFlex overflowed by 12 pixels on the right.',
          ),
        ),
      );
      await AppLogger.flush();
      expect(storage.saved.single.level, LogLevel.warning);
      expect(storage.saved.single.category, 'UI_LAYOUT');
    } finally {
      ErrorCapture.uninstall();
      FlutterError.onError = savedFlutter;
    }
  });
}
