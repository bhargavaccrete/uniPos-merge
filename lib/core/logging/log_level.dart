// How serious a log entry is. Only warning and above are saved on the phone
// (and later sent to the server); debug and info go to the debug console only.
enum LogLevel {
  debug,
  info,
  warning,
  error,
  fatal;

  bool get persisted => index >= LogLevel.warning.index;

  bool isAtLeast(LogLevel other) => index >= other.index;

  String get label => name.toUpperCase();

  static LogLevel parse(String? value) => LogLevel.values.firstWhere(
    (l) => l.label == value || l.name == value,
    orElse: () => LogLevel.error,
  );
}
