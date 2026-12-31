import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/data/rbac_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/code_dialog.dart';

enum _AuthFlowMode { login, register, staffSetup }

/// 2-step Login (Phone -> PIN) + 3-step New User Registration + Staff Setup.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  _AuthFlowMode _mode = _AuthFlowMode.login;

  // 2-step Login state
  int _loginStep = 1; // 1: Phone, 2: Enter PIN
  final _phoneCtrl = TextEditingController();
  PosStaffUser? _matchedUser;
  String _pinCode = '';
  bool _loading = false;
  bool _appliedRememberedPhone = false;
  bool _isLockedSession = false;
  String? _error;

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
      _loginStep = 2;
      _pinCode = '';
      _error = state.sessionEndedMessage;
    } else if (_isLockedSession && state.rememberedPhone.isEmpty) {
      // Logout cleared rememberedPhone: unlock back to phone step
      _isLockedSession = false;
      _appliedRememberedPhone = false;
      _loginStep = 1;
      _matchedUser = null;
      _phoneCtrl.clear();
      _pinCode = '';
      _error = null;
    }
  }

  // 2-step Registration state
  int _regStep = 1; // 1: Info, 2: Create PIN
  final _bizNameCtrl = TextEditingController();
  final _regNameCtrl = TextEditingController();
  final _regPhoneCtrl = TextEditingController();
  String _regPin = '';
  String _regPinConfirm = '';
  bool _confirmingPin = false;

  // Staff setup state
  final _setupCodeCtrl = TextEditingController();
  final _newPinCtrl = TextEditingController();

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _bizNameCtrl.dispose();
    _regNameCtrl.dispose();
    _regPhoneCtrl.dispose();
    _setupCodeCtrl.dispose();
    _newPinCtrl.dispose();
    super.dispose();
  }

  void _switchMode(_AuthFlowMode mode) {
    setState(() {
      _mode = mode;
      _loginStep = 1;
      _regStep = 1;
      _pinCode = '';
      _regPin = '';
      _regPinConfirm = '';
      _confirmingPin = false;
      _error = null;
    });
  }

  Future<void> _checkAccount() async {
    final state = AppStateScope.of(context);
    final digits = _phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 10) {
      setState(() => _error = 'Please enter a valid 10-digit mobile number');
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
    setState(() {
      _loading = false;
      _matchedUser = user;
      _pinCode = '';
      _error = null;
      _loginStep = 2;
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
      askCode: () => _ask(
        'New device',
        'Enter the code of your authenticator app. It is needed once on a new device.',
        6,
      ),
      confirmNewPin: () => _ask(
        'New PIN',
        'Your PIN was reset. The PIN you just typed becomes your new one: enter it again.',
        4,
      ),
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = err;
      if (err != null) _pinCode = '';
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

  Future<void> _handleRegistrationNext() async {
    final state = AppStateScope.of(context);
    if (_regStep == 1 && state.enableLiveSync) {
      final err = await state.registerNewUser(
          businessName: '', name: '', phone: '', pin: '');
      if (mounted) setState(() => _error = err);
      return;
    }
    if (_regStep == 1) {
      final biz = _bizNameCtrl.text.trim();
      final name = _regNameCtrl.text.trim();
      final digits = _regPhoneCtrl.text.replaceAll(RegExp(r'\D'), '');
      if (biz.isEmpty || name.isEmpty) {
        setState(() => _error = 'Business Name and Your Name are required');
        return;
      }
      if (digits.length != 10 || !RegExp(r'^[6-9]').hasMatch(digits)) {
        setState(() => _error = 'Enter 10 digits starting with 6, 7, 8, or 9');
        return;
      }
      if (state.findUserByPhone(digits) != null) {
        setState(() => _error = 'Phone number already registered');
        return;
      }
      setState(() {
        _error = null;
        _regPin = '';
        _regPinConfirm = '';
        _confirmingPin = false;
        _regStep = 2;
      });
      return;
    }
    if (_regStep == 2) {
      if (!_confirmingPin) {
        if (_regPin.length != 4) {
          setState(() => _error = 'Enter a 4-digit PIN');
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
    }
  }

  Future<void> _submitStaffSetup() async {
    final digits = _phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 10) {
      setState(() => _error = 'Enter a valid 10-digit mobile number');
      return;
    }
    final newPin = _newPinCtrl.text.trim();
    if (newPin.length != 4) {
      setState(() => _error = 'Enter a 4-digit PIN');
      return;
    }
    final state = AppStateScope.of(context);
    final err = await state.setupStaffWithCode(
      phone: digits,
      setupCode: _setupCodeCtrl.text,
      newPin: newPin,
      askCode: (key) => _ask(
        'Authenticator app',
        'Add this key to an authenticator app (for example Google Authenticator), then enter the 6 digits it shows.',
        6,
        copyText: key,
      ),
    );
    if (!mounted) return;
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    setState(() {
      _error = null;
      _mode = _AuthFlowMode.login;
      _loginStep = 1;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Account updated! Sign in with your phone.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);

    return PopScope(
      canPop: !_isLockedSession && _loginStep == 1 && _mode == _AuthFlowMode.login,
      child: Scaffold(
        backgroundColor: const Color(0xFFF4F6FA),
        body: SafeArea(
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB))),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Image.asset(
                      'assets/images/logo.png',
                      height: 28,
                      fit: BoxFit.contain,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: _mode == _AuthFlowMode.register ? 820 : 540,
                      ),
                      child: switch (_mode) {
                        _AuthFlowMode.login => _buildLoginFlow(state),
                        _AuthFlowMode.register => _buildRegisterFlow(state),
                        _AuthFlowMode.staffSetup => _buildStaffSetup(),
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLoginFlow(AppState state) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _HorizontalStepper(
          currentStep: _loginStep,
          steps: const [
            ('Phone Number', 'Enter phone'),
            ('Enter PIN', '4-digit PIN'),
          ],
        ),
        const SizedBox(height: 18),
        Card(
          elevation: 2,
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0xFFE5E7EB)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(26),
            child: _loginStep == 1
                ? _buildLoginStep1(state)
                : _buildLoginStep2Pin(state),
          ),
        ),
      ],
    );
  }

  Widget _buildLoginStep1(AppState state) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(
              'Login to Your Account',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            _StepBadge('Step 1 of 2 - Phone Number'),
          ],
        ),
        const SizedBox(height: 20),
        const Text(
          'Phone Number *',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _phoneCtrl,
          keyboardType: TextInputType.phone,
          maxLength: 10,
          style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600),
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(10),
          ],
          onSubmitted: (_) => _checkAccount(),
          decoration: InputDecoration(
            hintText: 'Enter 10-digit mobile number',
            prefixText: '+91  ',
            prefixStyle: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Color(0xFF374151),
            ),
            counterText: '',
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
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
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppTheme.brandPlum,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: _loading ? null : _checkAccount,
          child: _loading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text(
                  'Check Account',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
        ),
        const Divider(height: 24),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text("Don't have an account? ", style: TextStyle(fontSize: 12.5)),
            TextButton(
              onPressed: () => _switchMode(_AuthFlowMode.register),
              child: const Text('Register here',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('New staff member? ', style: TextStyle(fontSize: 12)),
            TextButton(
              onPressed: () => _switchMode(_AuthFlowMode.staffSetup),
              child: const Text('Setup with code',
                  style: TextStyle(color: Color(0xFF2563EB), fontWeight: FontWeight.w700)),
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
            width: 82,
            height: 82,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppTheme.brandPlum, width: 3),
              boxShadow: [
                BoxShadow(
                  color: AppTheme.brandPlum.withAlpha(46),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
              gradient: avatarImg == null
                  ? const LinearGradient(
                      colors: [AppTheme.brandPlum, Color(0xFF9A668A)],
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
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                    ),
                  )
                : null,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          displayName.isEmpty ? 'Enter Your PIN' : displayName,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 2),
        Text(
          outletLabel.isNotEmpty ? '$roleName • $outletLabel' : roleName,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: AppTheme.brandPlum,
          ),
        ),
        if (!_isLockedSession) ...[
          const SizedBox(height: 8),
          const Center(child: _StepBadge('Step 2 of 2 - Enter PIN')),
        ],
        const SizedBox(height: 14),
        const Text(
          'Enter Your PIN',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 2),
        const Text(
          'Enter your 4-digit security PIN',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: Color(0xFF4B5563)),
        ),
        const SizedBox(height: 12),
        _CodeBoxesRow(length: 4, value: _pinCode, obscure: true),
        if (_error != null) ...[
          const SizedBox(height: 12),
          _ErrorBanner(_error!),
        ],
        const SizedBox(height: 18),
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
              setState(() => _pinCode = _pinCode.substring(0, _pinCode.length - 1));
            }
          },
          onClear: () {
            if (_pinCode.isNotEmpty) {
              setState(() => _pinCode = '');
            }
          },
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            if (!_isLockedSession) ...[
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _loading
                      ? null
                      : () => setState(() {
                            _error = null;
                            _loginStep = 1;
                          }),
                  child: const Text('Back',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.brandPlum,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _loading ? null : _submitPinLogin,
                  child: _loading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('LOGIN',
                          style: TextStyle(
                              fontSize: 15.5, fontWeight: FontWeight.w800)),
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
                          _pinCode = '';
                          _error = null;
                          _loginStep = 1;
                        });
                      },
                icon: const Icon(Icons.switch_account_outlined,
                    size: 17, color: AppTheme.brandPlum),
                label: const Text(
                  'Change Phone Number / Switch Account',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.brandPlum,
                  ),
                ),
              ),
            ),
          ],
      ],
    );
  }

  Widget _buildRegisterFlow(AppState state) {
    final isWide = MediaQuery.sizeOf(context).width >= 720;
    final stepsWidget = _VerticalRegStepper(currentStep: _regStep);
    final importantCard = Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFBFDBFE)),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.info, size: 16, color: Color(0xFF2563EB)),
              SizedBox(width: 6),
              Text(
                'Important',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF1E3A8A),
                ),
              ),
            ],
          ),
          SizedBox(height: 8),
          Text('• Each phone number can only be registered once',
              style: TextStyle(fontSize: 12, color: Color(0xFF1E40AF))),
          SizedBox(height: 4),
          Text('• Create your own 4-digit PIN for POS sign-in',
              style: TextStyle(fontSize: 12, color: Color(0xFF1E40AF))),
        ],
      ),
    );

    final formCard = Card(
      elevation: 2,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xFFE5E7EB)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Create Your Account',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ),
                _StepBadge('Step $_regStep of 2'),
              ],
            ),
            const SizedBox(height: 16),
            if (_regStep == 1) ...[
              const Text('Business Name *',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              TextField(
                controller: _bizNameCtrl,
                decoration: InputDecoration(
                  hintText: 'e.g., Raj Restaurant',
                  prefixIcon: const Icon(Icons.storefront_outlined, size: 18),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              const Text('Your Name *',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              TextField(
                controller: _regNameCtrl,
                decoration: InputDecoration(
                  hintText: 'e.g., Rajesh Kumar',
                  prefixIcon: const Icon(Icons.person_outline, size: 18),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              const Text('Phone Number *',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              TextField(
                controller: _regPhoneCtrl,
                keyboardType: TextInputType.phone,
                maxLength: 10,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
                decoration: InputDecoration(
                  hintText: 'Enter 10-digit number',
                  prefixText: '+91  ',
                  counterText: '',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                '10 digits • Must start with 6, 7, 8, or 9',
                style: TextStyle(fontSize: 11, color: Color(0xFF6B7280)),
              ),
            ] else ...[
              Text(
                _confirmingPin ? 'Confirm Your 4-Digit PIN' : 'Create Your 4-Digit PIN',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              _CodeBoxesRow(
                length: 4,
                value: _confirmingPin ? _regPinConfirm : _regPin,
                obscure: true,
              ),
              const SizedBox(height: 12),
              _NumericKeypad(
                onDigit: (d) {
                  setState(() {
                    if (_confirmingPin) {
                      if (_regPinConfirm.length < 4) _regPinConfirm += d;
                    } else {
                      if (_regPin.length < 4) _regPin += d;
                    }
                  });
                },
                onBackspace: () {
                  setState(() {
                    if (_confirmingPin) {
                      if (_regPinConfirm.isNotEmpty) {
                        _regPinConfirm = _regPinConfirm.substring(0, _regPinConfirm.length - 1);
                      }
                    } else if (_regPin.isNotEmpty) {
                      _regPin = _regPin.substring(0, _regPin.length - 1);
                    }
                  });
                },
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              _ErrorBanner(_error!),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                if (_regStep > 1) ...[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => setState(() {
                        _error = null;
                        if (_regStep == 2 && _confirmingPin) {
                          _confirmingPin = false;
                          _regPinConfirm = '';
                        } else {
                          _regStep--;
                        }
                      }),
                      child: const Text('Back'),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.brandPlum,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: _loading ? null : _handleRegistrationNext,
                    child: Text(
                      _regStep == 1
                          ? 'CREATE SECURITY PIN'
                          : (_regStep == 2 && _confirmingPin ? 'CREATE ACCOUNT' : 'CONTINUE'),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Center(
              child: TextButton(
                onPressed: () => _switchMode(_AuthFlowMode.login),
                child: const Text('Already have an account? Go to Login'),
              ),
            ),
          ],
        ),
      ),
    );

    if (isWide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 185, child: stepsWidget),
          const SizedBox(width: 16),
          Expanded(child: formCard),
          const SizedBox(width: 16),
          SizedBox(width: 210, child: importantCard),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        formCard,
        const SizedBox(height: 12),
        importantCard,
      ],
    );
  }

  Widget _buildStaffSetup() {
    return Card(
      elevation: 2,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xFFE5E7EB)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Staff Setup with Code',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            const Text(
              'Enter your 10-digit staff phone, invite code from Admin, and choose your 4-digit PIN.',
              style: TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              maxLength: 10,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(10),
              ],
              decoration: const InputDecoration(
                labelText: '10-Digit Phone Number',
                prefixText: '+91 ',
                counterText: '',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _setupCodeCtrl,
              keyboardType: TextInputType.number,
              maxLength: 6,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              decoration: const InputDecoration(
                labelText: '6-Digit Setup Code',
                counterText: '',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _newPinCtrl,
              keyboardType: TextInputType.number,
              obscureText: true,
              maxLength: 4,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(4),
              ],
              decoration: const InputDecoration(
                labelText: 'New 4-Digit PIN',
                counterText: '',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              _ErrorBanner(_error!),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _switchMode(_AuthFlowMode.login),
                    child: const Text('Back to Login'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: AppTheme.brandPlum),
                    onPressed: _submitStaffSetup,
                    child: const Text('Save & Continue'),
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
                  radius: 16,
                  backgroundColor: (i + 1) < currentStep
                      ? AppTheme.onlineGreen
                      : ((i + 1) == currentStep
                          ? AppTheme.brandPlum
                          : const Color(0xFFE5E7EB)),
                  child: (i + 1) < currentStep
                      ? const Icon(Icons.check, size: 16, color: Colors.white)
                      : Text(
                          '${i + 1}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: (i + 1) == currentStep
                                ? Colors.white
                                : const Color(0xFF6B7280),
                          ),
                        ),
                ),
                const SizedBox(height: 4),
                Text(
                  steps[i].$1,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
                Text(
                  steps[i].$2,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 10, color: Color(0xFF6B7280)),
                ),
              ],
            ),
          ),
          if (i < steps.length - 1)
            Container(
              width: 24,
              height: 2,
              margin: const EdgeInsets.only(bottom: 24),
              color: (i + 1) < currentStep
                  ? AppTheme.onlineGreen
                  : const Color(0xFFD1D5DB),
            ),
        ],
      ],
    );
  }
}

class _VerticalRegStepper extends StatelessWidget {
  const _VerticalRegStepper({required this.currentStep});
  final int currentStep;

  @override
  Widget build(BuildContext context) {
    const items = [
      ('Business Info', 'Name & phone'),
      ('Create PIN', 'Security PIN'),
    ];
    return Card(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < items.length; i++) ...[
              Row(
                children: [
                  CircleAvatar(
                    radius: 13,
                    backgroundColor: (i + 1) < currentStep
                        ? AppTheme.onlineGreen
                        : ((i + 1) == currentStep
                            ? AppTheme.brandPlum
                            : const Color(0xFFE5E7EB)),
                    child: Text(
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
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(items[i].$1,
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w700)),
                        Text(items[i].$2,
                            style: const TextStyle(
                                fontSize: 10.5, color: Color(0xFF6B7280))),
                      ],
                    ),
                  ),
                ],
              ),
              if (i < items.length - 1) const SizedBox(height: 12),
            ],
          ],
        ),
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
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFF3E8FF),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: AppTheme.brandPlum,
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
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFEE2E2),
        borderRadius: BorderRadius.circular(8),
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
                  ? AppTheme.brandPlum
                  : (filled ? const Color(0xFF4B5563) : const Color(0xFFD1D5DB)),
              width: active ? 2.2 : 1.4,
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
    Widget keyBtn(String label, {VoidCallback? onTap, Color? bg, Widget? child}) {
      return Expanded(
        child: SizedBox(
          height: 54,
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
