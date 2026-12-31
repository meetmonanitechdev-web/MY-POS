# LiveRestro POS — Feature Comparison Report

Comparison between **LiveRestro Web POS (`https://pos.liverestro.com`)** and the **LiveRestro Flutter App** (`fix/api-mapping` branch, commit `912f5de`).

- **Generated:** 2026-12-31
- **Branch / Commit:** `fix/api-mapping` (`912f5de`)
- **Live Backend:** `https://pos.liverestro.com/api/v1`
- **Verification Status:** `flutter analyze` (0 issues) · `flutter test` (18/18 passed) · Release APK built (58.6 MB)

---

## 1. In `pos.liverestro.com`, NOT in Our Flutter App

### A. Major Modules Missing
| Module | Web Route | Description |
|---|---|---|
| **Recipes** | `/management/recipes` | Recipe Builder & Recipe Tester, unit conversion, wastage factor, moving-average costing, portion scaling. |
| **Stock Management** | `/management/stock` | 9-tab inventory suite: Inventory Health, Recipe Viewer, Consumption & Forecast, Unit Conversion, GRN History, GRN (Purchasing), Adjustments, Stock-Take, Transfers. |
| **Attendance & Salary** | `/management/attendance` | Daily attendance (`Present`, `Absent`, `Half-Day`, overtime hours), Calendar View, Salary Slip generation. |
| **COGS & Variance Reports** | `/management/cogs-reports` | Theoretical vs Actual COGS, Variance Analysis, Waste Report, Food Cost %. |
| **Stock Reports** | `/management/stock-reports` | Movement Ledger, Stock Value, Low Stock, GRN History, Adjustments, Transfers. |
| **Integrations Hub** | `/management/integrations` | Placeholder ("Coming Soon") covering Delivery Partners (Swiggy/Zomato/Dunzo), Payment Gateways, Accounting (Tally/Busy), SMS/Email, Analytics/BI, ERP, HR, Inventory, Webhooks. |
| **WhatsApp Support Info** | `/management/whatsapp` | Displays notice that WhatsApp E-bills are managed by LiveRestro support. |

### B. POS, Order & Security Flows Missing or Partial
- **Top-bar Bill Search (`Search Bill by Number`)** — Quick search modal by `ORD-...` / bill number from the POS header.
- **Manager Approval (Step-Up) Popup** — Handles `403 APPROVAL_NEEDED` with a manager PIN / TOTP popup to approve voids, reductions, or large discounts.
- **Expense Workflow Actions** — Approve, Reject, and Mark as Paid buttons on draft expenses.
- **Banquet Payment & Cancel/Refund Flows** — Recording actual advance/balance payments and cancelling bookings with refund tracking.
- **QR Orders Refunds Due** — `GET /orders/qr/refunds-due` and `POST /orders/qr/refunded` for declined paid delivery orders.
- **Full GST & Accounting Reports Suite** — Web POS has 41+ report sub-routes:
  - *GST Compliance:* GSTR-1, GST Rate-wise, Daily/Monthly Summary, Tax Breakdown (CGST/SGST/IGST), Taxable vs Exempt.
  - *Accounting & Receivables:* Payment Mode-wise, Customer Ledger, Sales Register, Receipt Register, Profit & Loss.
  - *Financial & Audit:* Cashier Closing (Z-Report), Discount Report, Void Bill Report, Tax Report, Revenue Per Head, Staff Performance, Inventory Consumption, Customer CRM, Due Payments, Complimentary Orders.
- **Backup & Restore Scheduling** — Scheduled automated backups (Daily/Weekly/Monthly at `02:00:00`, up to 30 retained).
- **Security Controls** — Change Password and Logout All Sessions on the server.
- **Print Bridge Desktop Installers** — macOS `.dmg`, Windows `.exe` (Coming Soon), Linux DEB/RPM/Shell script, and live server print-queue Cancel button.

---

## 2. EXTRA in Our Flutter App, NOT in `pos.liverestro.com`

| Feature | Benefit on Mobile |
|---|---|
| **Direct Native USB Type-C / OTG Printing** | Silent ESC/POS thermal printing straight from Android phone — no PC or print bridge needed. |
| **Direct Native Bluetooth Thermal Printing** | Auto-detects paired Bluetooth printers and saves MAC address for one-tap silent printing. |
| **Direct LAN TCP (`IP:9100`) Printing** | Sends raw ESC/POS bytes directly from phone to network thermal printers. |
| **Static Bill QR Photo Upload** | Upload any custom payment QR image and print it at the bottom of bills, E-Bills, and split bills. |
| **Dynamic Exact-Amount UPI QR** | Automatically generates a UPI QR code with the exact bill amount on thermal receipts. |
| **Local Thermal Receipt Preview & Custom Footer** | Preview formatted HTML/ESC-POS bills & KOTs on device, configurable 58mm/76mm/80mm width, auto-cut, custom tagline/footer, separate GSTIN & FSSAI fields. |
| **Native Offline Mutation Queue** | Persists pending offline actions in `PrefsStorage` and auto-flushes on reconnect, with a clear sync banner. |
| **Staff Profile Photo Upload** | Upload/display staff avatar in Profile page, top AppBar, and PIN login screen (stored locally on phone). |
| **Mobile-First Navigation & Responsive UX** | Bottom navigation bar (`Dashboard`, `Bills`, `New Order`, `Kitchen`, `Admin`), swipe-friendly layouts verified down to `360px` width, adaptive phone/landscape/tablet grids. |
| **Spoken TTS Voice Alerts on Kitchen Entry** | Queues and speaks new KOT announcements specifically when switching to the Kitchen tab. |
| **On-Device QR Sheet PDF Generation** | Builds printable A4 (3×3) table QR code PDFs directly from Android using native print/share dialog. |

---

## 3. Available in BOTH

- **Auth & Session:** Phone + PIN login, device trust / authenticator support, token refresh, logout, outlet selection.
- **Dashboard & Floor:** Today's overview KPIs, floor status, pending bills, live `staff/tables` floor plan with exact colors/borders (`available` white dashed, `unsent_kot`/`saved` light blue, `running_kot`/`occupied` yellow, `bill_requested` green, `reserved` sky blue, `dirty` slate).
- **Ordering & Cart:** `Save`, `Save & Print`, `EBill`, `KOT`, `KOT Print`, Temp Items, Variants/Sizes, Add-ons, Combos, BOGO Offers, Discounts, Loyalty, Complimentary, Hold/Resume/Move/Discard, Split Bill, Merge/Transfer Table, People Count.
- **Bills & Payments:** Settled & Recent Bills, Cash / UPI / Card / Online / Due / Part split payments, reprint, WhatsApp E-Bill.
- **QR Ordering:** Pending QR orders list, badge counter, Accept/Decline, Online/Offline QR ordering toggle.
- **Kitchen Display (KDS):** 5-tab workflow (`New Orders`, `Cooking`, `Prep List`, `Ready`, `Completed`), filters, sound alerts, KOT printing.
- **Admin & Management:** Zones & Tables CRUD + QR codes, Menu CRUD + Bulk Sizes + Categories + Import, Staff & Roles (RBAC), Expenses (Create/Categories/View/Reports), Banquets (List/New Booking/Reports), Loyalty Program, Audit Logs & Order/Error Logs, Printer Settings, Restaurant & Tax Settings, Operating Hours, Core Reports.

---

## 4. Suggested Future Roadmap

1. **Priority 1 — Security & POS Gaps:** Top-bar Bill Search, Manager Approval (Step-Up) popup on `403 APPROVAL_NEEDED`, full New-Device TOTP / Set-New-PIN login polish.
2. **Priority 2 — Operational Completeness:** Expense Approve/Reject/Paid buttons, Banquet payment/cancel/refund flows, QR Refunds Due screen.
3. **Priority 3 — Back-Office Modules:** Attendance & Salary, Recipes, Stock Management (9 tabs), COGS & Variance Reports.
4. **Priority 4 — Compliance & Accounting Reports:** GSTR-1, GST Rate-wise, Cashier Closing (Z-Report), Customer Ledger, Sales/Receipt Register, Profit & Loss.
