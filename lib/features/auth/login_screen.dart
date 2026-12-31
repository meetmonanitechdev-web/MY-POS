import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/data/rbac_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/code_dialog.dart';

enum _AuthFlowMode { login, register, staffSetup, totpRecovery }

/// Exact `pos.liverestro.com` brand palette tokens for Auth screens.
class _AuthColors {
  static const purple50 = Color(0xFFF9F7FB);
  static const purple100 = Color(0xFFF3EFF8);
  static const purple200 = Color(0xFFE8DEF2);
  static const purple300 = Color(0xFFD9C5E8);
  static const purple500 = Color(0xFF714B67);
  static const purple600 = Color(0xFF643D5A);
  static const purple700 = Color(0xFF562E4D);
  static const blue50 = Color(0xFFEFF6FF);
  static const blue200 = Color(0xFFBFDBFE);
  static const blue600 = Color(0xFF2563EB);
  static const blue700 = Color(0xFF1D4ED8);
  static const orange600 = Color(0xFFEA580C);
  static const green50 = Color(0xFFF0FDF4);
  static const green200 = Color(0xFFBBF7D0);
  static const green600 = Color(0xFF16A34A);
  static const green700 = Color(0xFF15803D);
}

bool _isValidIndianMobile(String digits) =>
    digits.length == 10 && RegExp(r'^[6-9]\d{9}$').hasMatch(digits);

String _maskPhone(String digits) {
  if (digits.length < 4) return '+91$digits';
  return '+91${'X' * (digits.length - 4)}${digits.substring(digits.length - 4)}';
}

Uint8List? _decodeQrDataUrl(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  try {
    final cleaned = raw.contains(',') ? raw.split(',').last : raw;
    return base64Decode(cleaned.trim());
  } catch (_) {
    return null;
  }
}

/// Unified Auth screen matching `pos.liverestro.com`:
/// - Login (`/auth/login` -> optional Google Auth -> `/auth/login/step-2`)
/// - Register (4 steps: `/auth/register/step-1` .. `step-4`)
/// - Staff Setup (3 steps: `/auth/staff-setup`)
/// - TOTP Recovery (4 steps: `/auth/totp-recovery`)
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  _AuthFlowMode _mode = _AuthFlowMode.login;

  // Login state: 1 = Phone, 2 = Google Auth (untrusted device), 3 = Enter PIN
  int _loginStep = 1;
  bool _requiresTotpStep = false;
  String _totpCode = '';
  Completer<String?>? _inlineTotpCompleter;
  final _phoneCtrl = TextEditingController();
  PosStaffUser? _matchedUser;
  String _pinCode = '';
  bool _loading = false;
  bool _appliedRememberedPhone = false;
  bool _isLockedSession = false;
  String? _error;

  // Register state (4 steps on live, 2 steps offline)
  int _regStep = 1;
  final _bizNameCtrl = TextEditingController();
  final _regNameCtrl = TextEditingController();
  final _regPhoneCtrl = TextEditingController();
  String _regOtp = '';
  String _regToken = '';
  String _regVerifiedToken = '';
  String _regTotpToken = '';
  String _regTotpSecret = '';
  String _regQrDataUrl = '';
  String _regTotpCode = '';
  String _regPin = '';
  String _regPinConfirm = '';
  bool _confirmingPin = false;

  // Staff setup state (3 steps: 1 = Identify, 2 = Authenticator, 3 = PIN)
  int _staffStep = 1;
  final _setupCodeCtrl = TextEditingController();
  String _staffTotpToken = '';
  String _staffTotpSecret = '';
  String _staffQrDataUrl = '';
  String _staffTotpCode = '';
  String _staffPin = '';
  String _staffPinConfirm = '';
  bool _staffConfirmingPin = false;

  // TOTP Recovery state (4 steps)
  int _recStep = 1;
  final _recPhoneCtrl = TextEditingController();
  String _recAttemptId = '';
  String _recVerificationToken = '';
  String _recOtp = '';
  String _recTotpSecret = '';
  String _recQrDataUrl = '';
  String _recTotpCode = '';
  String _recPin = '';
  String _recPinConfirm = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppStateScope.of(context);
    if (!_appliedRememberedPhone &&
        _mode == _AuthFlowMode.login &&
        state.rememberedPhone.isNotEmpty) {
      _appliedRememberedPhone = true;
      _isLockedSession = true;
      final digits = state.rememberedPhone;
      _phoneCtrl.text = digits;
      _matchedUser = state.findUserByPhone(digits) ??
          PosStaffUser(
            id: 'remembered',
            name: state.currentUserName.isNotEmpty
                ? state.currentUserName
                : '+91 $digits',
            phone: digits,
            roleId: state.currentUserRoleId,
            pin: '',
            outletId: state.selectedOutletId,
            businessName: state.activeRestaurantName,
            photoBase64: state.userPhotoForPhone(digits),
          );
      _loginStep = 3;
      _requiresTotpStep = false;
      _totpCode = '';
      _pinCode = '';
      _error = state.sessionEndedMessage;
    } else if (_isLockedSession && state.rememberedPhone.isEmpty) {
      _isLockedSession = false;
      _appliedRememberedPhone = false;
      _loginStep = 1;
      _requiresTotpStep = false;
      _totpCode = '';
      _matchedUser = null;
      _phoneCtrl.clear();
      _pinCode = '';
      _error = null;
    }
  }

  @override
  void dispose() {
    if (_inlineTotpCompleter != null && !_inlineTotpCompleter!.isCompleted) {
      _inlineTotpCompleter!.complete(null);
    }
    _phoneCtrl.dispose();
    _bizNameCtrl.dispose();
    _regNameCtrl.dispose();
    _regPhoneCtrl.dispose();
    _setupCodeCtrl.dispose();
    _recPhoneCtrl.dispose();
    super.dispose();
  }

  void _switchMode(_AuthFlowMode mode) {
    if (_inlineTotpCompleter != null && !_inlineTotpCompleter!.isCompleted) {
      _inlineTotpCompleter!.complete(null);
      _inlineTotpCompleter = null;
    }
    setState(() {
      _mode = mode;
      _loginStep = 1;
      _requiresTotpStep = false;
      _totpCode = '';
      _pinCode = '';
      _regStep = 1;
      _regOtp = '';
      _regTotpCode = '';
      _regPin = '';
      _regPinConfirm = '';
      _confirmingPin = false;
      _staffStep = 1;
      _staffTotpCode = '';
      _staffPin = '';
      _staffPinConfirm = '';
      _staffConfirmingPin = false;
      _recStep = 1;
      _recOtp = '';
      _recTotpCode = '';
      _recPin = '';
      _recPinConfirm = '';
      _error = null;
    });
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? const Color(0xFFDC2626) : _AuthColors.green700,
      ),
    );
  }

  // ──────────────────────────── LOGIN ────────────────────────────

  Future<void> _checkAccount() async {
    final state = AppStateScope.of(context);
    final digits = _phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 10) {
      setState(() => _error = 'Please enter a valid 10-digit mobile number');
      return;
    }
    if (!_isValidIndianMobile(digits)) {
      setState(() => _error = 'Mobile number must start with 6, 7, 8, or 9');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final PosStaffUser? user;
    try {
      user = await state.identifyUserRemoteOrLocal(digits);
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = AppState.errorText(e);
      });
      return;
    }
    if (!mounted) return;
    if (user == null) {
      setState(() {
        _loading = false;
        _error = 'No account found for $digits. Try Register here.';
      });
      return;
    }
    final needsTotp = state.enableLiveSync && state.loginNeedsTotp;
    setState(() {
      _loading = false;
      _matchedUser = user;
      _requiresTotpStep = needsTotp;
      _totpCode = '';
      _pinCode = '';
      _error = null;
      _loginStep = needsTotp ? 2 : 3;
    });
  }

  Future<String?> _askInlineTotp() {
    if (_inlineTotpCompleter != null && !_inlineTotpCompleter!.isCompleted) {
      _inlineTotpCompleter!.complete(null);
    }
    final completer = Completer<String?>();
    _inlineTotpCompleter = completer;
    if (mounted) {
      setState(() {
        _loading = false;
        _requiresTotpStep = true;
        _totpCode = '';
        _error = null;
        _loginStep = 2;
      });
    } else {
      completer.complete(null);
    }
    return completer.future;
  }

  void _submitTotpStep() {
    if (_totpCode.length != 6) {
      setState(() => _error = 'Enter the 6-digit Google Authenticator code');
      return;
    }
    final pending = _inlineTotpCompleter;
    if (pending != null && !pending.isCompleted) {
      _inlineTotpCompleter = null;
      setState(() {
        _loading = true;
        _error = null;
        _loginStep = 3;
      });
      pending.complete(_totpCode);
      return;
    }
    setState(() {
      _error = null;
      _pinCode = '';
      _loginStep = 3;
    });
  }

  Future<void> _submitPinLogin() async {
    if (_pinCode.length != 4) {
      setState(() => _error = 'Enter your 4-digit security PIN');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final state = AppStateScope.of(context);
    final err = await state.loginWithPhoneAndPin(
      phone: _phoneCtrl.text,
      pin: _pinCode,
      totpCode: _totpCode.isNotEmpty ? _totpCode : null,
      askCode: _askInlineTotp,
      confirmNewPin: () => _ask(
        'New PIN',
        'Your PIN was reset. The PIN you just typed becomes your new one: enter it again.',
        4,
      ),
    );
    if (!mounted) return;
    if (err != null) {
      final lower = err.toLowerCase();
      final isTotpErr = _requiresTotpStep &&
          (lower.contains('totp') ||
              lower.contains('authenticator') ||
              lower.contains('otp') ||
              lower.contains('code'));
      setState(() {
        _loading = false;
        _error = err;
        if (isTotpErr) {
          _totpCode = '';
          _loginStep = 2;
        } else {
          _pinCode = '';
        }
      });
      return;
    }
    setState(() {
      _loading = false;
      _error = null;
    });
  }

  Future<String?> _ask(String title, String message, int length,
          {String copyText = ''}) async =>
      mounted
          ? showCodeDialog(
              context,
              title: title,
              message: message,
              length: length,
              obscure: length == 4,
              copyText: copyText,
            )
          : null;

  // ──────────────────────────── REGISTER (4 STEPS) ────────────────────────────

  Future<void> _handleRegistrationNext() async {
    final state = AppStateScope.of(context);
    if (_regStep == 1) {
      final biz = _bizNameCtrl.text.trim();
      final name = _regNameCtrl.text.trim();
      final digits = _regPhoneCtrl.text.replaceAll(RegExp(r'\D'), '');
      if (biz.isEmpty || name.isEmpty) {
        setState(() => _error = 'Business Name and Your Name are required');
        return;
      }
      if (!_isValidIndianMobile(digits)) {
        setState(() => _error = 'Enter 10 digits starting with 6, 7, 8, or 9');
        return;
      }
      if (!state.enableLiveSync) {
        if (state.findUserByPhone(digits) != null) {
          setState(() => _error = 'Phone number already registered');
          return;
        }
        setState(() {
          _error = null;
          _regPin = '';
          _regPinConfirm = '';
          _confirmingPin = false;
          _regStep = 4;
        });
        return;
      }
      setState(() {
        _loading = true;
        _error = null;
      });
      try {
        final data = await state.registerStep1Basic(
          shopName: biz,
          ownerName: name,
          phoneNumber: digits,
        );
        if (!mounted) return;
        setState(() {
          _loading = false;
          _regToken = '${data['registration_token'] ?? data['token'] ?? ''}';
          _regOtp = '';
          _regStep = 2;
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = AppState.errorText(e);
        });
      }
      return;
    }

    if (_regStep == 2) {
      if (_regOtp.length != 6) {
        setState(() => _error = 'Enter the 6-digit SMS verification code');
        return;
      }
      setState(() {
        _loading = true;
        _error = null;
      });
      try {
        final digits = _regPhoneCtrl.text.replaceAll(RegExp(r'\D'), '');
        final vData = await state.registerStep2VerifyOtp(
          registrationToken: _regToken,
          otpCode: _regOtp,
        );
        _regVerifiedToken =
            '${vData['verified_token'] ?? vData['token'] ?? _regToken}';
        final tData = await state.registerStep3EnableTotp(
          verifiedToken: _regVerifiedToken,
          phoneNumber: digits,
        );
        if (!mounted) return;
        setState(() {
          _loading = false;
          _regTotpToken = '${tData['totp_token'] ?? tData['token'] ?? ''}';
          _regTotpSecret =
              '${tData['totp_secret'] ?? tData['secret'] ?? tData['manual_key'] ?? ''}';
          _regQrDataUrl =
              '${tData['qr_code'] ?? tData['qr_code_url'] ?? tData['totp_qr'] ?? ''}';
          _regTotpCode = '';
          _regStep = 3;
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = AppState.errorText(e);
        });
      }
      return;
    }

    if (_regStep == 3) {
      if (_regTotpCode.length != 6) {
        setState(() => _error = 'Enter the 6-digit code from your authenticator app');
        return;
      }
      setState(() {
        _error = null;
        _regPin = '';
        _regPinConfirm = '';
        _confirmingPin = false;
        _regStep = 4;
      });
      return;
    }

    if (_regStep == 4) {
      if (!_confirmingPin) {
        if (_regPin.length != 4) {
          setState(() => _error = 'Enter a 4-digit security PIN');
          return;
        }
        setState(() {
          _error = null;
          _confirmingPin = true;
        });
        return;
      }
      if (_regPinConfirm != _regPin) {
        setState(() {
          _error = 'PINs do not match. Re-enter confirm PIN.';
          _regPinConfirm = '';
        });
        return;
      }
      setState(() {
        _loading = true;
        _error = null;
      });
      if (!state.enableLiveSync) {
        final err = await state.registerNewUser(
          businessName: _bizNameCtrl.text,
          name: _regNameCtrl.text,
          phone: _regPhoneCtrl.text,
          pin: _regPin,
        );
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = err;
        });
        return;
      }
      try {
        await state.registerStep4ConfirmTotp(
          totpToken: _regTotpToken,
          totpCode: _regTotpCode,
          pin: _regPin,
          pinConfirm: _regPinConfirm,
        );
        if (!mounted) return;
        final digits = _regPhoneCtrl.text.replaceAll(RegExp(r'\D'), '');
        _phoneCtrl.text = digits;
        _switchMode(_AuthFlowMode.login);
        _showSnack('Account created! Sign in with your phone number and PIN.');
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = AppState.errorText(e);
        });
      }
    }
  }

  // ──────────────────────────── STAFF SETUP (3 STEPS) ────────────────────────────

  Future<void> _handleStaffNext() async {
    final state = AppStateScope.of(context);
    if (_staffStep == 1) {
      final setupCode = _setupCodeCtrl.text.trim();
      final digits = _phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
      if (setupCode.isEmpty) {
        setState(() => _error = 'Please enter the setup code from your manager');
        return;
      }
      if (!_isValidIndianMobile(digits)) {
        setState(() => _error = 'Enter 10 digits starting with 6, 7, 8, or 9');
        return;
      }
      if (!state.enableLiveSync) {
        setState(() {
          _error = null;
          _staffPin = '';
          _staffPinConfirm = '';
          _staffConfirmingPin = false;
          _staffStep = 3;
        });
        return;
      }
      setState(() {
        _loading = true;
        _error = null;
      });
      try {
        final data = await state.staffSetupIdentifyRemote(
          setupCode: setupCode,
          phone: digits,
        );
        final enroll = await state.staffSetupEnrollTotpRemote(
          '${data['setup_token'] ?? ''}',
        );
        if (!mounted) return;
        setState(() {
          _loading = false;
          _staffTotpToken = '${enroll['totp_token'] ?? ''}';
          _staffTotpSecret =
              '${enroll['totp_secret'] ?? enroll['secret'] ?? ''}';
          _staffQrDataUrl =
              '${enroll['qr_code'] ?? enroll['qr_code_url'] ?? ''}';
          _staffTotpCode = '';
          _staffStep = 2;
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = AppState.errorText(e);
        });
      }
      return;
    }

    if (_staffStep == 2) {
      if (_staffTotpCode.length != 6) {
        setState(() => _error = 'Enter the 6-digit code from your authenticator app');
        return;
      }
      setState(() {
        _error = null;
        _staffPin = '';
        _staffPinConfirm = '';
        _staffConfirmingPin = false;
        _staffStep = 3;
      });
      return;
    }

    if (_staffStep == 3) {
      if (!_staffConfirmingPin) {
        if (_staffPin.length != 4) {
          setState(() => _error = 'Enter a 4-digit PIN');
          return;
        }
        setState(() {
          _error = null;
          _staffConfirmingPin = true;
        });
        return;
      }
      if (_staffPinConfirm != _staffPin) {
        setState(() {
          _error = 'PINs do not match. Re-enter confirm PIN.';
          _staffPinConfirm = '';
        });
        return;
      }
      setState(() {
        _loading = true;
        _error = null;
      });
      try {
        if (state.enableLiveSync) {
          await state.staffSetupCompleteRemote(
            totpToken: _staffTotpToken,
            totpCode: _staffTotpCode,
            pin: _staffPin,
          );
        } else {
          final err = await state.setupStaffWithCode(
            phone: _phoneCtrl.text,
            setupCode: _setupCodeCtrl.text,
            newPin: _staffPin,
          );
          if (err != null) {
            if (!mounted) return;
            setState(() {
              _loading = false;
              _error = err;
            });
            return;
          }
        }
        if (!mounted) return;
        _switchMode(_AuthFlowMode.login);
        _showSnack('Account setup complete! Sign in with your phone and PIN.');
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = AppState.errorText(e);
        });
      }
    }
  }

  // ──────────────────────────── TOTP RECOVERY (4 STEPS) ────────────────────────────

  Future<void> _handleRecoveryNext() async {
    final state = AppStateScope.of(context);
    final digits = _recPhoneCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (_recStep == 1) {
      if (!_isValidIndianMobile(digits)) {
        setState(() => _error = 'Enter 10 digits starting with 6, 7, 8, or 9');
        return;
      }
      setState(() {
        _loading = true;
        _error = null;
      });
      try {
        final data = await state.totpRecoveryRequestOtp(digits);
        if (!mounted) return;
        setState(() {
          _loading = false;
          _recAttemptId = '${data['attempt_id'] ?? data['id'] ?? ''}';
          _recOtp = '';
          _recStep = 2;
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = AppState.errorText(e);
        });
      }
      return;
    }

    if (_recStep == 2) {
      if (_recOtp.length != 6) {
        setState(() => _error = 'Enter the 6-digit OTP code');
        return;
      }
      setState(() {
        _loading = true;
        _error = null;
      });
      try {
        final vData = await state.totpRecoveryVerifyOtp(
          phoneNumber: digits,
          attemptId: _recAttemptId,
          otpCode: _recOtp,
        );
        _recVerificationToken =
            '${vData['verification_token'] ?? vData['token'] ?? ''}';
        final qrData = await state.totpRecoveryGenerateQr(
          phoneNumber: digits,
          verificationToken: _recVerificationToken,
        );
        if (!mounted) return;
        setState(() {
          _loading = false;
          _recTotpSecret =
              '${qrData['totp_secret'] ?? qrData['secret'] ?? qrData['manual_key'] ?? ''}';
          _recQrDataUrl =
              '${qrData['qr_code'] ?? qrData['qr_code_url'] ?? qrData['totp_qr'] ?? ''}';
          _recTotpCode = '';
          _recStep = 3;
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = AppState.errorText(e);
        });
      }
      return;
    }

    if (_recStep == 3) {
      if (_recTotpCode.length != 6) {
        setState(() => _error = 'Enter the 6-digit code from Google Authenticator');
        return;
      }
      setState(() {
        _error = null;
        _recPin = '';
        _recPinConfirm = '';
        _recStep = 4;
      });
      return;
    }

    if (_recStep == 4) {
      if (_recPin.length != 4) {
        setState(() => _error = 'Enter your 4-digit security PIN');
        return;
      }
      setState(() {
        _loading = true;
        _error = null;
      });
      try {
        await state.totpRecoveryComplete(
          phoneNumber: digits,
          verificationToken: _recVerificationToken,
          totpCode: _recTotpCode,
          pin: _recPin,
          pinConfirm: _recPinConfirm.isNotEmpty ? _recPinConfirm : _recPin,
          pinMode: 'verify',
        );
        if (!mounted) return;
        _phoneCtrl.text = digits;
        _switchMode(_AuthFlowMode.login);
        _showSnack('Authenticator recovered! Sign in with your phone and PIN.');
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = AppState.errorText(e);
        });
      }
    }
  }

  // ──────────────────────────── BUILD ────────────────────────────

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final showTopHeader = _mode != _AuthFlowMode.staffSetup;

    return PopScope(
      canPop:
          !_isLockedSession && _loginStep == 1 && _mode == _AuthFlowMode.login,
      child: Scaffold(
        body: Stack(
          children: [
            // pos.liverestro.com gradient background + soft ambient blobs
            const _AuthAmbientBackground(),
            SafeArea(
              child: Column(
                children: [
                  if (showTopHeader)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 14),
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        boxShadow: [
                          BoxShadow(
                            color: Color(0x0D000000),
                            blurRadius: 6,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Image.asset(
                            'assets/images/logo.png',
                            height: 30,
                            fit: BoxFit.contain,
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 20),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: _mode == _AuthFlowMode.register ? 880 : 520,
                          ),
                          child: switch (_mode) {
                            _AuthFlowMode.login => _buildLoginFlow(state),
                            _AuthFlowMode.register => _buildRegisterFlow(state),
                            _AuthFlowMode.staffSetup => _buildStaffSetupFlow(),
                            _AuthFlowMode.totpRecovery =>
                              _buildTotpRecoveryFlow(),
                          },
                        ),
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
  }

  // ── Login Flow ──

  Widget _buildLoginFlow(AppState state) {
    final activeStep =
        _requiresTotpStep ? _loginStep : (_loginStep == 1 ? 1 : 2);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _HorizontalStepper(
          currentStep: activeStep,
          steps: _requiresTotpStep
              ? const [
                  ('Phone Number', 'Enter phone'),
                  ('Google Auth', '6-digit code'),
                  ('Verification', '4-digit PIN'),
                ]
              : const [
                  ('Phone Number', 'Enter phone'),
                  ('Verification', 'PIN or TOTP'),
                ],
        ),
        const SizedBox(height: 18),
        _GlassAuthCard(
          child: switch (_loginStep) {
            1 => _buildLoginStep1(),
            2 => _buildLoginStep2GoogleAuth(state),
            _ => _buildLoginStep2Pin(state),
          },
        ),
      ],
    );
  }

  Widget _buildLoginStep1() {
    final digits = _phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
    final canSubmit = _isValidIndianMobile(digits) && !_loading;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: const [
            Text(
              'Login to Your Account',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                color: Color(0xFF1F2937),
              ),
            ),
            _StepBadge('Step 1 of 2 - Phone Number'),
          ],
        ),
        const SizedBox(height: 22),
        const _FieldLabel('Phone Number', required: true),
        const SizedBox(height: 8),
        TextField(
          controller: _phoneCtrl,
          keyboardType: TextInputType.phone,
          maxLength: 10,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(10),
          ],
          onChanged: (_) => setState(() => _error = null),
          onSubmitted: (_) => _checkAccount(),
          decoration: _plumInputDecoration(
            hintText: '9876543210',
            prefixText: '+91  ',
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          "Enter your 10-digit mobile number. We'll check if you have an account.",
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          _ErrorBanner(_error!),
        ],
        const SizedBox(height: 20),
        _GradientButton(
          label: 'Check Account',
          loading: _loading,
          enabled: canSubmit || digits.length == 10,
          onPressed: _loading ? null : _checkAccount,
        ),
        const SizedBox(height: 18),
        const Divider(color: Color(0xFFE5E7EB), height: 1),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text("Don't have an account? ",
                style: TextStyle(fontSize: 12.5, color: Color(0xFF4B5563))),
            InkWell(
              onTap: () => _switchMode(_AuthFlowMode.register),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 2, horizontal: 2),
                child: Text(
                  'Register here',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: _AuthColors.purple600,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('New staff member? ',
                style: TextStyle(fontSize: 12, color: Color(0xFF4B5563))),
            InkWell(
              onTap: () => _switchMode(_AuthFlowMode.staffSetup),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 2, horizontal: 2),
                child: Text(
                  'Setup with code',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _AuthColors.blue600,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('Lost authenticator app? ',
                style: TextStyle(fontSize: 12, color: Color(0xFF4B5563))),
            InkWell(
              onTap: () => _switchMode(_AuthFlowMode.totpRecovery),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 2, horizontal: 2),
                child: Text(
                  'Recover access',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _AuthColors.orange600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildLoginStep2GoogleAuth(AppState state) {
    final displayName = (_matchedUser?.name ?? '').trim();
    final roleName = state.roles
        .firstWhere(
          (r) => r.id == _matchedUser?.roleId,
          orElse: () => state.roles.first,
        )
        .name;
    final outletLabel = (_matchedUser?.businessName ?? '').trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _AuthColors.purple100,
              border: Border.all(color: _AuthColors.purple300, width: 2),
            ),
            child: const Icon(
              Icons.verified_user_rounded,
              size: 34,
              color: _AuthColors.purple600,
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (displayName.isNotEmpty) ...[
          Text(
            displayName,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          Text(
            outletLabel.isNotEmpty ? '$roleName • $outletLabel' : roleName,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: _AuthColors.purple600,
            ),
          ),
          const SizedBox(height: 8),
        ],
        const Center(child: _StepBadge('Step 2 of 3 - Google Authenticator')),
        const SizedBox(height: 14),
        const Text(
          'Enter Authenticator Code',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        const Text(
          'Enter the 6-digit code from Google Authenticator.\nThis is required once to verify a new device.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5, color: Color(0xFF4B5563), height: 1.35),
        ),
        const SizedBox(height: 14),
        _CodeBoxesRow(length: 6, value: _totpCode, obscure: false),
        const SizedBox(height: 6),
        Center(
          child: TextButton.icon(
            onPressed: _loading
                ? null
                : () async {
                    final clip = await Clipboard.getData('text/plain');
                    final digits =
                        (clip?.text ?? '').replaceAll(RegExp(r'\D'), '');
                    if (!mounted) return;
                    if (digits.length >= 6) {
                      setState(() {
                        _error = null;
                        _totpCode = digits.substring(0, 6);
                      });
                    } else {
                      setState(() =>
                          _error = 'No 6-digit code found in clipboard');
                    }
                  },
            icon: const Icon(Icons.content_paste_rounded, size: 16),
            label: const Text(
              'Paste 6-digit code',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          _ErrorBanner(_error!),
        ],
        const SizedBox(height: 12),
        _NumericKeypad(
          onDigit: (d) {
            if (_totpCode.length < 6) {
              setState(() {
                _error = null;
                _totpCode += d;
              });
            }
          },
          onBackspace: () {
            if (_totpCode.isNotEmpty) {
              setState(() =>
                  _totpCode = _totpCode.substring(0, _totpCode.length - 1));
            }
          },
          onClear: () {
            if (_totpCode.isNotEmpty) setState(() => _totpCode = '');
          },
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: _loading
                    ? null
                    : () {
                        final pending = _inlineTotpCompleter;
                        if (pending != null && !pending.isCompleted) {
                          _inlineTotpCompleter = null;
                          pending.complete(null);
                        }
                        setState(() {
                          _error = null;
                          _totpCode = '';
                          _requiresTotpStep = false;
                          _loginStep = 1;
                        });
                      },
                child: const Text('Back',
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _GradientButton(
                label: 'VERIFY CODE',
                enabled: _totpCode.length == 6,
                onPressed: _loading ? null : _submitTotpStep,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildLoginStep2Pin(AppState state) {
    final roleName = state.roles
        .firstWhere(
          (r) => r.id == _matchedUser?.roleId,
          orElse: () => state.roles.first,
        )
        .name;
    final displayName = (_matchedUser?.name ?? '').trim();
    final initials = displayName
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => s[0].toUpperCase())
        .join();
    final phoneForPhoto = _matchedUser?.phone.isNotEmpty == true
        ? _matchedUser!.phone
        : _phoneCtrl.text;
    final rawPhoto = (_matchedUser?.photoBase64.isNotEmpty == true)
        ? _matchedUser!.photoBase64
        : state.userPhotoForPhone(phoneForPhoto);
    ImageProvider? avatarImg;
    if (rawPhoto.trim().isNotEmpty) {
      try {
        avatarImg = MemoryImage(base64Decode(rawPhoto.trim()));
      } catch (_) {}
    }
    final outletLabel = (_matchedUser?.businessName ?? '').trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 78,
            height: 78,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: _AuthColors.purple600, width: 3),
              boxShadow: [
                BoxShadow(
                  color: _AuthColors.purple600.withAlpha(45),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
              gradient: avatarImg == null
                  ? const LinearGradient(
                      colors: [_AuthColors.purple600, Color(0xFF9A668A)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : null,
              image: avatarImg != null
                  ? DecorationImage(image: avatarImg, fit: BoxFit.cover)
                  : null,
            ),
            child: avatarImg == null
                ? Text(
                    initials.isEmpty ? 'U' : initials,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                    ),
                  )
                : null,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          displayName.isEmpty ? 'Enter Your PIN' : displayName,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 19.5, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 2),
        Text(
          outletLabel.isNotEmpty ? '$roleName • $outletLabel' : roleName,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: _AuthColors.purple600,
          ),
        ),
        if (!_isLockedSession) ...[
          const SizedBox(height: 8),
          Center(
            child: _StepBadge(
              _requiresTotpStep
                  ? 'Step 3 of 3 - Verification'
                  : 'Step 2 of 2 - Verification',
            ),
          ),
        ],
        if (!_requiresTotpStep) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: _AuthColors.green50,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _AuthColors.green200),
            ),
            child: const Row(
              children: [
                Icon(Icons.check_circle, size: 17, color: _AuthColors.green600),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Device Recognized — Enter your 4-digit PIN.',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _AuthColors.green700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        const Text(
          'Enter Your PIN',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 2),
        const Text(
          'Enter the PIN you set during registration',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
        ),
        const SizedBox(height: 12),
        _CodeBoxesRow(length: 4, value: _pinCode, obscure: true),
        if (_error != null) ...[
          const SizedBox(height: 12),
          _ErrorBanner(_error!),
        ],
        const SizedBox(height: 16),
        _NumericKeypad(
          onDigit: (d) {
            if (_pinCode.length < 4) {
              setState(() {
                _error = null;
                _pinCode += d;
              });
            }
          },
          onBackspace: () {
            if (_pinCode.isNotEmpty) {
              setState(() =>
                  _pinCode = _pinCode.substring(0, _pinCode.length - 1));
            }
          },
          onClear: () {
            if (_pinCode.isNotEmpty) setState(() => _pinCode = '');
          },
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            if (!_isLockedSession) ...[
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: _loading
                      ? null
                      : () => setState(() {
                            _error = null;
                            _pinCode = '';
                            _loginStep = _requiresTotpStep ? 2 : 1;
                          }),
                  child: const Text('Back',
                      style: TextStyle(
                          fontSize: 14.5, fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: _GradientButton(
                label: 'LOGIN',
                loading: _loading,
                enabled: _pinCode.length == 4,
                onPressed: _loading ? null : _submitPinLogin,
              ),
            ),
          ],
        ),
        if (_isLockedSession) ...[
          const SizedBox(height: 10),
          Center(
            child: TextButton.icon(
              onPressed: _loading
                  ? null
                  : () {
                      state.logout();
                      setState(() {
                        _isLockedSession = false;
                        _appliedRememberedPhone = false;
                        _matchedUser = null;
                        _phoneCtrl.clear();
                        _totpCode = '';
                        _requiresTotpStep = false;
                        _pinCode = '';
                        _error = null;
                        _loginStep = 1;
                      });
                    },
              icon: const Icon(Icons.switch_account_outlined,
                  size: 17, color: _AuthColors.purple600),
              label: const Text(
                'Change Phone Number / Switch Account',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: _AuthColors.purple600,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  // ── Register Flow (4 Steps matching pos.liverestro.com/auth/register/step-1..4) ──

  Widget _buildRegisterFlow(AppState state) {
    final isWide = MediaQuery.of(context).size.width >= 760;
    const regSteps = [
      ('Business Name', 'Basic info'),
      ('Verify OTP', 'SMS code'),
      ('Two-Factor', 'Authenticator'),
      ('Create PIN', 'Security'),
    ];
    final card = _GlassAuthCard(child: _buildRegisterCardBody(state));

    if (!isWide) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _HorizontalStepper(currentStep: _regStep, steps: regSteps),
          const SizedBox(height: 16),
          card,
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 210,
          child: _VerticalStepperCard(currentStep: _regStep, steps: regSteps),
        ),
        const SizedBox(width: 18),
        Expanded(child: card),
        const SizedBox(width: 18),
        SizedBox(
          width: 205,
          child: _regStep == 2
              ? const _InfoCalloutCard(
                  icon: Icons.check_circle_outline,
                  title: 'Verification Tips',
                  bg: _AuthColors.green50,
                  border: _AuthColors.green200,
                  accent: _AuthColors.green700,
                  bullets: [
                    'Check your SMS inbox for the code',
                    'Code expires in 5 minutes',
                    "Don't share your OTP with anyone",
                  ],
                )
              : const _InfoCalloutCard(
                  icon: Icons.info_outline,
                  title: 'Important',
                  bg: _AuthColors.blue50,
                  border: _AuthColors.blue200,
                  accent: _AuthColors.blue700,
                  bullets: [
                    'Each phone number can only be registered once',
                    "You'll receive an SMS OTP for verification",
                    'Keep your phone number confidential',
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildRegisterCardBody(AppState state) {
    final badgeText = switch (_regStep) {
      1 => 'Step 1 of 4 - Basic Information',
      2 => 'Step 2 of 4 - Verify OTP',
      3 => 'Step 3 of 4 - Two-Factor Authenticator',
      _ => 'Step 4 of 4 - Create PIN',
    };
    final titleText = switch (_regStep) {
      1 => 'Create Your Account',
      2 => 'Verify Your Number',
      3 => 'Set Up Authenticator',
      _ => _confirmingPin ? 'Confirm Your PIN' : 'Create Security PIN',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              titleText,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: Color(0xFF1F2937),
              ),
            ),
            _StepBadge(badgeText),
          ],
        ),
        const SizedBox(height: 18),
        if (_regStep == 1) ...[
          const _FieldLabel('Business Name', required: true),
          const SizedBox(height: 6),
          TextField(
            controller: _bizNameCtrl,
            decoration: _plumInputDecoration(
              hintText: 'e.g., Raj Restaurant',
              prefixIcon: const Icon(Icons.storefront_outlined,
                  size: 19, color: _AuthColors.purple500),
            ),
          ),
          const SizedBox(height: 14),
          const _FieldLabel('Your Name', required: true),
          const SizedBox(height: 6),
          TextField(
            controller: _regNameCtrl,
            decoration: _plumInputDecoration(
              hintText: 'e.g., Rajesh Kumar',
              prefixIcon: const Icon(Icons.person_outline,
                  size: 19, color: _AuthColors.purple500),
            ),
          ),
          const SizedBox(height: 14),
          const _FieldLabel('Phone Number', required: true),
          const SizedBox(height: 6),
          TextField(
            controller: _regPhoneCtrl,
            keyboardType: TextInputType.phone,
            maxLength: 10,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(10),
            ],
            onChanged: (_) => setState(() => _error = null),
            decoration: _plumInputDecoration(
              hintText: 'Enter 10-digit number',
              prefixText: '+91  ',
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '10 digits • Must start with 6, 7, 8, or 9',
            style: TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
          ),
        ] else if (_regStep == 2) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _AuthColors.purple100,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _AuthColors.purple200),
            ),
            child: Column(
              children: [
                const Text(
                  'CODE SENT TO',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: _AuthColors.purple600,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _maskPhone(_regPhoneCtrl.text.replaceAll(RegExp(r'\D'), '')),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1F2937),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Enter 6-digit Code',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          _CodeBoxesRow(length: 6, value: _regOtp, obscure: false),
          const SizedBox(height: 8),
          const Text(
            'Check your SMS for a 6-digit code. It expires in 5 minutes.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
          ),
          const SizedBox(height: 12),
          _NumericKeypad(
            onDigit: (d) {
              if (_regOtp.length < 6) {
                setState(() {
                  _error = null;
                  _regOtp += d;
                });
              }
            },
            onBackspace: () {
              if (_regOtp.isNotEmpty) {
                setState(
                    () => _regOtp = _regOtp.substring(0, _regOtp.length - 1));
              }
            },
            onClear: () => setState(() => _regOtp = ''),
          ),
        ] else if (_regStep == 3) ...[
          _TotpEnrollCard(
            qrDataUrl: _regQrDataUrl,
            secretKey: _regTotpSecret,
          ),
          const SizedBox(height: 14),
          const Text(
            'Enter 6-digit Authenticator Code',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          _CodeBoxesRow(length: 6, value: _regTotpCode, obscure: false),
          const SizedBox(height: 12),
          _NumericKeypad(
            onDigit: (d) {
              if (_regTotpCode.length < 6) {
                setState(() {
                  _error = null;
                  _regTotpCode += d;
                });
              }
            },
            onBackspace: () {
              if (_regTotpCode.isNotEmpty) {
                setState(() => _regTotpCode =
                    _regTotpCode.substring(0, _regTotpCode.length - 1));
              }
            },
            onClear: () => setState(() => _regTotpCode = ''),
          ),
        ] else ...[
          Text(
            _confirmingPin
                ? 'Re-enter your 4-digit PIN to confirm'
                : 'Choose a 4-digit PIN for quick POS login',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: Color(0xFF4B5563)),
          ),
          const SizedBox(height: 14),
          _CodeBoxesRow(
            length: 4,
            value: _confirmingPin ? _regPinConfirm : _regPin,
            obscure: true,
          ),
          const SizedBox(height: 14),
          _NumericKeypad(
            onDigit: (d) {
              setState(() {
                _error = null;
                if (!_confirmingPin && _regPin.length < 4) {
                  _regPin += d;
                } else if (_confirmingPin && _regPinConfirm.length < 4) {
                  _regPinConfirm += d;
                }
              });
            },
            onBackspace: () {
              setState(() {
                if (!_confirmingPin && _regPin.isNotEmpty) {
                  _regPin = _regPin.substring(0, _regPin.length - 1);
                } else if (_confirmingPin && _regPinConfirm.isNotEmpty) {
                  _regPinConfirm =
                      _regPinConfirm.substring(0, _regPinConfirm.length - 1);
                }
              });
            },
            onClear: () {
              setState(() {
                if (!_confirmingPin) {
                  _regPin = '';
                } else {
                  _regPinConfirm = '';
                }
              });
            },
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          _ErrorBanner(_error!),
        ],
        const SizedBox(height: 18),
        Row(
          children: [
            if (_regStep > 1) ...[
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: _loading
                      ? null
                      : () => setState(() {
                            _error = null;
                            if (_regStep == 4 && _confirmingPin) {
                              _confirmingPin = false;
                              _regPinConfirm = '';
                            } else {
                              _regStep =
                                  state.enableLiveSync ? _regStep - 1 : 1;
                            }
                          }),
                  child: const Text('Back',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: _GradientButton(
                label: switch (_regStep) {
                  1 => 'PROCEED TO VERIFICATION',
                  2 => 'VERIFY CODE',
                  3 => 'CONTINUE TO PIN',
                  _ => _confirmingPin ? 'CREATE ACCOUNT' : 'NEXT',
                },
                loading: _loading,
                onPressed: _loading ? null : _handleRegistrationNext,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Center(
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Already have an account? ',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF4B5563))),
              TextButton(
                onPressed: () => _switchMode(_AuthFlowMode.login),
                child: const Text(
                  'Go to Login',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: _AuthColors.purple600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ── Staff Setup Flow (3 Steps matching pos.liverestro.com/auth/staff-setup) ──

  Widget _buildStaffSetupFlow() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Staff Setup',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            color: Color(0xFF111827),
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Complete your account setup to start using LiveRestro',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13.5, color: Color(0xFF4B5563)),
        ),
        const SizedBox(height: 16),
        _HorizontalStepper(
          currentStep: _staffStep,
          steps: const [
            ('Identify', 'Setup code'),
            ('Authenticator', 'Verify 2FA'),
            ('PIN', 'Create PIN'),
          ],
        ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: () => _switchMode(_AuthFlowMode.login),
          child: const Text(
            'Already logged in? Go to Login',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: _AuthColors.purple600,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            boxShadow: const [
              BoxShadow(
                color: Color(0x14000000),
                blurRadius: 20,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: _buildStaffStepBody(),
        ),
      ],
    );
  }

  Widget _buildStaffStepBody() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_staffStep == 1) ...[
          const Text(
            'Verify Your Identity',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          const Text(
            'Enter the setup code provided by your manager and your phone number',
            style: TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
          ),
          const SizedBox(height: 18),
          const _FieldLabel('Setup Code', required: true),
          const SizedBox(height: 6),
          TextField(
            controller: _setupCodeCtrl,
            maxLength: 20,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 17,
              letterSpacing: 1.5,
              fontWeight: FontWeight.w700,
            ),
            decoration: _plumInputDecoration(hintText: 'E.g., ABC123XYZ789'),
          ),
          const SizedBox(height: 4),
          const Text(
            '12-character code from your invitation',
            style: TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)),
          ),
          const SizedBox(height: 14),
          const _FieldLabel('Phone Number', required: true),
          const SizedBox(height: 6),
          TextField(
            controller: _phoneCtrl,
            keyboardType: TextInputType.phone,
            maxLength: 10,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(10),
            ],
            onChanged: (_) => setState(() => _error = null),
            decoration: _plumInputDecoration(
              hintText: '9876543210',
              prefixText: '+91  ',
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Use the same number as your invitation',
            style: TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _AuthColors.blue50,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _AuthColors.blue200),
            ),
            child: const Row(
              children: [
                Icon(Icons.lightbulb_outline,
                    size: 18, color: _AuthColors.blue700),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    "Don't have a setup code? Ask your manager to send you the setup code via SMS.",
                    style: TextStyle(fontSize: 12, color: _AuthColors.blue700),
                  ),
                ),
              ],
            ),
          ),
        ] else if (_staffStep == 2) ...[
          const Text(
            'Set Up Authenticator',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          _TotpEnrollCard(
            qrDataUrl: _staffQrDataUrl,
            secretKey: _staffTotpSecret,
          ),
          const SizedBox(height: 14),
          const Text(
            'Enter 6-digit Authenticator Code',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          _CodeBoxesRow(length: 6, value: _staffTotpCode, obscure: false),
          const SizedBox(height: 12),
          _NumericKeypad(
            onDigit: (d) {
              if (_staffTotpCode.length < 6) {
                setState(() {
                  _error = null;
                  _staffTotpCode += d;
                });
              }
            },
            onBackspace: () {
              if (_staffTotpCode.isNotEmpty) {
                setState(() => _staffTotpCode =
                    _staffTotpCode.substring(0, _staffTotpCode.length - 1));
              }
            },
            onClear: () => setState(() => _staffTotpCode = ''),
          ),
        ] else ...[
          Text(
            _staffConfirmingPin ? 'Confirm Your PIN' : 'Create Your PIN',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            _staffConfirmingPin
                ? 'Re-enter your 4-digit PIN to finish setup'
                : 'Choose a 4-digit PIN for future logins',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
          ),
          const SizedBox(height: 14),
          _CodeBoxesRow(
            length: 4,
            value: _staffConfirmingPin ? _staffPinConfirm : _staffPin,
            obscure: true,
          ),
          const SizedBox(height: 14),
          _NumericKeypad(
            onDigit: (d) {
              setState(() {
                _error = null;
                if (!_staffConfirmingPin && _staffPin.length < 4) {
                  _staffPin += d;
                } else if (_staffConfirmingPin &&
                    _staffPinConfirm.length < 4) {
                  _staffPinConfirm += d;
                }
              });
            },
            onBackspace: () {
              setState(() {
                if (!_staffConfirmingPin && _staffPin.isNotEmpty) {
                  _staffPin = _staffPin.substring(0, _staffPin.length - 1);
                } else if (_staffConfirmingPin && _staffPinConfirm.isNotEmpty) {
                  _staffPinConfirm = _staffPinConfirm.substring(
                      0, _staffPinConfirm.length - 1);
                }
              });
            },
            onClear: () {
              setState(() {
                if (!_staffConfirmingPin) {
                  _staffPin = '';
                } else {
                  _staffPinConfirm = '';
                }
              });
            },
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          _ErrorBanner(_error!),
        ],
        const SizedBox(height: 18),
        Row(
          children: [
            if (_staffStep > 1) ...[
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: _loading
                      ? null
                      : () => setState(() {
                            _error = null;
                            if (_staffStep == 3 && _staffConfirmingPin) {
                              _staffConfirmingPin = false;
                              _staffPinConfirm = '';
                            } else {
                              _staffStep = _staffStep - 1;
                            }
                          }),
                  child: const Text('Back',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: _GradientButton(
                label: switch (_staffStep) {
                  1 => 'Verify & Continue',
                  2 => 'Continue to PIN',
                  _ => _staffConfirmingPin ? 'Complete Setup' : 'Next',
                },
                loading: _loading,
                onPressed: _loading ? null : _handleStaffNext,
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ── TOTP Recovery Flow (4 Steps matching pos.liverestro.com/auth/totp-recovery) ──

  Widget _buildTotpRecoveryFlow() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _HorizontalStepper(
          currentStep: _recStep,
          steps: const [
            ('Phone Number', 'Enter phone'),
            ('OTP Verification', 'Verify code'),
            ('QR Code', 'Scan code'),
            ('Confirmation', 'Complete'),
          ],
        ),
        const SizedBox(height: 18),
        _GlassAuthCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                switch (_recStep) {
                  1 => 'Recover Authenticator',
                  2 => 'Verify OTP Code',
                  3 => 'Scan QR Code',
                  _ => 'Complete Recovery',
                },
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                switch (_recStep) {
                  1 => 'Enter your phone number to start recovery',
                  2 => 'Enter the 6-digit SMS verification code',
                  3 => 'Scan this QR code with Google Authenticator',
                  _ => 'Enter your 4-digit PIN to finish recovery',
                },
                style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
              ),
              const SizedBox(height: 18),
              if (_recStep == 1) ...[
                const _FieldLabel('Phone Number', required: true),
                const SizedBox(height: 6),
                TextField(
                  controller: _recPhoneCtrl,
                  keyboardType: TextInputType.phone,
                  maxLength: 10,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(10),
                  ],
                  onChanged: (_) => setState(() => _error = null),
                  decoration: _plumInputDecoration(
                    hintText: '9876543210',
                    prefixText: '+91  ',
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  "We'll send a verification code to this number",
                  style: TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                ),
              ] else if (_recStep == 2) ...[
                _CodeBoxesRow(length: 6, value: _recOtp, obscure: false),
                const SizedBox(height: 12),
                _NumericKeypad(
                  onDigit: (d) {
                    if (_recOtp.length < 6) {
                      setState(() {
                        _error = null;
                        _recOtp += d;
                      });
                    }
                  },
                  onBackspace: () {
                    if (_recOtp.isNotEmpty) {
                      setState(() =>
                          _recOtp = _recOtp.substring(0, _recOtp.length - 1));
                    }
                  },
                  onClear: () => setState(() => _recOtp = ''),
                ),
              ] else if (_recStep == 3) ...[
                _TotpEnrollCard(
                  qrDataUrl: _recQrDataUrl,
                  secretKey: _recTotpSecret,
                ),
                const SizedBox(height: 14),
                const Text(
                  'Enter 6-digit code from Google Authenticator',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                _CodeBoxesRow(length: 6, value: _recTotpCode, obscure: false),
                const SizedBox(height: 12),
                _NumericKeypad(
                  onDigit: (d) {
                    if (_recTotpCode.length < 6) {
                      setState(() {
                        _error = null;
                        _recTotpCode += d;
                      });
                    }
                  },
                  onBackspace: () {
                    if (_recTotpCode.isNotEmpty) {
                      setState(() => _recTotpCode =
                          _recTotpCode.substring(0, _recTotpCode.length - 1));
                    }
                  },
                  onClear: () => setState(() => _recTotpCode = ''),
                ),
              ] else ...[
                _CodeBoxesRow(length: 4, value: _recPin, obscure: true),
                const SizedBox(height: 14),
                _NumericKeypad(
                  onDigit: (d) {
                    if (_recPin.length < 4) {
                      setState(() {
                        _error = null;
                        _recPin += d;
                      });
                    }
                  },
                  onBackspace: () {
                    if (_recPin.isNotEmpty) {
                      setState(() =>
                          _recPin = _recPin.substring(0, _recPin.length - 1));
                    }
                  },
                  onClear: () => setState(() => _recPin = ''),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                _ErrorBanner(_error!),
              ],
              const SizedBox(height: 18),
              _GradientButton(
                label: switch (_recStep) {
                  1 => 'Send OTP Code',
                  2 => 'Verify OTP Code',
                  3 => 'Continue',
                  _ => 'Complete Recovery',
                },
                loading: _loading,
                isBlue: true,
                onPressed: _loading ? null : _handleRecoveryNext,
              ),
              const SizedBox(height: 8),
              Center(
                child: TextButton(
                  onPressed: () => _switchMode(_AuthFlowMode.login),
                  child: const Text(
                    'Back to Login',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ──────────────────────────── REUSABLE AUTH WIDGETS ────────────────────────────

InputDecoration _plumInputDecoration({
  required String hintText,
  String? prefixText,
  Widget? prefixIcon,
}) {
  return InputDecoration(
    hintText: hintText,
    hintStyle: const TextStyle(color: Color(0xFF9CA3AF)),
    prefixText: prefixText,
    prefixStyle: const TextStyle(
      fontSize: 15.5,
      fontWeight: FontWeight.w700,
      color: Color(0xFF374151),
    ),
    prefixIcon: prefixIcon,
    counterText: '',
    filled: true,
    fillColor: const Color(0xFFFDFCFE),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: _AuthColors.purple200, width: 1.8),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: _AuthColors.purple500, width: 2.0),
    ),
  );
}

class _AuthAmbientBackground extends StatelessWidget {
  const _AuthAmbientBackground();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [_AuthColors.purple50, Color(0xFFF0F6FB), _AuthColors.purple100],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            top: -80,
            left: -70,
            child: _AmbientBlob(color: _AuthColors.purple200.withAlpha(90), size: 260),
          ),
          Positioned(
            bottom: -90,
            right: -60,
            child: _AmbientBlob(color: _AuthColors.blue200.withAlpha(70), size: 280),
          ),
          Positioned(
            top: 220,
            right: -100,
            child: _AmbientBlob(color: const Color(0xFFFBCFE8).withAlpha(60), size: 240),
          ),
        ],
      ),
    );
  }
}

class _AmbientBlob extends StatelessWidget {
  const _AmbientBlob({required this.color, required this.size});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color, color.withAlpha(0)]),
      ),
    );
  }
}

class _GlassAuthCard extends StatelessWidget {
  const _GlassAuthCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(235),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withAlpha(180), width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0x18000000),
            blurRadius: 30,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text, {this.required = false});
  final String text;
  final bool required;

  @override
  Widget build(BuildContext context) {
    return RichText(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          color: _AuthColors.purple700,
        ),
        children: [
          if (required)
            const TextSpan(
              text: ' *',
              style: TextStyle(color: Color(0xFFEF4444)),
            ),
        ],
      ),
    );
  }
}

class _GradientButton extends StatelessWidget {
  const _GradientButton({
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.enabled = true,
    this.isBlue = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final bool enabled;
  final bool isBlue;

  @override
  Widget build(BuildContext context) {
    final active = onPressed != null && enabled && !loading;
    final colors = isBlue
        ? const [Color(0xFF3B82F6), _AuthColors.blue600]
        : const [_AuthColors.purple600, _AuthColors.purple700];
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(10),
        child: Ink(
          height: 48,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            gradient: active
                ? LinearGradient(colors: colors)
                : const LinearGradient(
                    colors: [Color(0xFF9CA3AF), Color(0xFF9CA3AF)]),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: colors.first.withAlpha(65),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Center(
            child: loading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white),
                  )
                : Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _TotpEnrollCard extends StatelessWidget {
  const _TotpEnrollCard({required this.qrDataUrl, required this.secretKey});
  final String qrDataUrl;
  final String secretKey;

  @override
  Widget build(BuildContext context) {
    final qrBytes = _decodeQrDataUrl(qrDataUrl);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        children: [
          if (qrBytes != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(qrBytes, width: 168, height: 168),
            ),
            const SizedBox(height: 10),
          ] else ...[
            const Icon(Icons.qr_code_2, size: 52, color: _AuthColors.purple600),
            const SizedBox(height: 6),
          ],
          const Text(
            "Can't scan? Enter key manually in Google Authenticator:",
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)),
          ),
          const SizedBox(height: 6),
          if (secretKey.isNotEmpty)
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFD1D5DB)),
                    ),
                    child: SelectableText(
                      secretKey,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Copy key',
                  icon: const Icon(Icons.copy, size: 19),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: secretKey));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Secret key copied')),
                    );
                  },
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _InfoCalloutCard extends StatelessWidget {
  const _InfoCalloutCard({
    required this.icon,
    required this.title,
    required this.bg,
    required this.border,
    required this.accent,
    required this.bullets,
  });

  final IconData icon;
  final String title;
  final Color bg;
  final Color border;
  final Color accent;
  final List<String> bullets;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: accent),
              const SizedBox(width: 6),
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final b in bullets) ...[
            Text('• $b', style: TextStyle(fontSize: 12, color: accent, height: 1.35)),
            const SizedBox(height: 4),
          ],
        ],
      ),
    );
  }
}

class _HorizontalStepper extends StatelessWidget {
  const _HorizontalStepper({required this.currentStep, required this.steps});
  final int currentStep;
  final List<(String, String)> steps;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < steps.length; i++) ...[
          Expanded(
            child: Column(
              children: [
                CircleAvatar(
                  radius: 15,
                  backgroundColor: (i + 1) < currentStep
                      ? AppTheme.onlineGreen
                      : ((i + 1) == currentStep
                          ? _AuthColors.purple600
                          : const Color(0xFFE5E7EB)),
                  child: (i + 1) < currentStep
                      ? const Icon(Icons.check, size: 15, color: Colors.white)
                      : Text(
                          '${i + 1}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: (i + 1) <= currentStep
                                ? Colors.white
                                : const Color(0xFF6B7280),
                          ),
                        ),
                ),
                const SizedBox(height: 5),
                Text(
                  steps[i].$1,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: (i + 1) <= currentStep
                        ? const Color(0xFF1F2937)
                        : const Color(0xFF6B7280),
                  ),
                ),
                if (MediaQuery.of(context).size.width >= 480)
                  Text(
                    steps[i].$2,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(fontSize: 10, color: Color(0xFF6B7280)),
                  ),
              ],
            ),
          ),
          if (i < steps.length - 1)
            Container(
              width: 22,
              height: 2,
              margin: const EdgeInsets.only(bottom: 18),
              color: (i + 1) < currentStep
                  ? AppTheme.onlineGreen
                  : _AuthColors.purple300,
            ),
        ],
      ],
    );
  }
}

class _VerticalStepperCard extends StatelessWidget {
  const _VerticalStepperCard({required this.currentStep, required this.steps});
  final int currentStep;
  final List<(String, String)> steps;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < steps.length; i++) ...[
            Row(
              children: [
                CircleAvatar(
                  radius: 13,
                  backgroundColor: (i + 1) < currentStep
                      ? AppTheme.onlineGreen
                      : ((i + 1) == currentStep
                          ? _AuthColors.purple600
                          : const Color(0xFFE5E7EB)),
                  child: (i + 1) < currentStep
                      ? const Icon(Icons.check, size: 13, color: Colors.white)
                      : Text(
                          '${i + 1}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: (i + 1) <= currentStep
                                ? Colors.white
                                : const Color(0xFF6B7280),
                          ),
                        ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        steps[i].$1,
                        style: const TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                      Text(
                        steps[i].$2,
                        style: const TextStyle(
                            fontSize: 11, color: Color(0xFF6B7280)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (i < steps.length - 1) const SizedBox(height: 14),
          ],
        ],
      ),
    );
  }
}

class _StepBadge extends StatelessWidget {
  const _StepBadge(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: _AuthColors.purple100,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _AuthColors.purple300),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: _AuthColors.purple700,
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner(this.message);
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFFFEE2E2),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Text(
        message,
        style: const TextStyle(
          color: Color(0xFFB91C1C),
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _CodeBoxesRow extends StatelessWidget {
  const _CodeBoxesRow({
    required this.length,
    required this.value,
    this.obscure = false,
  });

  final int length;
  final String value;
  final bool obscure;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(length, (i) {
        final filled = i < value.length;
        final active = i == value.length;
        return Flexible(
          child: Container(
            width: length == 6 ? 40 : 54,
            height: 54,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: active
                    ? _AuthColors.purple600
                    : (filled
                        ? _AuthColors.purple500
                        : _AuthColors.purple200),
                width: active ? 2.2 : 1.5,
              ),
            ),
            child: Text(
              filled ? (obscure ? '•' : value[i]) : '',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
          ),
        );
      }),
    );
  }
}

class _NumericKeypad extends StatelessWidget {
  const _NumericKeypad({
    required this.onDigit,
    required this.onBackspace,
    this.onClear,
  });

  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    Widget keyBtn(String label,
        {VoidCallback? onTap, Color? bg, Widget? child}) {
      return Expanded(
        child: SizedBox(
          height: 52,
          child: Material(
            color: bg ?? const Color(0xFFF3F4F6),
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap ?? () => onDigit(label),
              child: Center(
                child: child ??
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF111827),
                      ),
                    ),
              ),
            ),
          ),
        ),
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Column(
          children: [
            Row(
              children: [
                keyBtn('1'),
                const SizedBox(width: 10),
                keyBtn('2'),
                const SizedBox(width: 10),
                keyBtn('3'),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                keyBtn('4'),
                const SizedBox(width: 10),
                keyBtn('5'),
                const SizedBox(width: 10),
                keyBtn('6'),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                keyBtn('7'),
                const SizedBox(width: 10),
                keyBtn('8'),
                const SizedBox(width: 10),
                keyBtn('9'),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                keyBtn(
                  'CLR',
                  bg: const Color(0xFFE5E7EB),
                  onTap: onClear ?? onBackspace,
                  child: const Text(
                    'Clear',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF374151),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                keyBtn('0'),
                const SizedBox(width: 10),
                keyBtn(
                  'DEL',
                  bg: const Color(0xFFFEE2E2),
                  onTap: onBackspace,
                  child: const Icon(
                    Icons.backspace_outlined,
                    size: 20,
                    color: Color(0xFFDC2626),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
