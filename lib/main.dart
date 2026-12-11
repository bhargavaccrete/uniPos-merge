import 'dart:async';
import 'dart:ui' show PlatformDispatcher;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:billberrylite/util/color.dart';
import 'package:billberrylite/util/common/app_responsive.dart';
import 'package:billberrylite/core/di/service_locator.dart';
import 'package:billberrylite/core/config/app_config.dart';
import 'package:billberrylite/core/init/hive_init.dart';
import 'package:billberrylite/core/init/hive_safe_open.dart';
import 'package:billberrylite/core/init/mode_services.dart';
import 'package:billberrylite/core/init/release_logging.dart';
import 'package:billberrylite/core/init/crash_reporting.dart';
import 'package:billberrylite/core/logging/logging.dart';
import 'package:billberrylite/core/logging/error_capture.dart';
import 'package:billberrylite/core/logging/log_route_observer.dart';
import 'package:billberrylite/domain/services/common/device_id_service.dart';
import 'package:billberrylite/presentation/widget/componets/common/app_error_view.dart';
import 'package:billberrylite/presentation/widget/componets/common/support_log_share.dart';
import 'package:billberrylite/core/plan/plan_gate.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:billberrylite/data/repositories/business_type_repository.dart';
import 'package:billberrylite/presentation/screens/common/recovery/startup_recovery_screen.dart';
import 'package:billberrylite/core/routes/app_routes.dart';
import 'package:billberrylite/core/routes/routes_name.dart';


import 'domain/store/restaurant/appStore.dart';
import 'domain/store/restaurant/license_store.dart';
import 'domain/services/common/notification_service.dart';
import 'util/restaurant/restaurant_session.dart';
import 'domain/services/retail/retail_checkout_commit.dart';
import 'domain/services/restaurant/stock_journal.dart';
import 'domain/services/restaurant/void_order_commit.dart';
import 'domain/services/common/local_notification_service.dart';
import 'package:billberrylite/presentation/screens/retail/login_screen.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:billberrylite/presentation/screens/restaurant/customer_display/customer_display_app.dart';
final appStore = AppStore();

final GlobalKey<ScaffoldMessengerState> rootScaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

/// Entry point of the customer-facing second screen, started by
/// CustomerDisplayController.kt in its own engine. Must live in this library.
@pragma('vm:entry-point')
void customerDisplayMain() => runCustomerDisplay();

void main() {
  // AND-34: no app logs in release builds. The outer zone also covers the
  // error handlers below (runZonedGuarded's onError runs in this zone).
  silenceDebugPrintInRelease();
  runZoned(_main, zoneSpecification: releaseLogZone());
}

void _main() async {
  // 🔴 CRITICAL: Catch ALL errors to prevent white screen
  FlutterError.onError = (FlutterErrorDetails details) {
    debugPrint('🔴🔴🔴 FLUTTER ERROR CAUGHT 🔴🔴🔴');
    debugPrint('Exception: ${details.exception}');
    debugPrint('Stack trace: ${details.stack}');
    FlutterError.presentError(details);
    CrashReporting.recordFlutterError(details);
  };

  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();

    // Crashlytics before Hive, so a startup failure is reported too. Release
    // builds on Android/iOS only; local, no network wait; never throws.
    await CrashReporting.init();
    // Async errors outside this zone. `false` keeps the default handling.
    PlatformDispatcher.instance.onError = (error, stack) {
      CrashReporting.recordError(error, stack, fatal: true);
      return false;
    };

    // On-device error log (see docs/modules/logging.md). After Crashlytics:
    // ErrorCapture chains the handlers above, so both still receive errors.
    // Gives up after 2 s and never blocks startup.
    await AppLogger.init();
    LogContext.businessModeProvider = () => AppConfig.businessMode.name;
    LogContext.planProvider = () => PlanGate.planLabel;
    LogContext.deviceIdProvider = DeviceIdService.getDeviceId;
    ErrorCapture.install(errorView: (_) => const AppErrorView());

    // Poppins is bundled locally (assets/fonts/, registered in pubspec.yaml)
    // so GoogleFonts.poppins() must never try to fetch it over the network —
    // this app needs to work fully offline.
    GoogleFonts.config.allowRuntimeFetching = false;

    // Enable Wake Lock to prevent device from going to sleep
    WakelockPlus.enable();

    try {
      await _openData();
      await _startServices();
    } on HiveStartupBlocked catch (blocked) {
      // M4: a box could not be opened safely. Nothing has started; the
      // Recovery screen continues startup only once every box opens.
      runApp(StartupRecoveryApp(
        blocked: blocked,
        onRecovered: _startAfterRecovery,
        navigatorKey: navigatorKey,
        scaffoldMessengerKey: rootScaffoldMessengerKey,
      ));
      // Reported after the Recovery screen is up (non-fatal).
      CrashReporting.recordError(blocked, StackTrace.current,
          fatal: false, reason: 'hive_startup_blocked');
      AppLogger.error(
        module: LogModule.startup,
        event: 'DATA_OPEN_BLOCKED',
        title: 'App data could not be opened safely; Recovery screen shown',
        error: blocked,
        stack: StackTrace.current,
        category: 'STORAGE',
        toCrashlytics: false,
      );
      return;
    } catch (e, stackTrace) {
      debugPrint('🔴🔴🔴 INITIALIZATION ERROR 🔴🔴🔴');
      debugPrint('Error: $e');
      debugPrint('Stack trace: $stackTrace');
      CrashReporting.recordError(e, stackTrace,
          fatal: false, reason: 'startup_init_failed');
      AppLogger.error(
        module: LogModule.startup,
        event: 'STARTUP_FAILED',
        title: 'App could not start',
        error: e,
        stack: stackTrace,
        toCrashlytics: false,
      );
      runApp(ErrorApp(error: e.toString()));
      return;
    }

    runApp(const BillBerryApp());

    // Ask for notification permission once the Activity is truly RESUMED.
    // Firing from addPostFrameCallback alone is unreliable on cold start: the
    // first frame paints during the launch-screen transition, before the
    // Android 13+ activity resumes, so the POST_NOTIFICATIONS dialog is
    // scheduled on resume.
    _NotificationPermissionRequester.scheduleOnResume();
  }, (error, stackTrace) {
    debugPrint('🔴🔴🔴 ZONE ERROR CAUGHT 🔴🔴🔴');
    debugPrint('Error: $error');
    debugPrint('Stack trace: $stackTrace');
    CrashReporting.recordError(error, stackTrace, fatal: true);
    AppLogger.fatal(
      module: LogModule.app,
      event: 'UNCAUGHT_ERROR',
      title: 'Unhandled error in background work',
      error: error,
      stack: stackTrace,
    );
  });
}

/// Requests the Android 13+ notification permission on the first confirmed
/// `resumed` lifecycle event, then removes itself. Waiting for `resumed` (not
/// just the first frame) is what makes the POST_NOTIFICATIONS prompt reliable
/// on a cold start — see the call site in [main].
class _NotificationPermissionRequester with WidgetsBindingObserver {
  _NotificationPermissionRequester._();
  bool _done = false;

  static void scheduleOnResume() {
    final r = _NotificationPermissionRequester._();
    // Already resumed (warm start)? go now. Else wait for the resumed event.
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      r._fire();
    } else {
      WidgetsBinding.instance.addObserver(r);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _fire();
  }

  void _fire() {
    if (_done) return;
    _done = true;
    WidgetsBinding.instance.removeObserver(this);
    LocalNotificationService.instance.requestPermissionIfNeeded();
  }
}

/// Recovery succeeded (every box is open): normal startup from the service
/// locator on. A failed restore attempt may already have built the locator.
Future<void> _startAfterRecovery() async {
  try {
    if (locator.isRegistered<BusinessTypeRepository>()) {
      await resetServiceLocator();
    }
    await _startServices();
  } catch (e, stackTrace) {
    CrashReporting.recordError(e, stackTrace,
        fatal: false, reason: 'startup_after_recovery_failed');
    AppLogger.error(
      module: LogModule.startup,
      event: 'STARTUP_AFTER_RECOVERY_FAILED',
      title: 'App could not start after recovery',
      error: e,
      stack: stackTrace,
      toCrashlytics: false,
    );
    runApp(ErrorApp(error: e.toString()));
    return;
  }
  runApp(const BillBerryApp());
  _NotificationPermissionRequester.scheduleOnResume();
}

Future<void> _openData() async {
  debugPrint('🚀 Starting app initialization...');

  // Initialize Hive with Flutter and register common adapters
  // await HiveInit.init();


// Open common boxes (needed regardless of business mode)


  // Steps 1-4: Hive, AppConfig, common boxes, business boxes. Throws
  // HiveStartupBlocked (shown by ErrorApp) if any box could not be opened
  // safely — so nothing below can run with a missing box. Damaged originals
  // are preserved, never repaired or deleted.
  debugPrint('📦 Steps 1-4/7: Opening data...');
  await HiveInit.openStartupBoxes();
  debugPrint('✅ Data opened - Mode: ${AppConfig.businessMode.name}');
  for (final r in HiveSafeOpen.repairs) {
    debugPrint('🛟 ${r.boxName}: unfinished last write dropped; original kept at '
        '${r.preserved.path}');
  }
}

/// Safe metadata on crash reports: business mode, plan label and app version
/// only (see [CrashReporting.setContext]). Never blocks startup.
Future<void> _attachCrashContext() async {
  if (!CrashReporting.isCollecting) return;
  try {
    final info = await PackageInfo.fromPlatform();
    await CrashReporting.setContext(
      businessMode: AppConfig.businessMode.name,
      plan: PlanGate.planLabel,
      appVersion: '${info.version}+${info.buildNumber}',
    );
  } catch (_) {}
}

/// Everything after the data is open. Never runs while a box is missing.
Future<void> _startServices() async {

  // Setup GetIt dependency injection
  // IMPORTANT: This must be called AFTER boxes are initialized
  debugPrint('💉 Step 5/7: Setting up service locator...');
  await setupServiceLocator();
  debugPrint('✅ Service locator ready');

  // Pre-load license cache so RestaurantGuard can check synchronously.
  await locator<LicenseStore>().loadCachedLicense();
  debugPrint('🔑 License cache loaded');
  unawaited(_attachCrashContext());

  // Finish any Settle stock work a crash or force-close left unfinished,
  // before the first sale can touch the same items. Never throws; an entry
  // that still fails stays for the next Settle or start.
  if (AppConfig.isRestaurant) {
    final pending = await StockJournal.recoverAll();
    if (pending.isNotEmpty) {
      debugPrint('⚠️ Stock journal: ${pending.length} entry(ies) still pending');
    }
    // A void a stop left part-way: its record decides whether the stock return
    // is finished or the void never happened. Never throws.
    final voids = await VoidOrderCommit.recoverAll();
    if (voids.isNotEmpty) {
      debugPrint('⚠️ Void recovery: ${voids.length} entry(ies) still pending');
    }
    // An item cancel (POS or Captain) a stop left part-way: the saved order
    // decides whether its stock return is owed. Never throws.
    final cancels = await StockJournal.recoverCancels();
    if (cancels.isNotEmpty) {
      debugPrint('⚠️ Cancel recovery: ${cancels.length} entry(ies) still pending');
    }
    // Same for a goods receipt a stop left as a draft (S-06) — before any
    // sale can move the stock its interrupted lines are judged by.
    final receipts = await restaurantPurchaseOrderStore.resumeInterruptedReceipts();
    if (receipts > 0) debugPrint('📦 Finished $receipts interrupted goods receipt(s)');
  }

  // Finish any Retail sale a crash left saved but unfinished, before the first
  // sale can bill its cart again. Never throws; a failed entry stays for the
  // next start.
  if (AppConfig.isRetail) {
    final pending = await RetailCheckoutCommit.recoverAll();
    if (pending.isNotEmpty) {
      debugPrint('⚠️ Retail checkout: ${pending.length} sale(s) still pending');
    }
  }

  // Fire server validation in background — does not block startup.
  // The RestaurantGuard Observer reacts automatically if status changes.
  locator<LicenseStore>().checkStatusInBackground();


  // Per-mode startup (settings, Restaurant session lifecycle, auto-backup,
  // LAN server, notifications) — same steps and order as before, now shared
  // with the setup wizard and guarded to run once per process (WF-6).
  await ModeServices.start();

  // Debug: Print initialization status
  debugPrint('');
  debugPrint('✅✅✅ APP INITIALIZATION COMPLETE ✅✅✅');
  debugPrint('   Business Mode: ${AppConfig.businessMode.name}');
  debugPrint('   Setup Complete: ${AppConfig.isSetupComplete}');
  debugPrint('   Retail Boxes Open: ${HiveInit.areRetailBoxesOpen}');
  debugPrint('');
}

// Error screen to show instead of white screen
class ErrorApp extends StatelessWidget {
  final String error;
  const ErrorApp({Key? key, required this.error}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.red[50],
        body: SafeArea(
          // Scrolls: a blocked start lists every affected box and its copy.
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.error_outline, size: 80, color: Colors.red[700]),
                SizedBox(height: 24),
                Text(
                  'App Initialization Failed',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Colors.red[900],
                  ),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 16),
                Container(
                  padding: EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.red[300]!),
                  ),
                  child: Text(
                    error,
                    style: TextStyle(
                      fontSize: 14,
                      fontFamily: 'monospace',
                      color: Colors.black87,
                    ),
                  ),
                ),
                SizedBox(height: 24),
                // Support: the error log, so the shop can send it without
                // the app starting.
                Builder(
                  builder: (context) => OutlinedButton.icon(
                    onPressed: () =>
                        SupportLogShare.run(context, useSnackBar: true),
                    icon: const Icon(Icons.bug_report_outlined),
                    label: const Text('Share error log'),
                  ),
                ),
                SizedBox(height: 16),
                Text(
                  'Check the console logs for detailed error information',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey[700],
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class BillBerryApp extends StatelessWidget {
  const BillBerryApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      scaffoldMessengerKey: rootScaffoldMessengerKey,
      navigatorObservers: [LogRouteObserver()],
      title: 'Bill Berry Lite',
      debugShowCheckedModeBanner: false,

      // App-wide Poppins. Without this there is NO textTheme at all, so any
      // `Text` without a style — and any raw `TextStyle(...)` — falls back to
      // Roboto while its `GoogleFonts.poppins` siblings render Poppins.
      //
      // `fontFamily` (not `poppinsTextTheme`) on purpose: it changes ONLY the
      // typeface. A full text theme would also impose its own font SIZES and
      // colours, which would fight the AppResponsive ladders.
      //
      // 'Poppins' is the family declared in pubspec.yaml (assets/fonts/), so
      // this resolves from the bundled TTFs with no network access.
      theme: ThemeData(fontFamily: 'Poppins'),

      // Wrap all routes with NotificationOverlay + app-wide inactivity handling + global back exit protection.
      builder: (context, child) {
        return _CompactPosScale(
          child: NotificationOverlay(
            service: NotificationService.instance,
            child: _SessionActivityWrapper(
              child: _GlobalBackProtection(
                child: child ?? const SizedBox.shrink(),
              ),
            ),
          ),
        );
      },

      // Handle unknown routes
      onUnknownRoute: (settings) {
        return MaterialPageRoute(
          builder: (context) => Scaffold(
            appBar: AppBar(
              title: const Text('Page Not Found'),
              backgroundColor: const Color(0xFF2E7D32),
            ),
            body: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.error_outline,
                    size: 64,
                    color: Colors.orange,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Route not found: ${settings.name}',
                    style: const TextStyle(fontSize: 16),
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton(
                    onPressed: () => Navigator.pushReplacementNamed(context, '/'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2E7D32),
                    ),
                    child: const Text('Go to Home'),
                  ),
                ],
              ),
            ),
          ),
        );
      },

      // Set initial route
      initialRoute: RouteNames.splash,
      routes: AppRoutes.routes,
      // Always cold-start at splash. On a full restart the platform can replay
      // a stale route name (e.g. the screen the app was last on), which Flutter
      // can't resolve as an initial route and warns about. This pins startup to
      // the splash screen — splash then routes to login/home based on state.
      onGenerateInitialRoutes: (_) => [
        MaterialPageRoute(
          settings: const RouteSettings(name: RouteNames.splash),
          builder: AppRoutes.routes[RouteNames.splash]!,
        ),
      ],

    );
  }
}

/// App-wide inactivity handling, mounted once at the MaterialApp root (via
/// `builder`) so it works on EVERY screen regardless of how it was navigated
/// to — unlike the per-screen RestaurantGuard, which the post-login home
/// bypassed (the home is built directly, not via the guarded named route).
///   • Resets the inactivity timer on any pointer touch — a raw [Listener], so
///     it can't be swallowed by a child widget's gesture arena.
///   • Forces logout when [RestaurantSession.sessionExpiredNotifier] fires.
class _SessionActivityWrapper extends StatefulWidget {
  final Widget child;
  const _SessionActivityWrapper({required this.child});

  @override
  State<_SessionActivityWrapper> createState() => _SessionActivityWrapperState();
}

class _SessionActivityWrapperState extends State<_SessionActivityWrapper> {
  @override
  void initState() {
    super.initState();
    RestaurantSession.sessionExpiredNotifier.addListener(_onExpired);
  }

  @override
  void dispose() {
    RestaurantSession.sessionExpiredNotifier.removeListener(_onExpired);
    super.dispose();
  }

  void _onExpired() {
    if (!RestaurantSession.sessionExpiredNotifier.value) return;
    if (!RestaurantSession.isLoggedIn) {
      // Nothing to log out of — just clear the stale flag.
      RestaurantSession.sessionExpiredNotifier.value = false;
      return;
    }
    RestaurantSession.clearSession(); // clears session + resets the flag
    if (AppConfig.isRetail) {
      navigatorKey.currentState?.pushAndRemoveUntil(
        MaterialPageRoute(builder: (context) => const LoginScreen()),
        (route) => false,
      );
    } else {
      navigatorKey.currentState?.pushNamedAndRemoveUntil(
        RouteNames.restaurantLogin,
        (route) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        if (RestaurantSession.isLoggedIn) {
          RestaurantSession.resetInactivityTimer();
        }
      },
      child: widget.child,
    );
  }
}

/// App-wide back-button protection: on a root screen, the first back press
/// shows "Press back again to exit"; a second within 2 seconds exits.
///
/// This is a [WidgetsBindingObserver], not a `PopScope`: `MaterialApp.builder`
/// sits ABOVE the Navigator, outside any route, where a PopScope never fires.
/// `WidgetsBinding.handlePopRoute` asks observers in registration order, and
/// WidgetsApp's own observer (registered first) runs `navigator.maybePop()`.
/// So [didPopRoute] is reached only when no screen popped or blocked the press
/// — i.e. exactly when the app would otherwise close. Screens with their own
/// `PopScope(canPop: false)` keep handling back themselves.
class _GlobalBackProtection extends StatefulWidget {
  final Widget child;
  const _GlobalBackProtection({required this.child});

  @override
  State<_GlobalBackProtection> createState() => _GlobalBackProtectionState();
}

class _GlobalBackProtectionState extends State<_GlobalBackProtection>
    with WidgetsBindingObserver {
  DateTime? _lastBackPress;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Future<bool> didPopRoute() async {
    final now = DateTime.now();
    if (_lastBackPress != null &&
        now.difference(_lastBackPress!) < const Duration(seconds: 2)) {
      SystemNavigator.pop();
      return true;
    }
    _lastBackPress = now;
    _showExitHint();
    return true;
  }

  void _showExitHint() {
    rootScaffoldMessengerKey.currentState?.clearSnackBars();
    rootScaffoldMessengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.exit_to_app_rounded,
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(width: 10),
            Text(
              'Press back again to exit',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.primary,
        margin: const EdgeInsets.only(bottom: 24, left: 24, right: 24),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// How much smaller the whole UI is drawn on a compact POS (Landi C20 Pro).
const double kCompactPosScale = 0.9;

/// Draws the entire app at [kCompactPosScale] on an Android POS whose screen
/// is desktop-wide but short (see [AppResponsive.isCompactPosSize]). Every
/// other device gets [child] untouched.
///
/// The app lays out at size / scale and FittedBox paints it back to the real
/// screen, so painting and hit-testing stay aligned. Dialogs, sheets and the
/// notification overlay sit inside [child] and scale with it.
class _CompactPosScale extends StatelessWidget {
  final Widget child;
  const _CompactPosScale({required this.child});

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    if (!AppResponsive.isCompactPosSize(mq.size)) return child;

    const s = kCompactPosScale;
    final logical = mq.size / s;
    EdgeInsets up(EdgeInsets e) => EdgeInsets.fromLTRB(
          e.left / s,
          e.top / s,
          e.right / s,
          e.bottom / s,
        );

    return MediaQuery(
      data: mq.copyWith(
        size: logical,
        padding: up(mq.padding),
        viewPadding: up(mq.viewPadding),
        viewInsets: up(mq.viewInsets),
        devicePixelRatio: mq.devicePixelRatio * s,
      ),
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.fill,
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: logical.width,
            height: logical.height,
            child: child,
          ),
        ),
      ),
    );
  }
}
