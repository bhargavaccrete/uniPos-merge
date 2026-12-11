import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'log_event.dart';
import 'log_level.dart';

// Where saved log entries live on the phone.
abstract class LogStorage {
  Future<List<LogEvent>> load();
  Future<void> saveAll(List<LogEvent> logs);
}

// app_logs.json in the app's private support folder (same folder as the
// Outbox's outbox.json). Written to a temp file first, then renamed, so a
// crash mid-write never leaves a half file. Not encrypted: Android keeps the
// folder private to the app, and entries are masked before they get here.
class FileLogStorage implements LogStorage {
  FileLogStorage({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directory;
  File? _file;

  Future<File?> _target() async {
    if (kIsWeb) return null;
    return _file ??= File('${(await _directory()).path}/app_logs.json');
  }

  @override
  Future<List<LogEvent>> load() async {
    final file = await _target();
    if (file == null || !await file.exists()) return [];
    try {
      final json = jsonDecode(await file.readAsString());
      final list = json is Map ? json['logs'] : null;
      if (list is! List) return [];
      final out = <LogEvent>[];
      for (final item in list) {
        // One broken entry is skipped; the rest are kept.
        try {
          if (item is Map) {
            out.add(LogEvent.fromJson(Map<String, dynamic>.from(item)));
          }
        } catch (_) {}
      }
      return out;
    } catch (_) {
      // Damaged file: start again rather than stop logging.
      return [];
    }
  }

  @override
  Future<void> saveAll(List<LogEvent> logs) async {
    final file = await _target();
    if (file == null) return;
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
      jsonEncode({
        'version': 1,
        'logs': [for (final l in logs) l.toJson()],
      }),
      flush: true,
    );
    await tmp.rename(file.path);
  }
}

/// In-memory storage (tests, web).
class MemoryLogStorage implements LogStorage {
  List<LogEvent> saved = [];
  int saves = 0;

  @override
  Future<List<LogEvent>> load() async => List.of(saved);

  @override
  Future<void> saveAll(List<LogEvent> logs) async {
    saves++;
    saved = List.of(logs);
  }
}

/// Keeps entries from the last [maxAge] and at most [maxEntries]. When there
/// are too many, the oldest WARNINGs go first, then the oldest of the rest,
/// so ERROR / FATAL entries are kept longest. Result stays oldest first.
List<LogEvent> applyLogLimits(
  List<LogEvent> logs, {
  required DateTime now,
  int maxEntries = 500,
  Duration maxAge = const Duration(days: 7),
}) {
  final cutoff = now.toUtc().subtract(maxAge);
  final fresh = logs
      .where((l) => (l.lastAt ?? l.timestamp).isAfter(cutoff))
      .toList();
  var extra = fresh.length - maxEntries;
  if (extra <= 0) return fresh;
  final drop = <LogEvent>{};
  for (final l in fresh) {
    if (extra == 0) break;
    if (l.level == LogLevel.warning) {
      drop.add(l);
      extra--;
    }
  }
  for (final l in fresh) {
    if (extra == 0) break;
    if (!drop.contains(l)) {
      drop.add(l);
      extra--;
    }
  }
  return fresh.where((l) => !drop.contains(l)).toList();
}
