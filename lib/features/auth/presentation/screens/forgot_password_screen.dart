import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_assets.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/glass_container.dart';
import '../../../../core/widgets/gradient_button.dart';
import '../../../../core/widgets/tivoo_logo.dart';
import '../controllers/auth_controller.dart';
import '../widgets/auth_text_field.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  final String? initialEmail;

  const ForgotPasswordScreen({super.key, this.initialEmail});

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _emailController = TextEditingController();
  final _otpController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _codeSent = false;
  bool _isNewPasswordVisible = false;
  bool _isConfirmPasswordVisible = false;
  String? _inlineError;

  Timer? _resendTimer;
  int _resendSeconds = 0;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialEmail?.trim() ?? '';
    if (initial.isNotEmpty && initial.contains('@')) {
      _emailController.text = initial;
    }
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _emailController.dispose();
    _otpController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _startResendCountdown() {
    _resendTimer?.cancel();
    setState(() => _resendSeconds = 30);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendSeconds <= 1) {
        timer.cancel();
        setState(() => _resendSeconds = 0);
      } else {
        setState(() => _resendSeconds -= 1);
      }
    });
  }

  bool _isValidEmail(String email) {
    final trimmed = email.trim();
    return trimmed.contains('@') &&
        trimmed.contains('.') &&
        !trimmed.contains(' ');
  }

  Future<void> _onSendCode({bool isResend = false}) async {
    final email = _emailController.text.trim();
    if (!_isValidEmail(email)) {
      setState(() {
        _inlineError = 'Please enter a valid email address.';
      });
      return;
    }

    setState(() => _inlineError = null);

    final success = await ref
        .read(authControllerProvider.notifier)
        .sendEmailOtp(email, purpose: 'reset_password');

    if (!mounted) return;
    if (success) {
      setState(() {
        _codeSent = true;
        _inlineError = null;
      });
      _startResendCountdown();
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              isResend
                  ? 'A new 6-digit verification code was sent to $email.'
                  : 'Verification code sent to $email.',
            ),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 3),
          ),
        );
    } else {
      final err = ref.read(authControllerProvider).errorMessage ??
          'Could not send verification code.';
      setState(() => _inlineError = err);
    }
  }

  Future<void> _onResetPassword() async {
    final email = _emailController.text.trim();
    final otp = _otpController.text.trim();
    final newPassword = _newPasswordController.text;
    final confirmPassword = _confirmPasswordController.text;

    if (otp.length != 6) {
      setState(() {
        _inlineError = 'Please enter the 6-digit verification code.';
      });
      return;
    }
    if (newPassword.length < 8) {
      setState(() {
        _inlineError = 'Password must be at least 8 characters long.';
      });
      return;
    }
    if (newPassword != confirmPassword) {
      setState(() {
        _inlineError = 'Passwords do not match.';
      });
      return;
    }

    setState(() => _inlineError = null);

    final success = await ref
        .read(authControllerProvider.notifier)
        .resetPassword(
          email: email,
          otp: otp,
          newPassword: newPassword,
        );

    if (!mounted) return;
    if (success) {
      _resendTimer?.cancel();
      Navigator.of(context).pop(email);
    } else {
      final err = ref.read(authControllerProvider).errorMessage ??
          'Could not reset password.';
      setState(() => _inlineError = err);
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);

    return Scaffold(
      backgroundColor: const Color(0xFF09090F),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: Image.asset(
              AppAssets.loginBg,
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              errorBuilder: (context, error, stackTrace) =>
                  Container(color: const Color(0xFF09090F)),
            ),
          ),
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.black.withValues(alpha: 0.35),
                    Colors.black.withValues(alpha: 0.72),
                    const Color(0xFF09090F).withValues(alpha: 0.97),
                    const Color(0xFF09090F),
                  ],
                  stops: const [0.0, 0.30, 0.58, 0.90],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ),
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      IconButton(
                        onPressed: authState.isLoading
                            ? null
                            : () => Navigator.of(context).pop(),
                        icon: const Icon(
                          Icons.arrow_back_ios_new_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const TivooLogo(fontSize: 26),
                    ],
                  ),
                  const SizedBox(height: 24),
                  GlassContainer(
                    borderRadius: BorderRadius.circular(24),
                    glowColor: AppColors.glowPurple,
                    glowBlur: 28,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 20,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _codeSent ? 'Enter Reset Code' : 'Forgot Password',
                          style: AppTextStyles.heroHeading.copyWith(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _codeSent
                              ? 'Enter the 6-digit code sent to ${_emailController.text.trim()} and choose a new password.'
                              : 'Enter your registered email address and we will send you a 6-digit reset code.',
                          style: AppTextStyles.heroSubtitle.copyWith(
                            fontSize: 12.5,
                            color: Colors.white60,
                          ),
                        ),
                        const SizedBox(height: 18),
                        if (!_codeSent) ...[
                          AuthTextField(
                            controller: _emailController,
                            hintText: 'Email Address',
                            prefixIcon: Icons.mail_outline_rounded,
                            keyboardType: TextInputType.emailAddress,
                          ),
                        ] else ...[
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _emailController.text.trim(),
                                  style: const TextStyle(
                                    color: AppColors.primaryYellow,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              TextButton(
                                onPressed: authState.isLoading
                                    ? null
                                    : () {
                                        _resendTimer?.cancel();
                                        setState(() {
                                          _codeSent = false;
                                          _resendSeconds = 0;
                                          _inlineError = null;
                                          _otpController.clear();
                                        });
                                      },
                                child: const Text(
                                  'Change email',
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          AuthTextField(
                            controller: _otpController,
                            hintText: '6-digit verification code',
                            prefixIcon: Icons.pin_outlined,
                            keyboardType: TextInputType.number,
                            maxLength: 6,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(6),
                            ],
                          ),
                          const SizedBox(height: 10),
                          AuthTextField(
                            controller: _newPasswordController,
                            hintText: 'New Password (min 8 characters)',
                            prefixIcon: Icons.lock_outline_rounded,
                            isPassword: true,
                            isPasswordVisible: _isNewPasswordVisible,
                            onTogglePassword: () => setState(
                              () => _isNewPasswordVisible =
                                  !_isNewPasswordVisible,
                            ),
                          ),
                          const SizedBox(height: 10),
                          AuthTextField(
                            controller: _confirmPasswordController,
                            hintText: 'Confirm New Password',
                            prefixIcon: Icons.lock_reset_rounded,
                            isPassword: true,
                            isPasswordVisible: _isConfirmPasswordVisible,
                            onTogglePassword: () => setState(
                              () => _isConfirmPasswordVisible =
                                  !_isConfirmPasswordVisible,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: (authState.isLoading ||
                                      _resendSeconds > 0)
                                  ? null
                                  : () => _onSendCode(isResend: true),
                              child: Text(
                                _resendSeconds > 0
                                    ? 'Resend code (${_resendSeconds}s)'
                                    : 'Resend code',
                                style: TextStyle(
                                  color: _resendSeconds > 0
                                      ? Colors.white38
                                      : AppColors.primaryYellow,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                        if (_inlineError != null) ...[
                          const SizedBox(height: 10),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.redAccent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: Colors.redAccent.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Text(
                              _inlineError!,
                              style: const TextStyle(
                                color: Colors.redAccent,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        GradientButton(
                          text: _codeSent ? 'Reset Password' : 'Send Code',
                          height: 48,
                          borderRadius: 24,
                          isLoading: authState.isLoading,
                          onPressed: _codeSent
                              ? _onResetPassword
                              : () => _onSendCode(isResend: false),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
