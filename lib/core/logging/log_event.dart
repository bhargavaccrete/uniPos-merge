import 'log_level.dart';

/// One saved problem. Every text field is already masked (LogMasker) before
/// an event is built, so an event can be saved or shared as it is.
///
/// Read first:
///   module  which part of the app      "CHECKOUT"
///   event   what + result              "SALE_SAVE_FAILED"
///   title   what broke, plain words    "Sale could not be saved"
///   reason  why                        "HiveError: Box has already been closed."
///   hint    whose side / next step
///   where   first line of our code in the stack trace, or "unknown"
///   screen  the screen that was open
///   steps   the user's last steps before the problem
class LogEvent {
  const LogEvent({
    required this.id,
    required this.timestamp,
    required this.level,
    required this.category,
    required this.side,
    required this.module,
    required this.event,
    required this.title,
    this.reason,
    this.hint,
    this.where,
    this.screen,
    this.steps = const [],
    this.error,
    this.stackTrace,
    this.ownerUserId,
    this.role,
    this.businessMode,
    this.appVersion,
    this.buildNumber,
    this.buildMode,
    this.device,
    this.count = 1,
    this.lastAt,
    this.extra = const {},
  });

  final String id;
  final DateTime timestamp; // UTC, first time it happened
  final LogLevel level;
  final String category;
  final String side; // app | phone | printer | network | user | unknown
  final String module;
  final String event;
  final String title;
  final String? reason;
  final String? hint;
  final String? where;
  final String? screen;
  final List<String> steps;
  final String? error;
  final String? stackTrace;

  /// Who was logged in when it happened; null = before login / after logout.
  final String? ownerUserId;
  final String? role;
  final String? businessMode;
  final String? appVersion;
  final String? buildNumber;
  final String? buildMode;
  final String? device;

  /// The same problem again within a minute raises count instead of a new entry.
  final int count;
  final DateTime? lastAt; // UTC, last repeat
  final Map<String, Object?> extra;

  bool get hasOwner => ownerUserId != null;

  LogEvent repeated(DateTime at) => LogEvent(
        id: id,
        timestamp: timestamp,
        level: level,
        category: category,
        side: side,
        module: module,
        event: event,
        title: title,
        reason: reason,
        hint: hint,
        where: where,
        screen: screen,
        steps: steps,
        error: error,
        stackTrace: stackTrace,
        ownerUserId: ownerUserId,
        role: role,
        businessMode: businessMode,
        appVersion: appVersion,
        buildNumber: buildNumber,
        buildMode: buildMode,
        device: device,
        count: count + 1,
        lastAt: at,
        extra: extra,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'timestamp': timestamp.toIso8601String(),
        'level': level.label,
        'module': module,
        'event': event,
        'title': title,
        if (reason != null) 'reason': reason,
        'category': category,
        'side': side,
        if (hint != null) 'hint': hint,
        if (where != null) 'where': where,
        if (screen != null) 'screen': screen,
        if (steps.isNotEmpty) 'steps': steps,
        if (extra.isNotEmpty) 'extra': extra,
        if (error != null) 'error': error,
        if (stackTrace != null) 'stackTrace': stackTrace,
        'owner': ownerUserId == null
            ? null
            : {'userId': ownerUserId, if (role != null) 'role': role},
        if (businessMode != null) 'businessMode': businessMode,
        if (appVersion != null) 'appVersion': appVersion,
        if (buildNumber != null) 'buildNumber': buildNumber,
        if (buildMode != null) 'buildMode': buildMode,
        if (device != null) 'device': device,
        'count': count,
        if (lastAt != null) 'lastAt': lastAt!.toIso8601String(),
      };

  static LogEvent fromJson(Map<String, dynamic> j) {
    final owner = j['owner'];
    String? s(String k) => j[k] is String ? j[k] as String : null;
    return LogEvent(
      id: j['id'] as String,
      timestamp: DateTime.parse(j['timestamp'] as String).toUtc(),
      level: LogLevel.parse(s('level')),
      category: s('category') ?? 'UNKNOWN',
      side: s('side') ?? 'unknown',
      module: s('module') ?? 'APP',
      event: s('event') ?? 'UNKNOWN',
      title: s('title') ?? '',
      reason: s('reason'),
      hint: s('hint'),
      where: s('where'),
      screen: s('screen'),
      steps: (j['steps'] as List?)?.whereType<String>().toList() ?? const [],
      error: s('error'),
      stackTrace: s('stackTrace'),
      ownerUserId: owner is Map ? owner['userId']?.toString() : null,
      role: owner is Map ? owner['role']?.toString() : null,
      businessMode: s('businessMode'),
      appVersion: s('appVersion'),
      buildNumber: s('buildNumber'),
      buildMode: s('buildMode'),
      device: s('device'),
      count: (j['count'] as num?)?.toInt() ?? 1,
      lastAt:
          s('lastAt') == null ? null : DateTime.parse(s('lastAt')!).toUtc(),
      extra: j['extra'] is Map
          ? Map<String, Object?>.from(j['extra'] as Map)
          : const {},
    );
  }
}
