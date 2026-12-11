import 'package:billberrylite/presentation/widget/componets/common/support_log_share.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:billberrylite/util/color.dart';
import 'package:billberrylite/util/images.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../util/common/app_responsive.dart';
import '../../../../util/common/pin_attempt_guard.dart';
import '../../../../util/restaurant/restaurant_auth_helper.dart';
import '../../../../util/restaurant/restaurant_session.dart';
import '../../../widget/componets/restaurant/componets/Button.dart';
import '../../../widget/componets/common/app_text_field.dart';
import '../../../../domain/store/restaurant/license_store.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;

class RestaurantLogin extends StatefulWidget {
  const RestaurantLogin({super.key});

  @override
  State<RestaurantLogin> createState() => _RestaurantLoginState();
}

class _RestaurantLoginState extends State<RestaurantLogin>
    with PinLockoutCountdown {
  final TextEditingController _passwordController = TextEditingController();
  final _formkey = GlobalKey<FormState>();

  bool _isLoading = false;
  bool _obscurePassword = true;
  String? _errorMessage;

  // SharedPreferences keys
  static const String _usernameKey = 'restaurant_admin_username';
  static const String _passwordKey = 'restaurant_admin_password';
  static const String _isLoggedInKey = 'restaurant_is_logged_in';

  // Default credentials
  static const String _defaultUsername = 'admin';
  static const String _defaultPassword = '123456';

  @override
  void initState() {
    super.initState();
    _initializeDefaultCredentials();
    loadPinLock();
  }

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  /// Initialize default credentials if not set, and migrate plaintext → hashed.
  Future<void> _initializeDefaultCredentials() async {
    final prefs = await SharedPreferences.getInstance();

    if (!prefs.containsKey(_usernameKey)) {
      await prefs.setString(_usernameKey, _defaultUsername);
    }

    if (!prefs.containsKey(_passwordKey)) {
      await prefs.setString(
        _passwordKey,
        RestaurantAuthHelper.hashPassword(_defaultPassword),
      );
    } else {
      final stored = prefs.getString(_passwordKey)!;
      if (!RestaurantAuthHelper.isHashed(stored)) {
        await prefs.setString(
          _passwordKey,
          RestaurantAuthHelper.hashPassword(stored),
        );
      }
    }
  }

  /// PIN-only login. The PIN identifies whoever it is — admin first, then staff.
  Future<void> _handleLogin() async {
    if (isPinLocked) return;
    if (!_formkey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      // Locked: refuse without checking the PIN, or a lock would not slow
      // guessing.
      final locked = await PinAttemptGuard.remainingLock();
      if (locked != null) {
        _showLocked(locked);
        return;
      }

      final prefs = await SharedPreferences.getInstance();
      final enteredPin = _passwordController.text.trim();

      // ── 1. Admin (PIN = stored admin password) ────────────────────────────
      final storedPassword = prefs.getString(_passwordKey) ?? _defaultPassword;
      if (RestaurantAuthHelper.verifyPassword(enteredPin, storedPassword)) {
        await PinAttemptGuard.recordSuccess();
        await prefs.setBool(_isLoggedInKey, true);
        await RestaurantSession.saveAdminSession();
        await _autoClockIn('Admin', 'Admin');
        if (mounted) {
          LicenseStore.navigateToNextScreen(context);
        }
        return;
      }

      // ── 2. Staff (match PIN against active staff) ─────────────────────────
      await staffStore.loadStaff();
      final match = staffStore.staff
          .where(
            (s) =>
                s.isActive &&
                RestaurantAuthHelper.verifyPassword(enteredPin, s.pinNo.trim()),
          )
          .firstOrNull;

      if (match != null) {
        await PinAttemptGuard.recordSuccess();
        await prefs.setBool(_isLoggedInKey, true);
        await RestaurantSession.saveStaffSession(match);
        final name = '${match.firstName} ${match.lastName}'.trim();
        await _autoClockIn(name, match.isCashier);
        if (mounted) {
          LicenseStore.navigateToNextScreen(context);
        }
        return;
      }

      // ── 3. No match ───────────────────────────────────────────────────────
      final lock = await PinAttemptGuard.recordFailure();
      if (!mounted) return;
      if (lock != null) {
        _showLocked(lock);
        return;
      }
      setState(() {
        _errorMessage = 'Invalid PIN';
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'An error occurred. Please try again.';
        _isLoading = false;
      });
    }
  }

  void _showLocked(Duration left) {
    if (!mounted) return;
    _passwordController.clear();
    setState(() {
      _errorMessage = null;
      _isLoading = false;
    });
    startPinLockCountdown(left);
  }

  Future<void> _autoClockIn(String staffName, String role) async {
    try {
      await attendanceStore.clockIn(staffName: staffName, staffRole: role);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final errorText = isPinLocked
        ? PinAttemptGuard.lockedMessage(pinLockRemaining!)
        : _errorMessage;
    final canSubmit = !_isLoading && !isPinLocked;
    return Scaffold(
      backgroundColor: AppColors.white,
      body: SafeArea(
        // A login form is a bounded CARD, not page content, so it gets its own
        // cap rather than maxFormWidth — that helper is double.infinity on
        // mobile, which would stretch the card to the bezel on a phone.
        // Uncapped, the 5%-of-screen padding reached 96px and the logo 960px on
        // a 1920px laptop. Mirrors retail's login_screen, which already had
        // this fix.
        child: SingleChildScrollView(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: AppResponsive.getValue(
                  context,
                  mobile: 400.0,
                  tablet: 480.0,
                  desktop: 560.0,
                ),
              ),
              child: Container(
                width: double.infinity,
                height: AppResponsive.height(context, 0.95),
                padding: EdgeInsets.symmetric(
                  horizontal: AppResponsive.padding(context).left,
                  vertical: AppResponsive.height(context, 0.02),
                ),
                child: Form(
                  key: _formkey,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Logo
                      Container(
                        alignment: Alignment.center,
                        // Sized against the card, not the screen — 50% of a 1920px
                        // viewport made this 960px wide.
                        width: AppResponsive.getValue(
                          context,
                          mobile: 200.0,
                          tablet: 240.0,
                          desktop: 280.0,
                        ),
                        height: AppResponsive.height(context, 0.20),
                        child: SupportLogTapTarget(child: Image.asset(AppImages.logo)),
                      ),

                      SizedBox(height: AppResponsive.height(context, 0.02)),

                      // Title
                      Text(
                        'Restaurant',
                        style: GoogleFonts.poppins(
                          fontSize: AppResponsive.getValue(
                            context,
                            mobile: 24.0,
                            tablet: 26.4,
                            desktop: 28.8,
                          ),
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),

                      SizedBox(height: AppResponsive.height(context, 0.01)),

                      Text(
                        'Login to Continue',
                        style: GoogleFonts.poppins(
                          fontSize: AppResponsive.subheadingFontSize(context),
                          fontWeight: FontWeight.w400,
                          color: AppColors.textSecondary,
                        ),
                      ),

                      SizedBox(height: AppResponsive.height(context, 0.05)),

                      // Error Message
                      if (errorText != null) ...[
                        Container(
                          width: double.infinity,
                          padding: EdgeInsets.all(
                            AppResponsive.mediumSpacing(context),
                          ),
                          decoration: BoxDecoration(
                            color: Colors.red.shade50,
                            borderRadius: BorderRadius.circular(
                              AppResponsive.smallBorderRadius(context),
                            ),
                            border: Border.all(color: Colors.red.shade200),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.error_outline,
                                color: Colors.red.shade700,
                                size: AppResponsive.iconSize(context),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  errorText,
                                  style: GoogleFonts.poppins(
                                    color: Colors.red.shade700,
                                    fontSize: AppResponsive.bodyFontSize(
                                      context,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: AppResponsive.height(context, 0.02)),
                      ],

                      // PIN Field — the only credential needed
                      AppTextField(
                        controller: _passwordController,
                        autofocus: true,
                        enabled: !isPinLocked,
                        label: 'PIN',
                        hint: 'Enter your PIN',
                        icon: Icons.lock_outline_rounded,
                        required: true,
                        obscureText: _obscurePassword,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        maxLength: 6,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) {
                          if (canSubmit) _handleLogin();
                        },
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_off_rounded
                                : Icons.visibility_rounded,
                            size: AppResponsive.iconSize(context),
                            color: AppColors.textSecondary,
                          ),
                          onPressed: () => setState(
                            () => _obscurePassword = !_obscurePassword,
                          ),
                        ),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) {
                            return 'PIN is required';
                          }
                          if (!RegExp(r'^\d{4,6}$').hasMatch(v.trim())) {
                            return 'PIN must be 4–6 digits';
                          }
                          return null;
                        },
                      ),

                      SizedBox(height: AppResponsive.height(context, 0.04)),

                      // Login Button
                      CommonButton(
                        width: double.infinity,
                        height: AppResponsive.height(context, 0.065),
                        onTap: canSubmit ? _handleLogin : () {},
                        bgcolor: canSubmit
                            ? AppColors.primary
                            : AppColors.divider,
                        child: _isLoading
                            ? const SizedBox(
                                height: 24,
                                width: 24,
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 2,
                                ),
                              )
                            : Center(
                                child: Text(
                                  'Login',
                                  style: GoogleFonts.poppins(
                                    color: Colors.white,
                                    fontSize: AppResponsive.subheadingFontSize(
                                      context,
                                    ),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                      ),

                      SizedBox(height: AppResponsive.height(context, 0.03)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
