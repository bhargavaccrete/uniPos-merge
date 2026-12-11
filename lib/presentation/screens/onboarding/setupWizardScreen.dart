import 'package:billberrylite/core/logging/logging.dart';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:billberrylite/core/di/service_locator.dart';
import 'package:billberrylite/domain/services/restaurant/notification_service.dart';
import 'package:billberrylite/domain/store/restaurant/license_store.dart';
import 'package:billberrylite/stores/setup_wizard_store.dart';
import 'package:billberrylite/presentation/screens/onboarding/storeDetailsScreen.dart';
import 'package:billberrylite/presentation/screens/onboarding/email_verification_step.dart';
import 'package:billberrylite/presentation/screens/onboarding/taxSetupStep.dart';
import 'package:billberrylite/presentation/screens/onboarding/paymentSetupStep.dart';
import 'package:billberrylite/presentation/screens/onboarding/staffSetupStep.dart';
import 'package:billberrylite/presentation/screens/onboarding/securitySetupStep.dart';
import 'package:billberrylite/core/plan/mode_keys.dart';
import 'package:billberrylite/core/plan/plan_enforcement.dart';
import 'package:billberrylite/presentation/screens/onboarding/license_activated_screen.dart';
import 'package:billberrylite/presentation/widget/componets/common/app_dialog.dart';

import '../../../util/restaurant/restaurant_session.dart';
import '../../../util/color.dart';
import '../../../util/common/app_responsive.dart';
import '../../../core/config/app_config.dart';
import '../../../core/routes/routes_name.dart';
import '../restaurant/welcome_Admin.dart';
import 'businessTypeScreen.dart';
import 'add_product_screen.dart'; // Unified Add Product Screen
import '../restaurant/auth/setup_add_item_screen.dart'; // Restaurant-specific Add Item Screen

/// Setup Wizard Screen
/// UI Only - uses Observer to listen to store changes
/// Gets store from GetIt dependency injection
class SetupWizardScreen extends StatefulWidget {
  const SetupWizardScreen({Key? key}) : super(key: key);

  @override
  State<SetupWizardScreen> createState() => _SetupWizardScreenState();
}

class _SetupWizardScreenState extends State<SetupWizardScreen>
    with TickerProviderStateMixin {
  // Get store from GetIt
  final SetupWizardStore _store = locator<SetupWizardStore>();

  final PageController _pageController = PageController();

  /// Navigator for the DESKTOP content pane, so routes pushed from a step
  /// (Added Items, Category Selection, Bulk Import…) render beside the sidebar
  /// instead of covering the whole window. Mobile and tablet have no sidebar to
  /// preserve, so they keep pushing on the root navigator.
  final GlobalKey<NavigatorState> _paneNavigatorKey =
      GlobalKey<NavigatorState>();
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  // Dynamic: steps for modules the plan doesn't include (Staff/Tax/Payment) are
  // filtered out once the manifest loads at the Verify Email step.
  int get _totalSteps => SetupStep.getSteps(_store).length;

  /// `currentStep` clamped into the CURRENT step list.
  ///
  /// The list shrinks at runtime — answering "not tax registered" drops Tax
  /// Setup, and a manifest that withholds `users`/`settings` drops Staff and
  /// Payment. If that happens while the user sits past the new end, indexing
  /// the list throws a RangeError mid-build and the screen stops responding.
  int get _safeStep {
    final last = _totalSteps - 1;
    if (last < 0) return 0;
    return _store.currentStep > last ? last : _store.currentStep;
  }

  @override
  void initState() {
    super.initState();

    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
      ),
    );

    _animationController = AnimationController(
      duration: const Duration(milliseconds: 600),
      vsync: this,
    );

    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeIn),
    );

    _slideAnimation =
        Tween<Offset>(begin: const Offset(0.1, 0), end: Offset.zero).animate(
          CurvedAnimation(
            parent: _animationController,
            curve: Curves.easeOutCubic,
          ),
        );

    _animationController.forward();

    // Load existing data from Hive
    _store.loadExistingData().then((_) async {
      if (!mounted) return;
      final licenseStore = locator<LicenseStore>();
      final isLicensed = licenseStore.isLicensed;

      if (_store.hasStoreDetails) {
        final steps = SetupStep.getSteps(_store);
        int targetStep = 0;
        if (isLicensed) {
          targetStep = steps.indexWhere((s) => s.title == 'Tax Setup');
          if (targetStep < 0) {
            targetStep = steps.indexWhere((s) => s.title == 'Product Setup');
          }
        } else {
          targetStep = steps.indexWhere((s) => s.title == 'Verify Email');
        }

        // Restore saved progress index from SharedPreferences if higher
        final prefs = await SharedPreferences.getInstance();
        final savedStep = prefs.getInt('setup_wizard_last_step') ?? 0;
        if (savedStep > targetStep && savedStep < steps.length) {
          targetStep = savedStep;
        }

        if (targetStep >= 0) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              _jumpToStep(targetStep);
            }
          });
        }
      }
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    _animationController.dispose();
    super.dispose();
  }

  Future<void> _saveWizardProgress(int step) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('setup_wizard_last_step', step);
    } catch (e, logStack) {
      AppLogger.warning(
        module: LogModule.settings,
        event: 'WIZARD_STEP_SAVE_FAILED',
        title: 'Failed to save wizard step',
        error: e,
        stack: logStack,
      );
    }
  }

  /// True while the page is sliding to the next step. A double tap on a
  /// step's Continue runs its save twice and calls onNext twice; the second
  /// call must not advance again (it moved the counter but not the page, and
  /// could skip Verify Email).
  bool _advancing = false;

  void _nextStep() {
    if (_advancing) return;

    // Dismiss keyboard before moving to next step
    FocusScope.of(context).unfocus();

    if (_safeStep < _totalSteps - 1) {
      _advancing = true;
      Future.delayed(const Duration(milliseconds: 600), () => _advancing = false);
      final next = _safeStep + 1;
      // setCurrentStep, not nextStep(): the guard above already bounded `next`
      // against the REAL step count, and the store must not apply a second,
      // different ceiling or it desyncs from the PageView.
      _store.setCurrentStep(next);
      _saveWizardProgress(next);
      _pageController.nextPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
      _animationController.reset();
      _animationController.forward();
    }
  }

  void _previousStep() {
    // Dismiss keyboard before moving to previous step
    FocusScope.of(context).unfocus();

    if (_safeStep > 0) {
      // Once the license is activated, lock the Verify Email step (and anything
      // before it): going back would try to re-run email/OTP/activation, which
      // breaks (the key is consumed and the OTP expired). The activation is
      // permanent and remembered via LicenseStore.isLicensed.
      if (locator<LicenseStore>().isLicensed) {
        final steps = SetupStep.getSteps(_store);
        final emailIndex = steps.indexWhere((s) => s.title == 'Verify Email');
        if (emailIndex >= 0 && _safeStep - 1 <= emailIndex) {
          return; // don't step back onto (or before) the activated license step
        }
      }
      final prev = _safeStep - 1;
      _store.setCurrentStep(prev);
      _saveWizardProgress(prev);
      _pageController.previousPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  void _jumpToStep(int step) {
    // Dismiss keyboard before jumping to step
    FocusScope.of(context).unfocus();

    // The sidebar stays tappable while a route is open inside the pane, so
    // clear it — otherwise the PageView jumps underneath a screen that is
    // still covering it.
    _paneNavigatorKey.currentState?.popUntil((r) => r.isFirst);

    _store.setCurrentStep(step);
    _saveWizardProgress(step);

    // The store index and the PageView must move together. If the controller
    // has no client yet (restore firing before the PageView's first layout),
    // animateToPage is a silent no-op — the sidebar would then show the
    // restored step while the content sat on Welcome. Retry once attached.
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        step,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pageController.hasClients) {
          _pageController.jumpToPage(step);
        }
      });
    }
  }

  void _completeSetup() async {
    try {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => const Center(child: CircularProgressIndicator()),
      );

      await _store.completeSetup();
      await RestaurantSession.saveAdminSession();

      final hasPendingKey =
          await locator<LicenseStore>().getPendingKey() != null;

      if (mounted) {
        Navigator.pop(context); // dismiss loading indicator

        // Setup is finished: the walkthrough / user-selection screens below
        // are removed too, so Back on the dashboard never returns to setup.
        if (AppConfig.isRestaurant) {
          if (hasPendingKey) {
            // Hand off activation to the success screen — it fires the API
            // and shows the result before the user reaches the dashboard.
            Navigator.pushAndRemoveUntil(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    LicenseActivatedScreen(
                      businessName: _store.storeName,
                      businessType: _store.businessTypeCode,
                      businessSubtype: _store.businessSubtypeCode,
                    ),
              ),
              (_) => false,
            );
          } else {
            Navigator.pushAndRemoveUntil(
              context,
              MaterialPageRoute(builder: (_) => const AdminWelcome()),
              (_) => false,
            );
          }
        } else {
          // Retail takes the same deferred-activation path: if a key was saved
          // but not yet activated, hand off to the activation screen first —
          // otherwise the device reaches the dashboard with no manifest and
          // every gate silently bypassed.
          if (hasPendingKey) {
            Navigator.pushAndRemoveUntil(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    LicenseActivatedScreen(
                      businessName: _store.storeName,
                      businessType: _store.businessTypeCode,
                      businessSubtype: _store.businessSubtypeCode,
                    ),
              ),
              (_) => false,
            );
          } else {
            Navigator.pushNamedAndRemoveUntil(
                context, RouteNames.retailMenu, (_) => false);
          }
        }
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        NotificationService.instance.showError('Error completing setup: $e');
      }
    }
  }

  /// A context INSIDE the desktop pane's Navigator.
  ///
  /// The State's own `context` sits above that Navigator, so a dialog opened
  /// with it resolves to the root and covers the sidebar. The pane Navigator's
  /// overlay is below it, so `useRootNavigator: false` finds the pane instead.
  /// Falls back to the screen's context on mobile/tablet, where no pane exists.
  BuildContext get _paneDialogContext =>
      _paneNavigatorKey.currentState?.overlay?.context ?? context;

  void _showHelpDialog() {
    showAppInfoDialog(
      context: _paneDialogContext,
      title: 'Need Help?',
      message: 'Contact support for assistance with setup.',
      icon: Icons.support_agent_rounded,
    );
  }

  void _showExitDialog() async {
    final progress = ((_safeStep + 1) / _totalSteps * 100).round();

    final shouldExit = await showAppConfirmDialog(
      context: _paneDialogContext,
      title: 'Exit Setup?',
      message:
          'Your progress will be automatically saved ($progress% complete). '
          'You can resume anytime from where you left off.',
      confirmLabel: 'Save & Exit',
      cancelLabel: 'Continue Setup',
      accent: AppColors.warning,
      icon: Icons.exit_to_app,
    );

    if (!mounted || !shouldExit) return;

    if (Navigator.canPop(context)) {
      Navigator.pop(context); // exit setup
    }
    NotificationService.instance.showSuccess(
      'Progress saved ($progress% complete)',
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        // A route open inside the desktop pane owns the back gesture first —
        // otherwise back would offer to exit setup while the user is only two
        // levels deep in Category Selection.
        final pane = _paneNavigatorKey.currentState;
        if (pane != null && pane.canPop()) {
          pane.pop();
          return;
        }
        _showExitDialog();
      },
      child: Scaffold(
        backgroundColor: AppColors.surfaceLight,
        body: SafeArea(
          child: Observer(
            builder: (_) => Stack(
              children: [
                // AppResponsive (600/1024), not the legacy Responsive widget
                // (850/1100): the steps inside size themselves off AppResponsive,
                // so a different set of breakpoints out here left 600–849 showing
                // the mobile tree with tablet-sized contents.
                if (AppResponsive.isDesktop(context))
                  _buildDesktopLayout()
                else if (AppResponsive.isTablet(context))
                  _buildTabletLayout()
                else
                  _buildMobileLayout(),
                if (_store.isLoading)
                  Positioned.fill(
                    child: AbsorbPointer(
                      absorbing: true,
                      child: Container(
                        color: Colors.black.withOpacity(0.18),
                        child: Center(
                          child: CircularProgressIndicator(
                            valueColor: AlwaysStoppedAnimation<Color>(
                              AppColors.primary,
                            ),
                            strokeWidth: 4,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMobileLayout() {
    return Column(
      children: [
        _buildHeader(),
        _buildProgressBar(),
        Expanded(
          child: PageView(
            controller: _pageController,
            physics: const NeverScrollableScrollPhysics(),
            children: _buildSteps(),
          ),
        ),
      ],
    );
  }

  Widget _buildTabletLayout() {
    return Column(
      children: [
        _buildHeader(),
        _buildProgressBar(),
        Expanded(
          child: Center(
            child: Container(
              constraints: BoxConstraints(
                maxWidth: AppResponsive.maxFormWidth(context),
              ),
              child: PageView(
                controller: _pageController,
                physics: const NeverScrollableScrollPhysics(),
                children: _buildSteps(),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDesktopLayout() {
    return Row(
      children: [
        Observer(
          builder: (_) => SetupSidebar(
            steps: SetupStep.getSteps(_store),
            // _safeStep, not the raw currentStep: if the list shrank while the
            // user sat past the new end, the raw value renders >100% progress
            // and highlights nothing.
            currentStep: _safeStep,
            onStepTap: _jumpToStep,
            onGetHelp: _showHelpDialog,
            onExit: _showExitDialog,
          ),
        ),
        Expanded(
          child: Navigator(
            key: _paneNavigatorKey,
            onGenerateRoute: (_) => MaterialPageRoute(
              builder: (_) => _buildPaneContent(),
            ),
          ),
        ),
      ],
    );
  }

  /// The wizard itself, as the pane navigator's first route.
  ///
  /// The Observer must live HERE rather than around the Navigator: a route's
  /// content is built once by `onGenerateRoute` and is not rebuilt when an
  /// ancestor rebuilds, so an Observer outside would leave the header and step
  /// list frozen at whatever `currentStep` was when the pane was first built.
  Widget _buildPaneContent() {
    return Observer(
      builder: (_) => Column(
        children: [
          _buildDesktopHeader(),
          Expanded(
            child: Center(
              child: Container(
                constraints: BoxConstraints(
                  maxWidth: AppResponsive.maxFormWidth(context),
                ),
                child: PageView(
                  controller: _pageController,
                  physics: const NeverScrollableScrollPhysics(),
                  children: _buildSteps(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopHeader() {
    final steps = SetupStep.getSteps(_store);
    final currentStepInfo = steps[_safeStep];

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppResponsive.extraLargeSpacing(context),
        vertical: AppResponsive.largeSpacing(context),
      ),
      decoration: BoxDecoration(
        color: AppColors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  currentStepInfo.title,
                  style: GoogleFonts.poppins(
                    fontSize: AppResponsive.headingFontSize(context),
                    fontWeight: FontWeight.bold,
                    color: AppColors.darkNeutral,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  currentStepInfo.description,
                  style: GoogleFonts.poppins(
                    fontSize: AppResponsive.bodyFontSize(context),
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.info.withOpacity(0.1),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                Icon(Icons.timer, size: 18, color: AppColors.info),
                const SizedBox(width: 8),
                Text(
                  'Est. ${currentStepInfo.estimatedTime}',
                  style: GoogleFonts.poppins(
                    fontSize: AppResponsive.smallFontSize(context),
                    color: AppColors.info,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    final currentStepInfo = SetupStep.getSteps(_store)[_safeStep];
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppResponsive.mediumSpacing(context),
        vertical: AppResponsive.getValue(
          context,
          mobile: 8.0,
          tablet: 12.0,
          desktop: 16.0,
        ),
      ),
      child: Row(
        children: [
          if (_safeStep > 0)
            IconButton(
              icon: Icon(Icons.arrow_back, color: AppColors.darkNeutral),
              onPressed: _store.isLoading ? null : _previousStep,
            )
          else
            // Back-button column: reserves the IconButton's own 48px so the
            // centred title doesn't shift sideways on step 0.
            const SizedBox(width: 48),
          Expanded(
            child: Column(
              children: [
                Text(
                  'Setup Wizard',
                  style: GoogleFonts.poppins(
                    fontSize: AppResponsive.headingFontSize(context),
                    fontWeight: FontWeight.bold,
                    color: AppColors.darkNeutral,
                  ),
                ),
                Text(
                  'Step ${_safeStep + 1} of $_totalSteps · ~${currentStepInfo.estimatedTime}',
                  style: GoogleFonts.poppins(
                    fontSize: AppResponsive.smallFontSize(context),
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.close, color: AppColors.darkNeutral),
            onPressed: _store.isLoading ? null : _showExitDialog,
          ),
        ],
      ),
    );
  }

  Widget _buildProgressBar() {
    return Container(
      height: 5,
      margin: EdgeInsets.symmetric(
        horizontal: AppResponsive.mediumSpacing(context),
      ),
      decoration: BoxDecoration(
        color: AppColors.divider,
        borderRadius: BorderRadius.circular(2),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return Stack(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                width:
                    constraints.maxWidth *
                    ((_safeStep + 1) / _totalSteps),
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _buildSteps() {
    return [
      // Step 0: Welcome
      SlideTransition(
        position: _slideAnimation,
        child: FadeTransition(
          opacity: _fadeAnimation,
          child: WelcomeStep(onNext: _nextStep),
        ),
      ),

      // Step 1: Business Type — only when retail is enabled (otherwise there's
      // a single business type, auto-selected in the store, so we skip it).
      if (AppConfig.retailEnabled)
        SlideTransition(
          position: _slideAnimation,
          child: FadeTransition(
            opacity: _fadeAnimation,
            child: BusinessTypeStep(
              store: _store,
              onNext: _nextStep,
              onPrevious: _previousStep,
            ),
          ),
        ),

      // Step 2: Store Details - uses store
      SlideTransition(
        position: _slideAnimation,
        child: FadeTransition(
          opacity: _fadeAnimation,
          child: StoreDetailsStep(
            store: _store,
            onNext: _nextStep,
            onPrevious: _previousStep,
          ),
        ),
      ),

      // Step 3: Verify Email - self-signup OTP + license key. BOTH modes: retail
      // now activates the same way, so a signed manifest can reach it at all.
      // Runs before Product/Staff setup so those steps can enforce item/user caps.
      SlideTransition(
        position: _slideAnimation,
        child: FadeTransition(
          opacity: _fadeAnimation,
          child: EmailVerificationStep(
            store: _store,
            onNext: _nextStep,
            onPrevious: _previousStep,
          ),
        ),
      ),

      // Tax Setup — settings module; hidden when the plan excludes it, or when the
      // business answered "Not Registered" on Store Details (taxEnabled == false).
      if (PlanEnforce.allows(ModeKeys.settings) && _store.taxEnabled)
        SlideTransition(
          position: _slideAnimation,
          child: FadeTransition(
            opacity: _fadeAnimation,
            child: TaxSetupStep(
              store: _store,
              onNext: _nextStep,
              onPrevious: _previousStep,
            ),
          ),
        ),

      // Step 5: Product Setup - Restaurant or Retail specific
      SlideTransition(
        position: _slideAnimation,
        child: FadeTransition(
          opacity: _fadeAnimation,
          child: Observer(
            builder: (_) => AppConfig.isRestaurant
                ? SetupAddItemScreen(
                    onNext: _nextStep,
                    onPrevious: _previousStep,
                  )
                : AddProductScreen(
                    onNext: _nextStep,
                    onPrevious: _previousStep,
                  ),
          ),
        ),
      ),

      // Payment Methods — settings module; hidden when the plan excludes it.
      if (PlanEnforce.allows(ModeKeys.settings))
        SlideTransition(
          position: _slideAnimation,
          child: FadeTransition(
            opacity: _fadeAnimation,
            child: PaymentSetupStep(
              onNext: _nextStep,
              onPrevious: _previousStep,
            ),
          ),
        ),

      // Staff Setup — users module; hidden on single-user plans (users:false).
      if (PlanEnforce.allows(ModeKeys.users))
        SlideTransition(
          position: _slideAnimation,
          child: FadeTransition(
            opacity: _fadeAnimation,
            child: StaffSetupStep(
              store: _store,
              onNext: _nextStep,
              onPrevious: _previousStep,
            ),
          ),
        ),

      // Step 8: Security - admin PIN + backup password
      SlideTransition(
        position: _slideAnimation,
        child: FadeTransition(
          opacity: _fadeAnimation,
          child: SecuritySetupStep(
            store: _store,
            onNext: _nextStep,
            onPrevious: _previousStep,
          ),
        ),
      ),

      // Step 9: Review - uses store
      SlideTransition(
        position: _slideAnimation,
        child: FadeTransition(
          opacity: _fadeAnimation,
          child: Observer(
            builder: (_) => ReviewStep(
              storeName: _store.storeName,
              ownerName: _store.ownerName,
              phone: _store.phone,
              onComplete: _completeSetup,
            ),
          ),
        ),
      ),
    ];
  }
}

// ==================== SUPPORTING WIDGETS ====================

class SetupSidebar extends StatelessWidget {
  /// The SAME list the wizard built its PageView from — passed in rather than
  /// re-derived here, so a sidebar row can never name a different step than the
  /// page on screen.
  final List<SetupStep> steps;
  final int currentStep;
  final Function(int) onStepTap;
  final VoidCallback onGetHelp;
  final VoidCallback onExit;

  const SetupSidebar({
    super.key,
    required this.steps,
    required this.currentStep,
    required this.onStepTap,
    required this.onGetHelp,
    required this.onExit,
  });

  int get totalSteps => steps.length;

  @override
  Widget build(BuildContext context) {
    return Container(
      // 26% of the window, floored and capped. A fixed 320 is a third of a
      // 1024px laptop but only a sixth of a 1920px monitor — wrong at both ends.
      width: (AppResponsive.screenWidth(context) * 0.26).clamp(260.0, 320.0),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primary.withOpacity(0.95), AppColors.primary],
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(child: CustomPaint(painter: SidebarPatternPainter())),
          Column(
            children: [
              _buildLogoSection(context),
              _buildProgressIndicator(context),
              const SizedBox(height: 20),
              Expanded(child: _buildStepsList()),
              _buildBottomActions(context),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLogoSection(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 30),
      child: Column(
        children: [
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.2),
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withOpacity(0.3),
                width: 2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.1),
                  blurRadius: 20,
                  spreadRadius: 5,
                ),
              ],
            ),
            child: const Center(
              child: Icon(Icons.store, size: 40, color: Colors.white),
            ),
          ),
          const SizedBox(height: 15),
          Text(
            'Bill Berry Lite Setup',
            style: GoogleFonts.poppins(
              color: Colors.white,
              fontSize: AppResponsive.headingFontSize(context),
              fontWeight: FontWeight.bold,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 5),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '${currentStep + 1} of $totalSteps Steps',
              style: GoogleFonts.poppins(
                color: Colors.white.withOpacity(0.9),
                fontSize: AppResponsive.captionFontSize(context),
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProgressIndicator(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 30),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.2), width: 1),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Progress',
                style: GoogleFonts.poppins(
                  color: Colors.white.withOpacity(0.8),
                  fontSize: AppResponsive.smallFontSize(context),
                ),
              ),
              Text(
                '${((currentStep + 1) / totalSteps * 100).round()}%',
                style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontSize: AppResponsive.smallFontSize(context),
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (currentStep + 1) / totalSteps,
              backgroundColor: Colors.white.withOpacity(0.2),
              valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
              minHeight: 6,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepsList() {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemCount: steps.length,
      itemBuilder: (context, index) {
        final step = steps[index];
        final isActive = currentStep == index;
        final isCompleted = index < currentStep;
        final isUpcoming = index > currentStep;

        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          child: MouseRegion(
            cursor: isCompleted
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            child: InkWell(
              onTap: isCompleted ? () => onStepTap(index) : null,
              borderRadius: BorderRadius.circular(12),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: isActive
                      ? Colors.white.withOpacity(0.2)
                      : isCompleted
                      ? Colors.white.withOpacity(0.1)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isActive
                        ? Colors.white.withOpacity(0.3)
                        : Colors.transparent,
                    width: isActive ? 2 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: isCompleted
                            ? AppColors.success.withOpacity(0.2)
                            : isActive
                            ? Colors.white.withOpacity(0.2)
                            : Colors.white.withOpacity(0.1),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isCompleted
                              ? AppColors.success
                              : isActive
                              ? Colors.white
                              : Colors.white.withOpacity(0.3),
                          width: 2,
                        ),
                      ),
                      child: Center(
                        child: isCompleted
                            ? const Icon(
                                Icons.check,
                                color: AppColors.success,
                                size: 18,
                              )
                            : Icon(
                                step.icon,
                                color: isActive
                                    ? Colors.white
                                    : Colors.white.withOpacity(0.7),
                                size: 18,
                              ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            step.title,
                            style: GoogleFonts.poppins(
                              // Interactive (tappable once completed) → body, not small.
                              fontSize: AppResponsive.bodyFontSize(context),
                              fontWeight: isActive
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: isActive
                                  ? Colors.white
                                  : Colors.white.withOpacity(
                                      isUpcoming ? 0.5 : 0.8,
                                    ),
                            ),
                          ),
                          if (isCompleted)
                            Container(
                              margin: const EdgeInsets.only(top: 2),
                              child: Text(
                                'Completed',
                                style: GoogleFonts.poppins(
                                  fontSize: AppResponsive.captionFontSize(
                                    context,
                                  ),
                                  color: AppColors.success,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (isActive)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'Current',
                          style: GoogleFonts.poppins(
                            // Below the ladder's 11px floor. captionFontSize
                            // would inflate this micro-badge by 3px; static.
                            fontSize: 10,
                            color: AppColors.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBottomActions(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          OutlinedButton.icon(
            onPressed: onGetHelp,
            icon: const Icon(Icons.help_outline, size: 18),
            label: Text(
              'Get Help',
              style: GoogleFonts.poppins(
                fontSize: AppResponsive.bodyFontSize(context),
                fontWeight: FontWeight.w600,
              ),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: BorderSide(color: Colors.white.withOpacity(0.3)),
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 20),
              minimumSize: const Size(double.infinity, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextButton.icon(
            onPressed: onExit,
            icon: const Icon(Icons.exit_to_app, size: 18),
            label: Text(
              'Save & Exit',
              style: GoogleFonts.poppins(
                fontSize: AppResponsive.bodyFontSize(context),
                fontWeight: FontWeight.w600,
              ),
            ),
            style: TextButton.styleFrom(
              foregroundColor: Colors.white.withOpacity(0.8),
            ),
          ),
        ],
      ),
    );
  }
}

class SetupStep {
  final String title;
  final IconData icon;
  final String description;
  final String estimatedTime;

  const SetupStep({
    required this.title,
    required this.icon,
    required this.description,
    required this.estimatedTime,
  });

  /// The step list, derived from [store].
  ///
  /// The store MUST be the same instance the wizard uses to build its
  /// PageView. `SetupWizardStore` is registered with `registerFactory`, so
  /// calling `locator<SetupWizardStore>()` here would hand back a fresh store
  /// whose `taxEnabled` still defaults to true — the sidebar would then list a
  /// Tax Setup step the PageView had dropped, putting every later step one row
  /// out of sync with the screen actually being shown.
  static List<SetupStep> getSteps(SetupWizardStore store) {
    return [
      const SetupStep(
        title: 'Welcome',
        icon: Icons.waving_hand,
        description: "Let's get your store up and running",
        estimatedTime: '30s',
      ),
      // Retail is hidden, so there's only one business type — skip the step.
      if (AppConfig.retailEnabled)
        const SetupStep(
          title: 'Business Type',
          icon: Icons.business,
          description: 'Choose the type that best describes your business',
          estimatedTime: '1 min',
        ),
      const SetupStep(
        title: 'Store Details',
        icon: Icons.store,
        description: 'Basic details about your store',
        estimatedTime: '2 min',
      ),
      // Both modes — retail activates through the same OTP + key flow.
      const SetupStep(
        title: 'Verify Email',
        icon: Icons.mark_email_read_rounded,
        description: 'Verify your email and activate your license',
        estimatedTime: '2 min',
      ),
      if (PlanEnforce.allows(ModeKeys.settings) && store.taxEnabled)
        const SetupStep(
          title: 'Tax Setup',
          icon: Icons.receipt,
          description: 'Configure tax settings for your region',
          estimatedTime: '1 min',
        ),
      const SetupStep(
        title: 'Product Setup',
        icon: Icons.production_quantity_limits_outlined,
        description: 'Add your products and categories',
        estimatedTime: '3 min',
      ),
      if (PlanEnforce.allows(ModeKeys.settings))
        const SetupStep(
          title: 'Payment Methods',
          icon: Icons.payment,
          description: 'Setup payment acceptance methods',
          estimatedTime: '1 min',
        ),
      if (PlanEnforce.allows(ModeKeys.users))
        const SetupStep(
          title: 'Staff Setup',
          icon: Icons.people,
          description: 'Add staff members and permissions',
          estimatedTime: '1 min',
        ),
      const SetupStep(
        title: 'Security',
        icon: Icons.security_rounded,
        description: 'Set your admin PIN and backup password',
        estimatedTime: '1 min',
      ),
      const SetupStep(
        title: 'Review',
        icon: Icons.check_circle,
        description: 'Review your configuration',
        estimatedTime: '30s',
      ),
    ];
  }
}

class SidebarPatternPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withOpacity(0.05)
      ..style = PaintingStyle.fill;

    for (int i = 0; i < 5; i++) {
      final y = size.height * (i * 0.25);
      canvas.drawCircle(Offset(size.width * 0.9, y), 40, paint);
    }

    final linePaint = Paint()
      ..color = Colors.white.withOpacity(0.03)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;

    for (int i = 0; i < 20; i++) {
      final offset = i * 30.0;
      canvas.drawLine(Offset(0, offset), Offset(offset, 0), linePaint);
    }

    final wavePath = Path();
    wavePath.moveTo(0, size.height * 0.9);
    wavePath.quadraticBezierTo(
      size.width * 0.25,
      size.height * 0.85,
      size.width * 0.5,
      size.height * 0.9,
    );
    wavePath.quadraticBezierTo(
      size.width * 0.75,
      size.height * 0.95,
      size.width,
      size.height * 0.9,
    );
    wavePath.lineTo(size.width, size.height);
    wavePath.lineTo(0, size.height);
    wavePath.close();

    canvas.drawPath(wavePath, Paint()..color = Colors.white.withOpacity(0.05));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ==================== STEP WIDGETS ====================

class WelcomeStep extends StatelessWidget {
  final VoidCallback onNext;

  const WelcomeStep({super.key, required this.onNext});

  @override
  Widget build(BuildContext context) {
    final iconSize = AppResponsive.getValue(
      context,
      mobile: 88.0,
      tablet: 104.0,
      desktop: 120.0,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          child: ConstrainedBox(
            // minHeight fills the available space so mainAxisAlignment.center works
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Padding(
              padding: AppResponsive.screenPadding(context),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                // NO mainAxisSize.min — column must fill height for centering to work
                children: [
                  // Icon
                  Container(
                    width: iconSize,
                    height: iconSize,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.rocket_launch,
                      size: iconSize * 0.5,
                      color: AppColors.primary,
                    ),
                  ),
                  SizedBox(height: AppResponsive.largeSpacing(context)),

                  // Title
                  Text(
                    'Welcome to Bill Berry Lite Setup',
                    style: GoogleFonts.poppins(
                      fontSize: AppResponsive.getValue(
                        context,
                        mobile: 22.0,
                        tablet: 26.0,
                        desktop: 30.0,
                      ),
                      fontWeight: FontWeight.bold,
                      color: AppColors.darkNeutral,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: AppResponsive.smallSpacing(context)),
                  Text(
                    "Let's get your store up and running in just a few minutes",
                    style: GoogleFonts.poppins(
                      fontSize: AppResponsive.bodyFontSize(context),
                      color: AppColors.textSecondary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: AppResponsive.largeSpacing(context)),

                  // Compact reassurance row (slimmed from full feature-card list)
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: AppResponsive.smallSpacing(context),
                    runSpacing: AppResponsive.smallSpacing(context),
                    children: [
                      _buildChip(context, Icons.timer, 'Under 10 min'),
                      _buildChip(context, Icons.security, 'Private & secure'),
                      _buildChip(context, Icons.support_agent, 'Help anytime'),
                    ],
                  ),
                  SizedBox(height: AppResponsive.largeSpacing(context)),

                  // Button
                  SizedBox(
                    width: double.infinity,
                    height: AppResponsive.buttonHeight(context),
                    child: ElevatedButton(
                      onPressed: onNext,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AppResponsive.borderRadius(context),
                          ),
                        ),
                      ),
                      child: Text(
                        "Let's Start",
                        style: GoogleFonts.poppins(
                          fontSize: AppResponsive.buttonFontSize(context),
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: AppResponsive.mediumSpacing(context)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildChip(BuildContext context, IconData icon, String label) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppResponsive.mediumSpacing(context),
        vertical: AppResponsive.smallSpacing(context),
      ),
      decoration: BoxDecoration(
        color: AppColors.primary.withOpacity(0.08),
        // Pill shape — ornamental, not dimensional.
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: AppResponsive.smallIconSize(context),
            color: AppColors.primary,
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: GoogleFonts.poppins(
              fontSize: AppResponsive.smallFontSize(context),
              color: AppColors.primary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class ReviewStep extends StatelessWidget {
  final String storeName;
  final String ownerName;
  final String phone;
  final VoidCallback onComplete;

  const ReviewStep({
    super.key,
    required this.storeName,
    required this.ownerName,
    required this.phone,
    required this.onComplete,
  });

  @override
  Widget build(BuildContext context) {
    final iconSize = AppResponsive.getValue(
      context,
      mobile: 72.0,
      tablet: 90.0,
      desktop: 100.0,
    );

    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Container(
              constraints: BoxConstraints(
                maxWidth: AppResponsive.getValue(
                  context,
                  mobile: 460.0,
                  tablet: 540.0,
                  desktop: 620.0,
                ),
              ),
              padding: AppResponsive.padding(context),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: iconSize,
                    height: iconSize,
                    decoration: BoxDecoration(
                      color: AppColors.success.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.check_circle,
                      size: iconSize * 0.6,
                      color: AppColors.success,
                    ),
                  ),
                  SizedBox(height: AppResponsive.mediumSpacing(context)),
                  Text(
                    'Setup Complete!',
                    style: GoogleFonts.poppins(
                      fontSize: AppResponsive.getValue(
                        context,
                        mobile: 22.0,
                        tablet: 26.0,
                        desktop: 28.0,
                      ),
                      fontWeight: FontWeight.bold,
                      color: AppColors.darkNeutral,
                    ),
                  ),
                  SizedBox(height: AppResponsive.smallSpacing(context)),
                  Text(
                    'Your store is ready to use',
                    style: GoogleFonts.poppins(
                      fontSize: AppResponsive.bodyFontSize(context),
                      color: AppColors.textSecondary,
                    ),
                  ),
                  SizedBox(height: AppResponsive.largeSpacing(context)),
                  Container(
                    padding: AppResponsive.cardPadding(context),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(
                        AppResponsive.borderRadius(context),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.05),
                          blurRadius: 10,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        _buildSummaryItem(
                          context,
                          'Store Name',
                          storeName.isEmpty ? 'Not Set' : storeName,
                        ),
                        _buildSummaryItem(
                          context,
                          'Owner',
                          ownerName.isEmpty ? 'Not Set' : ownerName,
                        ),
                        _buildSummaryItem(
                          context,
                          'Phone',
                          phone.isEmpty ? 'Not Set' : phone,
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: AppResponsive.largeSpacing(context)),
                  ElevatedButton(
                    onPressed: onComplete,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.success,
                      elevation: 0,
                      padding: EdgeInsets.symmetric(
                        horizontal: AppResponsive.getValue(
                          context,
                          mobile: 32.0,
                          tablet: 44.0,
                          desktop: 50.0,
                        ),
                        vertical: AppResponsive.getValue(
                          context,
                          mobile: 12.0,
                          tablet: 14.0,
                          desktop: 15.0,
                        ),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(
                      'Go to Dashboard',
                      style: GoogleFonts.poppins(
                        color: AppColors.white,
                        fontSize: AppResponsive.buttonFontSize(context),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSummaryItem(BuildContext context, String label, String value) {
    return Padding(
      padding: EdgeInsets.symmetric(
        vertical: AppResponsive.smallSpacing(context),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: GoogleFonts.poppins(
              fontSize: AppResponsive.smallFontSize(context),
              color: AppColors.textSecondary,
            ),
          ),
          // Flexible: the value is user-entered (store name, owner name), so an
          // unbounded Text here overflows the row on the first long one.
          Flexible(
            child: Padding(
              padding: EdgeInsets.only(
                left: AppResponsive.mediumSpacing(context),
              ),
              child: Text(
                value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: GoogleFonts.poppins(
                  fontSize: AppResponsive.smallFontSize(context),
                  fontWeight: FontWeight.w600,
                  color: AppColors.darkNeutral,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
