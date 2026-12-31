# Required APIs from `https://pos.liverestro.com`

Complete list of all REST API endpoints required by the **LiveRestro Flutter POS App** (`lib/core/api/live_restro_api.dart` and `lib/core/qr/table_qr_service.dart`).

- **Base URL:** `https://pos.liverestro.com`
- **Auth Header (all protected routes):** `Authorization: Bearer <accessToken>`
- **Content-Type:** `application/json`

---

## 1. Auth & Session (10)
| Method | Endpoint | Purpose |
|---|---|---|
| `POST` | `/api/v1/auth/login/identify` | Identify account by phone number |
| `POST` | `/api/v1/auth/staff/login/pin` | Primary phone + PIN login |
| `POST` | `/api/v1/auth/login` | Fallback login |
| `POST` | `/api/v1/auth/staff/login` | Fallback staff login |
| `POST` | `/api/v1/auth/register` | Register new account / outlet |
| `POST` | `/api/v1/auth/verify-pin` | Verify Admin/Management PIN |
| `POST` | `/api/v1/auth/refresh` | Refresh expired access token |
| `POST` | `/api/v1/auth/logout` | Log out session |
| `GET` | `/api/v1/auth/me` | Current user profile *(optional)* |
| `GET` | `/api/v1/auth/outlets` | Fetch outlets for user |

---

## 2. Dashboard & Reports (8)
| Method | Endpoint | Purpose |
|---|---|---|
| `GET` | `/api/v1/admin/dashboard/today-summary` | Today's revenue, orders & floor summary |
| `GET` | `/api/v1/admin/dashboard/kpis` | Dashboard KPIs |
| `GET` | `/api/v1/reports/date-range` | Revenue trend chart data *(replaces `/admin/dashboard/revenue`)* |
| `GET` | `/api/v1/dashboard/table-analytics` | Pending bills / table analytics fallback |
| `GET` | `/api/v1/master-dashboard/metrics` | Master multi-outlet metrics |
| `GET` | `/api/v1/reports/payment-breakdown` | Payment method breakdown report |
| `GET` | `/api/v1/reports/modified-orders` | Modified orders report |
| `GET` | `/api/v1/reports/cancelled-kots` | Cancelled KOTs report |

---

## 3. Tables & Zones (13)
| Method | Endpoint | Purpose |
|---|---|---|
| `GET` | `/api/v1/orders/staff/tables` | **Primary floor-plan view** (exact status, `order_total`, `order_status`, elapsed time, `zone_active`, `merged_into_table`) |
| `PUT` | `/api/v1/orders/staff/table/{tableId}` | Update table status (`bill_requested`, `available`, etc.) |
| `GET` | `/api/v1/admin/tables` | Management tables list *(replaces `/tables`)* |
| `POST` | `/api/v1/admin/tables` | Create table |
| `PUT` | `/api/v1/admin/tables/{tableId}` | Update table |
| `DELETE` | `/api/v1/admin/tables/{tableId}` | Delete table |
| `POST` | `/api/v1/orders/{orderId}/merge-tables` | Merge tables *(replaces `/tables/{id}/merge`)* |
| `PUT` | `/api/v1/orders/{orderId}/bill-split` | Split bill shares *(replaces `/tables/{id}/split`)* |
| `POST` | `/api/v1/orders/{orderId}/transfer-table` | Transfer / shift table order *(replaces `/tables/{id}/transfer`)* |
| `GET` | `/api/v1/admin/zones` | List dining zones *(replaces `/zones`)* |
| `POST` | `/api/v1/admin/zones` | Create dining zone |
| `PUT` | `/api/v1/admin/zones/{zoneId}` | Update dining zone |
| `DELETE` | `/api/v1/admin/zones/{zoneId}` | Delete dining zone |

---

## 4. Orders, KOT & Held Carts (17)
| Method | Endpoint | Purpose |
|---|---|---|
| `GET` | `/api/v1/orders/recent/today` | Active/today's orders *(replaces full-history `/orders`)* |
| `POST` | `/api/v1/orders` | Create order (Save / Dine-In) |
| `POST` | `/api/v1/orders/saveprint/takeaway` | Takeaway / Delivery Save & Print |
| `POST` | `/api/v1/orders/{orderId}/items` | Add 1 item to existing order |
| `POST` | `/api/v1/orders/{orderId}/items/batch` | Add multiple items to existing order |
| `POST` | `/api/v1/orders/{orderId}/submit-kot` | **Primary KOT / KOT Print** (`{ items, print: false \| true }`) |
| `POST` | `/api/v1/orders/{orderId}/send-kot` | Fallback KOT endpoint (if `submit-kot` returns `404`) |
| `POST` | `/api/v1/orders/{orderId}/silent-print-latest-kot` | Silent print latest KOT |
| `POST` | `/api/v1/orders/{orderId}/log-action` | Audit / button action log |
| `GET` | `/api/v1/orders/held` | List held orders |
| `POST` | `/api/v1/orders/hold` | Hold current cart |
| `POST` | `/api/v1/orders/held/{id}/resume` | Resume held order |
| `DELETE` | `/api/v1/orders/held/{id}` | Discard held order |
| `POST` | `/api/v1/orders/held/{id}/move` | Move held order to another table |
| `GET` | `/api/v1/orders/qr/pending` | Pending customer QR orders |
| `POST` | `/api/v1/orders/{orderId}/qr/accept` | Accept QR order |
| `POST` | `/api/v1/orders/{orderId}/qr/decline` | Decline QR order |

---

## 5. Bills, Payments & Printing (8)
| Method | Endpoint | Purpose |
|---|---|---|
| `GET` | `/api/v1/bills/list/settled-today` | Today's settled bills |
| `POST` | `/api/v1/bills/generate/{orderId}` | Generate bill (`print: true` or `ebill: { customer_name, customer_phone }`) |
| `POST` | `/api/v1/bills/order/{orderId}/silent-print` | Silent print bill by order ID (fallback) |
| `POST` | `/api/v1/bills/{billId}/silent-print` | Silent print bill by bill ID |
| `POST` | `/api/v1/bills/{billId}/payment` | Settle / record bill payment |
| `POST` | `/api/v1/bills/{billId}/mark-as-due` | Move bill to Hold / Due |
| `PUT` | `/api/v1/bills/{billId}` | Update existing bill |
| `POST` | `/api/v1/bills/order/{orderId}/ebill` | Send E-Bill via WhatsApp *(replaces `/bills/{billId}/send-whatsapp`)* |

---

## 6. Kitchen Display (KDS) (3)
| Method | Endpoint | Purpose |
|---|---|---|
| `GET` | `/api/v1/kitchen/display` | Fetch live KOTs & `kot_id` mapping |
| `PUT` | `/api/v1/kitchen/{kotId}/status` | Update KOT status (Cooking / Ready / Completed) |
| `POST` | `/api/v1/kitchen/silent-print` | Silent print KOT |

---

## 7. Menu, Add-ons, Combos & Offers (16)
| Method | Endpoint | Purpose |
|---|---|---|
| `GET` | `/api/v1/menu/categories` | List categories |
| `POST` | `/api/v1/menu/categories` | Create category |
| `GET` | `/api/v1/menu/items` | List menu items |
| `POST` | `/api/v1/menu/items` | Create / import menu item |
| `PUT` | `/api/v1/menu/items/{itemId}` | Update menu item / bulk sizes |
| `DELETE` | `/api/v1/menu/items/{itemId}` | Delete menu item |
| `GET` | `/api/v1/menu/addons` | List add-ons |
| `POST` | `/api/v1/menu/addons` | Create / update add-on |
| `DELETE` | `/api/v1/menu/addons/{id}` | Delete add-on |
| `GET` | `/api/v1/menu/combos` | List combos |
| `POST` | `/api/v1/menu/combos` | Create combo |
| `PUT` | `/api/v1/menu/combos/{comboId}` | Update combo |
| `DELETE` | `/api/v1/menu/combos/{comboId}` | Delete combo |
| `GET` | `/api/v1/bogo-offers` | List BOGO offers |
| `POST` | `/api/v1/bogo-offers` | Create / update BOGO offer |
| `DELETE` | `/api/v1/bogo-offers/{id}` | Delete BOGO offer |

---

## 8. Table QR Codes (3)
| Method | Endpoint | Purpose |
|---|---|---|
| `GET` | `/api/v1/qr-codes/all` | Fallback table list by zone |
| `GET` | `/api/v1/qr-codes/restaurant-info` | Restaurant name & phone for QR print sheet |
| `GET` | `/api/v1/qr-codes/customer-menu/all` | Generate printable customer ordering QR codes |

---

## 9. Customers & Loyalty (6)
| Method | Endpoint | Purpose |
|---|---|---|
| `GET` | `/api/v1/customers/search/phone/{phonePrefix}` | Autocomplete customer by phone |
| `GET` | `/api/v1/loyalty/program` | Get loyalty program config |
| `PUT` | `/api/v1/loyalty/program` | Update loyalty program config |
| `GET` | `/api/v1/loyalty/stats` | Loyalty stats |
| `GET` | `/api/v1/loyalty/customers` | Loyalty customer list |
| `POST` | `/api/v1/loyalty/earn` | Award loyalty points on settled bill |

---

## 10. Admin: Staff, Roles, Expenses, Banquets, Printers, Audit & Company (31)
| Method | Endpoint | Purpose |
|---|---|---|
| `GET` | `/api/v1/staff` | List staff |
| `POST` | `/api/v1/staff` | Create staff |
| `PUT` | `/api/v1/staff/{id}` | Update staff |
| `POST` | `/api/v1/staff/{staffId}/disable` | Disable staff |
| `POST` | `/api/v1/staff/{staffId}/enable` | Enable staff |
| `POST` | `/api/v1/staff/{staffId}/reset-pin` | Reset staff PIN |
| `GET` | `/api/v1/roles` | List roles |
| `POST` | `/api/v1/roles` | Create role |
| `PUT` | `/api/v1/roles/{roleId}` | Update role |
| `DELETE` | `/api/v1/roles/{roleId}` | Delete role |
| `GET` | `/api/v1/expenses` | List expenses |
| `POST` | `/api/v1/expenses` | Create expense |
| `PUT` | `/api/v1/expenses/{expenseId}` | Update expense |
| `DELETE` | `/api/v1/expenses/{expenseId}` | Delete expense |
| `GET` | `/api/v1/expenses/categories` | List expense categories |
| `GET` | `/api/v1/expenses/reports/summary` | Expense report summary |
| `GET` | `/api/v1/banquets` | List banquet bookings |
| `POST` | `/api/v1/banquets` | Create banquet booking |
| `PUT` | `/api/v1/banquets/{id}` | Update banquet status |
| `GET` | `/api/v1/printers` | List server printers |
| `POST` | `/api/v1/printers` | Create server printer |
| `PUT` | `/api/v1/printers/{printerId}` | Update server printer |
| `DELETE` | `/api/v1/printers/{printerId}` | Delete server printer |
| `GET` | `/api/v1/audit-logs` | List audit logs |
| `GET` | `/api/v1/audit-logs/summary/stats` | Audit log summary stats |
| `GET` | `/api/v1/company/{restaurantId}` | Fetch restaurant details |
| `PUT` | `/api/v1/company/{restaurantId}` | Update restaurant details |
| `PUT` | `/api/v1/settings/qr-orders-online` | Store Online/Offline QR ordering toggle (`{ online: bool }`) |
| `PUT` | `/api/v1/company/{restaurantId}/settings` | Update company settings |
| `GET` | `/api/v1/company/{restaurantId}/tax-settings` | Fetch CGST/SGST tax settings |
| `PUT` | `/api/v1/company/{restaurantId}/tax-settings` | Update CGST/SGST tax settings |

---

## Key POS Button → API Flows (Matched to `pos.liverestro.com`)
| Button | New Order | Existing Order (`ORD-*`) |
|---|---|---|
| **Save** | `POST /api/v1/orders` *(no KOT)* | `POST /api/v1/orders/{orderId}/items/batch` (or `/items` for 1 item) |
| **KOT** | `POST /api/v1/orders` → `POST /api/v1/orders/{orderId}/submit-kot` (`{ items: [], print: false }`) | `POST /api/v1/orders/{orderId}/submit-kot` (`{ items: [...], print: false }`) |
| **KOT Print** | `POST /api/v1/orders` → `POST /api/v1/orders/{orderId}/submit-kot` (`{ items: [], print: true }`) | `POST /api/v1/orders/{orderId}/submit-kot` (`{ items: [...], print: true }`) |
| **Save & Print (Dine-in)** | `POST /api/v1/orders` → `POST /api/v1/bills/generate/{orderId}` (`print: true`) → `PUT /api/v1/orders/staff/table/{tableId}` (`bill_requested`) | `POST /api/v1/bills/generate/{orderId}` (`print: true`) *(fallback: `/bills/order/{orderId}/silent-print`)* → `PUT /api/v1/orders/staff/table/{tableId}` (`bill_requested`) |
| **Save & Print (Takeaway / Delivery)** | `POST /api/v1/orders/saveprint/takeaway` → `POST /api/v1/bills/generate/{orderId}` → `POST /api/v1/orders/{orderId}/silent-print-latest-kot` | Same bill generate / silent print flow |
| **EBill** | Same as Save & Print without `print` key (`ebill: { customer_name, customer_phone }`) | `POST /api/v1/bills/generate/{orderId}` (`ebill`, no `print`) → `PUT /api/v1/orders/staff/table/{tableId}` (`bill_requested`) |
| **Table Print Icon** | — | `POST /api/v1/bills/generate/{orderId}` (`print: true`) *(fallback: `/bills/order/{orderId}/silent-print`)* → `PUT /api/v1/orders/staff/table/{tableId}` (`bill_requested`) |
| **Settle** | — | `POST /api/v1/bills/{billId}/payment` *(auto-generates bill if `ORD-*`)* → `PUT /api/v1/orders/staff/table/{tableId}` (`available`, `guest_count: 0`) |

---

## Legacy / Optional Config Paths (Not Required on `pos.liverestro.com`)
- `/api/v1/app-config` — optional manifest sync (skipped for `liverestro.com`)
- `/api/v1/events` — SSE stream (skipped; app uses 3-second REST polling)
- `/api/v1/outlets/linked-with-details` — unused (returns `HTTP 500` on live server)

---

**Total active endpoints required:** **115** *(distinct method + path pairs across sections 1–10)*
