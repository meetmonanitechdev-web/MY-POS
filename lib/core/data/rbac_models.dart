import 'dart:convert';
import 'mock_data.dart';

/// Granular permissions matching LiveRestro Management Roles & Permissions.
enum AppPermission {
  // Order Management
  createOrder('Create Order', 'Take orders: start them, add items, send to kitchen, hold, move tables', 'Order Management'),
  updateOrder('Update Order', 'Change orders that are already open, without starting new ones', 'Order Management'),
  viewOwnOrders('View Own Orders', 'See only their own orders, QR orders and tables assigned to them', 'Order Management'),
  viewAllOrders('View All Orders', 'See the tables and orders of all staff', 'Order Management'),
  viewKitchen('Access Kitchen Display', 'See the kitchen display', 'Order Management'),
  updateKotStatus('Update KOT Status', 'Mark KOTs and items as preparing, ready or served', 'Order Management'),
  markItemAvailability('Mark Item Availability', 'Switch menu items on and off, nothing else on the menu', 'Order Management'),
  addTemporaryItem('Add Temporary Item', 'Add an item that is not on the menu to an order, with their own name and price', 'Order Management'),
  markComplimentary('Mark Complimentary', 'Settle an order as complimentary (free)', 'Order Management'),

  // Payments
  settleBill('Accept Payment', 'Print bills and take payment; sees all orders', 'Payments'),

  // Bill Management
  voidItem('Void Item', 'Remove or reduce items already sent to the kitchen', 'Bill Management'),
  voidBill('Void Bill', 'Void/cancel whole bill', 'Bill Management'),
  refundBill('Refund Bill', 'Refund closed/paid bill', 'Bill Management'),
  viewBills('View Bills', 'View bill details and history', 'Bill Management'),
  reprintBill('Reprint Bill', 'Reprint settled bills (Settled Bills page), without taking payments', 'Bill Management'),

  // Discounts
  applyDiscount('Apply Discount', 'Give discounts', 'Discounts'),

  // Reports
  viewReports('View Reports', 'View sales/reports', 'Reports'),
  exportReports('Export Reports', 'Export billing history (PII/financial)', 'Reports'),

  // Menu Management
  manageMenu('Edit Menu', 'Menu items, prices, add-ons and combos', 'Menu Management'),

  // Inventory & Expenses
  viewInventory('View Inventory', 'See stock, recipes, food cost and their reports', 'Inventory'),
  manageInventory('Manage Inventory', 'Receive, adjust and transfer stock, purchase orders, recipes', 'Inventory'),
  viewExpenses('View Expenses', 'See expenses and expense reports', 'Expenses'),
  addExpenses('Add Expenses', 'Add, edit and delete expenses and their categories', 'Expenses'),
  approveExpenses('Approve Expenses', 'Approve, reject and pay expenses', 'Expenses'),

  // Staff, Settings, Audit, Admin
  manageStaffRoles('Manage Staff', 'Create/edit staff & roles', 'Staff Management'),
  manageAdminSettings('Manage Settings', 'Tables, zones, printers, banquets, taxes, app settings', 'Settings'),
  viewAuditLog('View Audit Log', 'View the audit log, order and error logs', 'Audit'),
  approveOverrides('Approve Overrides', 'Approve with their PIN what other staff may not do themselves', 'Admin'),

  // Compatibility aliases
  viewDashboard('Dashboard', 'View revenue, floor status & analytics', 'Order Management'),
  editBill('Edit Bills', 'Modify running table items & quantities', 'Bill Management'),
  manageCombos('Combo Meals', 'Create & manage combo meals', 'Menu Management'),
  manageBanquet('Banquet Management', 'Create & manage banquet bookings', 'Settings');

  const AppPermission(this.label, this.description, this.category);
  final String label;
  final String description;
  final String category;

  /// Permission codes of the server behind this switch. An empty list needs no permission there.
  List<String> get serverCodes => switch (this) {
        createOrder => const ['order.create'],
        updateOrder => const ['order.update'],
        viewOwnOrders => const ['order.view_own'],
        viewAllOrders => const ['order.view_all'],
        viewKitchen => const ['order.view_kds'],
        updateKotStatus => const ['order.update_kot_status'],
        markItemAvailability => const ['order.mark_item_availability'],
        addTemporaryItem => const ['order.temp_item'],
        markComplimentary => const ['order.complimentary'],
        settleBill => const ['payment.take', 'bill.settle'],
        voidItem => const ['bill.void_item'],
        voidBill => const ['bill.void'],
        refundBill => const ['bill.refund'],
        viewBills => const ['bill.view'],
        reprintBill => const ['bill.reprint'],
        applyDiscount => const ['discount.apply'],
        viewReports => const ['report.view'],
        exportReports => const ['report.export'],
        manageMenu => const ['menu.edit'],
        viewInventory => const ['inventory.view'],
        manageInventory => const ['inventory.manage'],
        viewExpenses => const ['expense.view'],
        addExpenses => const ['expense.create'],
        approveExpenses => const ['expense.approve'],
        manageStaffRoles => const ['staff.manage'],
        manageAdminSettings => const ['settings.manage', 'table.edit'],
        viewAuditLog => const ['audit.view'],
        approveOverrides => const ['override.approve'],
        // Not on the server: each follows the permission it needs there
        viewDashboard => const ['report.view'],
        editBill => const ['order.update', 'order.create'],
        manageCombos => const ['menu.edit'],
        manageBanquet => const ['settings.manage'],
      };

  static Set<AppPermission> fromServerCodes(Iterable<String> codes) {
    final held = codes.toSet();
    return values.where((p) => p.serverCodes.any(held.contains)).toSet();
  }

  bool get _isAlias => index >= viewDashboard.index;
}

class PosRole {
  const PosRole({
    required this.id,
    required this.name,
    required this.description,
    required this.permissions,
    this.isSystem = false,
    this.serverCodes,
  });

  /// A role of the server, from GET /roles and GET /roles/:id.
  factory PosRole.fromServer(Map<String, dynamic> json, List<String> codes) {
    final isOwner = json['is_owner'] == true || json['is_owner'] == 1;
    return PosRole(
      id: 'srv_role_${json['id']}',
      name: (json['name'] ?? 'Role').toString(),
      description: (json['description'] ?? '').toString(),
      isSystem: isOwner,
      permissions: isOwner
          ? AppPermission.values.toSet()
          : AppPermission.fromServerCodes(codes),
      serverCodes: codes,
    );
  }

  /// Codes the role has on the server; null for a role that is only in this app.
  final List<String>? serverCodes;

  /// Codes to save: switches that were not touched, and codes this app has no switch for, stay as they are.
  List<String> codesToSave() {
    final before = serverCodes ?? const <String>[];
    final wasOn = AppPermission.fromServerCodes(before);
    final known = {for (final p in AppPermission.values) ...p.serverCodes};
    return {
      ...before.where((c) => !known.contains(c)),
      for (final p in permissions)
        if (p._isAlias) ...[
          if (!wasOn.contains(p)) p.serverCodes.first,
        ] else
          ...(wasOn.contains(p)
              ? p.serverCodes.where(before.contains)
              : p.serverCodes),
    }.toList();
  }

  final String id;
  final String name;
  final String description;
  final Set<AppPermission> permissions;
  final bool isSystem;

  bool has(AppPermission p) => permissions.contains(p);

  PosRole copyWith({
    String? name,
    String? description,
    Set<AppPermission>? permissions,
  }) {
    return PosRole(
      id: id,
      name: name ?? this.name,
      description: description ?? this.description,
      permissions: permissions ?? this.permissions,
      isSystem: isSystem,
      serverCodes: serverCodes,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'isSystem': isSystem,
        'permissions': permissions.map((e) => e.name).toList(),
        if (serverCodes != null) 'serverCodes': serverCodes,
      };

  factory PosRole.fromJson(Map<String, dynamic> json) {
    final rawPerms = (json['permissions'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toSet();
    final parsedPerms = AppPermission.values
        .where((p) => rawPerms.contains(p.name))
        .toSet();
    return PosRole(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Custom Role').toString(),
      description: (json['description'] ?? '').toString(),
      isSystem: json['isSystem'] == true,
      permissions: parsedPerms,
      serverCodes: (json['serverCodes'] as List?)?.map((e) => '$e').toList(),
    );
  }

  static List<PosRole> defaultRoles() => [
        PosRole(
          id: 'role_admin',
          name: 'Admin',
          description: 'Full Admin & POS access. Cannot be deleted.',
          isSystem: true,
          permissions: AppPermission.values.toSet(),
        ),
        const PosRole(
          id: 'role_user',
          name: 'User',
          description: 'POS User access: Dashboard, Billing, Orders, Kitchen & Reports.',
          isSystem: true,
          permissions: {
            AppPermission.viewDashboard,
            AppPermission.createOrder,
            AppPermission.updateOrder,
            AppPermission.viewAllOrders,
            AppPermission.editBill,
            AppPermission.applyDiscount,
            AppPermission.viewBills,
            AppPermission.reprintBill,
            AppPermission.settleBill,
            AppPermission.viewKitchen,
            AppPermission.updateKotStatus,
            AppPermission.manageBanquet,
            AppPermission.viewReports,
          },
        ),
      ];
}

class PosStaffUser {
  const PosStaffUser({
    required this.id,
    required this.name,
    required this.phone,
    required this.roleId,
    required this.pin,
    this.setupCode = '112233',
    this.businessName = '',
    this.outletId = 79,
    this.email = '',
    this.photoBase64 = '',
    this.assignedSection = '',
    this.joiningDate = '',
    this.salary = 0,
    this.geofenceLogin = false,
    this.shiftRestrictions = false,
    this.allowAllTables = true,
    this.isActive = true,
    this.isRemoved = false,
    this.isInvited = false,
  });

  final String id;
  final String name;
  final String phone;
  final String roleId;
  final String pin;
  final String setupCode;
  final String businessName;
  final int outletId;
  final String email;
  final String photoBase64;
  final String assignedSection;
  final String joiningDate;
  final double salary;
  final bool geofenceLogin;
  final bool shiftRestrictions;
  final bool allowAllTables;
  final bool isActive;
  final bool isRemoved;

  /// Made by the owner, but has not logged in with the setup code yet.
  final bool isInvited;

  PosStaffUser copyWith({
    String? name,
    String? phone,
    String? roleId,
    String? pin,
    String? setupCode,
    String? businessName,
    int? outletId,
    String? email,
    String? photoBase64,
    String? assignedSection,
    String? joiningDate,
    double? salary,
    bool? geofenceLogin,
    bool? shiftRestrictions,
    bool? allowAllTables,
    bool? isActive,
    bool? isRemoved,
  }) {
    return PosStaffUser(
      id: id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      roleId: roleId ?? this.roleId,
      pin: pin ?? this.pin,
      setupCode: setupCode ?? this.setupCode,
      businessName: businessName ?? this.businessName,
      outletId: outletId ?? this.outletId,
      email: email ?? this.email,
      photoBase64: photoBase64 ?? this.photoBase64,
      assignedSection: assignedSection ?? this.assignedSection,
      joiningDate: joiningDate ?? this.joiningDate,
      salary: salary ?? this.salary,
      geofenceLogin: geofenceLogin ?? this.geofenceLogin,
      shiftRestrictions: shiftRestrictions ?? this.shiftRestrictions,
      allowAllTables: allowAllTables ?? this.allowAllTables,
      isActive: isActive ?? this.isActive,
      isRemoved: isRemoved ?? this.isRemoved,
      isInvited: isInvited,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'phone': phone,
        'roleId': roleId,
        'pin': pin,
        'setupCode': setupCode,
        'businessName': businessName,
        'outletId': outletId,
        'email': email,
        'photoBase64': photoBase64,
        'assignedSection': assignedSection,
        'joiningDate': joiningDate,
        'salary': salary,
        'geofenceLogin': geofenceLogin,
        'shiftRestrictions': shiftRestrictions,
        'allowAllTables': allowAllTables,
        'isActive': isActive,
        'isRemoved': isRemoved,
        'isInvited': isInvited,
      };

  factory PosStaffUser.fromJson(Map<String, dynamic> json) => PosStaffUser(
        id: (json['id'] ?? '').toString(),
        name: (json['name'] ?? '').toString(),
        phone: (json['phone'] ?? '').toString(),
        roleId: (json['roleId'] ?? 'role_user').toString(),
        pin: (json['pin'] ?? '').toString(),
        setupCode: (json['setupCode'] ?? '').toString(),
        businessName: (json['businessName'] ?? '').toString(),
        outletId: intOrNull(json['outletId']) ?? 79,
        email: (json['email'] ?? '').toString(),
        photoBase64: (json['photoBase64'] ?? '').toString(),
        assignedSection: (json['assignedSection'] ?? '').toString(),
        joiningDate: (json['joiningDate'] ?? '').toString(),
        salary: doubleOrNull(json['salary']) ?? 0,
        geofenceLogin: json['geofenceLogin'] == true,
        shiftRestrictions: json['shiftRestrictions'] == true,
        allowAllTables: json['allowAllTables'] != false,
        isActive: json['isActive'] != false,
        isRemoved: json['isRemoved'] == true,
        isInvited: json['isInvited'] == true,
      );

  static String encodeList(List<PosStaffUser> users) =>
      jsonEncode(users.map((u) => u.toJson()).toList());

  static List<PosStaffUser> defaultUsers() => const [
        PosStaffUser(
          id: 'user_admin',
          name: 'Meet Monani',
          phone: '8128010202',
          roleId: 'role_admin',
          pin: '1234',
          businessName: 'LiveRestro',
        ),
        PosStaffUser(
          id: 'user_staff',
          name: 'POS User',
          phone: '9876543210',
          roleId: 'role_user',
          pin: '2222',
          businessName: 'LiveRestro',
        ),
      ];
}
