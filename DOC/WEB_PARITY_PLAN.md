# Plan: bring the Flutter app level with pos.liverestro.com

Checked on 2027-01-01.

> **Status: built.** Sections 2 and 4 are in the app, except what waits for the server. What is still open is in [PENDING_FIXES.md](PENDING_FIXES.md). The text below is the plan as it was made, so "missing" means missing before this work.
>
> Not built on purpose: recipe modifiers (they do nothing on the server), a new setup code for staff (the server refuses it; the app shows the existing code) and the order of tables (fault on the server).

- App: branch `fix/api-mapping`, commit `d4964ea`, plus the repairs marked **Done** in section 2. File and line numbers are those of `d4964ea`.
- Website and server: the version that is live, commit `1696d3b9` of 2026-12-31.

Contents:

1. [Which APIs are connected, and do they work](#1-which-apis-are-connected-and-do-they-work)
2. [Fix first: things that are wrong in the app now](#2-fix-first-things-that-are-wrong-in-the-app-now)
3. [Server problems that block some features](#3-server-problems-that-block-some-features)
4. [What is missing, and how to build it](#4-what-is-missing-and-how-to-build-it)
5. [What not to build](#5-what-not-to-build)
6. [Order of work](#6-order-of-work)
7. [Appendix: every connected API](#appendix-every-connected-api)

All paths below start with `/api/v1`. "Permission" is the code the server asks for; the owner always has it.

---

## 1. Which APIs are connected, and do they work

Before section 4 was built, the app used **201 server calls**: 77 GET, 79 POST, 26 PUT, 17 DELETE, 2 PATCH. Six of them are new with the repairs of section 2. The full list is in the appendix.

| Check | Result |
|---|---|
| Does each call exist in the code of the live server? | Yes, all 201 |
| Does the live site answer the GET calls? (called without a login) | Yes, none is missing. Two answer openly, the others ask for a login, as they should |
| Do the fields match? (new calls for expenses, attendance, salary, recipes, stock and banquets, by reading both sides) | Yes, except the mistake in 2.6 |
| `flutter analyze` and the 21 tests | No issues, all pass |

What this does **not** prove: nothing was called with a login here, and no POST, PUT or DELETE was sent to the live site. `QA_BUG_REPORT_2026-12-31.md` did test the GET calls with a login (36 of 38 were OK).

Three addresses in the app have no server route. None of them breaks anything:

| Address | What happens |
|---|---|
| `GET /events` | The app falls back to asking every 4 seconds |
| `GET /app-config` | The app uses its built-in addresses |
| `POST /auth/totp-recovery/forgot-pin` | No screen uses it. `totpRecoveryForgotPin` can be deleted |

**Two entries of the older reports are out of date.** `GET /orders/qr/refunds-due` and `GET /settings/qr-orders-online` were 404 on 2026-12-31. Both are live now, so "QR Refunds Due" is no longer blocked.

---

## 2. Fix first: things that are wrong in the app now

All of this section is **done**, except the three notification checkboxes of 2.4.

### 2.1 The printed bill could show a wrong total, no dishes, or no bill number (Done)

**When:** a new dine-in order was saved with **Save & Print** or **EBill**. Takeaway orders with a discount had the same problem.

**Why:** `POST /orders` answers only `orderId` and `orderNumber`. Since `d4964ea`, `createOrder` (`lib/core/api/live_restro_api.dart:2400`) built the order from that short answer instead of reading the saved order back. Tax, discount and bill number were then missing, and that record was printed.

Simulated order: 2 dishes of ₹100, GST 5% + 5%.

| GST | Discount | Correct total | Printed before, refresh running | Printed before, no refresh |
|---|---|---|---|---|
| Included in price | 0 | 200 | 200, but tax 0 | 200 |
| Included in price | 20 | 178 | **200**, no discount | 178, **no dishes** |
| Added on top | 0 | 220 | **200**, no tax | 220, **no dishes** |
| Added on top | 20 | 198 | **200**, no tax, no discount | 198, **no dishes** |

In all eight cases the order number was printed instead of the bill number. The order saved on the server was always correct.

**What was changed:**

1. `createOrder` reads the saved order back (`_savedOrder`), for dine-in and for takeaway. This costs one extra GET per order.
2. The table list has no bill number, so every refresh removed it from the order, and the printer takes the order from that list. `AppState._withKnownItems` now keeps the number as long as the order has the same bill.

Checked with simulated orders: new, changed and refreshed orders, GST included and on top, with and without a discount. All print the right total, dishes and bill number.

### 2.2 The second payment of a banquet failed (Done)

`_showBanquetPaymentDialog` sent `payment_stage: 'balance'`. The server knows only `advance`, `remaining` and `settlement`, and answered 404 "Payment stage not found".

**What was changed:** as on the website, the dialog loads `GET /banquets/:id`, offers the stages that are still open, and fills in the amount that is left on the chosen stage.

### 2.3 "Create Backup Now" made no backup (Done)

The button only added a line to a list on the phone. The schedule text under it was fixed text.

**What was changed:** the button calls `POST /backup/create` and says "Backup created" only after the server has answered. The list and the schedule come from the server. Restore, delete and changing the schedule stay on the website.

### 2.4 Settings that look saved but are not (Done, except the checkboxes)

**Done:**

| Where | Call | Remarks |
|---|---|---|
| Settings → Restaurant Location | `PUT /restaurant/location` `{latitude, longitude, radiusMeters, enableRestriction}` | Sent only when something in this card was changed. Owner only. The card shows what the server has |
| Staff form → Geofence Login | `requireLocationRestriction` in `POST /staff` and `PUT /staff/:id` | |
| Staff form → Shift restrictions | `shiftEnabled`, `shiftStartTime`, `shiftEndTime`, `shiftDays` (`"Mon,Tue,…"`) in the same calls | The shift must end later than it starts. The server allows no shift over midnight |
| Staff form → tables | `assignedTableIds` (`[]` means all tables) in the same calls | |

The staff list has none of these limits. So the form loads `GET /staff/:id` before it opens, and does not open when that fails. Otherwise a save would remove limits that were set on the website.

**Done later, with section 4:**

| Where | What the user saw | What happened | Call now used |
|---|---|---|---|
| Settings → Change PIN | "Use Staff Edit to update PIN" | Nothing | `POST /auth/pin/change` `{old_pin, new_pin, new_pin_confirm}`, 4 digits |
| Settings → Logout All | Logs out | Only this phone | `POST /auth/devices/logout-all-others` `{current_device_id}`, then log out |
| Loyalty → Points Redeemed | Always 0 | Fixed text (`admin_operations_pages.dart:344`) | `GET /loyalty/stats` |

The allowed tables work at once: the live server checks them on every order.

**Location and shift hours take effect only after a server update** (section 3). This is also so on the website.

The app is ready for it. When the server answers a login with `LOCATION_RESTRICTION`, the app asks for the location of the phone and sends the login again with `latitude` and `longitude`. Staff without this limit are never asked. This uses the package `geolocator` and the location permission. Give these staff members the new app **before** `d0ba00cc` goes live, or they cannot log in with the app.

The three notification checkboxes do nothing on the website either. They are still in the app.

### 2.5 One slow GET can break a payment that is being sent (Done)

When a GET times out, `_resetClient()` (`live_restro_api.dart:914`) closes the connection that **all** requests share. A payment on its way at that moment fails on the phone, although the server may have saved it. Found by reading the code, not reproduced.

**Fix:** do not close the old client while other requests use it. Start a new client and let the old one finish.

### 2.6 GRN History shows the wrong number and no supplier (Done)

`stock_management_page.dart:285` reads `grn_number`, `supplier_name` and `vendor`. The server sends `invoice_number`, `supplier`, `invoice_date`, `total_amount` and `items_count`.

### 2.7 A new recipe has no ingredients (Done)

Recipe Builder creates an empty recipe, and there is no screen to add ingredients. Such a recipe takes nothing from stock and costs ₹0. See 4.4.

---

## 3. Server problems that block some features

These are in the live server, not in the app. Several are already fixed in the offline-app branch `production-offlineApp-bhavya`, but **not on the live site**. The owner has to decide when those fixes go live.

| Problem on the live server | Already fixed in | Do not build in the app until fixed |
|---|---|---|
| Changing the items of a banquet **deletes every payment already received** (`POST /banquets/:id/items/bulk-update`) | `211e3011` | Banquet item editing |
| Cancelling a banquet with a fee does not save the fee; refund and fee are mixed up | `09f98c2d` | Settle Cancellation Fee. The Cancel button the app already has is affected too |
| A loyalty discount is accepted when the customer has too few points, and points can be taken twice | `be892f29` | Redeeming points on a bill |
| Completing a stock count overwrites the sales made while counting | `808426a6` | Stock-take |
| Receiving a stock transfer adds the numbers as text (100.00 + 5 becomes 100.005), and a transfer can be received twice (`stockService.js:1164`) | Not fixed. The offline branch hides the Transfers tab | Stock transfers |
| The location limit and the shift hours of a staff member have no effect at login | `d0ba00cc` | Already built (2.4), but without effect until this is live |
| A security repair for the server. Ask the owner for the details | Yes, in the offline branch | **Goes live first, with or without the app** |

---

## 4. What is missing, and how to build it

**Built**, except the rows marked "Wait for section 3", redeeming loyalty points, and what the status at the top names.

Rules for all of it:

- Put each call in `live_restro_api.dart` next to its module, and use the existing `_getJson`, `_postJson`, `_extractList` and `_dataOf`.
- Keep the look of the page it goes into. Use the same cards, dialogs and `showAppToast`.
- Hide a button when `state.hasPermission(…)` says no. The server checks again in any case.
- For a call that moves money or stock, send a request key (`key: newRequestKey()`), so a repeated tap does not count twice.

Size: **S** = one dialog or a few fields, **M** = about one page.

### 4.1 Selling and payments

| Missing | Put it in the app | API | Permission | How | Size |
|---|---|---|---|---|---|
| **QR refunds due**: paid QR orders that were declined, money to be sent back | Badge and list in the pending QR orders dialog (`pending_orders_dialog.dart`) | `GET /orders/qr/refunds-due` → `order_id, order_number, customer_name, customer_phone, amount, upi_id, paid_at, refund_due_at, reason`<br>`POST /orders/:orderId/qr/refunded` | order editing | List with a "Mark as refunded" button. Answer 409 = a colleague already did it: reload | S |
| **BOGO on the order itself**: the app sends the offer as a flat discount, so the bill does not name the offer | `placeOrder` and edit order | `PUT /orders/:orderId/promotion` `{promotion_ids: [1,2]}`, `[]` removes them<br>`GET /orders/:orderId/promotion`<br>`POST /bogo-offers/preview-all` `{items, offer_ids}` | order editing | Save the offer before `POST /bills/generate/:orderId`, and take it out of `discount_amount`, or it is counted twice. Test with GST included and on top | M |
| **Redeem loyalty points** | Settle dialog (`settle_payment_dialog.dart`) | `GET /loyalty/customer/:phone`<br>`POST /loyalty/reserve-points` `{customer_phone, bill_id, points_to_redeem}`<br>`POST /loyalty/release-points/:billId`<br>Payment gets `loyalty_discount` and `loyalty_points_redeemed` | `payment.take` | Order: make the bill, reserve, pay. If reserving fails, stop the payment. If the user closes the dialog, release. **Wait for section 3** | M |
| **Repeat an order** | Order detail sheet | `POST /orders/:orderId/repeat` | `order.create` | One button | S |
| **Kitchen status per dish** | Kitchen screen | `PATCH /orders/item/:orderItemId` `{status, reason}` | kitchen status | Tap a dish on the card | S |
| **Collect part of a due bill** | Bills → Due | `GET /customers/due-payments` (connected)<br>`POST /customers/:billId/record-payment` `{amount, payment_method}` | `bill.settle` | Amount and method dialog. Methods: cash, upi, card, wallet, cheque, bank_transfer, online, other | S |

### 4.2 Banquets and expenses

| Missing | API | How | Size |
|---|---|---|---|
| Booking details and payment history | `GET /banquets/:id` → `banquet, items, payments` | Detail sheet. The app already loads this for the payment dialog | S |
| Edit a booking (date, time, guest, hall, notes) | `PUT /banquets/:id` `{event_date, event_time, guest_name, guest_phone, guest_email, party_size, event_title, location_address, notes}`. Fields left out stay as they are | Reuse `new_banquet_booking_page.dart` with the values filled in. Also add the event time: the app always sends 12:00 | S |
| Invoice | `GET /banquets/:id/invoice` | Print with the existing receipt printer | S |
| Settle the cancellation fee | `GET /banquets/:id/cancellation`<br>`POST /banquets/:id/settlement` `{payment_amount, payment_date, payment_method, reference_id, notes, is_final_settlement, waived_amount, waiver_reason, refund_mode, refund_amount, refund_method}` | **Wait for section 3** | M |
| Reports from the server instead of counted on the phone | `GET /banquets/reports/comprehensive?outlet_id&start_date&end_date&status` | Change the source of `banquet_reports_page.dart` | S |
| Expense filters | `GET /expenses?startDate&endDate&category_id&status&vendor&minAmount&maxAmount` | Date range, category and vendor above the list | S |
| Edit a draft expense | `PUT /expenses/:id` with the fields of `POST /expenses` | Reuse the create dialog | S |

Banquets need `settings.manage`. Expenses need `expense.view`, `expense.create` and `expense.approve`.

### 4.3 Settings, staff and security

| Missing | API | Permission | How | Size |
|---|---|---|---|---|
| Change the backup schedule | `PUT /backup/schedule/update` `{daily_enabled, daily_time, weekly_enabled, weekly_day, weekly_time, monthly_enabled, monthly_day, monthly_time, max_backups_to_keep, auto_cleanup_enabled}` | `backup.manage_schedule` | The list, the schedule text and the button work (2.3). Leave **restore** and delete to the website: one wrong tap on a phone overwrites the restaurant's data | S |
| New setup code for a staff member | `POST /staff/:staffId/regenerate-setup-code` | `staff.manage` | Button in the staff list, show it with `showStaffSetupCode` | S |
| Approve or reject a salary slip, and all slips of a month | `GET /attendance/salary/slips/:yearMonth`<br>`PUT /attendance/salary/slip/:staffId/:yearMonth/approve`<br>`PUT …/reject` `{reason}` | `staff.manage` | Month list in the Salary tab, with CSV from `csv_downloader.dart` | M |
| Unpaid salary when removing staff | `GET /staff/:staffId/open-salary` | `staff.manage` | Show it in the question before removing | S |
| Role templates | `GET /roles/templates` | `role.manage` | "Start from" list in the role form | S |
| WhatsApp on/off, test message | `GET /whatsapp/settings`, `PUT /whatsapp/enabled` `{enabled}`, `PUT /whatsapp/settings` `{include_review}`, `POST /whatsapp/test` | admin | Card in Settings | S |
| WhatsApp wallet balance | `GET /wallet`, `GET /wallet/transactions` | admin | Show balance and history. Recharging needs Razorpay: open the website for that | S |
| Which dishes a printer prints | `GET /printers/:id/items`, `PUT /printers/:id/items` `{item_ids, selected}` or `{category_id, selected}`, `PUT /printers/:id/mode` `{print_mode: 'complete' or 'category-wise'}` | `settings.manage` | Dialog from the printer card | M |
| Print a failed job again | `POST /printer-server/jobs/:jobId/retry` | `settings.manage` | Button next to Cancel | S |
| Change the order of categories, dishes and tables | `POST /admin/categories/:id/reorder` `{drop_before_category_id}`<br>`POST /admin/items/:id/reorder` `{drop_before_item_id}`<br>`POST /admin/tables/:id/reorder` `{zone_id, drop_before_table_id}` | `menu.edit`, `settings.manage` | `ReorderableListView` | M |
| History of one order | `GET /logs/order-audit-trail/:orderId` | `audit.view` | Button in the order detail sheet | S |
| Loyalty customers and points from the server | `GET /loyalty/customers`, `/loyalty/customer/:phone/transactions`, `/loyalty/stats` | `payment.take` | Replace the list the page builds from local orders | S |

### 4.4 Recipes and stock

View needs `inventory.view`, changes need `inventory.manage`. The unit list is the same everywhere: `kg g mg L ml cup tbsp tsp piece dozen pack box bag bundle carton bottle jar can tube`.

| Missing | API | How | Size |
|---|---|---|---|
| **Ingredients of a recipe** | `GET /recipes/:id/lines`, `POST /recipes/:id/lines` `{stock_item_id, quantity, unit, is_optional}`, `PUT /recipes/:id/lines/:lineId`, `DELETE …` | Open the editor right after "Create Recipe". All calls except `PUT` are already in the API file, unused | M |
| Edit portions and notes | `PUT /recipes/:id` `{yield_amount, prep_notes}` (connected, no screen) | Same editor | S |
| Recipe changes for sizes and add-ons | `GET` and `POST /recipes/:id/modifiers` `{modifier_name, modifier_type, price_delta}` | Second part of the editor. Types: `size_variant`, `add_on` | M |
| Food cost % of a dish | `GET /recipes/menu/:menuItemId/cost?sale_price=` | Line in the editor | S |
| **New stock item** | `POST /stock/items` `{name, base_unit, category, purchase_unit, purchase_to_base_factor, reorder_level, par_level, supplier, storage_location, is_perishable, shelf_life_days, wastage_factor}`. Needed: name and base_unit | Dialog in the Stock Items tab | S |
| **Receive goods (GRN)** | `POST /stock/grn` `{supplier, received_date, notes, line_items: [{stock_item_id or item_name, quantity_received, purchase_unit, unit_cost, batch_number, expiry_date}]}` | Form in the GRN tab. A new name in `item_name` creates the stock item | M |
| View, edit or delete a GRN | `GET /stock/grn/:id`, `PATCH /stock/grn/:id` (same fields and `edit_reason`), `DELETE /stock/grn/:id`, `GET /stock/grn/:id/history` | Detail sheet | M |
| Read a supplier's bill from a photo | `POST /stock/upload` (field `file`), then `POST /stock/process-grn-photo` `{photoPath}` | Fill the GRN form, and let the user check it before saving | M |
| **Adjust stock** | `POST /stock/adjust` `{stock_item_id, reason, quantity_adjusted, unit_cost, description}`, `GET /stock/adjust?reason&startDate&endDate` | Loss is a **negative** number. Reasons: `spoilage breakage theft free_meal sample inventory_correction other` | S |
| Use and forecast of an item | `GET /stock/items/:id/usage?from&to`, `/stock/items/:id/consumption`, `/stock/items/:id/recipes`, `/stock/items/:id/conversion-details` | Item detail page | M |
| Stock movements and expiry | `GET /stock/movements?stockItemId&type&startDate&endDate&limit`, `GET /stock/alerts/expiry?daysThreshold` | Lists in the Health tab | S |
| Stock-take | `POST /stock/stocktake/start` `{stocktake_date, notes}`, `POST /stock/stocktake/:id/count` `{stock_item_id, counted_quantity, user_notes}`, `GET /stock/stocktake/:id`, `POST /stock/stocktake/:id/complete` | **Wait for section 3** | M |

### 4.5 Reports

**Build one page, not thirty.** Nearly all missing reports have the same answer: `metrics` (a few totals) and one list of rows. Make one `ServerReportPage` that takes the report name, title, list name and columns. It shows the totals with `_KpiGrid`, the rows as a table, and the date boxes from `specialized_reports_pages.dart`. Then each report is one entry in `openReport` (`admin_modules.dart:176`).

Call: `GET /reports/<name>?startDate=YYYY-MM-DD&endDate=YYYY-MM-DD`. Permission `report.view`.

| Report | `<name>` | List in the answer | Extra filters |
|---|---|---|---|
| Date range | `date-range` | `dailyTrend`, `topItems` | `orderType`, `paymentMethod`, `staffId`, `categoryId`, `startTime`, `endTime` |
| Category-wise sales | `category-wise-sales` | `categories` | the same |
| Revenue per head | `people-average` | `days`, `groupSizes` | |
| Discounts | `discount-report` | `discounts` | `discountType` |
| Void bills | `void-bill-report` | `void_bills` | |
| KOT | `kot-report` | `kots` | `status`, `stationId` |
| Tax | `tax-report` | `tax_breakdown` | |
| CGST / SGST | `tax-breakdown` | `breakdown` | |
| GST by rate | `gst-rate-wise` | `breakdown` | |
| Taxable and exempt | `taxable-vs-exempt` | `breakdown` | |
| Daily sales summary | `daily-sales-summary` | `breakdown` | |
| Monthly sales summary | `monthly-sales-summary` | `breakdown` | `year` instead of the dates |
| Payment modes | `payment-mode-wise` | `breakdown` | `orderType` |
| Customer ledger | `customer-ledger` | `breakdown` | `status` |
| Sales register | `sales-register` | `breakdown` | `pageNumber`, `pageSize` (at most 500) |
| Receipt register | `receipt-register` | `breakdown` | `paymentMethod` |
| Profit and loss | `profit-loss` | `breakdown` | `period` |
| Inventory consumption | `inventory-consumption` | `consumed_items` | `rawMaterialId` |

These need a little more than the shared page:

| Report | API | Note |
|---|---|---|
| **Cashier closing (Z-report)** | `GET /reports/cashier-closing?date=`<br>`POST /reports/cashier-closing` `{date, openingCash, actualCash, notes}` | Saving also needs `payment.take`. Most useful report on a phone: build it first |
| GSTR-1 | `GET /reports/gstr1`, `/gstr1/validation`, `/gstr1/summary` | Show summary and mistakes. Files: `/gstr1/export/excel`, `/pdf`, `/json` (`report.export`) |
| Customer CRM | `GET /reports/customer-crm?search&loyalty&sortBy` | |
| Order types with Zomato and Swiggy | `GET /reports/order-types`, `/order-types/:type/details` | Replaces the count made on the phone |
| Stock value, low stock | `GET /stock/reports/stock-value`, `/stock/reports/low-stock?threshold` | `inventory.view` |
| Movements, GRN, adjustments | `GET /stock/reports/movements`, `/grn`, `/adjustments` | Uses `dateFrom` and `dateTo` |
| Cost of goods | `GET /cogs/theoretical`, `/actual`, `/variance`, `/waste`, `/waste-by-item`, `/food-cost-percentage`, `/food-cost-by-category` | `inventory.view`, uses `dateFrom` and `dateTo`. Useful only when recipes and GRN are filled in |
| CSV of the reports in the first table, and of cashier closing | `GET /reports/export/csv?reportType=<name>&…` | `report.export`. Save with `csv_downloader.dart` |

---

## 5. What not to build

| Item | Why |
|---|---|
| Super admin pages | For the LiveRestro team, not for restaurants |
| Print-bridge installers | For PCs. The app prints by itself |
| `/management/integrations` | "Coming soon" page on the website |
| Managers, Customers, Kitchen Stations, Online Orders, staff check-in | The pages exist on the website, but no menu leads to them |
| Restoring or deleting backups | Too risky on a phone |
| Stock transfers | Broken on the server (section 3) |
| Recharging the WhatsApp wallet | Needs a payment kit in the app. Open the website instead |

---

## 6. Order of work

Steps 1 to 6 are built and still have to be tried with a real login. The last row waits for the server.

Each step can be released by itself.

| Step | Work | Done when |
|---|---|---|
| **1. Repair** | Left over from section 2: Change PIN, Logout All, Points Redeemed and the checkboxes (2.4), 2.5, 2.6 | A PIN changed in the app works at the next login. GRN History shows number and supplier |
| **2. Money** | QR refunds due, part payment of a due bill, cashier closing, BOGO on the order | The same bill in the app and on the website shows the same offer, discount, tax and total |
| **3. Daily management** | Banquet details, edit and invoice; expense filters; salary slips | What is saved in the app shows on the website, and the other way round |
| **4. Stock** | Recipe ingredients, new stock item, GRN, adjustments, usage | Receive 10 kg, sell a dish with a recipe, and the stock falls by the recipe amount |
| **5. Reports** | The shared report page with the first table, then GSTR-1, stock and cost reports, CSV | Totals equal the website's for the same dates |
| **6. The rest** | Printer dishes, order of the menu, WhatsApp, wallet, loyalty lists, templates, history of an order | |
| **After the server fixes** | Loyalty points on a bill, banquet items and cancellation fee, stock-take | Section 3 is live |

Test everything that saves in a **test restaurant**, not in a real one.

---

## Appendix: every connected API

These are the 201 calls from before section 4 was built. The calls added since then are those in the tables of section 4.

| Module | Calls | Paths |
|---|---|---|
| `/admin` | 21 | **GET** `/dashboard/kpis`, `/dashboard/today-summary`, `/menu/items`, `/menu/items/:itemId/variants`, `/menu/variants`, `/tables`, `/zones`<br>**POST** `/menu/items`, `/menu/items/:itemId/variants`, `/menu/variants/bulk`, `/menu/variants/merge`, `/tables`, `/zones`<br>**PUT** `/menu/items/:id`, `/menu/items/:itemId/variants/:variantId`, `/tables/:id`, `/zones/:id`<br>**DELETE** `/menu/items/:id`, `/menu/items/:itemId/variants/:variantId`, `/tables/:id`, `/zones/:id` |
| `/attendance` | 8 | **GET** `/monthly/:yearMonth`, `/salary/advances`, `/salary/advances/:staffId`<br>**POST** `/mark`, `/salary/advances/:staffId`, `/salary/calculate`, `/salary/config`<br>**DELETE** `/salary/advances/:staffId/:advanceId` |
| `/audit-logs` | 1 | **GET** `/` |
| `/auth` | 23 | **GET** `/me`, `/outlets`<br>**POST** `/login`, `/login/identify`, `/login/set-new-pin`, `/logout`, `/refresh`, `/register/step-1-basic`, `/register/step-2-verify-otp`, `/register/step-3-enable-totp`, `/register/step-4-confirm-totp`, `/staff/login`, `/staff/login/pin`, `/staff/login/pin-new-device`, `/staff/login/totp`, `/staff/setup/complete`, `/staff/setup/enroll-totp`, `/staff/setup/identify`, `/totp-recovery/complete`, `/totp-recovery/generate-qr`, `/totp-recovery/request-otp`, `/totp-recovery/verify-otp`, `/verify-pin` |
| `/backup` | 3 | **GET** `/list`, `/schedule/get`<br>**POST** `/create` |
| `/banquets` | 6 | **GET** `/`, `/:id`<br>**POST** `/`, `/:id/cancel`, `/:id/payment`<br>**PUT** `/:id` |
| `/bills` | 7 | **GET** `/list/settled-today`<br>**POST** `/:billId/mark-as-due`, `/:billId/payment`, `/:billId/refund`, `/generate/:orderId`, `/order/:orderId/ebill`<br>**PUT** `/:billId` |
| `/bogo-offers` | 6 | **GET** `/`, `/active`<br>**POST** `/`<br>**PUT** `/:id`<br>**PATCH** `/:id/toggle`<br>**DELETE** `/:id` |
| `/company` | 5 | **GET** `/:restaurantId`, `/:restaurantId/tax-settings`<br>**PUT** `/:restaurantId`, `/:restaurantId/settings`, `/:restaurantId/tax-settings` |
| `/customers` | 2 | **GET** `/due-payments`, `/search/phone/:phonePrefix` |
| `/dashboard` | 1 | **GET** `/table-analytics` |
| `/expenses` | 9 | **GET** `/`, `/categories`<br>**POST** `/`, `/:id/approve`, `/:id/paid`, `/:id/reject`, `/categories`<br>**DELETE** `/:id`, `/categories/:id` |
| `/kitchen` | 3 | **GET** `/display`<br>**POST** `/silent-print`<br>**PUT** `/:kotId/status` |
| `/kots` | 1 | **GET** `/table/:tableId` |
| `/loyalty` | 3 | **GET** `/program`<br>**POST** `/earn`<br>**PUT** `/program` |
| `/master-dashboard` | 1 | **GET** `/metrics` |
| `/menu` | 13 | **GET** `/addons`, `/categories`, `/combos`, `/items`, `/items/:itemId/addons`<br>**POST** `/addons`, `/categories`, `/combos`<br>**PUT** `/addons/:addonId`, `/combos/:comboId`, `/items/:itemId/addons`<br>**DELETE** `/addons/:addonId`, `/combos/:comboId` |
| `/orders` | 33 | **GET** `/`, `/:orderId`, `/held`, `/held/:id`, `/qr/pending`, `/qr/pending/count`, `/recent/today`, `/search/by-number/:orderNumber`, `/staff/menu/items`, `/staff/tables`, `/table/:tableId`<br>**POST** `/`, `/:orderId/cancel`, `/:orderId/items/batch`, `/:orderId/log-action`, `/:orderId/merge-tables`, `/:orderId/qr/accept`, `/:orderId/qr/decline`, `/:orderId/silent-print-latest-kot`, `/:orderId/submit-kot`, `/:orderId/transfer-table`, `/held/:id/move`, `/held/:id/resume`, `/hold`, `/saveprint/takeaway`<br>**PUT** `/:orderId/bill-split`, `/:orderId/items/:orderItemId`, `/:orderId/people-count`, `/:orderId/saved-discount`, `/staff/table/:tableId`<br>**PATCH** `/:orderId/items/:orderItemId/notes`<br>**DELETE** `/:orderId/items/:orderItemId`, `/held/:id` |
| `/out-of-role` | 1 | **POST** `/step-up/verify-pin` |
| `/outlets` | 1 | **GET** `/linked-with-details` |
| `/printer-server` | 3 | **GET** `/jobs`, `/status`<br>**POST** `/jobs/:jobId/cancel` |
| `/printers` | 7 | **GET** `/`, `/installers`, `/token/auth`<br>**POST** `/`, `/:printerId/test`<br>**PUT** `/:printerId`<br>**DELETE** `/:printerId` |
| `/qr-codes` | 1 | **GET** `/customer-menu/all` |
| `/recipes` | 11 | **GET** `/`, `/:id`, `/:id/lines`, `/:id/modifiers`<br>**POST** `/`, `/:id/cost`, `/:id/lines`, `/:id/resolve/detailed`<br>**PUT** `/:id`<br>**DELETE** `/:id`, `/:recipeId/lines/:lineId` |
| `/reports` | 10 | **GET** `/bill-details`, `/cancelled-kots`, `/daily-sales`, `/date-range`, `/hourly-distribution`, `/modified-orders`, `/order-details`, `/payment-breakdown`, `/receipt-register`, `/staff-performance` |
| `/restaurant/location` | 1 | **PUT** `/` |
| `/roles` | 5 | **GET** `/`, `/:roleId`<br>**POST** `/`<br>**PUT** `/:roleId`<br>**DELETE** `/:roleId` |
| `/settings` | 2 | **GET** `/qr-orders-online`<br>**PUT** `/qr-orders-online` |
| `/staff` | 9 | **GET** `/`, `/:id`<br>**POST** `/`, `/:staffId/disable`, `/:staffId/enable`, `/:staffId/reset-pin`, `/:staffId/restore`<br>**PUT** `/:staffId`<br>**DELETE** `/:staffId` |
| `/stock` | 3 | **GET** `/dashboard/summary`, `/grn`, `/items` |
| `/whatsapp` | 1 | **GET** `/status` |
