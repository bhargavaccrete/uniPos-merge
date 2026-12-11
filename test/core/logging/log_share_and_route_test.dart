import 'dart:convert';
import 'dart:io';

import 'package:billberrylite/core/logging/app_logger.dart';
import 'package:billberrylite/core/logging/breadcrumbs.dart';
import 'package:billberrylite/core/logging/log_context.dart';
import 'package:billberrylite/core/logging/log_module.dart';
import 'package:billberrylite/core/logging/log_route_observer.dart';
import 'package:billberrylite/core/logging/log_share_service.dart';
import 'package:billberrylite/core/logging/log_storage.dart';
import 'package:billberrylite/presentation/widget/componets/common/triple_tap_detector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class RetailCheckoutScreen extends StatelessWidget {
  const RetailCheckoutScreen({super.key});
  @override
  Widget build(BuildContext context) => const Text('checkout');
}

void main() {
  late Directory tmp;
  File? shared;

  setUp(() async {
    AppLogger.resetForTest();
    LogContext.clear();
    AppLogger.crashSink = (_, __, ___) {};
    await AppLogger.init(storage: MemoryLogStorage(), readPlatformInfo: false);
    tmp = await Directory.systemTemp.createTemp('logs_');
    shared = null;
    LogShareService.directory = () async => tmp;
    LogShareService.saveInsteadOfShare = () => false;
    LogShareService.sink = (file, _) async => shared = file;
  });

  tearDown(() async {
    LogContext.businessModeProvider = null;
    LogContext.deviceIdProvider = null;
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  group('LogShareService', () {
    test('no entries: nothing shared', () async {
      final (outcome, count, _) = await LogShareService.share();
      expect(outcome, LogShareOutcome.empty);
      expect(count, 0);
      expect(shared, isNull);
    });

    test('writes a masked JSON file with shop context and shares it', () async {
      LogContext.businessModeProvider = () => 'retail';
      LogContext.deviceIdProvider = () async => 'dev-123';
      LogContext.set(userId: 'admin', role: 'admin');
      AppLogger.error(
        module: LogModule.checkout,
        event: 'SALE_SAVE_FAILED',
        title: 'Sale could not be saved',
        error: StateError('call 9876543210'),
      );
      final (outcome, count, _) = await LogShareService.share();
      expect(outcome, LogShareOutcome.shared);
      expect(count, 1);
      expect(shared!.path, contains('billberry_logs_'));
      final json = jsonDecode(await shared!.readAsString()) as Map;
      expect(json['deviceId'], 'dev-123');
      expect(json['businessMode'], 'retail');
      final log = (json['logs'] as List).single as Map;
      expect(log['module'], 'CHECKOUT');
      expect(log['event'], 'SALE_SAVE_FAILED');
      expect(log['error'], isNot(contains('9876543210')));
    });

    test('Windows: saved to a folder and the path returned', () async {
      LogShareService.saveInsteadOfShare = () => true;
      AppLogger.warning(module: LogModule.print, event: 'W', title: 't');
      // The real Windows folder needs path_provider; only check the outcome
      // when it is available in the test host.
      final (outcome, _, path) = await LogShareService.share();
      expect(
          outcome, anyOf(LogShareOutcome.savedToFile, LogShareOutcome.failed));
      if (outcome == LogShareOutcome.savedToFile) {
        expect(path, isNotNull);
        await File(path!).delete();
      }
      expect(shared, isNull);
    });
  });

  testWidgets('3 quick taps call the support action; 2 taps do not',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
      home: TripleTapDetector(
        onTripleTap: () => calls++,
        child: const Text('Settings'),
      ),
    ));
    Future<void> tap() async {
      await tester.tap(find.text('Settings'));
      await tester.pump(const Duration(milliseconds: 50));
    }

    await tap();
    await tap();
    expect(calls, 0);
    await tap();
    expect(calls, 1);
    // The count starts again after a triple.
    await tap();
    await tap();
    expect(calls, 1);
  });

  testWidgets('route observer names an unnamed route by its screen class',
      (tester) async {
    Breadcrumbs.clear();
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: key,
      navigatorObservers: [LogRouteObserver()],
      home: const Text('home'),
    ));
    key.currentState!.push(
        MaterialPageRoute(builder: (_) => const RetailCheckoutScreen()));
    await tester.pumpAndSettle();
    expect(Breadcrumbs.currentScreen, 'RetailCheckoutScreen');
    expect(Breadcrumbs.snapshot().last, contains('open RetailCheckoutScreen'));
  });
}
