import 'app_logger.dart';
import 'log_module.dart';

/// For MobX stores: records a caught failure with its stack trace and returns
/// the same text the store already shows in `errorMessage`.
///
///   } catch (e, s) {
///     errorMessage = logFailure('CATEGORY_LOAD_FAILED', 'Failed to load categories', e, s);
///   }
///
/// The store says its module once ([logModule]); a call site only says what
/// failed. Validation messages with no exception are not passed through here.
mixin StoreErrorLog {
  LogModule get logModule;

  String logFailure(
    String event,
    String title,
    Object error,
    StackTrace stack, {
    Map<String, Object?>? extra,
  }) {
    AppLogger.error(
      module: logModule,
      event: event,
      title: title,
      error: error,
      stack: stack,
      extra: extra,
    );
    return '$title: $error';
  }
}
