"""Unit and integration tests for the LiveRestro SQLite backend."""

from __future__ import annotations

import json
import os
import shutil
import sqlite3
import sys
import tempfile
import threading
import unittest
from http.server import ThreadingHTTPServer
from pathlib import Path
from urllib.request import Request, urlopen

os.environ["LIVERESTRO_QUIET_LOGS"] = "1"

_BACKEND_DIR = Path(__file__).resolve().parent
if str(_BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(_BACKEND_DIR))

import db_queries as db  # noqa: E402
import server  # noqa: E402


class LiveRestroBackendTest(unittest.TestCase):
    """Spins up LiveRestroHandler against an isolated copy of liverestro.db."""

    @classmethod
    def setUpClass(cls) -> None:
        cls._tmpdir = tempfile.TemporaryDirectory()
        cls._temp_db = Path(cls._tmpdir.name) / "liverestro_test.db"
        source_db = _BACKEND_DIR / "liverestro.db"
        shutil.copy2(source_db, cls._temp_db)

        cls._orig_db_path = db.DB_PATH
        db.DB_PATH = cls._temp_db
        server.DB_PATH = cls._temp_db
        db.ensure_schema(cls._temp_db)

        cls._httpd = ThreadingHTTPServer(("127.0.0.1", 0), server.LiveRestroHandler)
        cls._port = cls._httpd.server_address[1]
        cls._thread = threading.Thread(target=cls._httpd.serve_forever, daemon=True)
        cls._thread.start()

    @classmethod
    def tearDownClass(cls) -> None:
        cls._httpd.shutdown()
        cls._httpd.server_close()
        db.DB_PATH = cls._orig_db_path
        server.DB_PATH = cls._orig_db_path
        cls._tmpdir.cleanup()

    def _request(self, method: str, path: str, payload: dict | None = None) -> tuple[int, dict]:
        data = json.dumps(payload).encode("utf-8") if payload is not None else None
        headers = {"Content-Type": "application/json"} if data is not None else {}
        req = Request(f"http://127.0.0.1:{self._port}{path}", data=data, headers=headers, method=method)
        with urlopen(req, timeout=10) as resp:
            return resp.status, json.loads(resp.read().decode("utf-8"))

    def test_wal_mode_and_busy_timeout(self) -> None:
        conn = db.get_conn(self._temp_db)
        try:
            mode = conn.execute("PRAGMA journal_mode").fetchone()[0]
            timeout = conn.execute("PRAGMA busy_timeout").fetchone()[0]
            self.assertEqual(str(mode).lower(), "wal")
            self.assertGreaterEqual(int(timeout), 5000)
        finally:
            conn.close()

    def test_menu_returns_all_items_without_limit_80(self) -> None:
        status, data = self._request("GET", "/api/menu?outlet_id=55")
        self.assertEqual(status, 200)
        items = data.get("items", [])
        self.assertGreater(len(items), 80, "Expected full catalog (>80 items), not truncated at 80")
        self.assertIn("id", items[0])
        self.assertIn("name", items[0])

    def test_order_variants_item_id_tax_rate_and_loyalty(self) -> None:
        _, tables_resp = self._request("GET", "/api/tables?outlet_id=55")
        free_table = next((t for t in tables_resp["tables"] if t["status"] == "available"), tables_resp["tables"][0])
        _, menu_resp = self._request("GET", "/api/menu?outlet_id=55")
        first_menu = menu_resp["items"][0]

        payload = {
            "outlet_id": 55,
            "order_type": "Dine-In",
            "table_id": free_table["id"],
            "table_name": free_table["name"],
            "action": "kot",
            "tax_rate": 0.12,
            "is_loyalty": True,
            "customer_name": "Priya Patel",
            "customer_phone": "9876543210",
            "items": [
                {
                    "item_id": first_menu["id"],
                    "name": first_menu["name"],
                    "quantity": 1,
                    "unit_price": 200.0,
                    "modifications": ["Extra Cheese"],
                    "special_instructions": "Less spicy",
                },
                {
                    "item_id": first_menu["id"],
                    "name": first_menu["name"],
                    "quantity": 2,
                    "unit_price": 200.0,
                    "modifications": [],
                    "special_instructions": "No onion",
                },
            ],
        }
        status, created_resp = self._request("POST", "/api/orders", payload)
        self.assertEqual(status, 201)
        order = created_resp["order"]
        self.assertTrue(order["is_loyalty"])
        self.assertEqual(len(order["items"]), 2, "Modified variants must remain distinct bill items")
        self.assertAlmostEqual(order["subtotal"], 600.0, places=2)
        self.assertAlmostEqual(order["tax"], 72.0, places=2)
        self.assertAlmostEqual(order["total"], 672.0, places=2)
        self.assertEqual(order["items"][0]["item_id"], first_menu["id"])

        # Update items with configurable 18% GST and verify DB FK item_id preserved
        bill_id_str = order["id"]
        upd_status, upd_resp = self._request(
            "POST",
            f"/api/bills/{bill_id_str}/items",
            {
                "tax_rate": 0.18,
                "is_loyalty": True,
                "items": [
                    {
                        "name": first_menu["name"],
                        "quantity": 1,
                        "unit_price": 200.0,
                        "modifications": ["Extra Cheese"],
                        "special_instructions": "Well done",
                    }
                ],
            },
        )
        self.assertEqual(upd_status, 200)
        self.assertTrue(upd_resp["ok"])
        _, orders_after = self._request("GET", "/api/orders?outlet_id=55&limit=10")
        updated_order = next(o for o in orders_after["orders"] if o["id"] == bill_id_str)
        self.assertAlmostEqual(updated_order["tax"], 36.0, places=2)
        self.assertAlmostEqual(updated_order["total"], 236.0, places=2)
        self.assertEqual(updated_order["items"][0]["item_id"], first_menu["id"])

        # Hold updates dashboard hold_tables, then settle frees the table
        h_status, _ = self._request("POST", f"/api/bills/{bill_id_str}/hold", {})
        self.assertEqual(h_status, 200)
        _, dash_held = self._request("GET", "/api/dashboard?outlet_id=55&filter=today")
        self.assertGreaterEqual(dash_held["floor_status"]["hold_tables"], 1)

        s_status, _ = self._request("POST", f"/api/bills/{bill_id_str}/settle", {"payment_method": "upi"})
        self.assertEqual(s_status, 200)

        _, tables_after = self._request("GET", "/api/tables?outlet_id=55")
        matched = next(t for t in tables_after["tables"] if t["id"] == free_table["id"])
        self.assertEqual(matched["status"], "available")

    def test_add_table_persists_in_tables_endpoint(self) -> None:
        status, resp = self._request(
            "POST",
            "/api/tables",
            {"outlet_id": 55, "table_name": "T-99", "zone": "ROOF TOP", "capacity": 6},
        )
        self.assertEqual(status, 201)
        self.assertTrue(resp["ok"])
        _, tables_resp = self._request("GET", "/api/tables?outlet_id=55")
        names = [t["short_name"] for t in tables_resp["tables"]]
        self.assertIn("T-99", names)

    def test_table_lifecycle_statuses_and_audit_events(self) -> None:
        _, tables_resp = self._request("GET", "/api/tables?outlet_id=55")
        tbl = next(t for t in tables_resp["tables"] if t["status"] == "available")

        # KOT -> running_kot
        _, kot_resp = self._request(
            "POST",
            "/api/orders",
            {
                "outlet_id": 55,
                "table_id": tbl["id"],
                "table_name": tbl["name"],
                "action": "kot",
                "items": [{"name": "Masala Papad", "quantity": 2, "unit_price": 49.0}],
            },
        )
        order = kot_resp["order"]
        self.assertTrue(order["kot_sent"])
        _, t1 = self._request("GET", "/api/tables?outlet_id=55")
        self.assertEqual(next(x for x in t1["tables"] if x["id"] == tbl["id"])["status"], "running_kot")

        # Save -> saved (Blue) + record Cancelled KOT decrease audit
        self._request(
            "POST",
            f"/api/bills/{order['id']}/items",
            {
                "action": "save",
                "items": [{"name": "Masala Papad", "quantity": 1, "unit_price": 49.0}],
                "audit_events": [
                    {
                        "order_ref": order["id"],
                        "bill_number": order["bill_number"],
                        "table_name": tbl["name"],
                        "event_type": "kot_cancelled",
                        "item_name": "Masala Papad",
                        "old_qty": 2,
                        "new_qty": 1,
                        "unit_price": 49.0,
                        "removed_amount": 49.0,
                        "reason": "Customer cancelled",
                    }
                ],
            },
        )
        _, t2 = self._request("GET", "/api/tables?outlet_id=55")
        self.assertEqual(next(x for x in t2["tables"] if x["id"] == tbl["id"])["status"], "saved")

        # Incremental KOT -> sends ONLY newly added item in kot_items while keeping full bill items
        self._request(
            "POST",
            f"/api/bills/{order['id']}/items",
            {
                "action": "kot",
                "items": [
                    {"name": "Masala Papad", "quantity": 1, "unit_price": 49.0},
                    {"name": "Butter Naan", "quantity": 2, "unit_price": 45.0},
                ],
                "kot_items": [
                    {"name": "Butter Naan", "quantity": 2, "unit_price": 45.0},
                ],
            },
        )
        _, orders_kot = self._request("GET", "/api/orders?outlet_id=55&limit=10")
        updated_kot_order = next(o for o in orders_kot["orders"] if o["id"] == order["id"])
        self.assertEqual(len(updated_kot_order["items"]), 2)
        self.assertEqual(len(updated_kot_order["kot_items"]), 1)
        self.assertEqual(updated_kot_order["kot_items"][0]["name"], "Butter Naan")
        self.assertEqual(updated_kot_order["kot_items"][0]["quantity"], 2)
        self.assertEqual(len(updated_kot_order["kots"]), 2)
        self.assertEqual(updated_kot_order["kots"][0]["kot_number"], "KOT #1")
        self.assertEqual(updated_kot_order["kots"][1]["kot_number"], "KOT #2")

        # Print driver preview endpoint formats both KOT and Tax Invoice cleanly
        p_status, p_resp = self._request(
            "POST",
            "/api/print",
            {
                "mode": "preview",
                "job_type": "kot",
                "restaurant_name": "LiveRestro",
                "paper_width": 80,
                "order": updated_kot_order,
                "items": updated_kot_order["kot_items"],
            },
        )
        self.assertEqual(p_status, 200)
        self.assertTrue(p_resp["ok"])
        self.assertIn("Butter Naan", p_resp["text"])
        self.assertNotIn("Masala Papad", p_resp["text"])

        # Silent archive print on server (zero OS dialog)
        sa_status, sa_resp = self._request(
            "POST",
            "/api/print",
            {
                "mode": "silent_archive",
                "job_type": "bill",
                "restaurant_name": "LiveRestro",
                "paper_width": 80,
                "order": {
                    "bill_number": "BILL-SILENT-1",
                    "table_name": "Table 4",
                    "customer_name": "Meet",
                    "subtotal": 100.0,
                    "discount": 0.0,
                    "tax": 5.0,
                    "total": 105.0,
                    "payment_method": "cash",
                },
                "items": [{"name": "Masala Dosa", "quantity": 1, "unit_price": 100.0}],
            },
        )
        self.assertEqual(sa_status, 200)
        self.assertTrue(sa_resp["ok"])
        self.assertEqual(sa_resp["mode"], "silent_archive")
        archived = Path(sa_resp["file"])
        self.assertTrue(archived.exists())
        archived.unlink(missing_ok=True)

        # Save & Print -> bill_requested (Green)
        self._request(
            "POST",
            f"/api/bills/{order['id']}/items",
            {
                "action": "save_print",
                "items": [
                    {"name": "Masala Papad", "quantity": 1, "unit_price": 49.0},
                    {"name": "Butter Naan", "quantity": 2, "unit_price": 45.0},
                ],
            },
        )
        _, t3 = self._request("GET", "/api/tables?outlet_id=55")
        self.assertEqual(next(x for x in t3["tables"] if x["id"] == tbl["id"])["status"], "bill_requested")

        # Dashboard cancelled_kot reflects -49.0
        _, dash = self._request("GET", "/api/dashboard?outlet_id=55&filter=today")
        self.assertGreaterEqual(dash["cancelled_kot"]["orders_count"], 1)
        self.assertGreaterEqual(dash["cancelled_kot"]["removed_amount"], 49.0)

        # Settle -> available (White)
        self._request("POST", f"/api/bills/{order['id']}/settle", {"payment_method": "cash"})
        _, t4 = self._request("GET", "/api/tables?outlet_id=55")
        self.assertEqual(next(x for x in t4["tables"] if x["id"] == tbl["id"])["status"], "available")

    def test_settle_closes_older_orphans_and_validates_outlet_table_id(self) -> None:
        _, tables_resp = self._request("GET", "/api/tables?outlet_id=79")
        target_tbl = next(t for t in tables_resp["tables"] if t["status"] == "available")

        # 1. Passing an out-of-outlet fallback table_id (2 != outlet 79) must map to outlet 79's table by name
        st1, older = self._request(
            "POST",
            "/api/orders",
            {
                "outlet_id": 79,
                "order_type": "Dine-In",
                "table_id": 2,
                "table_name": target_tbl["name"],
                "action": "kot",
                "items": [{"name": "Paneer Tikka", "quantity": 1, "unit_price": 320.0}],
            },
        )
        self.assertEqual(st1, 201)
        older_id = older["order"]["id"]

        # 2. Place a newer bill on the same table, then settle the newer bill -> older orphan must NOT resurface!
        st2, newer = self._request(
            "POST",
            "/api/orders",
            {
                "outlet_id": 79,
                "order_type": "Dine-In",
                "table_id": target_tbl["id"],
                "table_name": target_tbl["name"],
                "action": "save_print",
                "items": [{"name": "Veg Biryani", "quantity": 1, "unit_price": 310.0}],
            },
        )
        self.assertEqual(st2, 201)
        newer_id = newer["order"]["id"]
        self.assertNotEqual(older_id, newer_id)

        self._request("POST", f"/api/bills/{newer_id}/settle", {"payment_method": "upi"})
        _, after_tbls = self._request("GET", "/api/tables?outlet_id=79")
        settled_tbl = next(t for t in after_tbls["tables"] if t["id"] == target_tbl["id"])
        self.assertEqual(settled_tbl["status"], "available")
        self.assertIsNone(settled_tbl["active_order_id"])

        # Settled bill should show kitchen_status == 'completed' even when settled straight from save_print
        _, ord_resp = self._request("GET", "/api/orders?outlet_id=79")
        settled_rec = next(o for o in ord_resp["orders"] if o["id"] == newer_id)
        self.assertEqual(settled_rec["kitchen_status"], "completed")

    def test_v1_website_api_routes_and_manifest(self) -> None:
        # 1. /health and /api/v1/app-config expose manifest
        h_status, h_resp = self._request("GET", "/health")
        self.assertEqual(h_status, 200)
        self.assertTrue(h_resp["ok"])
        self.assertIn("endpoints", h_resp)

        cfg_status, cfg_resp = self._request("GET", "/api/v1/app-config")
        self.assertEqual(cfg_status, 200)
        self.assertEqual(cfg_resp["endpoints"]["orders"], "/api/v1/orders")

        # 2. v1 menu, categories, tables, zones, dashboard, outlets
        _, outlets_resp = self._request("GET", "/api/v1/auth/outlets")
        self.assertGreater(len(outlets_resp["outlets"]), 0)
        _, menu_resp = self._request("GET", "/api/v1/menu/items?outlet_id=55")
        self.assertGreater(len(menu_resp["items"]), 80)
        _, cats_resp = self._request("GET", "/api/v1/menu/categories?outlet_id=55")
        self.assertIn("categories", cats_resp)
        _, tbl_resp = self._request("GET", "/api/v1/tables?outlet_id=55")
        free_tbl = next(t for t in tbl_resp["tables"] if t["status"] == "available")

        # 3. Create order via POST /api/v1/orders, update via PUT /api/v1/bills/{id},
        #    kitchen status via PUT /api/v1/kitchen/{id}/status, hold & settle via v1 routes
        st, created = self._request(
            "POST",
            "/api/v1/orders",
            {
                "outlet_id": 55,
                "order_type": "dineIn",
                "table_id": free_tbl["id"],
                "table_name": free_tbl["name"],
                "action": "kot",
                "items": [{"name": "Masala Papad", "quantity": 2, "unit_price": 49.0}],
            },
        )
        self.assertEqual(st, 201)
        numeric_bill_id = str(created["order"]["bill_id"])

        put_st, _ = self._request(
            "PUT",
            f"/api/v1/bills/{numeric_bill_id}",
            {
                "action": "kot",
                "items": [{"name": "Masala Papad", "quantity": 3, "unit_price": 49.0}],
            },
        )
        self.assertEqual(put_st, 200)

        k_st, k_resp = self._request(
            "PUT",
            f"/api/v1/kitchen/{numeric_bill_id}/status",
            {"status": "cooking"},
        )
        self.assertEqual(k_st, 200)
        self.assertEqual(k_resp["status"], "cooking")

        due_st, _ = self._request("POST", f"/api/v1/bills/{numeric_bill_id}/mark-as-due", {})
        self.assertEqual(due_st, 200)

        pay_st, pay_resp = self._request(
            "POST",
            f"/api/v1/bills/{numeric_bill_id}/payment",
            {"payment_method": "card"},
        )
        self.assertEqual(pay_st, 200)
        self.assertEqual(pay_resp["payment_method"], "card")

        # 4. Store status via PUT /api/v1/company/{id}/settings
        s_st, s_resp = self._request(
            "PUT",
            "/api/v1/company/55/settings",
            {"is_online": False},
        )
        self.assertEqual(s_st, 200)
        self.assertFalse(s_resp["is_online"])
        self._request("PUT", "/api/v1/company/55/settings", {"is_online": True})

    def test_all_manifest_get_routes_and_settle_idempotency(self) -> None:
        get_paths = [
            "/api/v1/auth/me",
            "/api/v1/admin/dashboard/revenue?outlet_id=55",
            "/api/v1/dashboard/table-analytics?outlet_id=55",
            "/api/v1/reports/payment-breakdown?outlet_id=55",
            "/api/v1/reports/modified-orders?outlet_id=55",
            "/api/v1/reports/cancelled-kots?outlet_id=55",
            "/api/v1/bills/list/settled-today?outlet_id=55",
            "/api/v1/orders/held?outlet_id=55",
            "/api/v1/company/55/settings",
        ]
        for path in get_paths:
            st, body = self._request("GET", path)
            self.assertEqual(st, 200, f"Expected 200 for {path}, got {st}: {body}")
            self.assertTrue(body.get("ok"), f"Expected ok=True for {path}")

        # Verify price fallback when unit_price is omitted & double-settle idempotency
        c_st, c_resp = self._request(
            "POST",
            "/api/v1/orders",
            {
                "outlet_id": 55,
                "order_type": "pickup",
                "customer_name": "Consistency Check",
                "customer_phone": "9876543210",
                "items": [{"name": "Idli", "quantity": 2, "price": 50.0}],
                "action": "save",
            },
        )
        self.assertEqual(c_st, 201)
        order = c_resp["order"]
        self.assertEqual(order["subtotal"], 100.0)

        s1_st, s1_resp = self._request(
            "POST",
            f"/api/v1/bills/{order['bill_id']}/payment",
            {"payment_method": "upi"},
        )
        self.assertEqual(s1_st, 200)
        self.assertFalse(s1_resp.get("already_settled", False))

        s2_st, s2_resp = self._request(
            "POST",
            f"/api/v1/bills/{order['bill_id']}/payment",
            {"payment_method": "upi"},
        )
        self.assertEqual(s2_st, 200)
        self.assertTrue(s2_resp.get("already_settled", False))

    def test_merge_and_shift_tables(self) -> None:
        _, tbls_resp = self._request("GET", "/api/v1/tables?outlet_id=79")
        tables = tbls_resp["tables"]
        t1, t2, t3 = tables[0], tables[1], tables[2]

        # Create KOT orders on t1 and t2
        st1, _ = self._request(
            "POST",
            "/api/v1/orders",
            {
                "outlet_id": 79,
                "table_id": t1["id"],
                "table_name": t1["name"],
                "order_type": "dine_in",
                "items": [{"name": "Masala Papad", "quantity": 1, "price": 50.0}],
                "action": "kot",
            },
        )
        self.assertEqual(st1, 201)
        st2, _ = self._request(
            "POST",
            "/api/v1/orders",
            {
                "outlet_id": 79,
                "table_id": t2["id"],
                "table_name": t2["name"],
                "order_type": "dine_in",
                "items": [{"name": "Paneer Tikka", "quantity": 1, "price": 200.0}],
                "action": "kot",
            },
        )
        self.assertEqual(st2, 201)

        # Merge t1 into t2
        mst, mresp = self._request(
            "POST",
            "/api/v1/tables/merge",
            {"source_table_ids": [t1["id"]], "target_table_id": t2["id"]},
        )
        self.assertEqual(mst, 200)
        self.assertTrue(mresp.get("ok"))

        # Shift t2 into t3
        sst, sresp = self._request(
            "POST",
            "/api/v1/tables/shift",
            {"source_table_id": t2["id"], "target_table_id": t3["id"]},
        )
        self.assertEqual(sst, 200)
        self.assertTrue(sresp.get("ok"))


if __name__ == "__main__":
    unittest.main()
