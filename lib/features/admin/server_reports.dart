part of 'specialized_reports_pages.dart';

/// Which period a report is for.
enum ReportPeriod { days, year, none }

/// One request of a report, with what to show of its answer.
///
/// A field starts with a sign when it is not written as it comes: ₹ money, % percent, @ date and time,
/// ~ a word of the server (dine-in), ? yes or no. A dot goes one level deeper.
class ReportPart {
  const ReportPart(
    this.path, {
    this.totalsIn = 'metrics',
    this.totals = const {},
    this.lists = const [],
    this.notes,
  });

  /// After /api/v1/
  final String path;

  /// Where the totals are in the answer; empty when they are at the top.
  final String totalsIn;

  /// Label and field
  final Map<String, String> totals;

  /// Title, the field with the rows, and the columns (label and field)
  final List<(String, String, Map<String, String>)> lists;

  /// Sentences made from the whole answer
  final List<String> Function(Map<String, dynamic> answer)? notes;
}

/// A report the server works out. The columns are those of its CSV.
class ServerReport {
  const ServerReport(
    this.title,
    this.subtitle,
    this.parts, {
    this.period = ReportPeriod.days,
    this.filters = const {},
    this.query = const {},
    this.hasSearch = false,
    this.files = const ['csv'],
  });

  final String title;
  final String subtitle;
  final List<ReportPart> parts;
  final ReportPeriod period;

  /// Parameter, its label and its choices. The first one is used at the start.
  final Map<String, (String, Map<String, String>)> filters;

  /// Parameters that are always sent
  final Map<String, String> query;
  final bool hasSearch;

  /// csv (the server makes it from the same figures), or the formats of GSTR-1
  final List<String> files;
}

const _types = {
  '': 'All types',
  'dine-in': 'Dine-in',
  'takeaway': 'Takeaway',
  'delivery': 'Delivery',
};
const _methods = {
  '': 'All methods',
  'cash': 'Cash',
  'card': 'Card',
  'upi': 'UPI',
  'other': 'Other',
};

List<String> _kotNotes(Map<String, dynamic> answer) {
  final data = answer['data'] as Map;
  final counts = (data['metrics'] as Map?)?['by_status'];
  return [
    if (counts is Map && counts.isNotEmpty)
      counts.entries.map((e) => '${_word('${e.key}')}: ${e.value}').join(' • '),
  ];
}

List<String> _registerNotes(Map<String, dynamic> answer) {
  final data = answer['data'] as Map;
  final all = intOrNull((data['pagination'] as Map?)?['totalRecords']) ?? 0;
  final here = (data['breakdown'] as List?)?.length ?? 0;
  return [
    if (all > here)
      'These are the first $here of $all bills. Choose a shorter period, or download the CSV for all of them.',
  ];
}

List<String> _gstNotes(Map<String, dynamic> answer) {
  final check = answer['validation'];
  return check is! Map
      ? const []
      : [
          for (final e in check['errors'] as List? ?? const [])
            'To be corrected: $e',
          for (final w in check['warnings'] as List? ?? const []) '$w',
        ];
}

List<String> _costNotes(Map<String, dynamic> answer) {
  final data = answer['data'] as Map;
  final missing = doubleOrNull(data['items_without_recipe']) ?? 0;
  final broken = data['broken_recipes'];
  return [
    if (data['analysis'] != null) '${data['analysis']}',
    if (missing > 0)
      '${plainNumber(missing)} dishes sold have no recipe with a cost, so they are not counted.',
    if (broken is List && broken.isNotEmpty)
      'Recipes to check: ${broken.join(', ')}',
  ];
}

List<String> _movementNotes(Map<String, dynamic> answer) {
  final data = answer['data'] as Map;
  final all = intOrNull(data['total']) ?? 0;
  final here = (data['movements'] as List?)?.length ?? 0;
  return [if (all > here) 'These are the last $here of $all movements.'];
}

const _invoiceColumns = {
  'Invoice': 'invoice_number',
  'Date': 'invoice_date',
  'Customer': 'customer_name',
  'GSTIN': 'customer_gstin',
  'Place of Supply': 'place_of_supply',
  'Rate': '%rate',
  'Taxable Value': '₹total_value',
  'CGST': '₹cgst',
  'SGST': '₹sgst',
  'Total': '₹total_with_tax',
};

/// The reports that were only on the website, in the groups of its report page.
const serverReports = <(String, IconData, List<ServerReport>)>[
  ('Sales', Icons.trending_up_rounded, [
    ServerReport(
      'Date Range Report',
      'Sales of any period, by day, payment, order type and item',
      [
        ReportPart('reports/date-range', totals: {
          'Revenue': '₹total_revenue',
          'Orders': 'order_count',
          'Items Sold': 'items_sold',
          'Average Order': '₹avg_order_value',
          'Discount': '₹total_discount',
          'GST': '₹total_tax',
          'Service Charge': '₹total_service_charge',
          'Due': '₹total_due',
          'Complimentary': '₹complimentary_waived_amount',
          'Cancelled': '₹total_cancelled_amount',
        }, lists: [
          ('By Day', 'dailyTrend', {
            'Date': 'date',
            'Orders': 'order_count',
            'Items': 'items_count',
            'Revenue': '₹revenue',
          }),
          ('Payment Methods', 'paymentBreakdown', {
            'Method': '~payment_method',
            'Bills': 'count',
            'Amount': '₹amount',
          }),
          ('Order Types', 'orderTypeBreakdown', {
            'Type': '~order_type',
            'Orders': 'count',
            'Items': 'items_count',
            'Revenue': '₹revenue',
          }),
          ('Items Sold', 'topItems', {
            'Item': 'name',
            'Category': 'category',
            'Quantity': 'qty_sold',
            'Revenue': '₹revenue',
          }),
        ]),
      ],
      filters: {
        'orderType': ('Type', _types),
        'paymentMethod': ('Payment', _methods),
      },
    ),
    ServerReport('Category-wise Sales', 'Revenue by food category', [
      ReportPart('reports/category-wise-sales', totals: {
        'Amount before Discount and GST': '₹total_revenue',
        'Quantity Sold': 'total_quantity_sold',
        'Categories': 'total_categories',
      }, lists: [
        ('Categories', 'categories', {
          'Category': 'category_name',
          'Items': 'item_count',
          'Quantity': 'quantity_sold',
          'Average Price': '₹avg_price',
          'Amount': '₹revenue',
          'Share': '%contribution_percent',
        }),
      ]),
    ]),
    ServerReport('Revenue Per Head',
        'Dine-in revenue per person, by day and by group size', [
      ReportPart('reports/people-average', totalsIn: 'summary', totals: {
        'Revenue per Head': '₹averagePerPerson',
        'People': 'people',
        'Revenue': '₹revenue',
        'Orders without People': 'notCounted',
      }, lists: [
        ('By Day', 'days', {
          'Date': 'day',
          'Orders': 'orders',
          'People': 'people',
          'Revenue': '₹revenue',
          'Per Head': '₹averagePerPerson',
          'Without People': 'notCounted',
        }),
        ('By Group Size', 'groupSizes', {
          'People': 'size',
          'Orders': 'orders',
          'Revenue': '₹revenue',
          'Per Head': '₹averagePerPerson',
        }),
      ]),
    ]),
    ServerReport('Daily Sales Summary', 'Every day with its payments', [
      ReportPart('reports/daily-sales-summary', totals: {
        'Revenue': '₹total_revenue',
        'Bills': 'total_bills',
        'GST': '₹total_tax',
        'Average Bill': '₹avg_bill_value',
      }, lists: [
        ('Days', 'breakdown', {
          'Date': 'date',
          'Bills': 'order_count',
          'Subtotal': '₹subtotal',
          'Discount': '₹discount',
          'Service Charge': '₹service_charge',
          'GST': '₹total_tax',
          'Revenue': '₹total_revenue',
          'Cash': '₹cash_amount',
          'Card': '₹card_amount',
          'UPI': '₹upi_amount',
          'Other': '₹other_amount',
        }),
      ]),
    ]),
    ServerReport(
      'Monthly Sales Summary',
      'Every month of a year',
      [
        ReportPart('reports/monthly-sales-summary', totals: {
          'Revenue': '₹total_revenue',
          'Bills': 'total_bills',
          'Average Bill': '₹avg_bill_value',
        }, lists: [
          ('Months', 'breakdown', {
            'Month': 'month_label',
            'Bills': 'bill_count',
            'Subtotal': '₹subtotal',
            'Discount': '₹discount',
            'Service Charge': '₹service_charge',
            'GST': '₹total_tax',
            'Revenue': '₹revenue',
            'Average Bill': '₹avg_bill_value',
          }),
        ]),
      ],
      period: ReportPeriod.year,
    ),
  ]),
  ('Money and Accounts', Icons.account_balance_wallet_outlined, [
    ServerReport(
      'Profit & Loss',
      'Sales less the cost of goods and the expenses',
      [
        ReportPart('reports/profit-loss', totals: {
          'Net Profit': '₹total_net_profit',
          'Net Margin': '%net_margin_percentage',
          'Revenue': '₹total_revenue',
          'GST': '₹total_tax',
          'Net Sales': '₹net_sales',
          'Cost of Goods': '₹total_cogs',
          'Gross Profit': '₹gross_profit',
          'Expenses': '₹total_operating_expenses',
        }, lists: [
          ('Periods', 'breakdown', {
            'Period': 'period',
            'Revenue': '₹revenue',
            'GST': '₹total_tax',
            'Net Sales': '₹net_sales',
            'Cost of Goods': '₹cogs',
            'Gross Profit': '₹gross_profit',
            'Gross Margin': '%margin_percentage',
            'Expenses': '₹operating_expenses',
            'Net Profit': '₹net_profit',
          }),
        ]),
      ],
      filters: {
        'period': ('Show by', {
          'daily': 'Day',
          'weekly': 'Week',
          'monthly': 'Month',
        }),
      },
    ),
    ServerReport('Payment Mode-wise', 'Money received by each method', [
      ReportPart('reports/payment-mode-wise', totals: {
        'Money Received': '₹total_amount',
        'Bills': 'total_bills',
      }, lists: [
        ('Payment Methods', 'breakdown', {
          'Method': '~payment_method',
          'Bills': 'bill_count',
          'Amount': '₹amount',
          'Average': '₹avg_amount',
        }),
      ]),
    ]),
    ServerReport(
      'Sales Register',
      'Every settled bill in order',
      [
        ReportPart('reports/sales-register', totals: {
          'Revenue': '₹total_revenue',
          'Bills': 'total_bills',
          'Discount': '₹total_discount',
          'GST': '₹total_tax',
        }, lists: [
          ('Bills', 'breakdown', {
            'Bill': 'bill_number',
            'Date': 'bill_date',
            'Time': 'bill_time',
            'Customer': 'customer_name',
            'Type': '~order_type',
            'Subtotal': '₹subtotal',
            'Discount': '₹discount_amount',
            'Service Charge': '₹service_charge',
            'GST': '₹total_tax',
            'Total': '₹total',
            'Paid By': '~payment_method',
            'Billed By': 'staff_name',
          }),
        ], notes: _registerNotes),
      ],
      query: {'pageSize': '500'},
    ),
    ServerReport(
      'Receipt Register',
      'Every payment that came in',
      [
        ReportPart('reports/receipt-register', totals: {
          'Received': '₹total_receipts',
          'Receipts': 'receipt_count',
          'Average': '₹avg_receipt_value',
        }, lists: [
          ('Receipts', 'breakdown', {
            'Date': 'receipt_date',
            'Time': 'receipt_time',
            'Bill': 'bill_number',
            'Customer': 'customer_name',
            'Amount': '₹amount',
            'Method': '~payment_method',
            'Reference': 'reference_id',
            'Received By': 'received_by',
          }),
        ]),
      ],
      filters: {'paymentMethod': ('Payment', _methods)},
    ),
    ServerReport('Discount Report', 'Every discount and offer on a bill', [
      ReportPart('reports/discount-report', totals: {
        'Total Discount': '₹total_discount',
        'Bills with Discount': 'count',
        'Average Discount': '₹avg_discount',
        'Share of Sales': '%impact_percent',
      }, lists: [
        ('Discounts', 'discounts', {
          'Bill': 'bill_number',
          'Order': 'order_number',
          'Type': '~discount_type',
          'Offer': 'promotion_name',
          'Subtotal': '₹subtotal',
          'Discount': '₹discount_amount',
          'Bill Total': '₹bill_total',
          'Date': '@created_at',
        }),
      ]),
    ]),
    ServerReport('Void Bill Report', 'Cancelled bills, by whom and why', [
      ReportPart('reports/void-bill-report', totals: {
        'Cancelled Bills': 'total_void_count',
        'Amount': '₹total_void_amount',
      }, lists: [
        ('Cancelled Bills', 'void_bills', {
          'Bill': 'bill_number',
          'Order': 'order_number',
          'Amount': '₹amount',
          'Paid': '₹amount_paid',
          'Cancelled By': 'voided_by',
          'Reason': 'cancellation_reason',
          'Created': '@created_at',
          'Cancelled': '@cancelled_at',
        }),
      ]),
    ]),
  ]),
  ('GST and Tax', Icons.receipt_long_outlined, [
    ServerReport(
      'GSTR-1 Report',
      'For the GST return, with Excel and PDF',
      [
        ReportPart('reports/gstr1', totalsIn: 'summary', totals: {
          'Invoices': 'total_invoices',
          'Taxable Value': '₹total_value',
          'CGST': '₹total_cgst',
          'SGST': '₹total_sgst',
          'Total with Tax': '₹total_with_tax',
          'Nil Rated': '₹exempt_value',
        }, lists: [
          ('B2B Invoices', 'b2b_supplies', _invoiceColumns),
          ('B2C Invoices', 'b2c_supplies', _invoiceColumns),
          ('Nil Rated Invoices', 'nil_rated', _invoiceColumns),
        ], notes: _gstNotes),
      ],
      files: ['excel', 'pdf', 'json'],
    ),
    ServerReport('Tax Report', 'GST by order type, with the taxable value', [
      ReportPart('reports/tax-report', totals: {
        'Taxable Value': '₹taxable_value',
        'Total GST': '₹total_tax',
        'CGST': '₹total_cgst',
        'SGST': '₹total_sgst',
        'Effective Rate': '%effective_tax_rate',
        'Service Charge': '₹total_service_charge',
      }, lists: [
        ('By Order Type', 'tax_breakdown', {
          'Type': '~order_type',
          'Bills': 'bill_count',
          'Subtotal': '₹subtotal',
          'Taxable Value': '₹taxable_value',
          'SGST': '₹sgst',
          'CGST': '₹cgst',
          'Total GST': '₹total_tax',
          'Service Charge': '₹service_charge',
        }),
      ]),
    ]),
    ServerReport('CGST / SGST Breakdown', 'Both halves of the GST', [
      ReportPart('reports/tax-breakdown', totals: {
        'CGST': '₹total_cgst',
        'SGST': '₹total_sgst',
        'Total GST': '₹total_tax',
        'Service Charge': '₹total_service_charge',
      }, lists: [
        ('By Order Type', 'breakdown', {
          'Type': '~order_type',
          'Bills': 'bill_count',
          'Subtotal': '₹subtotal',
          'Taxable Value': '₹taxable_value',
          'CGST': '₹cgst_amount',
          'SGST': '₹sgst_amount',
          'Total GST': '₹total_tax',
          'Service Charge': '₹service_charge',
        }),
      ]),
    ]),
    ServerReport('GST Rate-wise Sales', 'Sales of each GST rate', [
      ReportPart('reports/gst-rate-wise', totals: {
        'Taxable Value': '₹total_revenue',
        'Total GST': '₹total_tax',
        'Bills': 'total_bills',
        'Effective Rate': '%effective_rate',
      }, lists: [
        ('By Rate', 'breakdown', {
          'SGST Rate': '%sgst_rate',
          'CGST Rate': '%cgst_rate',
          'Bills': 'bill_count',
          'Taxable Value': '₹taxable_value',
          'SGST': '₹sgst_amount',
          'CGST': '₹cgst_amount',
          'Total GST': '₹total_tax',
          'Items': 'total_items',
        }),
      ]),
    ]),
    ServerReport('Taxable vs Exempt', 'Items sold with and without GST', [
      ReportPart('reports/taxable-vs-exempt', totals: {
        'Taxable Sales': '₹taxable_revenue',
        'Exempt Sales': '₹exempt_revenue',
        'Total': '₹total_revenue',
        'Taxable': '%taxable_percentage',
      }, lists: [
        ('Items', 'breakdown', {
          'Item': 'item_name',
          'Taxed': '?taxed',
          'Bills': 'bill_count',
          'Quantity': 'units_sold',
          'Amount': '₹revenue',
          'GST': '₹tax_amount',
        }),
      ]),
    ]),
  ]),
  ('Customers and Kitchen', Icons.groups_outlined, [
    ServerReport(
      'Customer Ledger',
      'Who still has to pay, and for how long',
      [
        ReportPart('reports/customer-ledger', totals: {
          'Outstanding': '₹total_outstanding',
          'Customers': 'customer_count',
          'Average Days Overdue': 'avg_days_overdue',
        }, lists: [
          ('Bills', 'breakdown', {
            'Customer': 'customer_name',
            'Phone': 'customer_phone',
            'Bill': 'bill_number',
            'Date': 'bill_date',
            'Amount': '₹bill_amount',
            'Paid': '₹amount_paid',
            'Outstanding': '₹outstanding',
            'Days Overdue': 'days_overdue',
          }),
        ]),
      ],
      filters: {
        'status': ('Bills', {'open': 'Still to pay', 'all': 'All bills'}),
      },
    ),
    ServerReport(
      'Customer CRM',
      'What each customer spent, owes and when they last came',
      [
        ReportPart('reports/customer-crm', totalsIn: 'summary', totals: {
          'Customers': 'total_customers',
          'Loyalty Customers': 'loyalty_customers',
          'Revenue': '₹total_revenue',
          'Outstanding': '₹total_outstanding',
          'Average per Customer': '₹avg_customer_value',
        }, lists: [
          ('Customers', 'customers', {
            'Name': 'name',
            'Phone': 'phone_number',
            'Orders': 'total_orders',
            'Spent': '₹total_spent',
            'Due': '₹total_due',
            'Paid Share': '%health_score',
            'Points': 'loyalty_status.available_points',
            'Last Order': '@last_order_date',
          }),
        ]),
      ],
      period: ReportPeriod.none,
      filters: {
        'loyalty': ('Customers', {
          '': 'All customers',
          'loyalty': 'Loyalty only',
          'regular': 'Regular only',
        }),
        'sortBy': ('Sort by', {
          'total_spent': 'Most spent',
          'health_score': 'Paid share',
          'last_order': 'Last order',
          'name': 'Name',
        }),
      },
      hasSearch: true,
      files: [],
    ),
    ServerReport('KOT Report', 'Kitchen tickets and how long they took', [
      ReportPart('reports/kot-report', totals: {
        'Total KOTs': 'total_kots',
        'Average Minutes to Ready': 'avg_time_to_ready_minutes',
      }, lists: [
        ('KOTs', 'kots', {
          'KOT': 'kot_number',
          'Order': 'order_number',
          'Type': '~order_type',
          'Status': '~status',
          'Items': 'items_count',
          'Created': '@created_at',
          'Completed': '@completed_at',
          'Minutes to Ready': 'time_to_ready_minutes',
        }),
      ], notes: _kotNotes),
    ]),
  ]),
];

/// The same for stock and the cost of goods: for who may see the stock.
const stockReports = <ServerReport>[
  ServerReport('Inventory Consumption', 'Materials used by the dishes sold', [
    ReportPart('reports/inventory-consumption', totals: {
      'Cost': '₹total_cost_consumed',
      'Materials Used': 'total_items_consumed',
    }, lists: [
      ('Materials', 'consumed_items', {
        'Material': 'material_name',
        'Quantity': 'quantity_consumed',
        'Unit': 'unit',
        'Cost': '₹total_cost',
      }),
    ]),
  ]),
  ServerReport(
    'Stock Value',
    'What the stock is worth, by item',
    [
      ReportPart('stock/reports/stock-value', totalsIn: 'total', totals: {
        'Stock Value': '₹total_value',
        'Items': 'total_items',
      }, lists: [
        ('Items', 'items', {
          'Item': 'name',
          'Category': 'category',
          'In Stock': 'quantity_on_hand',
          'Unit': 'base_unit',
          'Average Cost': '₹average_cost',
          'Value': '₹total_value',
        }),
      ]),
    ],
    period: ReportPeriod.none,
    files: [],
  ),
  ServerReport(
    'Low Stock',
    'Items under their reorder level',
    [
      ReportPart('stock/reports/low-stock', totalsIn: '', totals: {
        'Items': 'count',
      }, lists: [
        ('Items', 'items', {
          'Item': 'name',
          'Level': '~alert_level',
          'In Stock': 'quantity_on_hand',
          'Low Below': 'reorder_level',
          'Unit': 'base_unit',
          'Value': '₹total_value',
        }),
      ]),
    ],
    period: ReportPeriod.none,
    filters: {
      'threshold': ('Critical under', {
        '20': '20% of the level',
        '50': '50% of the level',
        '80': '80% of the level',
      }),
    },
    files: [],
  ),
  ServerReport(
    'Goods Received',
    'Every GRN with its supplier and cost',
    [
      ReportPart('stock/reports/grn', totalsIn: '', totals: {
        'GRNs': 'count',
      }, lists: [
        ('GRNs', 'grns', {
          'GRN': 'grn_number',
          'Supplier': 'supplier',
          'Received': 'received_date',
          'Items': 'line_count',
          'Cost': '₹total_cost',
          'By': 'received_by',
          'Notes': 'notes',
        }),
      ]),
    ],
    query: {'limit': '500'},
    files: [],
  ),
  ServerReport(
    'Stock Adjustments',
    'Losses and corrections with their cost',
    [
      ReportPart('stock/reports/adjustments', totalsIn: 'summary', totals: {
        'Effect on Stock Value': '₹total_cost_impact',
        'Adjustments': 'total_adjustments',
        'Items': 'total_items_affected',
      }, lists: [
        ('Adjustments', 'adjustments', {
          'Item': 'item_name',
          'Quantity': 'quantity',
          'Unit': 'base_unit',
          'Reason': '~reason',
          'Cost': '₹cost_impact',
          'By': 'adjusted_by',
          'Date': '@created_at',
          'Notes': 'notes',
        }),
      ]),
    ],
    query: {'limit': '500'},
    files: [],
  ),
  ServerReport(
    'Stock Movements',
    'Everything that went in and out of the stock',
    [
      ReportPart('stock/reports/movements', totalsIn: '', totals: {
        'Movements': 'total',
      }, lists: [
        ('Movements', 'movements', {
          'Date': '@created_at',
          'Item': 'item_name',
          'Type': '~movement_type',
          'Quantity': 'quantity',
          'Left': 'quantity_on_hand',
          'Unit': 'unit',
          'Reference': 'reference',
          'By': 'user_name',
        }),
      ], notes: _movementNotes),
    ],
    query: {'limit': '500'},
    files: [],
  ),
  ServerReport(
    'Cost of Goods',
    'What the recipes say against the stock really used',
    [
      ReportPart('cogs/variance', totalsIn: '', totals: {
        'By the Recipes': '₹theoretical_cogs',
        'Stock Used': '₹actual_cogs',
        'Difference': '₹variance',
        'Difference in %': '%variance_pct',
      }, notes: _costNotes),
      ReportPart('cogs/theoretical', totalsIn: '', totals: {
        'Cost per Bill': '₹avg_cogs_per_bill',
        'Dishes Counted': 'items_count',
      }, notes: _costNotes),
    ],
    files: [],
  ),
  ServerReport(
    'Food Cost',
    'The share of the sales that goes into food',
    [
      ReportPart('cogs/food-cost-percentage', totalsIn: '', totals: {
        'Food Cost': '%food_cost_pct',
        'Target': '%target_pct',
        'Cost of Goods': '₹cogs',
        'Sales without GST': '₹revenue',
      }),
      ReportPart('cogs/food-cost-by-category', lists: [
        ('By Category', 'categories', {
          'Category': 'category_name',
          'Items Sold': 'items_sold',
          'Sales': '₹revenue',
          'Cost': '₹theoretical_cogs',
          'Food Cost': '%food_cost_pct',
        }),
      ]),
    ],
    files: [],
  ),
  ServerReport(
    'Waste',
    'What was lost, why and for how much',
    [
      ReportPart('cogs/waste', totalsIn: '', totals: {
        'Lost': '₹total_waste_cost',
        'Share of Cost of Goods': '%waste_pct_of_cogs',
      }, lists: [
        ('By Reason', 'by_reason', {
          'Reason': '~reason',
          'Times': 'adjustment_count',
          'Cost': '₹total_cost',
        }),
      ]),
      ReportPart('cogs/waste-by-item', lists: [
        ('By Item', 'items', {
          'Item': 'item_name',
          'Reason': '~reason',
          'Quantity': 'waste_qty',
          'Unit': 'base_unit',
          'Cost': '₹waste_cost',
        }),
      ]),
    ],
    files: [],
  ),
];

/// The orders of one type: dine-in, takeaway, delivery, zomato or swiggy.
ServerReport orderTypeOrders(String type) => ServerReport(
      '$type Orders',
      '',
      [
        ReportPart(
          'reports/order-types/${type.toLowerCase()}/details',
          totalsIn: 'summary',
          totals: const {'Revenue': '₹totalRevenue', 'Orders': 'totalOrders'},
          lists: const [
            ('Orders', 'orders', {
              'Order': 'order_number',
              'Bill': 'bill_number',
              'Table': 'table_name',
              'Customer': 'customer_name',
              'Phone': 'customer_phone',
              'Total': '₹bill_total',
              'Status': '~bill_status',
              'Date': '@created_at',
            }),
          ],
        ),
      ],
      files: const [],
    );

/// dine-in as Dine in, sale_deduction as Sale deduction
String _word(String text) => text.toLowerCase() == 'upi'
    ? 'UPI'
    : text.isEmpty
        ? text
        : text[0].toUpperCase() +
            text.substring(1).toLowerCase().replaceAll(RegExp('[_-]'), ' ');

String _rupees(double v) =>
    '${v < 0 ? '-' : ''}₹${v.abs().toStringAsFixed(2)}';

String _sign(String field) => '₹%@~?'.contains(field[0]) ? field[0] : '';

Object? _valueOf(String field, Map row) {
  Object? v = row;
  for (final key in field.substring(_sign(field).length).split('.')) {
    v = v is Map ? v[key] : null;
  }
  return v;
}

/// The value of a field, written as its sign says.
String _written(String field, Map row) {
  final v = _valueOf(field, row);
  if (v == null || v == '') return '-';
  return switch (_sign(field)) {
    '₹' => _rupees(doubleOrNull(v) ?? 0),
    '%' => '${plainNumber(v)}%',
    '@' => '$v'.replaceFirst('T', ' ').split('.').first,
    '~' => _word('$v'),
    '?' => v == true || v == 1 ? 'Yes' : 'No',
    _ => v is num ? plainNumber(v) : '$v',
  };
}

/// Shows any [ServerReport]: its period and filters, the totals and the rows.
class ServerReportPage extends StatefulWidget {
  const ServerReportPage({super.key, required this.report, this.from, this.to});

  final ServerReport report;
  final DateTime? from;
  final DateTime? to;

  @override
  State<ServerReportPage> createState() => _ServerReportPageState();
}

class _ServerReportPageState extends State<ServerReportPage> {
  late DateTime _from;
  late DateTime _to;
  late final _chosen = {
    for (final f in widget.report.filters.entries) f.key: f.value.$2.keys.first,
  };
  final _search = TextEditingController();
  List<Map<String, dynamic>>? _answers;
  String? _error;
  bool _downloading = false;

  /// Counts the requests, so a slow old answer does not replace a newer one.
  int _request = 0;

  /// A table shows this many rows at first: thousands at once would freeze the phone.
  static const _step = 100;
  final _shown = <String, int>{};

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final today = AppStateScope.of(context).businessDateFor(DateTime.now());
    _to = widget.to ?? today;
    _from = widget.from ?? DateTime(today.year, today.month, today.day - 6);
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Map<String, String> _query(String path) => {
        ...widget.report.query,
        ...switch (widget.report.period) {
          ReportPeriod.days when path.startsWith('reports/') => {
              'startDate': _iso(_from),
              'endDate': _iso(_to),
            },
          ReportPeriod.days => {'dateFrom': _iso(_from), 'dateTo': _iso(_to)},
          ReportPeriod.year => {'year': '${_to.year}'},
          ReportPeriod.none => const <String, String>{},
        },
        for (final c in _chosen.entries)
          if (c.value.isNotEmpty) c.key: c.value,
        if (_search.text.trim().isNotEmpty) 'search': _search.text.trim(),
      };

  Future<void> _load() async {
    final state = AppStateScope.of(context);
    final request = ++_request;
    setState(() {
      _answers = null;
      _error = null;
      _shown.clear();
    });
    try {
      final answers = await Future.wait([
        for (final p in widget.report.parts)
          state.apiClient.fetchServerReport(p.path,
              outletId: state.selectedOutletId, query: _query(p.path)),
      ]);
      if (mounted && request == _request) setState(() => _answers = answers);
    } on Exception catch (e) {
      if (mounted && request == _request) {
        setState(() => _error = AppState.errorText(e));
      }
    }
  }

  void _setDays(DateTime from, DateTime to) {
    _from = from;
    _to = to;
    _load();
  }

  Future<void> _download(String format) async {
    final state = AppStateScope.of(context);
    final path = widget.report.parts.first.path;
    final name = path.split('/').last;
    setState(() => _downloading = true);
    await savedOrToast(context, () async {
      final bytes = await state.apiClient.fetchReportFile(
        format == 'csv' ? 'reports/export/csv' : '$path/export/$format',
        outletId: state.selectedOutletId,
        query: {
          ..._query(path),
          if (format == 'csv') 'reportType': name,
        },
      );
      final period = switch (widget.report.period) {
        ReportPeriod.days => '_${_iso(_from)}_${_iso(_to)}',
        ReportPeriod.year => '_${_to.year}',
        ReportPeriod.none => '',
      };
      final said = await downloadFile(
        filename: '$name$period.${format == 'excel' ? 'xlsx' : format}',
        bytes: bytes,
        mimeType: switch (format) {
          'excel' =>
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          'csv' => 'text/csv',
          final other => 'application/$other',
        },
      );
      if (mounted) showAppToast(context, said);
    });
    if (mounted) setState(() => _downloading = false);
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final mayExport =
        AppStateScope.of(context).hasPermission(AppPermission.exportReports);
    return Scaffold(
      appBar: AppBar(
        title: Text(report.title),
        actions: [
          if (mayExport)
            for (final format in report.files)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: report.files.length == 1
                    ? FilledButton.icon(
                        onPressed: _downloading ? null : () => _download(format),
                        style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF16A34A)),
                        icon: const Icon(Icons.table_chart_outlined, size: 16),
                        label: const Text('CSV'),
                      )
                    : TextButton(
                        onPressed: _downloading ? null : () => _download(format),
                        style: TextButton.styleFrom(
                            minimumSize: const Size(44, 40),
                            padding: const EdgeInsets.symmetric(horizontal: 6)),
                        child: Text(format == 'excel'
                            ? 'Excel'
                            : format.toUpperCase()),
                      ),
              ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _choices(),
          const SizedBox(height: 14),
          if (_error != null)
            _ReportCardShell(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_error!,
                      style: const TextStyle(color: Color(0xFFB91C1C))),
                  const SizedBox(height: 10),
                  FilledButton(onPressed: _load, child: const Text('Retry')),
                ],
              ),
            )
          else if (_answers == null)
            const Padding(
              padding: EdgeInsets.all(30),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            for (final (i, part) in report.parts.indexed)
              ..._part(part, _answers![i]),
        ],
      ),
    );
  }

  Widget _choices() {
    final report = widget.report;
    final today = AppStateScope.of(context).businessDateFor(DateTime.now());
    return _ReportCardShell(
      child: Wrap(
        spacing: 8,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (report.period == ReportPeriod.days) ...[
            SizedBox(
              width: 145,
              child: _DateBox(
                label: 'From',
                date: _from,
                onPick: (d) => _setDays(d, _to.isBefore(d) ? d : _to),
              ),
            ),
            SizedBox(
              width: 145,
              child: _DateBox(
                label: 'To',
                date: _to,
                onPick: (d) => _setDays(_from.isAfter(d) ? d : _from, d),
              ),
            ),
            for (final (label, days) in const [
              ('Today', 1),
              ('7 Days', 7),
              ('30 Days', 30),
            ])
              ActionChip(
                label: Text(label),
                backgroundColor: const Color(0xFFDBEAFE),
                onPressed: () => _setDays(
                    DateTime(today.year, today.month, today.day - days + 1),
                    today),
              ),
          ],
          if (report.period == ReportPeriod.year) ...[
            IconButton(
              tooltip: 'Year before',
              onPressed: () => _setDays(_from, DateTime(_to.year - 1)),
              icon: const Icon(Icons.chevron_left),
            ),
            Text('${_to.year}',
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            IconButton(
              tooltip: 'Year after',
              onPressed: _to.year >= today.year
                  ? null
                  : () => _setDays(_from, DateTime(_to.year + 1)),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
          if (report.hasSearch)
            SizedBox(
              width: 220,
              child: TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  labelText: 'Name or phone',
                  border: OutlineInputBorder(),
                  isDense: true,
                  prefixIcon: Icon(Icons.search, size: 18),
                ),
                onSubmitted: (_) => _load(),
              ),
            ),
          for (final f in report.filters.entries)
            SizedBox(
              width: 170,
              child: DropdownButtonFormField<String>(
                initialValue: _chosen[f.key],
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: f.value.$1,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  for (final o in f.value.$2.entries)
                    DropdownMenuItem(value: o.key, child: Text(o.value)),
                ],
                onChanged: (v) {
                  _chosen[f.key] = v ?? '';
                  _load();
                },
              ),
            ),
          if (report.period == ReportPeriod.none &&
              report.filters.isEmpty &&
              !report.hasSearch)
            const Text('As it is now'),
        ],
      ),
    );
  }

  List<Widget> _part(ReportPart part, Map<String, dynamic> answer) {
    final data = answer['data'];
    if (data is! Map) return const [];
    final totals = part.totalsIn.isEmpty ? data : data[part.totalsIn];
    const colors = [
      (Color(0xFFF0FDF4), Color(0xFF15803D)),
      (Color(0xFFEFF6FF), Color(0xFF1D4ED8)),
      (Color(0xFFF5F3FF), Color(0xFF7C3AED)),
      (Color(0xFFFFFBEB), Color(0xFFD97706)),
    ];
    return [
      for (final note in part.notes?.call(answer) ?? const <String>[])
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(note,
              style: const TextStyle(
                  fontWeight: FontWeight.w600, color: Color(0xFF92400E))),
        ),
      if (totals is Map && part.totals.isNotEmpty) ...[
        _KpiGrid(cards: [
          for (final (i, t) in part.totals.entries.indexed)
            (
              t.key,
              _written(t.value, totals),
              '',
              colors[i % 4].$1,
              colors[i % 4].$2
            ),
        ]),
        const SizedBox(height: 14),
      ],
      for (final (title, field, columns) in part.lists)
        _table(
          title,
          columns,
          (data[field] as List? ?? const []).whereType<Map>().toList(),
        ),
    ];
  }

  Widget _table(String title, Map<String, String> columns, List<Map> rows) {
    final shown = math.min(_shown[title] ?? _step, rows.length);
    bool isNumber(String field) =>
        '₹%'.contains(field[0]) ||
        rows.take(shown).any((r) => _valueOf(field, r) is num);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: _ReportCardShell(
        title: '$title (${rows.length})',
        child: rows.isEmpty
            ? const Text('Nothing in this period',
                style: TextStyle(color: Color(0xFF6B7280)))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columns: [
                        for (final c in columns.entries)
                          DataColumn(
                              label: Text(c.key), numeric: isNumber(c.value)),
                      ],
                      rows: [
                        for (final r in rows.take(shown))
                          DataRow(cells: [
                            for (final field in columns.values)
                              DataCell(Text(_written(field, r))),
                          ]),
                      ],
                    ),
                  ),
                  if (shown < rows.length)
                    TextButton(
                      onPressed: () =>
                          setState(() => _shown[title] = shown + _step),
                      child: Text('Show more (${rows.length - shown} left)'),
                    ),
                ],
              ),
      ),
    );
  }
}
