# Pending fixes

Written on 2027-01-01, after the features of [WEB_PARITY_PLAN.md](WEB_PARITY_PLAN.md) were built.

The app has no open fix that stops daily work. Most of what is pending is on the **server** (`pos-api`), and some app features wait for it. "Live server" here is commit `1696d3b9` of 2026-12-31.

Paths start with `/api/v1`. File names without a folder are in `pos-api/src`.

---

## 1. Server fixes that are ready, but not live

These are already repaired in the branch `production-offlineApp-bhavya`. They need to go live. After that, the app feature in the last column can be built.

| What is wrong on the live server | Repaired in | What the app gets then |
|---|---|---|
| Changing the items of a banquet deletes the payments already received | `211e3011` | Edit the items of a banquet |
| Cancelling a banquet with a fee does not save the fee, and mixes up fee and refund. **The Cancel button that is already in the app has this problem too** | `09f98c2d` | Settle the cancellation fee |
| A loyalty discount is accepted when the customer has too few points, and points can be taken twice | `be892f29` | Use loyalty points on a bill |
| Completing a stock count overwrites the sales made while counting | `808426a6` | Stock-take |
| The location limit and the shift hours of a staff member have no effect at login | `d0ba00cc` | Already in the app. Give these staff members the new app **before** this goes live, or they cannot log in |

There is also a security repair for the server that should go live **first**. The details are with the owner, because this repository is public.

---

## 2. Server fixes that still have to be made

| # | What is wrong | Where | How to fix | Also in the offline-app branch |
|---|---|---|---|---|
| 1 | Editing a draft expense always fails | `routes/expenses.js:328` calls `updateExpense(RestroID, id, {...})`, but `services/expenseService.js:343` expects `(RestroID, userId, expenseId, updates)` | Pass the user id as the second value | Yes |
| 2 | The list of banquets shows too much money received: each payment is counted once per item of the banquet | `routes/banquets.js:301` joins items and payments in one query | Add up the payments in a subquery. **Then also remove the division in the app**, see section 3 | Yes |
| 3 | Changing the amount of a banquet does not change its payment stages | `PUT /banquets/:id` in `routes/banquets.js` | Work out the open stages again from the new amount | Not checked |
| 4 | Moving a category or a dish **up** does nothing | `routes/admin.js:2179` and `:2256`: the id from the address is text and is compared with a number, so the moved row stays in the list twice | `Number(req.params.id)`. The app does not need it: it saves the order in another way | Yes |
| 5 | Changing the order of tables: the first table loses its place | `routes/admin.js:1510`: place 0 is read as "has no place yet" | Use only `null` for "no place yet" | Yes, partly |
| 6 | A new setup code for a staff member is refused at the first login | `services/staffService.js:888` writes the code to `users`, but the login reads `staff_invitations` (`services/staffProvisioningService.js:150`) | Write the new code and its end date to `staff_invitations` too | Yes |
| 7 | Receiving a stock transfer adds the numbers as text: 100.00 + 5 becomes 100.005 | `services/stockService.js:1164` | `Number(...)` around both values. Also refuse a transfer that was already received | Yes |
| 8 | Editing goods received (GRN) does not change the batches, so expiry dates can be wrong | `updateGRN` in `services/stockService.js:1240` | Change the batches together with the lines | Not checked |
| 9 | Reading a supplier bill from a photo adds unknown items to the stock at once, also when the user cancels | `routes/stock.js:214` | Only return the new names. Saving the GRN already creates them | Not checked |
| 10 | Recipe "modifiers" (sizes, add-ons) have no ingredients and cannot be changed or deleted. The website adds them again at every save | `routes/recipes.js:361` | Decide if they are needed. If yes, they need ingredients and routes to edit and delete | Yes |

What the app does until then: it shows the existing setup code (6), has no button for the order of tables (5), and leaves out transfers (7) and modifiers (10). An expense can be edited once 1 is live; until then the app shows an error.

---

## 3. Small things in the app

| What | Where | What to do |
|---|---|---|
| Three notification checkboxes in Settings do nothing. They do nothing on the website either | `lib/features/admin/admin_operations_pages.dart:2809` | Remove them, or build the notifications on the server first |
| "Attach receipt" on an expense saves only the file name, not the picture | Expense form | Needs an upload on the server |
| Two BOGO offers on the same dish are both counted in the amount shown **before** the bill is made. The bill itself is right | `lib/features/orders/new_order_screen.dart` | Count a dish for one offer only |
| The list of settled bills does not show an offer discount until the bill is opened | Bills screen | Show it when the list of the server has it |
| The amount received of a banquet is divided by its number of items, to make up for server fix 2 | `lib/core/api/live_restro_api.dart:3938` | **Remove this on the same day that fix 2 goes live**, or the amounts become too small |
| The Date Range Report can be filtered by order type and payment, not by staff, category and time | `lib/features/admin/server_reports.dart` | Add when somebody needs it |

---

## 4. Not tried yet on a real phone

The code was checked with made-up data only, never with a real login, phone or printer. Please try in a **test restaurant**, not in a real one:

1. **Cashier Closing:** save a cash count, and compare the amounts with the website.
2. **Goods Received:** add one, and check that the stock goes up. Then delete it, and check that it goes down again.
3. **Recipe:** add an ingredient, sell the dish, and check that the stock falls by that amount.
4. **Saving a file:** a report as CSV and GSTR-1 as Excel must be in Downloads.
5. **Bill from a photo:** choose a clear photo, and compare every line before saving.
6. **Printing:** the banquet invoice, and a printer set to "Item Wise KOT".
7. **Change PIN** and **Logout All:** log in again on both phones.
