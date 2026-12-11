import 'dart:io';

import 'package:billberrylite/core/logging/app_logger.dart';
import 'package:billberrylite/core/logging/breadcrumbs.dart';
import 'package:billberrylite/core/logging/data_checks.dart';
import 'package:billberrylite/core/logging/error_classifier.dart';
import 'package:billberrylite/core/logging/error_message_log.dart';
import 'package:billberrylite/core/logging/log_context.dart';
import 'package:billberrylite/core/logging/log_level.dart';
import 'package:billberrylite/core/logging/log_module.dart';
import 'package:billberrylite/core/logging/log_storage.dart';
import 'package:billberrylite/core/logging/store_error_log.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart' show HiveError;

class _FakeStore with StoreErrorLog {
  @override
  LogModule get logModule => LogModule.product;
}

void main() {
  late MemoryLogStorage storage;
  late List<String> crashReasons;
  var clock = DateTime.utc(2026, 12, 12, 10);

  setUp(() async {
    AppLogger.resetForTest();
    LogContext.clear();
    clock = DateTime.utc(2026, 12, 12, 10);
    AppLogger.now = () => clock;
    crashReasons = [];
    AppLogger.crashSink = (e, s, reason) => crashReasons.add(reason);
    storage = MemoryLogStorage();
    await AppLogger.init(storage: storage, readPlatformInfo: false);
  });

  group('AppLogger', () {
    test('only warning and above are saved', () async {
      AppLogger.debug(LogModule.app, 'D', 'debug');
      AppLogger.info(LogModule.app, 'I', 'info');
      AppLogger.warning(module: LogModule.app, event: 'W', title: 'warn');
      AppLogger.error(
          module: LogModule.app, event: 'E', title: 'err', error: StateError('x'));
      await AppLogger.flush();
      expect(storage.saved.map((e) => e.level),
          [LogLevel.warning, LogLevel.error]);
    });

    test('module is the fixed upper-case label', () async {
      AppLogger.error(
          module: LogModule.saleReturn,
          event: 'RETURN_SAVE_FAILED',
          title: 't',
          error: StateError('x'));
      AppLogger.error(
          module: LogModule.cashDrawer,
          event: 'E',
          title: 't',
          error: StateError('y'));
      await AppLogger.flush();
      expect(storage.saved.map((e) => e.module), ['RETURN', 'CASH_DRAWER']);
    });

    test('same problem within 60 s raises count', () async {
      for (var i = 0; i < 3; i++) {
        AppLogger.error(
            module: LogModule.app, event: 'E', title: 'same', error: StateError('x'));
        clock = clock.add(const Duration(seconds: 20));
      }
      clock = clock.add(const Duration(seconds: 90));
      AppLogger.error(
          module: LogModule.app, event: 'E', title: 'same', error: StateError('x'));
      await AppLogger.flush();
      expect(storage.saved.map((e) => e.count), [3, 1]);
    });

    test('at most 30 new entries a minute', () async {
      for (var i = 0; i < 40; i++) {
        AppLogger.error(
            module: LogModule.app, event: 'E$i', title: 't', error: StateError('$i'));
      }
      await AppLogger.flush();
      expect(storage.saved.length, AppLogger.perMinuteCap);
      expect(AppLogger.suppressed, 10);
    });

    test('stamps owner, screen and steps; masks text', () async {
      LogContext.set(userId: 'st_7', role: 'cashier');
      LogContext.businessModeProvider = () => 'retail';
      Breadcrumbs.currentScreen = 'RetailCheckoutScreen';
      AppLogger.step('Complete sale pressed');
      AppLogger.error(
        module: LogModule.checkout,
        event: 'SALE_SAVE_FAILED',
        title: 'Call 9876543210 failed',
        error: StateError('pin=1234'),
        extra: {'invoiceNo': 'INV-00042', 'customerName': 'Ramesh'},
      );
      await AppLogger.flush();
      final e = storage.saved.single;
      expect(e.ownerUserId, 'st_7');
      expect(e.role, 'cashier');
      expect(e.businessMode, 'retail');
      expect(e.screen, 'RetailCheckoutScreen');
      expect(e.steps.last, contains('Complete sale pressed'));
      expect(e.title, 'Call *** failed');
      expect(e.error, contains('pin=***'));
      expect(e.extra, {'invoiceNo': 'INV-00042'});
      expect(e.id, startsWith('log_'));
      LogContext.businessModeProvider = null;
    });

    test('where skips the logging code and points at the app line', () {
      final stack = StackTrace.fromString(
          '#0 AppLogger.log (package:billberrylite/core/logging/app_logger.dart:200:5)\n'
          '#1 NotificationService.showError (package:billberrylite/domain/services/common/notification_service.dart:106:5)\n'
          '#2 _CheckoutState._run (package:billberrylite/presentation/screens/retail/checkout_screen.dart:612:9)\n'
          '#3 main (package:flutter/src/widgets/framework.dart:1:1)');
      expect(ErrorClassifier.whereIn(stack),
          'package:billberrylite/presentation/screens/retail/checkout_screen.dart:612');
      expect(ErrorClassifier.whereIn(StackTrace.fromString('#0 x (dart:async)')),
          'unknown');
      expect(ErrorClassifier.whereIn(null), isNull);
    });

    test('ERROR goes to Crashlytics as non-fatal; warning / fatal / opt-out do not',
        () async {
      AppLogger.error(
          module: LogModule.checkout,
          event: 'SALE_SAVE_FAILED',
          title: 't',
          error: StateError('a'));
      AppLogger.warning(
          module: LogModule.print, event: 'W', title: 't', error: StateError('b'));
      AppLogger.fatal(
          module: LogModule.app, event: 'F', title: 't', error: StateError('c'));
      AppLogger.error(
          module: LogModule.startup,
          event: 'STARTUP_FAILED',
          title: 't',
          error: StateError('d'),
          toCrashlytics: false);
      expect(crashReasons, ['CHECKOUT/SALE_SAVE_FAILED']);
    });

    test('admin sees every entry; staff see their own and pre-login ones',
        () async {
      AppLogger.warning(module: LogModule.app, event: 'PRE', title: 'before login');
      LogContext.set(userId: 'st_1', role: 'cashier');
      AppLogger.warning(module: LogModule.app, event: 'S1', title: 'staff 1');
      LogContext.set(userId: 'st_2', role: 'cashier');
      AppLogger.warning(module: LogModule.app, event: 'S2', title: 'staff 2');

      expect((await AppLogger.entriesForCurrentOwner()).map((e) => e.event),
          ['PRE', 'S2']);
      LogContext.set(userId: 'admin', role: 'admin');
      expect((await AppLogger.entriesForCurrentOwner()).map((e) => e.event),
          ['PRE', 'S1', 'S2']);
    });
  });

  group('ErrorClassifier (POS categories)', () {
    test('Hive and file errors are STORAGE on the phone', () {
      expect(ErrorClassifier.classify(HiveError('Box has already been closed.')).category,
          'STORAGE');
      expect(ErrorClassifier.classify(const FileSystemException('full', '/a/b.json')).side,
          'phone');
    });

    test('network errors are NETWORK warnings', () {
      final c = ErrorClassifier.classify(const SocketException('refused'));
      expect(c.category, 'NETWORK');
      expect(c.level, LogLevel.warning);
    });

    test('other errors in our code are APP_BUG', () {
      expect(ErrorClassifier.classify(StateError('x'), stack: StackTrace.current)
          .category, 'APP_BUG');
    });
  });

  group('ErrorMessageLog (red messages)', () {
    test('failure messages are saved with module from the file that showed them',
        () async {
      ErrorMessageLog.record('Failed to load customers: HiveError: closed');
      await AppLogger.flush();
      final e = storage.saved.single;
      expect(e.event, 'USER_SAW_ERROR');
      expect(e.level, LogLevel.warning);
      expect(e.category, 'STORAGE');
      expect(e.title, 'Failed to load customers: HiveError: closed');
    });

    test('form checks stay steps and are not saved', () async {
      ErrorMessageLog.record('Please enter actual cash amount');
      ErrorMessageLog.record('Name is required');
      await AppLogger.flush();
      expect(storage.saved, isEmpty);
      expect(Breadcrumbs.snapshot().last, contains('Name is required'));
    });

    test('a message right after a logged ERROR is not saved twice', () async {
      AppLogger.error(
          module: LogModule.checkout,
          event: 'SALE_SAVE_FAILED',
          title: 'Sale could not be saved',
          error: StateError('x'));
      ErrorMessageLog.record('Error processing checkout: Bad state: x');
      clock = clock.add(const Duration(seconds: 10));
      ErrorMessageLog.record('Could not print: offline');
      await AppLogger.flush();
      expect(storage.saved.map((e) => e.event),
          ['SALE_SAVE_FAILED', 'USER_SAW_ERROR']);
    });

    test('module from path', () {
      String w(String f) => 'package:billberrylite/presentation/screens/$f:10';
      expect(ErrorMessageLog.moduleFor(w('retail/checkout_screen.dart')),
          LogModule.checkout);
      expect(ErrorMessageLog.moduleFor(w('retail/sale_return_screen.dart')),
          LogModule.saleReturn);
      expect(ErrorMessageLog.moduleFor(w('retail/eod_screen.dart')),
          LogModule.eod);
      expect(ErrorMessageLog.moduleFor(w('retail/stock_adjustment_screen.dart')),
          LogModule.inventory);
      expect(ErrorMessageLog.moduleFor(w('retail/purchase_order_screen.dart')),
          LogModule.purchase);
      expect(ErrorMessageLog.moduleFor(w('retail/posscreen.dart')),
          LogModule.billing);
      expect(ErrorMessageLog.moduleFor(null), LogModule.app);
    });
  });

  group('StoreErrorLog', () {
    test('logs with the store module and returns the text shown today',
        () async {
      final text = _FakeStore().logFailure('CATEGORIES_LOAD_FAILED',
          'Failed to load categories', StateError('boom'), StackTrace.current);
      expect(text, 'Failed to load categories: Bad state: boom');
      await AppLogger.flush();
      final e = storage.saved.single;
      expect(e.module, 'PRODUCT');
      expect(e.event, 'CATEGORIES_LOAD_FAILED');
      expect(e.title, 'Failed to load categories');
      expect(e.level, LogLevel.error);
    });
  });

  group('DataChecks', () {
    test('payments that add up log nothing', () async {
      final ok = DataChecks.salePayments(
        invoiceNo: 'INV-00001',
        paymentLegs: [
          {'method': 'cash', 'amount': 2000.0},
          {'method': 'upi', 'amount': 2032.0},
        ],
        paidAmount: 4032,
        grandTotal: 4032,
      );
      await AppLogger.flush();
      expect(ok, isTrue);
      expect(storage.saved, isEmpty);
    });

    test('a payment gap logs DATA_MISMATCH with both figures', () async {
      final ok = DataChecks.salePayments(
        invoiceNo: 'INV-00002',
        paymentLegs: [
          {'method': 'cash', 'amount': 2000.0},
        ],
        paidAmount: 4032,
        grandTotal: 4032,
      );
      await AppLogger.flush();
      expect(ok, isFalse);
      final e = storage.saved.single;
      expect(e.event, 'DATA_MISMATCH');
      expect(e.category, 'DATA_MISMATCH');
      expect(e.extra['expected'], 4032);
      expect(e.extra['actual'], 2000.0);
    });

    test('negative stock logs DATA_MISMATCH', () async {
      expect(
          DataChecks.stockNotNegative(
              module: LogModule.inventory, productId: 'p1', stockAfter: 3),
          isTrue);
      expect(
          DataChecks.stockNotNegative(
              module: LogModule.inventory, productId: 'p1', stockAfter: -2),
          isFalse);
      await AppLogger.flush();
      expect(storage.saved.single.title, 'Stock went below zero');
    });
  });
}
