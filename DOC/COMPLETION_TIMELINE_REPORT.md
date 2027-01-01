# LiveRestro Flutter App — Completion Timeline & Effort Report

Detailed estimate of how many days are required to bring the **LiveRestro Flutter App** to **full 1:1 feature parity** with **`https://pos.liverestro.com`**, based on live inspections and the codebase as of **2027-01-01**.

- **Current Branch:** `fix/api-mapping` (plus today's 6 newly built & tested modules)
- **Live Backend:** `https://pos.liverestro.com/api/v1`
- **Test Status:** `flutter analyze` (**0 issues**) · `flutter test` (**21/21 passed**) · Release APK built (**59.4 MB**)

---

## Executive Summary

| Scope | Remaining Effort (AI-Assisted / Fast Pace) | Calendar Estimate (Solo Dev, 8h/day) |
|---|---|---|
| **Operational Parity** *(recommended launch target — everything restaurant staff & managers use daily)* | **6–8 working days** | **9–12 working days** |
| **Full 1:1 Web Parity** *(including all 9 Stock tabs, full Recipe Builder lines/modifiers, 41+ GST/Accounting/COGS/Stock reports, Backup & Security)* | **13–17 working days** | **20–26 working days** |

> **Current Parity Snapshot:** The Flutter app is already roughly **~75% complete** for daily POS operations (ordering, tables, KDS, billing, payments, QR ordering, auth/TOTP, zones, menu, combos, BOGO, staff/roles, expenses, banquets, attendance & salary, bill search). The remaining ~25% is mostly **back-office inventory depth** and the **large compliance/reporting suite**.

---

## 1. Already Completed & Verified (No Days Needed)

These are **already built, wired to exact `pos.liverestro.com` APIs, analyzed (0 issues), and tested (21/21)**:

- **Auth & Security:** Exact `pos.liverestro.com` UI & API flows — Login, inline Google Authenticator (6-digit TOTP) page, 4-step Register, 3-step Staff Setup, 4-step TOTP Recovery, auto HTTP socket reset & retry, token refresh, remembered phone lock.
- **Core POS & Floor Plan:** Live `staff/tables` floor plan with exact status colors, dashed available borders, `Save`, `Save & Print`, `EBill`, `KOT`, `KOT Print`, Temp Items, Variants/Sizes, Add-ons, Combos, BOGO, Discounts, Loyalty, Complimentary, Hold/Resume/Move/Discard, Split Bill, Merge/Shift Table, People Count, duplicate table-name `tableId` fix, required 10-digit mobile (`6–9`) validation, separate CGST/SGST display.
- **Fast Sync:** Optimized 4s floor-plan polling with cached/parallelized `/orders/recent/today` (~1.1s fast polls vs. 5.3s previously).
- **Top-bar Bill Search:** `GET /api/v1/orders/search/by-number/{number}` modal + `OrderSearchResultPage`.
- **Kitchen Display (KDS):** 5-tab workflow (`New Orders`, `Cooking`, `Prep List`, `Ready`, `Completed`), per-KOT status tracking, voice alerts, filters.
- **Bills & Payments:** Recent/Settled/Hold/Split tabs, Cash/UPI/Card/Online/Due/Part split payments, PDF E-Bill WhatsApp/SMS sharing.
- **Admin Core:** Zones & Tables CRUD + QR sheets, Menu CRUD + Bulk Sizes + Categories + Import, Staff & Roles (RBAC), Operating Hours, Restaurant & Tax Settings, Printer Settings, Audit Logs, Order/Error Logs.
- **Expense Workflow:** Status pills + state-based **Approve**, **Reject**, **Mark as Paid**, **Delete** with `{reason}` payload.
- **Banquet Flows:** Monthly calendar, New Booking, **Record Payment** (`POST /banquets/{id}/payment`), **Cancel Booking** with refund/fee options (`POST /banquets/{id}/cancel`), Banquet Reports.
- **Attendance & Salary:** 3 tabs (**Mark Attendance**, **Calendar View**, **Salary Slip** with Config, Calc breakdown & Owner-TOTP Advance).
- **Recipes (Core):** **Recipe Tester** (`resolve/detailed` + `cost`) and **Recipe Builder** (list, create, test, delete).
- **Stock Management (Core):** **Inventory Health** KPIs, **Stock Items** (search), **GRN History**.

*Mobile-Only Extras Already Ahead of Web POS:* Direct USB/Bluetooth/LAN thermal printing, exact-amount dynamic UPI QR on receipts, static payment QR upload, offline mutation queue, TTS kitchen voice alerts, on-device A4 3×3 Table QR PDF sheets, profile photo upload.

---

## 2. Detailed Breakdown of Remaining Work

### Phase A — Operational & Security Gaps *(2–3 days)*
| Feature | Web Route / API | Current State | Effort |
|---|---|---|---|
| **Manager Approval (Step-Up) Popup** | `403 APPROVAL_NEEDED` → step-up PIN/TOTP | Backend hook exists in `live_restro_api.dart`; needs polished modal wired consistently on void/reduce/discount | **0.5 day** |
| **Banquet Remaining Modals** | `/banquets-admin` (`Edit Booking`, `Settle Cancellation Fee`, `Print Invoice` PDF) | Create, Status, Record Payment & Cancel done; missing Edit, Settle Fee & server invoice fetch | **1.0 day** |
| **Expense Filters & Detail Modal** | `/management/expenses` (date range, vendor search, single-row `View` modal) | Status chips + actions done; needs date-range/vendor filters & detail modal | **0.5 day** |
| **Security Controls** | Change Password, **Logout All Sessions**, Auth `EN/हि/ગુ` toggle *(optional)* | Single-session logout & 2FA done | **0.5 day** |
| **QR Refunds Due** | `GET /orders/qr/refunds-due`, `POST /orders/qr/refunded` | **Blocked:** live server returned `HTTP 404` during QA | **0.5 day*** *(once backend enables route)* |

### Phase B — Complete Recipes & Full 9-Tab Stock Management *(4–5 days)*
| Feature | Web Route / Scope | Current State | Effort |
|---|---|---|---|
| **Recipe Builder Full Editor** | `/management/recipes` (Edit yield/notes, add/edit/remove ingredient lines with unit dropdown & wastage info, size/add-on modifiers, live Cost Preview) | Create/list/delete/test done; full ingredient line & modifier editor remaining | **1.5 days** |
| **Stock Tab: GRN (Purchasing)** | `/management/stock` (`POST /stock/grn` — supplier, invoice, line items, unit conversions, costing) | GRN History view done | **1.0 day** |
| **Stock Tab: Recipe Viewer & Consumption/Forecast** | `/stock/items/{id}/recipes`, `/consumption`, `/usage?from&to` | Not yet built | **1.0 day** |
| **Stock Tabs: Unit Conversion, Adjustments, Stock-Take & Transfers** | Remaining 4 tabs of `/management/stock` (create/approve adjustments, count sheet, transfer between stores) | Not yet built | **1.5 days** |

### Phase C — Reports Suite (41+ Web Sub-Routes) *(5–6 days)*
| Report Group | Key Reports on `pos.liverestro.com` | Effort |
|---|---|---|
| **COGS & Variance Reports** | Theoretical vs Actual COGS, Variance Analysis, Waste Report, Food Cost % | **1.0 day** |
| **Stock Reports** | Movement Ledger, Stock Value, Low Stock, GRN History, Adjustments, Transfers | **1.0 day** |
| **GST Compliance Reports** | GSTR-1, GST Rate-wise, Daily/Monthly Summary, CGST/SGST/IGST Breakdown, Taxable vs Exempt | **1.5 days** |
| **Accounting & Financial Reports** | Cashier Closing (Z-Report), Sales Register, Receipt Register, Customer Ledger, Profit & Loss, Payment Mode-wise, Void Bill, Discount, Revenue Per Head, Staff Performance | **2.0 days** |
| **CSV / PDF Export Polish** | Consistent Android download/share across all new reports | **0.5 day** |

### Phase D — Admin Polish & Full End-to-End QA *(2–3 days)*
| Task | Description | Effort |
|---|---|---|
| **Backup & Restore Scheduling** | Daily/Weekly/Monthly scheduled backup config (`02:00:00`, retention count) | **0.5 day** |
| **Attendance Polish** | Bulk `Generate & Download All` salary statements + single-staff CSV export + day-tap modal on Calendar View | **0.5 day** |
| **End-to-End Regression & Device QA** | Test every flow on emulator + physical phone (plus staging server for write/POST mutations), fix overflow/edge cases, final release APK | **1.5–2.0 days** |

---

## 3. Recommended Day-by-Day Schedule (15 Working Days Total)

| Days | Focus | Deliverable |
|---|---|---|
| **Day 1–2** | Phase A (Operational & Security) | Step-Up approval modal, Banquet Edit/Settle Fee/Invoice, Expense filters, Security controls |
| **Day 3–4** | Recipes Full Editor | Ingredient line CRUD, modifiers, unit conversion display, live Cost Preview |
| **Day 5–7** | Stock Management (Full 9 Tabs) | GRN Purchasing, Recipe Viewer, Consumption/Forecast, Unit Conversion, Adjustments, Stock-Take, Transfers |
| **Day 8–9** | COGS & Stock Reports | Variance, Waste, Food Cost %, Movement Ledger, Stock Value, Low Stock |
| **Day 10–12** | GST & Accounting Reports | GSTR-1, GST Rate-wise, Z-Report, Sales/Receipt Register, Customer Ledger, P&L, Void/Discount |
| **Day 13** | Backup Scheduling & Attendance Polish | Automated backup settings, bulk salary CSV export, Calendar day-tap edit |
| **Day 14–15** | Full QA, Bug Fixes & Release | Widget/contract tests, emulator + phone smoke tests, staging write-flow verification, final APK + GitHub push |

---

## 4. Risks, Dependencies & Notes

1. **Live Server `404` Endpoints (Backend Dependency):**
   - `GET /api/v1/settings/qr-orders-online` → returns `404` (app already falls back cleanly).
   - `GET /api/v1/orders/qr/refunds-due` → returns `404` (cannot go live until backend deploys it).
   - `GET /api/v1/orders/staff/zones?outlet_id=135` → returns `0` zones (app uses `/admin/zones`).
2. **Safe Testing of Write Operations:**
   - All write flows (Approve Expense, Record Banquet Payment, Mark Attendance, Create Recipe, GRN Purchasing, Stock Adjustments) should be verified against a **staging/test outlet** so production data (`RestroID: 135`) is never polluted.
3. **Out of Scope (Not Needed on Android):**
   - Desktop Print Bridge installers (macOS `.dmg`, Windows `.exe`, Linux DEB/RPM) — Android prints directly via native USB/Bluetooth/LAN.
   - Placeholder/static pages (`/management/integrations` "Coming Soon" & `/management/whatsapp` support notice).
