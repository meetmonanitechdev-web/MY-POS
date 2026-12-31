# LiveRestro POS — Full Emulator & Live Web Crosscheck Report

- **Date:** 2026-12-31
- **Flutter Branch / Commit:** `fix/api-mapping` (`912f5de`)
- **Emulator:** `Medium_Phone_API_37.0` (`1080×2400`) · Package `com.liverestro.live_restro`
- **Live Server:** `https://pos.liverestro.com` · Account: `Meet Monani` (`RestroID: 135`, `Super Sales`)
- **Mode:** Strictly read-only (no live orders created, edited, deleted, settled, or printed)

---

## 1. Bugs & Errors Found in the Flutter App

| # | Severity | Screen / File | Bug / Error |
|---|---|---|---|
| **1** | **High** | Kitchen Display (`kitchen_screen.dart` / `app_state.dart`) | Live API `/api/v1/kitchen/display` reports **`stats.preparing = 1`**, and the web `/kds` shows **`1` ticket in Cooking**. Our app's **Cooking** tab shows **`"No tickets in Cooking right now."`** (and no count badge on the `Cooking` tab). |
| **2** | **High** | Live API Client (`live_restro_api.dart:3650, 4177`) | Calls **`GET /api/v1/settings/qr-orders-online`**, which returns **`HTTP 404 Not Found`** on live `https://pos.liverestro.com`. |
| **3** | **Medium** | Dashboard → Floor Status (`dashboard_screen.dart` / `app_state.dart`) | Shows `Available: 13/16`, `Bill Requested: 0`, `Occupied: 3`, `Occupancy: 19%`. Disagrees with live `/dashboard` (`12/15`, `Bill Requested: 1`, `Occupied: 2`, `Expecting Vacant: 1`, `13%`) AND with our own Table View (`Table - 2` green `bill_requested`, `Table - 3` & `4` yellow `running_kot`). |
| **4** | **Medium** | Table View (`table_view_section.dart`) | Available tables (`Table - 1`, `Table - 5`, Roof Top) are missing the **dashed grey border** (`1.5px dashed #BBBBBB`) seen on `pos.liverestro.com/tables-select`. *(Branch `fix/api-mapping` did not include the `_DashedBorderPainter` from the local pass.)* |
| **5** | **Medium** | Live API Client (`live_restro_api.dart:52, 68, 69`) | `ApiEndpointConfig` defaults still point to old paths (`/api/v1/admin/dashboard/revenue`, `/api/v1/tables`, `/api/v1/zones`). While specific methods override them to `/reports/date-range`, `/admin/tables`, and `/admin/zones`, leaving stale defaults risks future regressions. |
| **6** | **Low** | Dashboard filter pills (`dashboard_screen.dart`) | On `1080×2400` phone width, top pills truncate to `"Today's Overv..."` and `"Advance F..."`. |
| **7** | **Low** | Kitchen Display item text (`kitchen_screen.dart`) | Item names from live DB with leading spaces render double spaces (e.g. `1x  Spaghetti Carbonara`). Should `.trim()` item names before display. |
| **8** | **Low** | `Bills -> Recent` | Shows `"1 items"` (should pluralize cleanly: `"1 item"`). |

---

## 2. Bugs & Errors Found on `pos.liverestro.com` (Server / Web POS Side)

| # | Severity | Endpoint / Page | Bug / Error |
|---|---|---|---|
| **1** | **High** | `GET /api/v1/settings/qr-orders-online` | Returns **`HTTP 404 Not Found`** on live server (documented in the API guide as replacement for `is_online` in company settings). |
| **2** | **High** | `GET /api/v1/orders/qr/refunds-due` | Returns **`HTTP 404 Not Found`** on live server. |
| **3** | **High** | `GET /management/printers` | Returns **`HTTP 404` ("404 Page Not Found")**. Actual route is `/management/printer-settings`. |
| **4** | **Medium** | `Ac Hall / Table - 2` (`id: 13645`) | Stuck in **`table_status: "bill_requested"`** (green) with **`order_id: null`, `order_total: "0.00"`, `bill_id: 0`**, no timer. Both web POS and Flutter app render a green card with a Settle icon and no order. |
| **5** | **Medium** | `GET /api/v1/orders/staff/zones?outlet_id=135` | Returns **`zones: []` (0 zones)** even though `GET /api/v1/admin/zones?RestroID=135` returns **3 zones**. |
| **6** | **Medium** | `/dashboard/settled-bills` vs `/dashboard` | Reports **`14` bills settled** today with shifted bill numbers vs `/orders/recent` (e.g. Settled `#42` = `₹1347` vs Recent `#41` = `₹1347`), while `/dashboard` reports only **`11` Total Orders**. |
| **7** | **Medium** | `/dashboard` Floor Status | Reports `12/15` available (implying `3` busy), yet `Occupied (2) + Bill Requested (1) + Expecting Vacant (1) = 4`. |
| **8** | **Low** | `/kds` (web) | Header says **`15 Active`** because it counts `Completed (11)` as active; cards `#36/#37/#38` show `0s elapsed`. *(Our Flutter app correctly shows `3 Active` and real timers `11m 45s` / `12m 12s`.)* |
| **9** | **Low** | `/tables-select` (web) | `Roof Top / Table - 1` sorts **last** (after `Table - 10`) instead of first. |
| **10** | **Low** | `/dashboard` Top 10 Selling Items | Displays first 10 Fast Food + Gujarati items instead of highest-quantity items (omits `Spaghetti Carbonara` 9 sold and `Lasagna` 8 sold). |
| **11** | **Low** | `/management/menu` & `/management/tables` | Raw `0` rendered in item badges; star overlaps `"Food"` placeholder; titles/columns clip at `1440px` (`"Menu M..."`, `"Zone & Ta..."`, `Actions` overflow). |
| **12** | **Low** | `/orders/recent` | Table name missing on top order cards; Order `#39` duplicates modifier strings. |
| **13** | **Low** | `/auth/login` unauthenticated | Triggers `GET /api/v1/auth/outlets` → **`HTTP 401`** before login. |

---

## 3. Verified Working & Exact Matches (Emulator vs Live Web POS)

- **Login (`8128010202` / `4561`):** Logged straight in on fresh emulator (`Meet Monani`, `RestroID: 135`, `Super Sales`).
- **Live API GET Audit:** **36/38** endpoints returned **`HTTP 200 OK`** (only the 2 server `404`s listed above failed).
- **Dashboard Sales Metrics:** `₹34,763.00`, `11` orders, `Dine-In: ₹34,763.00`, `Pickup: ₹0.00`, `Delivery: ₹0.00`, `Discount: ₹0.00` — **100% match**.
- **Dashboard Payment Methods:** `Cash ₹8,591.00 (5)`, `UPI ₹1,946.00 (1)`, `Card ₹14,083.00 (4)`, `Online/Other ₹10,143.00 (1)` — **100% match**.
- **Table View Running Amounts:** `Table - 3` **`₹394`**, `Table - 4` **`₹394`** — **100% match** with `pos.liverestro.com/tables-select` (GST-inclusive fix `912f5de` confirmed).
- **Settled Bills:** `#41` Cash `₹2,395.00` (`Ac Hall/Table - 5`), `#42` Card `₹1,347.00` (`Roof Top/Table - 3`), `#36` UPI `₹1,946.00` (`Ac Hall/Table - 1`) — **100% match**.
- **Android Runtime Stability:** **0 Flutter exceptions / 0 FATAL crashes** in `logcat` across Dashboard, Payment Methods, Floor Status, Bills (Recent & Settled), Table View, and Kitchen Display.
