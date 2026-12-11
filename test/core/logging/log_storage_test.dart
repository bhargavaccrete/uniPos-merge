import 'dart:io';

import 'package:billberrylite/core/logging/log_event.dart';
import 'package:billberrylite/core/logging/log_level.dart';
import 'package:billberrylite/core/logging/log_storage.dart';
import 'package:flutter_test/flutter_test.dart';

LogEvent ev(String id, DateTime at, {LogLevel level = LogLevel.error}) =>
    LogEvent(
      id: id,
      timestamp: at,
      level: level,
      category: 'APP_BUG',
      side: 'app',
      module: 'APP',
      event: 'E',
      title: 't',
      ownerUserId: '45',
      steps: const ['10:00:00 open x'],
      extra: const {'invoiceNo': 'INV-00042'},
    );

void main() {
  final now = DateTime.utc(2026, 12, 8, 12);

  test('LogEvent JSON round trip', () {
    final e = ev('log_1', now).repeated(now.add(const Duration(seconds: 5)));
    final back = LogEvent.fromJson(e.toJson());
    expect(back.id, 'log_1');
    expect(back.level, LogLevel.error);
    expect(back.ownerUserId, '45');
    expect(back.count, 2);
    expect(back.steps, ['10:00:00 open x']);
    expect(back.extra['invoiceNo'], 'INV-00042');
  });

  test('drops entries older than 7 days', () {
    final logs = [
      ev('old', now.subtract(const Duration(days: 8))),
      ev('new', now),
    ];
    expect(applyLogLimits(logs, now: now).map((e) => e.id), ['new']);
  });

  test('over the limit: oldest warnings go first, order kept', () {
    final logs = [
      ev('e1', now),
      ev('w1', now, level: LogLevel.warning),
      ev('e2', now),
      ev('w2', now, level: LogLevel.warning),
      ev('e3', now),
    ];
    final kept = applyLogLimits(logs, now: now, maxEntries: 3);
    expect(kept.map((e) => e.id), ['e1', 'e2', 'e3']);
    final kept2 = applyLogLimits(logs, now: now, maxEntries: 2);
    expect(kept2.map((e) => e.id), ['e2', 'e3']);
  });

  group('FileLogStorage', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('dms_logs_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('saves and loads', () async {
      final s = FileLogStorage(directory: () async => dir);
      await s.saveAll([ev('a', now), ev('b', now)]);
      final loaded = await FileLogStorage(directory: () async => dir).load();
      expect(loaded.map((e) => e.id), ['a', 'b']);
      expect(File('${dir.path}/app_logs.json.tmp').existsSync(), isFalse);
    });

    test('damaged file starts empty', () async {
      File('${dir.path}/app_logs.json').writeAsStringSync('{not json');
      expect(await FileLogStorage(directory: () async => dir).load(), isEmpty);
    });

    test('one broken entry is skipped', () async {
      File('${dir.path}/app_logs.json').writeAsStringSync(
        '{"version":1,"logs":[{"bad":true},'
        '{"id":"ok","timestamp":"2026-12-08T12:00:00.000Z","level":"ERROR","title":"t"}]}',
      );
      final loaded = await FileLogStorage(directory: () async => dir).load();
      expect(loaded.map((e) => e.id), ['ok']);
    });
  });
}
