import 'dart:convert';
import 'package:flutter/material.dart';
import '../../core/printing/qr_image_picker.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_toast.dart';

/// User Profile screen accessible from the POS User Dashboard.
class UserProfilePage extends StatefulWidget {
  const UserProfilePage({super.key});

  @override
  State<UserProfilePage> createState() => _UserProfilePageState();
}

class _UserProfilePageState extends State<UserProfilePage> {
  bool _editing = false;
  bool _pickingPhoto = false;
  late TextEditingController _nameCtrl;
  late TextEditingController _emailCtrl;
  bool _init = false;

  Future<void> _pickProfilePhoto(AppState state) async {
    if (_pickingPhoto) return;
    setState(() => _pickingPhoto = true);
    try {
      final b64 = await pickQrImageBase64();
      if (!mounted) return;
      if (b64 == null || b64.trim().isEmpty) {
        showAppToast(context, 'No photo selected');
        return;
      }
      state.updateUserProfile(
        name: state.currentUserName,
        email: state.activeUserEmail,
        photoBase64: b64.trim(),
      );
      showAppToast(context, 'Profile photo updated');
    } catch (_) {
      if (mounted) showAppToast(context, 'Could not load photo', isError: true);
    } finally {
      if (mounted) setState(() => _pickingPhoto = false);
    }
  }

  Widget _buildAvatar(AppState state, String initials) {
    final rawB64 = state.currentUserPhotoBase64.isNotEmpty
        ? state.currentUserPhotoBase64
        : state.userPhotoForPhone(state.currentUserPhone);
    ImageProvider? img;
    if (rawB64.trim().isNotEmpty) {
      try {
        img = MemoryImage(base64Decode(rawB64.trim()));
      } catch (_) {}
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        GestureDetector(
          onTap: () => _pickProfilePhoto(state),
          child: Container(
            width: 76,
            height: 76,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppTheme.brandPlum.withAlpha(80), width: 2.5),
              gradient: img == null
                  ? const LinearGradient(
                      colors: [AppTheme.brandPlum, Color(0xFF9A668A)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : null,
              image: img != null
                  ? DecorationImage(image: img, fit: BoxFit.cover)
                  : null,
            ),
            child: img == null
                ? Text(
                    initials.isEmpty ? 'U' : initials,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 25,
                      fontWeight: FontWeight.w800,
                    ),
                  )
                : null,
          ),
        ),
        Positioned(
          right: -2,
          bottom: -2,
          child: Material(
            color: AppTheme.brandPlum,
            shape: const CircleBorder(),
            elevation: 2,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => _pickProfilePhoto(state),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: _pickingPhoto
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(
                        Icons.camera_alt_rounded,
                        size: 15,
                        color: Colors.white,
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_init) {
      final state = AppStateScope.of(context);
      _nameCtrl = TextEditingController(text: state.currentUserName);
      _emailCtrl = TextEditingController(text: state.activeUserEmail);
      _init = true;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final initials = state.currentUserName
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => s[0].toUpperCase())
        .join();

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.person_outline, size: 20),
            SizedBox(width: 8),
            Text('Profile', style: TextStyle(fontWeight: FontWeight.w800)),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: Color(0xFFE5E7EB)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      _buildAvatar(state, initials),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              state.currentUserName,
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              state.activeUserEmail,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: Color(0xFF4B5563),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFDBEAFE),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    state.currentUserRole,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF1D4ED8),
                                    ),
                                  ),
                                ),
                                InkWell(
                                  onTap: () => _pickProfilePhoto(state),
                                  borderRadius: BorderRadius.circular(8),
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    child: Text(
                                      'Change Photo',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: AppTheme.brandPlum,
                                      ),
                                    ),
                                  ),
                                ),
                                if (state.currentUserPhotoBase64.isNotEmpty ||
                                    state.userPhotoForPhone(
                                            state.currentUserPhone)
                                        .isNotEmpty)
                                  InkWell(
                                    onTap: () {
                                      state.updateUserProfile(
                                        name: state.currentUserName,
                                        email: state.activeUserEmail,
                                        photoBase64: '',
                                      );
                                      showAppToast(
                                          context, 'Profile photo removed');
                                    },
                                    borderRadius: BorderRadius.circular(8),
                                    child: const Padding(
                                      padding: EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      child: Text(
                                        'Remove',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFFDC2626),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isWide = constraints.maxWidth >= 540;
                      final fullNameField = _ProfileField(
                        label: 'Full Name',
                        value: state.currentUserName,
                        editing: _editing,
                        controller: _nameCtrl,
                      );
                      final emailField = _ProfileField(
                        label: 'Email Address',
                        value: state.activeUserEmail,
                        editing: _editing,
                        controller: _emailCtrl,
                      );
                      final roleField = _ProfileField(
                        label: 'Role',
                        value: state.currentUserRole,
                      );
                      final restField = _ProfileField(
                        label: 'Restaurant',
                        value:
                            '${state.activeRestaurantName} (#${state.selectedOutletId})',
                      );
                      if (isWide) {
                        return Column(
                          children: [
                            Row(
                              children: [
                                Expanded(child: fullNameField),
                                const SizedBox(width: 12),
                                Expanded(child: emailField),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(child: roleField),
                                const SizedBox(width: 12),
                                Expanded(child: restField),
                              ],
                            ),
                          ],
                        );
                      }
                      return Column(
                        children: [
                          fullNameField,
                          const SizedBox(height: 10),
                          emailField,
                          const SizedBox(height: 10),
                          roleField,
                          const SizedBox(height: 10),
                          restField,
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF2563EB),
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: () {
                            if (_editing) {
                              final name = _nameCtrl.text.trim();
                              if (name.isEmpty) {
                                showAppToast(context, 'Name cannot be empty');
                                return;
                              }
                              state.updateUserProfile(
                                name: name,
                                email: _emailCtrl.text.trim(),
                              );
                              setState(() => _editing = false);
                              showAppToast(context, 'Profile updated');
                            } else {
                              setState(() => _editing = true);
                            }
                          },
                          icon: Icon(
                            _editing ? Icons.check : Icons.edit_outlined,
                            size: 18,
                          ),
                          label: Text(_editing ? 'Save Profile' : 'Edit Profile'),
                        ),
                      ),
                      if (_editing) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: () {
                              _nameCtrl.text = state.currentUserName;
                              _emailCtrl.text = state.activeUserEmail;
                              setState(() => _editing = false);
                            },
                            child: const Text('Cancel'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFBFDBFE)),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Profile Information:',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1E3A8A),
                  ),
                ),
                SizedBox(height: 6),
                Text('• Update your name and email address anytime',
                    style: TextStyle(fontSize: 12, color: Color(0xFF1D4ED8))),
                SizedBox(height: 3),
                Text('• Your role and restaurant are fixed and managed by the admin',
                    style: TextStyle(fontSize: 12, color: Color(0xFF1D4ED8))),
                SizedBox(height: 3),
                Text('• Changes are saved to your account immediately',
                    style: TextStyle(fontSize: 12, color: Color(0xFF1D4ED8))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileField extends StatelessWidget {
  const _ProfileField({
    required this.label,
    required this.value,
    this.editing = false,
    this.controller,
  });

  final String label;
  final String value;
  final bool editing;
  final TextEditingController? controller;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: Color(0xFF374151),
          ),
        ),
        const SizedBox(height: 5),
        if (editing && controller != null)
          TextField(
            controller: controller,
            decoration: InputDecoration(
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              isDense: true,
            ),
          )
        else
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              color: const Color(0xFFF3F4F6),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF111827),
              ),
            ),
          ),
      ],
    );
  }
}
