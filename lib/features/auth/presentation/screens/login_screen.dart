import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_assets.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/glass_container.dart';
import '../../../../core/widgets/gradient_button.dart';
import '../../../root/presentation/main_navigation_screen.dart';
import '../controllers/auth_controller.dart';
import '../widgets/auth_text_field.dart';
import '../widgets/login_hero_section.dart';
import '../widgets/social_login_buttons.dart';
import 'forgot_password_screen.dart';
import 'register_screen.dart';

class LoginScreen extends ConsumerStatefulWidget {
  final String? initialEmail;
  const LoginScreen({super.key, this.initialEmail});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _otpController = TextEditingController();
  bool _isOtpMode = false;
  bool _otpSent = false;
  Timer? _otpResendTimer;
  int _otpResendSeconds = 0;

  @override
  void initState() {
    super.initState();
    if (widget.initialEmail != null && widget.initialEmail!.isNotEmpty) {
      _emailController.text = widget.initialEmail!;
    }
  }

  @override
  void dispose() {
    _otpResendTimer?.cancel();
    _emailController.dispose();
    _passwordController.dispose();
    _otpController.dispose();
    super.dispose();
  }

  void _startOtpCountdown() {
    _otpResendTimer?.cancel();
    setState(() => _otpResendSeconds = 30);
    _otpResendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_otpResendSeconds <= 1) {
        timer.cancel();
        setState(() => _otpResendSeconds = 0);
      } else {
        setState(() => _otpResendSeconds -= 1);
      }
    });
  }

  void _onLogin() async {
    final authController = ref.read(authControllerProvider.notifier);
    final success = await authController.login(
      _emailController.text.trim(),
      _passwordController.text,
    );

    if (!mounted) return;
    if (success) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (context) => const MainNavigationScreen(),
        ),
      );
    } else {
      final error = ref.read(authControllerProvider).errorMessage ??
          'Login failed. Please check your credentials.';

      // If email is not verified yet, switch directly to OTP entry
      if (error.toLowerCase().contains('email not verified')) {
        setState(() {
          _isOtpMode = true;
          _otpSent = true;
        });
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error),
          backgroundColor: Colors.redAccent,
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  Future<void> _onForgotPassword() async {
    final resultEmail = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => ForgotPasswordScreen(
          initialEmail: _emailController.text.trim(),
        ),
      ),
    );
    if (!mounted || resultEmail == null) return;

    setState(() {
      _isOtpMode = false;
      if (resultEmail.isNotEmpty) {
        _emailController.text = resultEmail;
      }
      _passwordController.clear();
    });
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        const SnackBar(
          content: Text('Password changed'),
          backgroundColor: Colors.green,
          duration: Duration(seconds: 3),
        ),
      );
  }

  Future<void> _onGoogleTap() async {
    final ok = await ref.read(authControllerProvider.notifier).signInWithGoogle();
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (context) => const MainNavigationScreen()),
      );
      return;
    }
    final error = ref.read(authControllerProvider).errorMessage;
    if (error == null) return; // closed the account picker
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error), backgroundColor: Colors.redAccent),
    );
  }

  void _onSocialLoginTap(String provider) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '$provider sign-in is coming soon. Please log in with your email and password.',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _onSendOtp() async {
    final email = _emailController.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid email address to receive an OTP.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    final success = await ref
        .read(authControllerProvider.notifier)
        .sendEmailOtp(email, purpose: 'login');
    if (!mounted) return;

    if (success) {
      setState(() => _otpSent = true);
      _startOtpCountdown();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Verification code sent to $email.'),
          backgroundColor: Colors.green,
          duration: const Duration(seconds: 4),
        ),
      );
    } else {
      final error =
          ref.read(authControllerProvider).errorMessage ?? 'Failed to send code.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error), backgroundColor: Colors.redAccent),
      );
    }
  }

  void _onVerifyOtp() async {
    final email = _emailController.text.trim();
    final otp = _otpController.text.trim();
    if (otp.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter the OTP code.'), backgroundColor: Colors.redAccent),
      );
      return;
    }

    final success = await ref.read(authControllerProvider.notifier).verifyEmailOtp(email, otp, purpose: 'login');
    if (!mounted) return;

    if (success) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (context) => const MainNavigationScreen()),
      );
    } else {
      final error = ref.read(authControllerProvider).errorMessage ?? 'Invalid OTP code.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error), backgroundColor: Colors.redAccent),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final authController = ref.read(authControllerProvider.notifier);

    return Scaffold(
      backgroundColor: const Color(0xFF09090F),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Background Image from assets/Login.png
          Positioned.fill(
            child: Image.asset(
              AppAssets.loginBg,
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              errorBuilder: (context, error, stackTrace) =>
                  Container(color: const Color(0xFF09090F)),
            ),
          ),

          // 2. Dark Atmospheric Gradient Overlay
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.black.withValues(alpha: 0.35),
                    Colors.black.withValues(alpha: 0.70),
                    const Color(0xFF09090F).withValues(alpha: 0.95),
                    const Color(0xFF09090F),
                  ],
                  stops: const [0.0, 0.35, 0.65, 0.95],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ),

          // 3. Form Content (fitted for full-screen zero-scroll responsive layout)
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: (constraints.maxHeight - 32) > 0
                          ? constraints.maxHeight - 32
                          : 0,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Top Hero Section: Logo, Live. Stream. Connect., Subtitle
                        const LoginHeroSection(),

                        const SizedBox(height: 16),

                        // Welcome Back form, in a neon-glass card
                        GlassContainer(
                          borderRadius: BorderRadius.circular(24),
                          glowColor: AppColors.glowPurple,
                          glowBlur: 24,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 18,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Welcome Back',
                                style: AppTextStyles.heroHeading.copyWith(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Login to continue your journey',
                                style: AppTextStyles.heroSubtitle.copyWith(
                                  fontSize: 12.5,
                                  color: Colors.white60,
                                ),
                              ),

                              const SizedBox(height: 12),

                              // Login Mode Switch: Password vs Email OTP
                              Container(
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.05),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Colors.white12),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: GestureDetector(
                                        onTap: () => setState(() => _isOtpMode = false),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(vertical: 8),
                                          decoration: BoxDecoration(
                                            color: !_isOtpMode ? AppColors.primaryYellow.withValues(alpha: 0.25) : Colors.transparent,
                                            borderRadius: BorderRadius.circular(9),
                                            border: Border.all(
                                              color: !_isOtpMode ? AppColors.primaryYellow : Colors.transparent,
                                              width: 1,
                                            ),
                                          ),
                                          alignment: Alignment.center,
                                          child: Text(
                                            'Password',
                                            style: TextStyle(
                                              color: !_isOtpMode ? AppColors.primaryYellow : Colors.white60,
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: GestureDetector(
                                        onTap: () => setState(() => _isOtpMode = true),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(vertical: 8),
                                          decoration: BoxDecoration(
                                            color: _isOtpMode ? AppColors.primaryYellow.withValues(alpha: 0.25) : Colors.transparent,
                                            borderRadius: BorderRadius.circular(9),
                                            border: Border.all(
                                              color: _isOtpMode ? AppColors.primaryYellow : Colors.transparent,
                                              width: 1,
                                            ),
                                          ),
                                          alignment: Alignment.center,
                                          child: Text(
                                            'Email OTP',
                                            style: TextStyle(
                                              color: _isOtpMode ? AppColors.primaryYellow : Colors.white60,
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              const SizedBox(height: 14),

                              if (!_isOtpMode) ...[
                                // Email or Username Input Field (phone login disabled)
                                AuthTextField(
                                  controller: _emailController,
                                  hintText: 'Email or Username',
                                  prefixIcon: Icons.mail_outline_rounded,
                                  keyboardType: TextInputType.emailAddress,
                                ),

                                const SizedBox(height: 10),

                                // Password Input Field with Visibility Toggle
                                AuthTextField(
                                  controller: _passwordController,
                                  hintText: 'Password',
                                  prefixIcon: Icons.lock_outline_rounded,
                                  isPassword: true,
                                  isPasswordVisible: authState.isPasswordVisible,
                                  onTogglePassword: authController.togglePasswordVisibility,
                                ),

                                const SizedBox(height: 10),

                                // Forgot Password Button
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: GestureDetector(
                                    onTap: _onForgotPassword,
                                    child: const Text(
                                      'Forgot Password?',
                                      style: TextStyle(
                                        color: AppColors.primaryYellow,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),

                                const SizedBox(height: 14),

                                // Gradient Log In CTA Button
                                GradientButton(
                                  text: 'Log In',
                                  height: 48,
                                  borderRadius: 24,
                                  isLoading: authState.isLoading,
                                  onPressed: _onLogin,
                                ),
                              ] else ...[
                                // Email for OTP
                                AuthTextField(
                                  controller: _emailController,
                                  hintText: 'Enter your email',
                                  prefixIcon: Icons.email_rounded,
                                  keyboardType: TextInputType.emailAddress,
                                ),

                                if (_otpSent) ...[
                                  const SizedBox(height: 10),
                                  AuthTextField(
                                    controller: _otpController,
                                    hintText: '6-digit OTP Code',
                                    prefixIcon: Icons.pin_outlined,
                                    keyboardType: TextInputType.number,
                                    maxLength: 6,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                      LengthLimitingTextInputFormatter(6),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: GestureDetector(
                                      onTap: (authState.isLoading ||
                                              _otpResendSeconds > 0)
                                          ? null
                                          : _onSendOtp,
                                      child: Text(
                                        _otpResendSeconds > 0
                                            ? 'Resend OTP (${_otpResendSeconds}s)'
                                            : 'Resend OTP',
                                        style: TextStyle(
                                          color: _otpResendSeconds > 0
                                              ? Colors.white38
                                              : AppColors.primaryYellow,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  GradientButton(
                                    text: 'Verify & Log In',
                                    height: 48,
                                    borderRadius: 24,
                                    isLoading: authState.isLoading,
                                    onPressed: _onVerifyOtp,
                                  ),
                                ] else ...[
                                  const SizedBox(height: 14),
                                  GradientButton(
                                    text: 'Send OTP Code',
                                    height: 48,
                                    borderRadius: 24,
                                    isLoading: authState.isLoading,
                                    onPressed: _onSendOtp,
                                  ),
                                ],

                                const SizedBox(height: 8),
                                Text(
                                  'Check your email inbox or spam folder for the 6-digit code.',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.45),
                                    fontSize: 11,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ],
                          ),
                        ),

                      const SizedBox(height: 16),

                      // OR Divider
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              height: 1,
                              color: Colors.white.withValues(alpha: 0.12),
                            ),
                          ),
                          Padding(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 14),
                            child: Text(
                              'OR',
                              style: TextStyle(
                                color:
                                    Colors.white.withValues(alpha: 0.45),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 1.2,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Container(
                              height: 1,
                              color: Colors.white.withValues(alpha: 0.12),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 14),

                      // Social Logins: Google, Apple, Facebook
                      SocialLoginButtons(
                        onGoogleTap: _onGoogleTap,
                        onAppleTap: () => _onSocialLoginTap('Apple'),
                        onFacebookTap: () => _onSocialLoginTap('Facebook'),
                      ),

                      const SizedBox(height: 16),

                          // Sign Up Footer
                          Center(
                            child: Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  "Don't have an account? ",
                                  style: TextStyle(
                                    color:
                                        Colors.white.withValues(alpha: 0.65),
                                    fontSize: 12.5,
                                  ),
                                ),
                                GestureDetector(
                                  onTap: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => const RegisterScreen(),
                                      ),
                                    );
                                  },
                                  child: const Text(
                                    'Sign Up',
                                    style: TextStyle(
                                      color: AppColors.primaryYellow,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
            ),
          ),
        ],
      ),
    );
  }
}
