import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/data/rbac_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_toast.dart';

/// Dedicated Admin page for creating, editing, and assigning granular role permissions.
class RolesManagementPage extends StatefulWidget {
  const RolesManagementPage({super.key});

  @override
  State<RolesManagementPage> createState() => _RolesManagementPageState();
}

class _RolesManagementPageState extends State<RolesManagementPage> {
  PosRole? _editingRole;
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  Set<AppPermission> _selectedPerms = {};

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  void _openEditor(PosRole? role) {
    setState(() {
      if (role == null) {
        _editingRole = PosRole(
          id: 'role_${DateTime.now().millisecondsSinceEpoch}',
          name: '',
          description: '',
          permissions: {AppPermission.createOrder, AppPermission.viewBills},
        );
        _nameCtrl.text = '';
        _descCtrl.text = '';
        _selectedPerms = {AppPermission.createOrder, AppPermission.viewBills};
      } else {
        _editingRole = role;
        _nameCtrl.text = role.name;
        _descCtrl.text = role.description;
        _selectedPerms = role.permissions.toSet();
      }
    });
  }

  void _saveRole(AppState state) {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      showAppToast(context, 'Enter a role name');
      return;
    }
    final role = _editingRole!.copyWith(
      name: name,
      description: _descCtrl.text.trim(),
      permissions: _selectedPerms,
    );
    state.upsertRole(role);
    setState(() => _editingRole = null);
    showAppToast(context, 'Role "${role.name}" saved');
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    if (_editingRole != null) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () => setState(() => _editingRole = null),
                icon: const Icon(Icons.arrow_back),
              ),
              Expanded(
                child: Text(
                  _nameCtrl.text.isEmpty ? 'Create Role' : 'Edit Role • ${_nameCtrl.text}',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
              TextButton(
                onPressed: () => setState(() {
                  _selectedPerms = AppPermission.values.toSet();
                }),
                child: const Text('Select All'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(
              labelText: 'Role Name *',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _descCtrl,
            decoration: const InputDecoration(
              labelText: 'Description',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Permissions Matrix',
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: AppPermission.values.map((perm) {
                final checked = _selectedPerms.contains(perm);
                return CheckboxListTile(
                  value: checked,
                  activeColor: AppTheme.brandPlum,
                  title: Text(perm.label,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                  subtitle: Text(perm.description,
                      style: const TextStyle(fontSize: 11.5)),
                  onChanged: (v) {
                    setState(() {
                      if (v == true) {
                        _selectedPerms.add(perm);
                      } else {
                        _selectedPerms.remove(perm);
                      }
                    });
                  },
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.brandPlum,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: () => _saveRole(state),
            icon: const Icon(Icons.save_outlined),
            label: const Text('Save Role & Permissions'),
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Roles & Access Control',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: AppTheme.brandPlum),
              onPressed: () => _openEditor(null),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('New Role'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final role in state.roles)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          role.name,
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w800),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEDE9FE),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${role.permissions.length}/${AppPermission.values.length} perms',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF5B21B6),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Edit Role',
                        onPressed: () => _openEditor(role),
                        icon: const Icon(Icons.edit_outlined, size: 19),
                      ),
                      if (!role.isSystem)
                        IconButton(
                          tooltip: 'Delete Role',
                          onPressed: () {
                            state.deleteRole(role.id);
                            showAppToast(context, 'Deleted role "${role.name}"');
                          },
                          icon: const Icon(Icons.delete_outline,
                              size: 19, color: Colors.red),
                        ),
                    ],
                  ),
                  if (role.description.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(role.description,
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFF6B7280))),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: role.permissions
                        .map((p) => Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF3F4F6),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                p.label,
                                style: const TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.w600),
                              ),
                            ))
                        .toList(),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Dedicated Admin page for Staff Accounts, 10-digit Phone, Role assignment & PINs.
class StaffManagementPage extends StatefulWidget {
  const StaffManagementPage({super.key});

  @override
  State<StaffManagementPage> createState() => _StaffManagementPageState();
}

class _StaffManagementPageState extends State<StaffManagementPage> {
  PosStaffUser? _editingUser;
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  final _setupCtrl = TextEditingController();
  String _roleId = 'role_cashier';

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _pinCtrl.dispose();
    _setupCtrl.dispose();
    super.dispose();
  }

  void _openUserEditor(AppState state, PosStaffUser? user) {
    setState(() {
      if (user == null) {
        _editingUser = PosStaffUser(
          id: 'user_${DateTime.now().millisecondsSinceEpoch}',
          name: '',
          phone: '',
          roleId: 'role_user',
          pin: '',
        );
        _nameCtrl.text = '';
        _phoneCtrl.text = '';
        _pinCtrl.text = '';
        _setupCtrl.text = '';
        _roleId = state.roles.any((r) => r.id == 'role_user')
            ? 'role_user'
            : state.roles.first.id;
      } else {
        _editingUser = user;
        _nameCtrl.text = user.name;
        _phoneCtrl.text = user.phone;
        _pinCtrl.text = user.pin;
        _setupCtrl.text = user.setupCode;
        _roleId = user.roleId;
      }
    });
  }

  void _saveUser(AppState state) {
    final name = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
    final pin = _pinCtrl.text.trim();
    if (name.isEmpty) {
      showAppToast(context, 'Enter staff name');
      return;
    }
    if (phone.length != 10) {
      showAppToast(context, 'Enter exact 10-digit phone number');
      return;
    }
    if (pin.length != 4) {
      showAppToast(context, 'Enter 4-digit PIN');
      return;
    }
    final user = _editingUser!.copyWith(
      name: name,
      phone: phone,
      roleId: _roleId,
      pin: pin,
      setupCode: _setupCtrl.text.trim().length == 6
          ? _setupCtrl.text.trim()
          : '112233',
    );
    state.upsertStaffUser(user);
    setState(() => _editingUser = null);
    showAppToast(context, 'Staff "${user.name}" saved');
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    if (_editingUser != null) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () => setState(() => _editingUser = null),
                icon: const Icon(Icons.arrow_back),
              ),
              Text(
                _nameCtrl.text.isEmpty ? 'Add Staff Member' : 'Edit Staff • ${_nameCtrl.text}',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(
              labelText: 'Full Name *',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _phoneCtrl,
            keyboardType: TextInputType.phone,
            maxLength: 10,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(10),
            ],
            decoration: const InputDecoration(
              labelText: '10-Digit Mobile Number *',
              prefixText: '+91 ',
              counterText: '',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: state.roles.any((r) => r.id == _roleId)
                ? _roleId
                : state.roles.first.id,
            decoration: const InputDecoration(
              labelText: 'Assigned Role *',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: state.roles
                .map((r) => DropdownMenuItem(value: r.id, child: Text(r.name)))
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _roleId = v);
            },
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _pinCtrl,
            keyboardType: TextInputType.number,
            maxLength: 4,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            decoration: const InputDecoration(
              labelText: '4-Digit PIN *',
              counterText: '',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.brandPlum,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: () => _saveUser(state),
            icon: const Icon(Icons.save_outlined),
            label: const Text('Save Staff Member'),
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Staff & Login Accounts',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: AppTheme.brandPlum),
              onPressed: () => _openUserEditor(state, null),
              icon: const Icon(Icons.person_add_alt_1, size: 18),
              label: const Text('Add Staff'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final u in state.staffUsers)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: u.isActive
                    ? const Color(0xFFEDE9FE)
                    : const Color(0xFFF3F4F6),
                child: Text(
                  u.name.isEmpty ? '?' : u.name[0].toUpperCase(),
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, color: AppTheme.brandPlum),
                ),
              ),
              title: Text(u.name,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(
                '+91 ${u.phone} • ${state.roles.firstWhere((r) => r.id == u.roleId, orElse: () => state.roles.first).name} • PIN: ${u.pin}',
                style: const TextStyle(fontSize: 12),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Switch.adaptive(
                    value: u.isActive,
                    onChanged: (v) =>
                        state.upsertStaffUser(u.copyWith(isActive: v)),
                  ),
                  IconButton(
                    onPressed: () => _openUserEditor(state, u),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                  ),
                  if (u.id != 'user_admin')
                    IconButton(
                      onPressed: () {
                        state.deleteStaffUser(u.id);
                        showAppToast(context, 'Removed ${u.name}');
                      },
                      icon: const Icon(Icons.delete_outline,
                          size: 18, color: Colors.red),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

