"""LiveRestro REST API & SSE HTTP server backed by SQLite."""

from __future__ import annotations

import json
import os
import socket
import sqlite3
import subprocess
import sys
import threading
import time
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

# Support running as `python backend/server.py` or importing as `backend.server`
_HERE = Path(__file__).resolve().parent
if str(_HERE) not in sys.path:
    sys.path.insert(0, str(_HERE))

import db_queries as db  # noqa: E402
from pdf_bill import generate_bill_pdf_bytes  # noqa: E402
from whatsapp_service import send_pdf_via_whatsapp_cloud_api  # noqa: E402
from db_queries import (  # noqa: E402
    DB_PATH,
    ensure_schema,
    get_conn,
    normalize_payment,
    now_str,
    outlet_clause,
    query_dashboard,
    query_menu,
    query_orders,
    query_tables,
    record_audit_events,
    refresh_table_state,
    resolve_item_id,
)


class _EventBus:
    """Thread-safe broadcast bus notifying SSE clients on DB/order changes."""

    def __init__(self) -> None:
        self._cond = threading.Condition()
        self.revision = 1
        self.last_event: dict = {
            "revision": 1,
            "reason": "connected",
            "message": "Connected to live updates",
            "time": datetime.now().strftime("%H:%M:%S"),
        }

    def notify(self, reason: str, message: str) -> None:
        with self._cond:
            self.revision += 1
            self.last_event = {
                "revision": self.revision,
                "reason": reason,
                "message": message,
                "time": datetime.now().strftime("%H:%M:%S"),
            }
            self._cond.notify_all()

    def wait_after(self, seen_rev: int, timeout: float = 15.0) -> dict | None:
        with self._cond:
            if self.revision == seen_rev:
                self._cond.wait(timeout=timeout)
            if self.revision != seen_rev:
                return dict(self.last_event)
            return None


EVENT_BUS = _EventBus()


def start_db_watcher() -> None:
    """Detects external writes to liverestro.db every 0.5s and pushes SSE."""

    def _watch() -> None:
        conn: sqlite3.Connection | None = None
        last_ver: int | None = None
        last_max_order: int | None = None
        last_max_bill: int | None = None
        last_rev_seen = EVENT_BUS.revision
        while True:
            time.sleep(0.5)
            try:
                if not db.DB_PATH.exists():
                    continue
                if conn is None:
                    conn = sqlite3.connect(str(db.DB_PATH), timeout=5.0, check_same_thread=False)
                ver = conn.execute("PRAGMA data_version").fetchone()[0]
                max_o = conn.execute("SELECT COALESCE(MAX(order_id), 0) FROM orders").fetchone()[0]
                max_b = conn.execute("SELECT COALESCE(MAX(bill_id), 0) FROM bills").fetchone()[0]
                if last_ver is None:
                    last_ver = ver
                    last_max_order = max_o
                    last_max_bill = max_b
                    continue
                if ver != last_ver or max_o != last_max_order or max_b != last_max_bill:
                    if EVENT_BUS.revision == last_rev_seen:
                        if max_o > (last_max_order or 0):
                            reason = "new_order"
                            msg = "New order detected in LiveRestro database"
                        elif max_b > (last_max_bill or 0):
                            reason = "new_bill"
                            msg = "New bill detected in LiveRestro database"
                        else:
                            reason = "db_updated"
                            msg = "LiveRestro database updated"
                        EVENT_BUS.notify(reason, msg)
                    last_ver = ver
                    last_max_order = max_o
                    last_max_bill = max_b
                    last_rev_seen = EVENT_BUS.revision
            except Exception:
                if conn is not None:
                    try:
                        conn.close()
                    except Exception:
                        pass
                    conn = None

    threading.Thread(target=_watch, daemon=True).start()


ENDPOINT_MANIFEST: dict[str, str] = {
    "health": "/health",
    "app_config": "/api/v1/app-config",
    "auth_login": "/api/v1/auth/login",
    "auth_staff_login": "/api/v1/auth/staff/login",
    "auth_refresh": "/api/v1/auth/refresh",
    "auth_logout": "/api/v1/auth/logout",
    "auth_me": "/api/v1/auth/me",
    "outlets": "/api/v1/auth/outlets",
    "outlets_fallback": "/api/v1/outlets/linked-with-details",
    "dashboard_summary": "/api/v1/admin/dashboard/today-summary",
    "dashboard_kpis": "/api/v1/admin/dashboard/kpis",
    "dashboard_revenue": "/api/v1/admin/dashboard/revenue",
    "dashboard_table_analytics": "/api/v1/dashboard/table-analytics",
    "master_dashboard_metrics": "/api/v1/master-dashboard/metrics",
    "payment_breakdown": "/api/v1/reports/payment-breakdown",
    "modified_orders_report": "/api/v1/reports/modified-orders",
    "cancelled_kots_report": "/api/v1/reports/cancelled-kots",
    "orders": "/api/v1/orders",
    "settled_bills_today": "/api/v1/bills/list/settled-today",
    "held_orders": "/api/v1/orders/held",
    "bill_generate": "/api/v1/bills/generate/{orderId}",
    "bill_payment": "/api/v1/bills/{billId}/payment",
    "bill_mark_as_due": "/api/v1/bills/{billId}/mark-as-due",
    "bill_update": "/api/v1/bills/{billId}",
    "bill_silent_print": "/api/v1/bills/{billId}/silent-print",
    "menu_items": "/api/v1/menu/items",
    "menu_categories": "/api/v1/menu/categories",
    "tables": "/api/v1/tables",
    "zones": "/api/v1/zones",
    "kitchen_display": "/api/v1/kitchen/display",
    "kitchen_status": "/api/v1/kitchen/{kotId}/status",
    "kitchen_silent_print": "/api/v1/kitchen/silent-print",
    "qr_orders_pending": "/api/v1/orders/qr/pending",
    "qr_order_accept": "/api/v1/orders/{orderId}/qr/accept",
    "qr_order_decline": "/api/v1/orders/{orderId}/qr/decline",
    "order_log_action": "/api/v1/orders/{orderId}/log-action",
    "company_settings": "/api/v1/company/{restaurantId}/settings",
    "events": "/api/v1/events",
}


class LiveRestroHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, format: str, *args: object) -> None:
        if os.environ.get("LIVERESTRO_QUIET_LOGS") != "1":
            super().log_message(format, *args)

    def _send_json(self, payload: dict | list, status: int = 200) -> None:
        body = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, PUT, PATCH, DELETE, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type, Cache-Control, Accept, Authorization")
        self.end_headers()
        self.wfile.write(body)

    def _read_json_body(self) -> dict:
        length = int(self.headers.get("Content-Length", "0") or "0")
        if length <= 0:
            return {}
        raw = self.rfile.read(length)
        try:
            return json.loads(raw.decode("utf-8"))
        except json.JSONDecodeError:
            return {}

    def do_OPTIONS(self) -> None:
        self.send_response(204)
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, PUT, PATCH, DELETE, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type, Cache-Control, Accept, Authorization")
        self.send_header("Content-Length", "0")
        self.end_headers()

    @staticmethod
    def _filter_from_dates(qs: dict[str, list[str]]) -> str:
        if "filter" in qs and qs["filter"][0]:
            return qs["filter"][0]
        sd = qs.get("startDate", [None])[0]
        ed = qs.get("endDate", [None])[0]
        if sd and ed:
            today_str = datetime.now().strftime("%Y-%m-%d")
            yest_str = datetime.fromtimestamp(time.time() - 86400).strftime("%Y-%m-%d")
            if sd == ed == today_str:
                return "today"
            if sd == ed == yest_str:
                return "yesterday"
            if sd.endswith("-01") and ed == today_str:
                return "month"
            return "7days"
        return "today"

    def do_GET(self) -> None:
        parsed = urlparse(self.path)
        path = parsed.path
        qs = parse_qs(parsed.query)
        outlet_raw = qs.get("outlet_id", qs.get("RestroID", ["79"]))[0]
        outlet_id = int(outlet_raw) if outlet_raw.isdigit() else 79
        if outlet_id == 0:
            outlet_id = None

        conn = get_conn()
        try:
            if path in ("/health", "/health/live", "/health/ready", "/health/db", "/api/health"):
                dash = query_dashboard(conn, outlet_id, "today")
                self._send_json(
                    {
                        "ok": True,
                        "status": "ok",
                        "outlet_id": dash["outlet_id"],
                        "restaurant_name": dash["restaurant_name"],
                        "is_online": dash["is_online"],
                        "server_time": dash["server_time"],
                        "endpoints": ENDPOINT_MANIFEST,
                        "realtime": {"sse_enabled": True, "poll_interval_seconds": 15},
                    }
                )
            elif path == "/api/v1/app-config":
                self._send_json(
                    {
                        "ok": True,
                        "api_version": "v1",
                        "endpoints": ENDPOINT_MANIFEST,
                        "realtime": {"sse_enabled": True, "poll_interval_seconds": 15},
                    }
                )
            elif path == "/api/v1/auth/me":
                dash = query_dashboard(conn, outlet_id, "today")
                self._send_json(
                    {
                        "ok": True,
                        "user": {
                            "id": 1,
                            "name": "Meet Monani",
                            "role": "owner",
                            "outlet_id": dash["outlet_id"],
                            "restaurant_name": dash["restaurant_name"],
                        },
                    }
                )
            elif path in ("/api/v1/auth/outlets", "/api/v1/outlets/linked", "/api/v1/outlets/linked-with-details", "/api/outlets"):
                rows = conn.execute(
                    """
                    SELECT r.RestroID, r.RestroName,
                      (SELECT COUNT(*) FROM bills b WHERE b.outlet_id = r.RestroID) AS bill_count,
                      (SELECT COUNT(*) FROM admin_tables t WHERE t.RestroID = r.RestroID) AS table_count
                    FROM restaurants r
                    WHERE r.RestroID IN (79, 55, 1, 22)
                       OR EXISTS (SELECT 1 FROM bills b WHERE b.outlet_id = r.RestroID)
                    ORDER BY bill_count DESC
                    LIMIT 15
                    """
                ).fetchall()
                outlets = [{"id": 0, "name": "All Outlets", "bill_count": 0, "table_count": 0}]
                for row in rows:
                    outlets.append(
                        {
                            "id": row["RestroID"],
                            "name": row["RestroName"],
                            "bill_count": row["bill_count"],
                            "table_count": row["table_count"],
                        }
                    )
                self._send_json({"outlets": outlets})
            elif path in (
                "/api/v1/admin/dashboard/today-summary",
                "/api/v1/admin/dashboard/kpis",
                "/api/v1/master-dashboard/metrics",
                "/api/dashboard",
            ):
                filt = self._filter_from_dates(qs)
                target_outlet = None if path == "/api/v1/master-dashboard/metrics" else outlet_id
                self._send_json(
                    query_dashboard(
                        conn,
                        target_outlet,
                        filt,
                        start_date=qs.get("startDate", [None])[0],
                        end_date=qs.get("endDate", [None])[0],
                        from_time=qs.get("fromTime", [None])[0],
                        to_time=qs.get("toTime", [None])[0],
                        order_type=qs.get("orderType", [None])[0],
                        payment_method=qs.get("paymentMethod", [None])[0],
                    )
                )
            elif path == "/api/v1/admin/dashboard/revenue":
                filt = self._filter_from_dates(qs)
                dash = query_dashboard(conn, outlet_id, filt)
                self._send_json(
                    {
                        "ok": True,
                        "outlet_id": dash["outlet_id"],
                        "daily_trend": dash["daily_trend"],
                        "sales_metrics": dash["sales_metrics"],
                    }
                )
            elif path == "/api/v1/dashboard/table-analytics":
                dash = query_dashboard(conn, outlet_id, "today")
                tbls = query_tables(conn, outlet_id)
                self._send_json(
                    {
                        "ok": True,
                        "outlet_id": dash["outlet_id"],
                        "floor_status": dash["floor_status"],
                        "tables": tbls,
                    }
                )
            elif path == "/api/v1/reports/payment-breakdown":
                filt = self._filter_from_dates(qs)
                dash = query_dashboard(conn, outlet_id, filt)
                self._send_json(
                    {
                        "ok": True,
                        "outlet_id": dash["outlet_id"],
                        "payment_methods": dash["payment_methods"],
                    }
                )
            elif path == "/api/v1/reports/modified-orders":
                filt = self._filter_from_dates(qs)
                dash = query_dashboard(conn, outlet_id, filt)
                self._send_json(
                    {
                        "ok": True,
                        "outlet_id": dash["outlet_id"],
                        "modified_orders": dash["modified_orders"],
                    }
                )
            elif path == "/api/v1/reports/cancelled-kots":
                filt = self._filter_from_dates(qs)
                dash = query_dashboard(conn, outlet_id, filt)
                self._send_json(
                    {
                        "ok": True,
                        "outlet_id": dash["outlet_id"],
                        "cancelled_kot": dash["cancelled_kot"],
                    }
                )
            elif path == "/api/v1/bills/list/settled-today":
                today_iso = now_str()[:10]
                records = query_orders(
                    conn,
                    outlet_id=outlet_id,
                    bucket="settled",
                    from_date=today_iso,
                    to_date=today_iso,
                )
                self._send_json({"ok": True, "bills": records, "orders": records})
            elif path.startswith("/api/v1/company/") and path.endswith("/settings"):
                parts = [p for p in path.split("/") if p]
                comp_outlet = int(parts[3]) if len(parts) == 5 and parts[3].isdigit() else (outlet_id or 79)
                dash = query_dashboard(conn, comp_outlet, "today")
                self._send_json(
                    {
                        "ok": True,
                        "outlet_id": dash["outlet_id"],
                        "restaurant_name": dash["restaurant_name"],
                        "is_online": dash["is_online"],
                        "settings": {"is_online": dash["is_online"]},
                    }
                )
            elif path in ("/api/v1/orders", "/api/v1/orders/recent/today", "/api/v1/kitchen/display", "/api/v1/kots/kitchen/live", "/api/orders"):
                records = query_orders(
                    conn,
                    outlet_id=outlet_id,
                    bucket=qs.get("bucket", [None])[0],
                    from_date=qs.get("from", [None])[0],
                    to_date=qs.get("to", [None])[0],
                    table_filter=qs.get("table", [None])[0],
                    status_filter=qs.get("status", [None])[0],
                    search_q=qs.get("q", [None])[0],
                )
                self._send_json({"all_buckets": True, "orders": records})
            elif path in ("/api/v1/menu/items", "/api/v1/orders/staff/menu/items", "/api/menu"):
                inc = qs.get("include_unavailable", ["0"])[0] in ("1", "true", "True")
                self._send_json({"items": query_menu(conn, outlet_id, include_unavailable=inc)})
            elif path in ("/api/v1/menu/categories", "/api/v1/orders/staff/menu/categories"):
                o_sql, o_params = outlet_clause("RestroID", outlet_id)
                cats = conn.execute(
                    f"SELECT id, category_name, display_order, is_active FROM admin_menu_categories WHERE {o_sql} ORDER BY display_order, id",
                    o_params,
                ).fetchall()
                self._send_json({"categories": [dict(c) for c in cats]})
            elif path == "/api/v1/menu/addons":
                self._handle_list_menu_addons(conn, outlet_id)
            elif path in ("/api/v1/tables", "/api/v1/orders/staff/tables", "/api/tables"):
                self._send_json({"tables": query_tables(conn, outlet_id)})
            elif path in ("/api/v1/zones", "/api/v1/orders/staff/zones"):
                tbls = query_tables(conn, outlet_id)
                seen_z: dict[str, dict] = {}
                for idx, t in enumerate(tbls, start=1):
                    z = t["zone"]
                    if z not in seen_z:
                        seen_z[z] = {"id": idx, "zone_name": z, "name": z}
                self._send_json({"zones": list(seen_z.values())})
            elif path in ("/api/v1/events", "/api/events"):
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream; charset=utf-8")
                self.send_header("Cache-Control", "no-cache")
                self.send_header("Connection", "keep-alive")
                self.send_header("Access-Control-Allow-Origin", "*")
                self.end_headers()
                conn.close()

                seen_rev = EVENT_BUS.revision
                init_payload = json.dumps(
                    {
                        "revision": seen_rev,
                        "reason": "connected",
                        "message": "Connected to live updates",
                        "time": now_str()[11:19],
                    }
                )
                self.wfile.write(f"event: sync\ndata: {init_payload}\n\n".encode("utf-8"))
                self.wfile.flush()

                try:
                    while True:
                        ev = EVENT_BUS.wait_after(seen_rev, timeout=15.0)
                        if ev is not None:
                            seen_rev = ev["revision"]
                            payload = json.dumps(ev)
                            self.wfile.write(f"event: sync\ndata: {payload}\n\n".encode("utf-8"))
                        else:
                            self.wfile.write(b": keepalive\n\n")
                        self.wfile.flush()
                except (BrokenPipeError, ConnectionResetError, OSError):
                    return
                return
            elif path.startswith("/api/v1/bills/") and path.endswith("/pdf"):
                parts = [p for p in path.split("/") if p]
                if len(parts) == 5:
                    self._handle_bill_pdf(conn, parts[3])
                else:
                    self._send_json({"error": "Invalid bill PDF path"}, status=400)
            elif path.startswith("/api/v1/customers/search/phone/"):
                prefix = path.split("/api/v1/customers/search/phone/", 1)[1].strip()
                self._handle_search_customers_by_phone(conn, outlet_id, prefix)
            elif path == "/api/v1/orders/held":
                self._handle_list_held_orders(conn, outlet_id)
            elif path == "/api/v1/bogo-offers":
                self._handle_list_bogo_offers(conn, outlet_id)
            elif path == "/api/v1/staff":
                self._handle_list_staff(conn, outlet_id)
            elif path == "/api/v1/banquets":
                self._handle_list_banquets(conn, outlet_id)
            elif path in ("/api/v1/orders/qr/pending", "/api/v1/orders/qr/pending/count", "/api/qr-orders"):
                o_sql, o_params = outlet_clause("o.outlet_id", outlet_id)
                rows = conn.execute(
                    f"""
                    SELECT o.order_id, o.customer_name, o.total, o.created_at, t.table_number
                    FROM orders o
                    LEFT JOIN admin_tables t ON t.id = o.table_id
                    WHERE {o_sql} AND o.qr_order = 1 AND o.status = 'pending'
                    ORDER BY o.created_at DESC
                    """,
                    o_params,
                ).fetchall()
                qr_list = []
                for r in rows:
                    items = conn.execute(
                        "SELECT ItemName, quantity FROM order_items WHERE order_id = ? AND is_deleted = 0",
                        (r["order_id"],),
                    ).fetchall()
                    summary = ", ".join(f"{it['quantity']}x {it['ItemName']}" for it in items) or "QR Order"
                    qr_list.append(
                        {
                            "id": str(r["order_id"]),
                            "table_name": r["table_number"] or "QR Table",
                            "customer_name": r["customer_name"] or "QR Guest",
                            "items_summary": summary,
                            "amount": float(r["total"] or 0.0),
                            "received_at": (r["created_at"] or "")[11:16],
                        }
                    )
                if path.endswith("/count"):
                    self._send_json({"count": len(qr_list)})
                else:
                    self._send_json({"qr_orders": qr_list})
            else:
                self._send_json({"error": "Not found"}, status=404)
        finally:
            try:
                conn.close()
            except Exception:
                pass

    def do_POST(self) -> None:
        parsed = urlparse(self.path)
        path = parsed.path
        parts = [p for p in path.split("/") if p]
        body = self._read_json_body()
        conn = get_conn()
        try:
            if path in ("/api/v1/orders", "/api/orders"):
                self._handle_create_order(conn, body)
            elif (
                (len(parts) == 5 and parts[:2] == ["api", "v1"] and parts[2] == "bills" and parts[4] == "payment")
                or (len(parts) == 4 and parts[0] == "api" and parts[1] == "bills" and parts[3] == "settle")
            ):
                target_id = parts[3] if parts[1] == "v1" else parts[2]
                self._handle_settle_bill(conn, target_id, body)
            elif len(parts) == 5 and parts[:3] == ["api", "v1", "bills"] and parts[3] == "generate":
                oid = int(parts[4].replace("ORD-", ""))
                b_row = conn.execute("SELECT bill_id FROM bills WHERE order_id = ? LIMIT 1", (oid,)).fetchone()
                if b_row:
                    self._send_json({"ok": True, "bill_id": b_row["bill_id"]})
                else:
                    self._send_json({"error": "Bill not found"}, status=404)
            elif (
                (len(parts) == 5 and parts[:2] == ["api", "v1"] and parts[2] == "bills" and parts[4] in ("items", "payment-items"))
                or (len(parts) == 4 and parts[0] == "api" and parts[1] == "bills" and parts[3] == "items")
            ):
                target_id = parts[3] if parts[1] == "v1" else parts[2]
                self._handle_update_bill_items(conn, target_id, body)
            elif len(parts) == 4 and parts[0] == "api" and parts[1] == "kitchen" and parts[3] == "status":
                self._handle_kitchen_status(conn, parts[2], body)
            elif path in ("/api/v1/auth/login", "/api/v1/auth/staff/login", "/api/auth/login"):
                self._handle_login(conn, body)
            elif path == "/api/v1/auth/refresh":
                self._send_json({"ok": True, "token": "lr-refreshed", "refreshToken": "lr-refresh"})
            elif path == "/api/v1/auth/logout":
                self._send_json({"ok": True})
            elif len(parts) == 5 and parts[:3] == ["api", "v1", "bills"] and parts[4] == "send-whatsapp":
                self._handle_send_bill_whatsapp(conn, parts[3], body)
            elif (
                (len(parts) == 5 and parts[:3] == ["api", "v1", "bills"] and parts[4] == "mark-as-due")
                or (len(parts) == 4 and parts[:2] == ["api", "bills"] and parts[3] == "hold")
            ):
                target_id = parts[3] if parts[1] == "v1" else parts[2]
                self._handle_hold_bill(conn, target_id)
            elif path == "/api/v1/orders/hold":
                self._handle_hold_cart_order(conn, body)
            elif path == "/api/v1/bogo-offers":
                self._handle_upsert_bogo_offer(conn, body)
            elif path == "/api/v1/menu/items":
                self._handle_create_menu_item(conn, body)
            elif path == "/api/v1/menu/addons":
                self._handle_upsert_menu_addon(conn, body)
            elif path == "/api/v1/menu/categories":
                self._handle_create_menu_category(conn, body)
            elif path == "/api/v1/menu/bulk-sizes":
                self._handle_bulk_menu_sizes(conn, body)
            elif path == "/api/v1/menu/import":
                self._handle_import_menu_items(conn, body)
            elif path == "/api/v1/tables/merge":
                self._handle_merge_tables(conn, body)
            elif path == "/api/v1/tables/shift":
                self._handle_shift_table(conn, body)
            elif path == "/api/v1/staff":
                self._handle_create_staff(conn, body)
            elif path == "/api/v1/banquets":
                self._handle_create_banquet(conn, body)
            elif len(parts) == 5 and parts[:3] == ["api", "v1", "orders"] and parts[3] == "held" and parts[4] in ("resume", "move"):
                # Unsupported shape, handled in 6-part below
                self._send_json({"error": "Not found"}, status=404)
            elif len(parts) == 6 and parts[:4] == ["api", "v1", "orders", "held"] and parts[5] == "resume":
                self._handle_resume_held_order(conn, parts[4])
            elif len(parts) == 6 and parts[:4] == ["api", "v1", "orders", "held"] and parts[5] == "move":
                self._handle_move_held_order(conn, parts[4], body)
            elif path in ("/api/v1/orders/qr", "/api/qr-orders"):
                self._handle_create_qr_order(conn, body)
            elif (
                (len(parts) == 6 and parts[:3] == ["api", "v1", "orders"] and parts[4:] == ["qr", "accept"])
                or (len(parts) == 4 and parts[:2] == ["api", "qr-orders"] and parts[3] == "accept")
            ):
                order_id = int(parts[3] if parts[1] == "v1" else parts[2])
                conn.execute("UPDATE orders SET status = 'in_progress' WHERE order_id = ?", (order_id,))
                conn.commit()
                EVENT_BUS.notify("qr_accepted", f"QR order #{order_id} accepted")
                self._send_json({"ok": True})
            elif (
                (len(parts) == 6 and parts[:3] == ["api", "v1", "orders"] and parts[4:] == ["qr", "decline"])
                or (len(parts) == 4 and parts[:2] == ["api", "qr-orders"] and parts[3] == "decline")
            ):
                order_id = int(parts[3] if parts[1] == "v1" else parts[2])
                conn.execute("UPDATE orders SET status = 'declined' WHERE order_id = ?", (order_id,))
                conn.commit()
                EVENT_BUS.notify("qr_declined", f"QR order #{order_id} declined")
                self._send_json({"ok": True})
            elif path in ("/api/v1/tables", "/api/tables"):
                self._handle_create_table(conn, body)
            elif (
                (len(parts) == 5 and parts[:3] == ["api", "v1", "orders"] and parts[4] == "log-action")
                or path == "/api/audit-events"
            ):
                outlet_id = int(body.get("outlet_id") or 79)
                events = body.get("events") or []
                record_audit_events(
                    conn,
                    outlet_id,
                    str(body.get("order_ref") or ""),
                    str(body.get("bill_number") or ""),
                    str(body.get("table_name") or ""),
                    events,
                )
                conn.commit()
                EVENT_BUS.notify("db_updated", "Order audit updated")
                self._send_json({"ok": True}, status=201)
            elif (
                path in ("/api/v1/kitchen/silent-print", "/api/v1/orders/print/silent", "/api/print")
                or (len(parts) == 5 and parts[:3] == ["api", "v1", "bills"] and parts[4] == "silent-print")
            ):
                self._handle_print_receipt(body)
            elif path == "/api/store/status":
                self._handle_store_status(conn, body)
            else:
                self._send_json({"error": "Not found"}, status=404)
        finally:
            conn.close()

    def do_PUT(self) -> None:
        parsed = urlparse(self.path)
        parts = [p for p in parsed.path.split("/") if p]
        body = self._read_json_body()
        conn = get_conn()
        try:
            if len(parts) == 4 and parts[:3] == ["api", "v1", "bills"]:
                self._handle_update_bill_items(conn, parts[3], body)
            elif len(parts) == 5 and parts[:2] == ["api", "v1"] and parts[2] in ("kitchen", "kots") and parts[4] == "status":
                self._handle_kitchen_status(conn, parts[3], body)
            elif len(parts) == 5 and parts[:3] == ["api", "v1", "company"] and parts[4] == "settings":
                outlet_id = int(parts[3]) if parts[3].isdigit() else int(body.get("outlet_id") or 79)
                payload = dict(body)
                payload["outlet_id"] = outlet_id
                self._handle_store_status(conn, payload)
            else:
                self._send_json({"error": "Not found"}, status=404)
        finally:
            conn.close()

    def do_PATCH(self) -> None:
        parsed = urlparse(self.path)
        parts = [p for p in parsed.path.split("/") if p]
        body = self._read_json_body()
        conn = get_conn()
        try:
            if len(parts) == 5 and parts[:2] == ["api", "v1"] and parts[2] in ("kitchen", "kots") and parts[4] == "status":
                self._handle_kitchen_status(conn, parts[3], body)
            elif len(parts) == 5 and parts[:4] == ["api", "v1", "menu", "items"]:
                self._handle_update_menu_item(conn, parts[4], body)
            elif len(parts) == 4 and parts[:3] == ["api", "v1", "staff"]:
                self._handle_update_staff(conn, parts[3], body)
            elif len(parts) == 4 and parts[:3] == ["api", "v1", "banquets"]:
                self._handle_update_banquet(conn, parts[3], body)
            else:
                self._send_json({"error": "Not found"}, status=404)
        finally:
            conn.close()

    def do_DELETE(self) -> None:
        parsed = urlparse(self.path)
        parts = [p for p in parsed.path.split("/") if p]
        conn = get_conn()
        try:
            if len(parts) == 5 and parts[:4] == ["api", "v1", "orders", "held"]:
                self._handle_discard_held_order(conn, parts[4])
            elif len(parts) == 4 and parts[:3] == ["api", "v1", "bogo-offers"]:
                self._handle_delete_bogo_offer(conn, parts[3])
            elif len(parts) == 5 and parts[:4] == ["api", "v1", "menu", "items"]:
                self._handle_delete_menu_item(conn, parts[4])
            elif len(parts) == 5 and parts[:4] == ["api", "v1", "menu", "addons"]:
                self._handle_delete_menu_addon(conn, parts[4])
            elif len(parts) == 5 and parts[:4] == ["api", "v1", "menu", "categories"]:
                self._handle_delete_menu_category(conn, parts[4])
            else:
                self._send_json({"error": "Not found"}, status=404)
        finally:
            conn.close()

    def _handle_store_status(self, conn: sqlite3.Connection, body: dict) -> None:
        outlet_id = int(body.get("outlet_id") or 79)
        settings = body.get("settings") if isinstance(body.get("settings"), dict) else {}
        raw_online = body.get("is_online", settings.get("is_online", True))
        is_online = 1 if raw_online else 0
        conn.execute(
            """
            INSERT INTO store_state (outlet_id, is_online, updated_at)
            VALUES (?, ?, ?)
            ON CONFLICT(outlet_id) DO UPDATE SET is_online = excluded.is_online, updated_at = excluded.updated_at
            """,
            (outlet_id, is_online, now_str()),
        )
        conn.commit()
        EVENT_BUS.notify("store_status", "Store is now Online" if is_online else "Store is now Offline")
        self._send_json({"ok": True, "is_online": bool(is_online)})

    def _handle_create_order(self, conn: sqlite3.Connection, body: dict) -> None:
        outlet_id = int(body.get("outlet_id") or 79)
        if outlet_id <= 0:
            outlet_id = 79
        order_type_raw = str(body.get("order_type") or "dineIn").lower()
        db_order_type = (
            "takeaway"
            if order_type_raw in ("pickup", "takeaway")
            else ("delivery" if order_type_raw == "delivery" else "dine-in")
        )
        table_id = body.get("table_id")
        table_name = str(body.get("table_name") or "Counter")
        if db_order_type == "dine-in":
            # Verify provided table_id actually belongs to this outlet_id (guards against pre-sync fallback IDs 1..6).
            if table_id is not None:
                valid_tbl = conn.execute(
                    "SELECT id FROM admin_tables WHERE id = ? AND RestroID = ? LIMIT 1",
                    (table_id, outlet_id),
                ).fetchone()
                if not valid_tbl:
                    table_id = None
            if table_id is None:
                t_row = conn.execute(
                    "SELECT id FROM admin_tables WHERE RestroID = ? AND LOWER(table_number) = LOWER(?) LIMIT 1",
                    (outlet_id, table_name.strip()),
                ).fetchone()
                if t_row:
                    table_id = t_row["id"]

        customer_name = str(body.get("customer_name") or "Walk-in Guest")
        customer_phone = body.get("customer_phone")
        guest_count = int(body.get("guest_count") or 1)
        discount_amount = round(float(body.get("discount_amount") or 0.0), 2)
        is_complimentary = 1 if body.get("is_complimentary") else 0
        is_loyalty = 1 if body.get("is_loyalty") else 0
        tax_rate = float(body.get("tax_rate") if body.get("tax_rate") is not None else 0.05)
        action = str(body.get("action") or "kot").lower().strip()
        items = body.get("items") or []

        subtotal = round(
            sum(
                float(i.get("unit_price") if i.get("unit_price") is not None else i.get("price", 0))
                * int(i.get("quantity", 1))
                for i in items
            ),
            2,
        )
        tax = 0.0 if is_complimentary else round(max(0.0, subtotal - discount_amount) * tax_rate, 2)
        cgst = round(tax / 2, 2)
        sgst = round(tax - cgst, 2)
        total = 0.0 if is_complimentary else round(max(0.0, subtotal - discount_amount) + tax, 2)
        total_items = sum(int(i.get("quantity", 1)) for i in items)
        ts = now_str()
        seq_tag = datetime.now().strftime("%H%M%S")

        bill_status = "settled" if is_complimentary else ("due" if action == "hold" else "open")
        order_status = "settled" if is_complimentary else "open"
        kot_sent = 1 if action in ("kot", "kot_print", "hold") else 0

        cur_o = conn.execute(
            """
            INSERT INTO orders (
              outlet_id, table_id, order_number, guest_count, status, order_type,
              created_at, updated_at, total_items, subtotal, customer_name,
              customer_phone, discount_amount, total, tax_amount, is_loyalty, kot_sent
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                outlet_id, table_id, f"ORD-{seq_tag}", guest_count, order_status, db_order_type,
                ts, ts, total_items, subtotal, customer_name, customer_phone,
                discount_amount, total, tax, is_loyalty, kot_sent,
            ),
        )
        new_order_id = cur_o.lastrowid

        cur_b = conn.execute(
            """
            INSERT INTO bills (
              outlet_id, order_id, bill_number, bill_date, subtotal,
              cgst, sgst, discount_amount, total, amount_paid, amount_due,
              bill_status, is_complimentary, is_loyalty, kot_sent, created_at, customer_name, customer_mobile
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0.0, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                outlet_id, new_order_id, f"LR-{new_order_id}", ts[:10], subtotal,
                cgst, sgst, discount_amount, total,
                0.0 if is_complimentary else total,
                bill_status, is_complimentary, is_loyalty, kot_sent, ts, customer_name, customer_phone,
            ),
        )
        new_bill_id = cur_b.lastrowid

        for item in items:
            qty = int(item.get("quantity", 1))
            unit_price = float(
                item.get("unit_price") if item.get("unit_price") is not None else item.get("price", 0.0)
            )
            name = str(item.get("name", "Item"))
            item_id = resolve_item_id(conn, outlet_id, name, item.get("item_id"))
            mods_json = json.dumps(item.get("modifications") or [])
            notes = str(item.get("special_instructions") or "")
            cur_oi = conn.execute(
                """
                INSERT INTO order_items (
                  order_id, item_id, ItemName, Price, quantity, status,
                  created_at, modifications_json, special_instructions
                ) VALUES (?, ?, ?, ?, ?, 'sent_to_kitchen', ?, ?, ?)
                """,
                (new_order_id, item_id, name, unit_price, qty, ts, mods_json, notes),
            )
            conn.execute(
                """
                INSERT INTO bill_items (
                  bill_id, order_item_id, item_id, ItemName, quantity, price, total,
                  modifications_json, special_instructions
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (new_bill_id, cur_oi.lastrowid, item_id, name, qty, unit_price, round(qty * unit_price, 2), mods_json, notes),
            )

        if table_id is not None and not is_complimentary:
            if action == "hold":
                pref = "hold"
            elif action in ("save_print", "ebill"):
                pref = "bill_requested"
            elif action == "save":
                pref = "saved"
            else:
                pref = "running_kot"
            refresh_table_state(conn, table_id, preferred_status=pref)

        if kot_sent:
            kot_items_payload = body.get("kot_items") or items
            kot_status = "served" if action in ("save_print", "ebill") else "pending"
            conn.execute(
                "INSERT INTO kots (outlet_id, order_id, kot_number, status, items_json, created_at) VALUES (?, ?, ?, ?, ?, ?)",
                (outlet_id, new_order_id, f"KOT-{new_order_id}", kot_status, json.dumps(kot_items_payload), ts),
            )
        if action in ("save_print", "ebill"):
            conn.execute("UPDATE orders SET status = 'served' WHERE order_id = ?", (new_order_id,))
            conn.execute("UPDATE kots SET status = 'served' WHERE order_id = ?", (new_order_id,))
        audit_events = body.get("audit_events") or []
        if audit_events:
            record_audit_events(conn, outlet_id, f"BILL-{new_bill_id}", f"LR-{new_order_id}", table_name, audit_events)
        split_payments = body.get("split_payments")
        if isinstance(split_payments, list) and split_payments:
            sp_json = json.dumps(split_payments)
            conn.execute("UPDATE orders SET split_payments_json = ? WHERE order_id = ?", (sp_json, new_order_id))
            conn.execute("UPDATE bills SET split_payments_json = ? WHERE bill_id = ?", (sp_json, new_bill_id))
        conn.commit()

        created_list = query_orders(conn, outlet_id=outlet_id, limit=5)
        created = next((o for o in created_list if o["bill_id"] == new_bill_id), created_list[0] if created_list else {})
        EVENT_BUS.notify("new_order", f"New order {created.get('bill_number', '')} placed")
        self._send_json({"ok": True, "order": created}, status=201)

    def _handle_settle_bill(self, conn: sqlite3.Connection, raw_id: str, body: dict) -> None:
        if raw_id.isdigit():
            raw_id = f"BILL-{raw_id}"
        method = normalize_payment(body.get("payment_method") or body.get("paymentMethod"))
        ts = now_str()
        if raw_id.startswith("BILL-"):
            bill_id = int(raw_id.replace("BILL-", ""))
            b_row = conn.execute("SELECT * FROM bills WHERE bill_id = ?", (bill_id,)).fetchone()
            if not b_row:
                self._send_json({"error": "Bill not found"}, status=404)
                return
            if (b_row["bill_status"] or "").lower() == "settled":
                existing_pm = (b_row["settlement_payment_method"] or "").lower()
                if existing_pm == method:
                    self._send_json({"ok": True, "payment_method": method, "already_settled": True})
                    return
                conn.execute(
                    "UPDATE bills SET settlement_payment_method = ? WHERE bill_id = ?",
                    (method, bill_id),
                )
                conn.execute(
                    "UPDATE payments SET payment_method = ? WHERE bill_id = ?",
                    (method, bill_id),
                )
                conn.commit()
                EVENT_BUS.notify("bill_updated", f"Bill {raw_id} payment updated to {method.upper()}")
                self._send_json({"ok": True, "payment_method": method, "updated": True})
                return
            total_amt = float(b_row["total"] or 0.0)
            conn.execute(
                """
                UPDATE bills
                SET bill_status = 'settled', settled_amount = ?, amount_paid = ?,
                    amount_due = 0.0, settlement_payment_method = ?, settled_at = ?
                WHERE bill_id = ?
                """,
                (total_amt, total_amt, method, ts, bill_id),
            )
            conn.execute(
                "INSERT INTO payments (outlet_id, bill_id, amount, payment_method, status, created_at) VALUES (?, ?, ?, ?, 'completed', ?)",
                (b_row["outlet_id"], bill_id, total_amt, method, ts),
            )
            if b_row["order_id"]:
                conn.execute("UPDATE orders SET status = 'settled', settled_at = ? WHERE order_id = ?", (ts, b_row["order_id"]))
                o_row = conn.execute("SELECT table_id FROM orders WHERE order_id = ?", (b_row["order_id"],)).fetchone()
                if o_row:
                    self._close_older_table_orphans(conn, o_row["table_id"], int(b_row["order_id"]), ts)
                    refresh_table_state(conn, o_row["table_id"])
        elif raw_id.startswith("ORD-"):
            order_id = int(raw_id.replace("ORD-", ""))
            o_row = conn.execute("SELECT * FROM orders WHERE order_id = ?", (order_id,)).fetchone()
            if not o_row:
                self._send_json({"error": "Order not found"}, status=404)
                return
            total_amt = float(o_row["total"] or 0.0)
            conn.execute("UPDATE orders SET status = 'settled', settled_at = ? WHERE order_id = ?", (ts, order_id))
            cur_b = conn.execute(
                """
                INSERT INTO bills (
                  outlet_id, order_id, bill_number, bill_date, subtotal,
                  cgst, sgst, discount_amount, total, amount_paid, amount_due,
                  bill_status, settled_amount, settlement_payment_method, created_at, settled_at,
                  customer_name, customer_mobile
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0.0, 'settled', ?, ?, ?, ?, ?, ?)
                """,
                (
                    o_row["outlet_id"], order_id, o_row["order_number"] or f"LR-{order_id}", ts[:10],
                    float(o_row["subtotal"] or total_amt),
                    round(float(o_row["tax_amount"] or 0.0) / 2, 2),
                    round(float(o_row["tax_amount"] or 0.0) / 2, 2),
                    float(o_row["discount_amount"] or 0.0),
                    total_amt, total_amt, total_amt, method,
                    o_row["created_at"] or ts, ts, o_row["customer_name"], o_row["customer_phone"],
                ),
            )
            conn.execute(
                "INSERT INTO payments (outlet_id, bill_id, amount, payment_method, status, created_at) VALUES (?, ?, ?, ?, 'completed', ?)",
                (o_row["outlet_id"], cur_b.lastrowid, total_amt, method, ts),
            )
            self._close_older_table_orphans(conn, o_row["table_id"], order_id, ts)
            refresh_table_state(conn, o_row["table_id"])
        elif raw_id.startswith("HOLD-"):
            hold_id = int(raw_id.replace("HOLD-", ""))
            h_row = conn.execute("SELECT * FROM held_orders WHERE id = ?", (hold_id,)).fetchone()
            if not h_row:
                self._send_json({"error": "Held order not found"}, status=404)
                return
            raw_items = json.loads(h_row["items_json"] or "[]")
            sub = sum(float(i.get("price", 0)) * int(i.get("quantity", 1)) for i in raw_items if isinstance(i, dict))
            tax = round(sub * 0.05, 2)
            total_amt = round(sub + tax, 2)
            cur_b = conn.execute(
                """
                INSERT INTO bills (
                  outlet_id, bill_number, bill_date, subtotal, cgst, sgst,
                  total, amount_paid, amount_due, bill_status, settled_amount,
                  settlement_payment_method, created_at, settled_at, customer_name
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0.0, 'settled', ?, ?, ?, ?, ?)
                """,
                (
                    h_row["outlet_id"], f"HOLD-{hold_id}", ts[:10], sub,
                    round(tax / 2, 2), round(tax / 2, 2),
                    total_amt, total_amt, total_amt, method,
                    h_row["held_at"] or ts, ts, h_row["notes"] or "Held Guest",
                ),
            )
            conn.execute(
                "INSERT INTO payments (outlet_id, bill_id, amount, payment_method, status, created_at) VALUES (?, ?, ?, ?, 'completed', ?)",
                (h_row["outlet_id"], cur_b.lastrowid, total_amt, method, ts),
            )
            conn.execute("UPDATE held_orders SET resumed_at = ? WHERE id = ?", (ts, hold_id))
            refresh_table_state(conn, h_row["table_id"])

        conn.commit()
        EVENT_BUS.notify("bill_settled", f"Bill {raw_id} settled via {method.upper()}")
        self._send_json({"ok": True, "payment_method": method})

    @staticmethod
    def _close_older_table_orphans(
        conn: sqlite3.Connection,
        table_id: int | None,
        settled_order_id: int,
        ts: str,
    ) -> None:
        """Closes stale unclosed duplicate/legacy orders on a settled table so older bills cannot reappear."""
        if table_id is None:
            return
        stale = conn.execute(
            """
            SELECT o.order_id, b.bill_id, COALESCE(b.amount_paid, 0) AS paid
            FROM orders o
            LEFT JOIN bills b ON b.order_id = o.order_id
            WHERE o.table_id = ? AND o.order_id != ?
              AND (
                (b.bill_id IS NOT NULL AND b.bill_status IN ('open', 'due'))
                OR (b.bill_id IS NULL AND COALESCE(o.status, 'open') NOT IN ('cancelled', 'settled', 'served', 'completed', 'declined'))
              )
            """,
            (table_id, settled_order_id),
        ).fetchall()
        for r in stale:
            if r["bill_id"] is not None:
                b_next = "settled" if float(r["paid"] or 0) > 0 else "cancelled"
                conn.execute(
                    "UPDATE bills SET bill_status = ?, settled_at = COALESCE(settled_at, ?) WHERE bill_id = ?",
                    (b_next, ts, r["bill_id"]),
                )
            conn.execute(
                "UPDATE orders SET status = 'cancelled', updated_at = ? WHERE order_id = ?",
                (ts, r["order_id"]),
            )

    def _handle_update_bill_items(self, conn: sqlite3.Connection, raw_id: str, body: dict) -> None:
        if raw_id.isdigit():
            raw_id = f"BILL-{raw_id}"
        items = body.get("items") or []
        req_disc = body.get("discount_amount")
        req_comp = body.get("is_complimentary")
        req_loyalty = body.get("is_loyalty")
        req_action = str(body.get("action") or "").lower().strip()
        tax_rate = float(body.get("tax_rate") if body.get("tax_rate") is not None else 0.05)
        subtotal = round(
            sum(
                float(i.get("unit_price") if i.get("unit_price") is not None else i.get("price", 0))
                * int(i.get("quantity", 1))
                for i in items
            ),
            2,
        )
        total_items = sum(int(i.get("quantity", 1)) for i in items)
        ts = now_str()

        if raw_id.startswith("BILL-"):
            bill_id = int(raw_id.replace("BILL-", ""))
            b_row = conn.execute("SELECT * FROM bills WHERE bill_id = ?", (bill_id,)).fetchone()
            if not b_row:
                self._send_json({"error": "Bill not found"}, status=404)
                return
            if (b_row["bill_status"] or "").lower() == "settled":
                existing_pm = (b_row["settlement_payment_method"] or "").lower()
                if existing_pm == method:
                    self._send_json({"ok": True, "payment_method": method, "already_settled": True})
                    return
                conn.execute(
                    "UPDATE bills SET settlement_payment_method = ? WHERE bill_id = ?",
                    (method, bill_id),
                )
                conn.execute(
                    "UPDATE payments SET payment_method = ? WHERE bill_id = ?",
                    (method, bill_id),
                )
                conn.commit()
                EVENT_BUS.notify("bill_updated", f"Bill {raw_id} payment updated to {method.upper()}")
                self._send_json({"ok": True, "payment_method": method, "updated": True})
                return
            outlet_id = b_row["outlet_id"]
            paid = float(b_row["amount_paid"] or 0.0)
            disc = float(req_disc) if req_disc is not None else float(b_row["discount_amount"] or 0.0)
            is_comp = (1 if req_comp else 0) if req_comp is not None else int(b_row["is_complimentary"] or 0)
            is_loy = (1 if req_loyalty else 0) if req_loyalty is not None else int(b_row["is_loyalty"] or 0)
            tax = 0.0 if is_comp else round(max(0.0, subtotal - disc) * tax_rate, 2)
            cgst = round(tax / 2, 2)
            sgst = round(tax - cgst, 2)
            new_total = 0.0 if is_comp else round(max(0.0, subtotal - disc) + tax, 2)
            new_due = 0.0 if is_comp else round(max(0.0, new_total - paid), 2)
            new_b_status = (
                "settled"
                if is_comp
                else (
                    "due"
                    if req_action == "hold"
                    else (
                        "open"
                        if req_action in ("save", "save_print", "ebill", "kot", "kot_print")
                        and b_row["bill_status"] == "due"
                        else b_row["bill_status"]
                    )
                )
            )
            kot_inc = 1 if req_action in ("kot", "kot_print", "hold") else 0
            conn.execute(
                """
                UPDATE bills
                SET subtotal = ?, cgst = ?, sgst = ?, discount_amount = ?,
                    total = ?, amount_due = ?, is_complimentary = ?, is_loyalty = ?,
                    kot_sent = CASE WHEN ? = 1 THEN 1 ELSE COALESCE(kot_sent, 0) END,
                    bill_status = ?
                WHERE bill_id = ?
                """,
                (subtotal, cgst, sgst, disc, new_total, new_due, is_comp, is_loy, kot_inc, new_b_status, bill_id),
            )
            conn.execute("UPDATE bill_items SET is_deleted = 1 WHERE bill_id = ?", (bill_id,))
            order_id = b_row["order_id"]
            if order_id:
                conn.execute("UPDATE order_items SET is_deleted = 1 WHERE order_id = ?", (order_id,))
                conn.execute(
                    """
                    UPDATE orders
                    SET subtotal = ?, discount_amount = ?, tax_amount = ?, total = ?, total_items = ?,
                        is_loyalty = ?,
                        kot_sent = CASE WHEN ? = 1 THEN 1 ELSE COALESCE(kot_sent, 0) END,
                        status = CASE WHEN ? = 1 THEN 'settled' ELSE status END,
                        updated_at = ?
                    WHERE order_id = ?
                    """,
                    (subtotal, disc, tax, new_total, total_items, is_loy, kot_inc, is_comp, ts, order_id),
                )
                o_row = conn.execute("SELECT table_id FROM orders WHERE order_id = ?", (order_id,)).fetchone()
                if o_row and o_row["table_id"] is not None:
                    if is_comp:
                        pref = None
                    elif req_action == "hold":
                        pref = "hold"
                    elif req_action in ("save_print", "ebill"):
                        pref = "bill_requested"
                    elif req_action == "save":
                        pref = "saved"
                    elif req_action in ("kot", "kot_print"):
                        pref = "running_kot"
                    else:
                        pref = None
                    if pref is not None or is_comp:
                        refresh_table_state(conn, o_row["table_id"], preferred_status=pref)
                if req_action in ("save_print", "ebill"):
                    conn.execute("UPDATE orders SET status = 'served' WHERE order_id = ?", (order_id,))
                    conn.execute("UPDATE kots SET status = 'served' WHERE order_id = ?", (order_id,))

            for item in items:
                qty = int(item.get("quantity", 1))
                unit_price = float(item.get("unit_price", 0.0))
                name = str(item.get("name", "Item"))
                item_id = resolve_item_id(conn, outlet_id, name, item.get("item_id"))
                mods_json = json.dumps(item.get("modifications") or [])
                notes = str(item.get("special_instructions") or "")
                oi_id = None
                if order_id:
                    cur_oi = conn.execute(
                        """
                        INSERT INTO order_items (
                          order_id, item_id, ItemName, Price, quantity, status,
                          created_at, modifications_json, special_instructions
                        ) VALUES (?, ?, ?, ?, ?, 'sent_to_kitchen', ?, ?, ?)
                        """,
                        (order_id, item_id, name, unit_price, qty, ts, mods_json, notes),
                    )
                    oi_id = cur_oi.lastrowid
                conn.execute(
                    """
                    INSERT INTO bill_items (
                      bill_id, order_item_id, item_id, ItemName, quantity, price, total,
                      modifications_json, special_instructions
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (bill_id, oi_id, item_id, name, qty, unit_price, round(qty * unit_price, 2), mods_json, notes),
                )
            kot_items = body.get("kot_items") or []
            if order_id and req_action in ("kot", "kot_print") and kot_items:
                kot_seq = conn.execute(
                    "SELECT COUNT(*) FROM kots WHERE order_id = ?",
                    (order_id,),
                ).fetchone()[0] + 1
                kot_num = f"KOT-{order_id}" if kot_seq == 1 else f"KOT-{order_id}-{kot_seq}"
                conn.execute(
                    "INSERT INTO kots (outlet_id, order_id, kot_number, status, items_json, created_at) VALUES (?, ?, ?, 'pending', ?, ?)",
                    (outlet_id, order_id, kot_num, json.dumps(kot_items), ts),
                )
                conn.execute(
                    "UPDATE orders SET status = 'accepted', updated_at = ? WHERE order_id = ?",
                    (ts, order_id),
                )
            split_payments = body.get("split_payments")
            if isinstance(split_payments, list) and split_payments:
                sp_json = json.dumps(split_payments)
                conn.execute("UPDATE orders SET split_payments_json = ? WHERE order_id = ?", (sp_json, order_id))
                conn.execute("UPDATE bills SET split_payments_json = ? WHERE bill_id = ?", (sp_json, bill_id))
        elif raw_id.startswith("ORD-"):
            order_id = int(raw_id.replace("ORD-", ""))
            o_row = conn.execute("SELECT * FROM orders WHERE order_id = ?", (order_id,)).fetchone()
            if not o_row:
                self._send_json({"error": "Order not found"}, status=404)
                return
            outlet_id = o_row["outlet_id"]
            disc = float(req_disc) if req_disc is not None else 0.0
            is_loy = (1 if req_loyalty else 0) if req_loyalty is not None else int(o_row["is_loyalty"] or 0)
            tax = round(max(0.0, subtotal - disc) * tax_rate, 2)
            total = round(max(0.0, subtotal - disc) + tax, 2)
            conn.execute(
                """
                UPDATE orders
                SET subtotal = ?, discount_amount = ?, tax_amount = ?, total = ?, total_items = ?,
                    is_loyalty = ?,
                    kot_sent = CASE WHEN ? = 1 THEN 1 ELSE COALESCE(kot_sent, 0) END,
                    updated_at = ?
                WHERE order_id = ?
                """,
                (
                    subtotal,
                    disc,
                    tax,
                    total,
                    total_items,
                    is_loy,
                    1 if req_action in ("kot", "kot_print", "hold") else 0,
                    ts,
                    order_id,
                ),
            )
            if o_row["table_id"] is not None:
                pref = (
                    "hold"
                    if req_action == "hold"
                    else (
                        "bill_requested"
                        if req_action in ("save_print", "ebill")
                        else (
                            "saved"
                            if req_action == "save"
                            else ("running_kot" if req_action in ("kot", "kot_print") else None)
                        )
                    )
                )
                refresh_table_state(conn, o_row["table_id"], preferred_status=pref)
            conn.execute("UPDATE order_items SET is_deleted = 1 WHERE order_id = ?", (order_id,))
            for item in items:
                qty = int(item.get("quantity", 1))
                unit_price = float(item.get("unit_price", 0.0))
                name = str(item.get("name", "Item"))
                item_id = resolve_item_id(conn, outlet_id, name, item.get("item_id"))
                mods_json = json.dumps(item.get("modifications") or [])
                notes = str(item.get("special_instructions") or "")
                conn.execute(
                    """
                    INSERT INTO order_items (
                      order_id, item_id, ItemName, Price, quantity, status,
                      created_at, modifications_json, special_instructions
                    ) VALUES (?, ?, ?, ?, ?, 'sent_to_kitchen', ?, ?, ?)
                    """,
                    (order_id, item_id, name, unit_price, qty, ts, mods_json, notes),
                )

        audit_events = body.get("audit_events") or []
        if audit_events:
            bill_num = raw_id
            tbl_name = ""
            out_id = int(body.get("outlet_id") or 79)
            if raw_id.startswith("BILL-"):
                b_info = conn.execute(
                    "SELECT b.outlet_id, b.bill_number, t.table_number FROM bills b LEFT JOIN orders o ON o.order_id = b.order_id LEFT JOIN admin_tables t ON t.id = o.table_id WHERE b.bill_id = ?",
                    (int(raw_id.replace("BILL-", "")),),
                ).fetchone()
                if b_info:
                    out_id = int(b_info["outlet_id"] or out_id)
                    bill_num = b_info["bill_number"] or bill_num
                    tbl_name = b_info["table_number"] or ""
            record_audit_events(conn, out_id, raw_id, bill_num, tbl_name, audit_events)
        conn.commit()
        EVENT_BUS.notify("bill_updated", f"Updated items on {raw_id}")
        self._send_json({"ok": True})

    def _handle_kitchen_status(self, conn: sqlite3.Connection, raw_id: str, body: dict) -> None:
        next_k = str(body.get("status") or "cooking").lower()
        order_status_map = {"neworder": "accepted", "new_order": "accepted", "cooking": "in_progress", "ready": "ready", "completed": "served"}
        kot_status_map = {"neworder": "pending", "new_order": "pending", "cooking": "preparing", "ready": "ready", "completed": "completed"}
        db_order_status = order_status_map.get(next_k, "in_progress")
        db_kot_status = kot_status_map.get(next_k, "preparing")
        ts = now_str()

        order_id = None
        if raw_id.isdigit():
            row = conn.execute("SELECT order_id FROM bills WHERE bill_id = ?", (int(raw_id),)).fetchone()
            order_id = row["order_id"] if row else int(raw_id)
        elif raw_id.startswith("BILL-"):
            bill_id = int(raw_id.replace("BILL-", ""))
            row = conn.execute("SELECT order_id FROM bills WHERE bill_id = ?", (bill_id,)).fetchone()
            if row:
                order_id = row["order_id"]
        elif raw_id.startswith("ORD-"):
            order_id = int(raw_id.replace("ORD-", ""))

        if order_id:
            conn.execute("UPDATE orders SET status = ?, updated_at = ? WHERE order_id = ?", (db_order_status, ts, order_id))
            conn.execute("UPDATE kots SET status = ? WHERE order_id = ?", (db_kot_status, order_id))
            conn.commit()

        EVENT_BUS.notify("kitchen_updated", f"Kitchen ticket {raw_id} -> {next_k}")
        self._send_json({"ok": True, "status": next_k})

    def _build_escpos_receipt(self, body: dict) -> tuple[bytes, str]:
        paper_w = int(body.get("paper_width") or 58)
        font_style = str(body.get("font_style") or "boldCrispA").strip()
        use_font_b = font_style == "modernCompactB"
        always_bold = font_style == "boldCrispA"
        if use_font_b:
            cols = 42 if paper_w <= 58 else (56 if paper_w <= 76 else 64)
        else:
            cols = 32 if paper_w <= 58 else (42 if paper_w <= 76 else 48)
        sep = "-" * cols
        job_type = str(body.get("job_type") or "bill").lower()
        rest_name = str(body.get("restaurant_name") or "LiveRestro")
        order = body.get("order") or {}
        bill_no = str(order.get("bill_number") or "LR-POS")
        kot_no = str(order.get("kot_number") or "")
        table_name = str(order.get("table_name") or "Counter")
        cust_name = str(order.get("customer_name") or "Walk-in Guest")
        created_at = str(order.get("created_at") or now_str())
        items = body.get("items") or order.get("items") or []

        def fmt_lr(left: str, right: str) -> str:
            if len(left) + len(right) + 1 <= cols:
                return f"{left}{' ' * (cols - len(left) - len(right))}{right}"
            max_l = max(1, cols - len(right) - 1)
            l_clip = left[:max_l]
            return f"{l_clip}{' ' * (cols - len(l_clip) - len(right))}{right}"

        def wrap_text(txt: str, indent: str = "") -> list[str]:
            words = txt.strip().split()
            eff = max(8, cols - len(indent))
            out_lines: list[str] = []
            cur = ""
            for w in words:
                if not cur:
                    cur = w[:eff]
                elif len(cur) + 1 + len(w) <= eff:
                    cur = f"{cur} {w}"
                else:
                    out_lines.append(f"{indent}{cur}")
                    cur = w[:eff]
            if cur:
                out_lines.append(f"{indent}{cur}")
            return out_lines

        def esc_style(bold: bool = False, double_h: bool = False) -> bytes:
            eff_bold = bold or always_bold
            mode = (0x08 if eff_bold else 0x00) | (0x10 if double_h else 0x00)
            return bytes([0x1B, 0x45, 0x01 if eff_bold else 0x00, 0x1B, 0x21, mode])

        lines: list[str] = []
        raw = bytearray(
            [
                0x1B, 0x40,
                0x1B, 0x52, 0x00,
                0x1B, 0x32,
                0x1B, 0x4D, 0x01 if use_font_b else 0x00,
                0x1B, 0x74, 0x00,
                0x1B, 0x45, 0x01 if always_bold else 0x00,
                0x1B, 0x21, 0x08 if always_bold else 0x00,
                0x1B, 0x61, 0x00,
            ]
        )
        raw.extend(b"\x1ba\x01")
        raw.extend(esc_style(bold=True, double_h=True))
        for ln in wrap_text(rest_name.upper()):
            raw.extend(f"{ln}\r\n".encode("ascii", "replace"))
            lines.append(ln.center(cols))
        raw.extend(esc_style())
        auto_cut = bool(body.get("auto_cut", True))

        if job_type == "kot":
            hdr = "KITCHEN ORDER TICKET"
            raw.extend(esc_style(bold=True, double_h=True))
            raw.extend(f"{hdr}\r\n".encode("ascii", "replace"))
            raw.extend(esc_style())
            raw.extend(b"\x1ba\x00")
            lines.extend([hdr.center(cols), sep])
            for ln in [fmt_lr(f"KOT: {kot_no or bill_no}", created_at[-8:]), f"Table: {table_name}", sep]:
                raw.extend(f"{ln}\r\n".encode("ascii", "replace"))
                lines.append(ln)
            total_qty = 0
            for it in items:
                qty = int(it.get("quantity") or 1)
                total_qty += qty
                nm = str(it.get("name") or "Item")
                raw.extend(esc_style(bold=True, double_h=True))
                for ln in wrap_text(f"{qty:2d} x {nm}"):
                    raw.extend(f"{ln}\r\n".encode("ascii", "replace"))
                    lines.append(ln)
                raw.extend(esc_style())
                mods = it.get("modifications") or []
                notes = str(it.get("special_instructions") or "").strip()
                if mods:
                    for ln in wrap_text(f"* {', '.join(str(m) for m in mods)}", indent="     "):
                        raw.extend(f"{ln}\r\n".encode("ascii", "replace"))
                        lines.append(ln)
                if notes:
                    for ln in wrap_text(f"Note: {notes}", indent="     "):
                        raw.extend(f"{ln}\r\n".encode("ascii", "replace"))
                        lines.append(ln)
            raw.extend(f"{sep}\r\n".encode("ascii", "replace"))
            tot_ln = fmt_lr("Total Items", str(total_qty))
            raw.extend(esc_style(bold=True))
            raw.extend(f"{tot_ln}\r\n".encode("ascii", "replace"))
            raw.extend(esc_style())
            raw.extend(b"\x1bd\x05" if auto_cut else b"\x1bd\x04")
            if auto_cut:
                raw.extend(b"\x1dV\x42\x00")
            lines.extend([sep, tot_ln])
            return bytes(raw), "\n".join(lines)

        sub_hdr = "TAX INVOICE"
        raw.extend(esc_style(bold=True))
        raw.extend(f"{sub_hdr}\r\n".encode("ascii", "replace"))
        raw.extend(esc_style())
        raw.extend(b"\x1ba\x00")
        lines.extend([sub_hdr.center(cols), sep])
        item_w, qty_w, rate_w, amt_w = (
            (12, 3, 7, 7)
            if cols <= 32
            else ((17, 4, 8, 10) if cols <= 42 else ((22, 4, 9, 10) if cols <= 48 else (cols - 27, 4, 9, 11)))
        )
        col_hdr = f"{'ITEM':<{item_w}} {'QTY':>{qty_w}} {'RATE':>{rate_w}} {'AMT':>{amt_w}}"
        meta = [
            fmt_lr(f"Bill: {bill_no}", created_at[-8:]),
            f"Table: {table_name}"[:cols],
            f"Guest: {cust_name}"[:cols],
            sep,
            col_hdr,
            sep,
        ]
        for ln in meta:
            raw.extend(f"{ln}\r\n".encode("ascii", "replace"))
            lines.append(ln)

        total_qty = 0
        for it in items:
            qty = int(it.get("quantity") or 1)
            total_qty += qty
            price = float(it.get("unit_price") or 0.0)
            amt = qty * price
            nm = str(it.get("name") or "Item").strip()
            r_str = f"{price:.2f}" if len(f"{price:.2f}") <= rate_w else f"{price:.0f}"
            a_str = f"{amt:.2f}" if len(f"{amt:.2f}") <= amt_w else f"{amt:.0f}"
            if len(nm) <= item_w:
                ln = f"{nm:<{item_w}} {qty:>{qty_w}d} {r_str:>{rate_w}} {a_str:>{amt_w}}"
                raw.extend(f"{ln}\r\n".encode("ascii", "replace"))
                lines.append(ln)
            else:
                for n_ln in wrap_text(nm):
                    raw.extend(f"{n_ln}\r\n".encode("ascii", "replace"))
                    lines.append(n_ln)
                ln = f"{'':<{item_w}} {qty:>{qty_w}d} {r_str:>{rate_w}} {a_str:>{amt_w}}"
                raw.extend(f"{ln}\r\n".encode("ascii", "replace"))
                lines.append(ln)

        sub = float(order.get("subtotal") or 0.0)
        disc = float(order.get("discount") or 0.0)
        tax = float(order.get("tax") or 0.0)
        tot = float(order.get("total") or max(0.0, sub - disc + tax))
        pm = str(order.get("payment_method") or "due").upper()

        totals = [
            sep,
            fmt_lr(f"Subtotal ({total_qty} items)", f"{sub:.2f}"),
            *([fmt_lr("Discount", f"-{disc:.2f}")] if disc > 0 else []),
            fmt_lr("CGST", f"{tax / 2:.2f}"),
            fmt_lr("SGST", f"{tax - (tax / 2):.2f}"),
            sep,
        ]
        for ln in totals:
            raw.extend(f"{ln}\r\n".encode("ascii", "replace"))
            lines.append(ln)

        grand = fmt_lr("GRAND TOTAL", f"Rs.{tot:.2f}")
        raw.extend(esc_style(bold=True, double_h=True))
        raw.extend(f"{grand}\r\n".encode("ascii", "replace"))
        raw.extend(esc_style())
        lines.append(grand)

        footer = [
            sep,
            fmt_lr("Payment", pm),
        ]
        for ln in footer:
            raw.extend(f"{ln}\r\n".encode("ascii", "replace"))
            lines.append(ln)
        raw.extend(b"\x1ba\x01")
        for c_ln in ("SAC 996331", "Thank You! Visit Again!"):
            raw.extend(f"{c_ln}\r\n".encode("ascii", "replace"))
            lines.append(c_ln.center(cols))
        raw.extend(b"\x1ba\x00")
        raw.extend(b"\x1bd\x05" if auto_cut else b"\x1bd\x04")
        if auto_cut:
            raw.extend(b"\x1dV\x42\x00")
        return bytes(raw), "\n".join(lines)

    def _handle_print_receipt(self, body: dict) -> None:
        mode = str(body.get("mode") or "preview").lower().strip()
        escpos_bytes, plain_text = self._build_escpos_receipt(body)

        if mode == "escpos_tcp":
            host = str(body.get("host") or "").strip()
            port = int(body.get("port") or 9100)
            if not host:
                self._send_json({"ok": False, "error": "Printer IP address is required"}, status=400)
                return
            try:
                with socket.create_connection((host, port), timeout=3.0) as sock:
                    sock.sendall(escpos_bytes)
                self._send_json({"ok": True, "mode": "escpos_tcp", "target": f"{host}:{port}", "text": plain_text})
            except OSError as exc:
                self._send_json({"ok": False, "error": f"Could not reach printer {host}:{port}: {exc}"}, status=502)
            return

        if mode == "windows_spooler":
            printer_name = str(body.get("printer_name") or "").strip()
            cmd = ["powershell", "-NoProfile", "-Command"]
            if printer_name:
                safe_name = printer_name.replace("'", "''")
                cmd.append(f"$input | Out-Printer -Name '{safe_name}'")
            else:
                cmd.append("$input | Out-Printer")
            try:
                res = subprocess.run(cmd, input=plain_text, text=True, capture_output=True, timeout=8)
                if res.returncode != 0:
                    err = (res.stderr or res.stdout or "Windows printer error").strip()
                    self._send_json({"ok": False, "error": err}, status=500)
                    return
                self._send_json({"ok": True, "mode": "windows_spooler", "text": plain_text})
            except Exception as exc:
                self._send_json({"ok": False, "error": str(exc)}, status=500)
            return

        if mode == "silent_archive":
            out_dir = _HERE / "printed_receipts"
            out_dir.mkdir(parents=True, exist_ok=True)
            job_tag = "kot" if str(body.get("job_type") or "").lower() == "kot" else "bill"
            order_obj = body.get("order") or {}
            raw_ref = str(order_obj.get("kot_number") or order_obj.get("bill_number") or "receipt")
            safe_ref = "".join(ch if ch.isalnum() or ch in ("-", "_") else "_" for ch in raw_ref).strip("_") or "receipt"
            stamp = datetime.now().strftime("%Y%m%d_%H%M%S_%f")
            out_file = out_dir / f"{stamp}_{job_tag}_{safe_ref}.txt"
            out_file.write_text(plain_text + "\n", encoding="utf-8")
            self._send_json({
                "ok": True,
                "mode": "silent_archive",
                "file": str(out_file),
                "text": plain_text,
            })
            return

        self._send_json({"ok": True, "mode": "preview", "text": plain_text})

    def _handle_login(self, conn: sqlite3.Connection, body: dict) -> None:
        identifier = str(
            body.get("identifier") or body.get("email") or body.get("phone_number") or ""
        ).strip()
        pin = str(body.get("pin") or body.get("password") or "").strip()
        user = conn.execute(
            """
            SELECT UserID, role, RestroID, UserName, Email, pin, FirstName, LastName, Status
            FROM users
            WHERE (LOWER(UserName) = LOWER(?) OR LOWER(Email) = LOWER(?) OR phone_number = ? OR LOWER(FirstName) = LOWER(?))
              AND (Status IS NULL OR Status = 'active')
            LIMIT 1
            """,
            (identifier, identifier, identifier, identifier),
        ).fetchone()

        if user is None:
            self._send_json({"ok": False, "error": "Invalid user or PIN"}, status=401)
            return

        stored_pin = (user["pin"] or "").strip()
        if stored_pin and pin != stored_pin:
            self._send_json({"ok": False, "error": "Incorrect PIN"}, status=401)
            return
        if not stored_pin and pin not in ("1234", "1111"):
            self._send_json({"ok": False, "error": "Incorrect PIN (use 1234)"}, status=401)
            return

        full_name = f"{user['FirstName'] or ''} {user['LastName'] or ''}".strip() or user["UserName"]
        self._send_json(
            {
                "ok": True,
                "token": f"lr-session-{user['UserID']}",
                "refreshToken": f"lr-refresh-{user['UserID']}",
                "user": {
                    "id": user["UserID"],
                    "name": full_name,
                    "role": user["role"] or "staff",
                    "outlet_id": user["RestroID"] or 79,
                },
            }
        )

    def _handle_search_customers_by_phone(
        self, conn: sqlite3.Connection, outlet_id: int | None, raw_prefix: str
    ) -> None:
        prefix = "".join(ch for ch in raw_prefix if ch.isdigit())
        if len(prefix) < 3:
            self._send_json({"ok": True, "customers": []})
            return
        like_pat = f"%{prefix}%"
        o_sql, o_params = outlet_clause("outlet_id", outlet_id)
        rows = conn.execute(
            f"""
            SELECT phone, name, COUNT(*) AS visits FROM (
                SELECT TRIM(COALESCE(customer_phone, '')) AS phone,
                       TRIM(COALESCE(customer_name, '')) AS name
                FROM orders
                WHERE {o_sql} AND customer_phone IS NOT NULL AND customer_phone != ''
                UNION ALL
                SELECT TRIM(COALESCE(customer_mobile, '')) AS phone,
                       TRIM(COALESCE(customer_name, '')) AS name
                FROM bills
                WHERE {o_sql} AND customer_mobile IS NOT NULL AND customer_mobile != ''
            )
            WHERE phone LIKE ? AND name != '' AND LOWER(name) != 'walk-in guest'
            GROUP BY phone
            ORDER BY visits DESC, phone ASC
            LIMIT 15
            """,
            o_params + o_params + [like_pat],
        ).fetchall()
        customers = [
            {"phone": r["phone"], "name": r["name"], "visits": int(r["visits"])}
            for r in rows
        ]
        self._send_json({"ok": True, "customers": customers})

    def _load_order_dict_for_pdf(self, conn: sqlite3.Connection, raw_id: str) -> tuple[dict | None, str]:
        rid = raw_id[5:] if raw_id.startswith("BILL-") else raw_id
        bill_id = int(rid) if rid.isdigit() else None
        if bill_id is None:
            return None, "LiveRestro"
        b_row = conn.execute("SELECT * FROM bills WHERE bill_id = ?", (bill_id,)).fetchone()
        if not b_row:
            return None, "LiveRestro"
        items_rows = conn.execute(
            "SELECT ItemName, quantity, price FROM bill_items WHERE bill_id = ? AND COALESCE(is_deleted, 0) = 0",
            (bill_id,),
        ).fetchall()
        r_row = conn.execute(
            "SELECT RestroName FROM restaurants WHERE RestroID = ?",
            (b_row["outlet_id"],),
        ).fetchone()
        rest_name = (r_row["RestroName"] if r_row else "LiveRestro") or "LiveRestro"
        o_dict = {
            "id": f"BILL-{bill_id}",
            "bill_number": b_row["bill_number"] or f"LR-{bill_id}",
            "table_name": b_row["order_type"] if "order_type" in b_row.keys() else "POS Bill",
            "customer_name": b_row["customer_name"] or "Walk-in Guest",
            "customer_phone": b_row["customer_mobile"] or "",
            "created_at": b_row["created_at"] or now_str(),
            "payment_method": b_row["settlement_payment_method"] or "due",
            "bill_status": b_row["bill_status"] or "open",
            "subtotal": float(b_row["subtotal"] or 0.0),
            "discount_amount": float(b_row["discount_amount"] or 0.0),
            "tax_amount": float(b_row["cgst"] or 0.0) + float(b_row["sgst"] or 0.0),
            "total": float(b_row["total"] or 0.0),
            "items": [
                {"name": it["ItemName"], "quantity": int(it["quantity"] or 1), "unit_price": float(it["price"] or 0.0)}
                for it in items_rows
            ],
        }
        return o_dict, rest_name

    def _handle_bill_pdf(self, conn: sqlite3.Connection, raw_id: str) -> None:
        order_dict, rest_name = self._load_order_dict_for_pdf(conn, raw_id)
        if order_dict is None:
            self._send_json({"error": "Bill not found"}, status=404)
            return
        review_url = os.environ.get("GOOGLE_REVIEW_URL", "https://g.page/r/LiveRestro/review")
        pdf_bytes = generate_bill_pdf_bytes(
            order_dict,
            restaurant_name=rest_name,
            google_review_url=review_url,
        )
        fname = f"{order_dict['bill_number']}.pdf".replace("/", "-")
        self.send_response(200)
        self.send_header("Content-Type", "application/pdf")
        self.send_header("Content-Disposition", f'inline; filename="{fname}"')
        self.send_header("Content-Length", str(len(pdf_bytes)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.end_headers()
        self.wfile.write(pdf_bytes)

    def _handle_send_bill_whatsapp(
        self, conn: sqlite3.Connection, raw_id: str, body: dict
    ) -> None:
        phone = "".join(ch for ch in str(body.get("phone") or "") if ch.isdigit())
        name = str(body.get("customer_name") or body.get("name") or "").strip()
        msg = str(body.get("message") or "").strip()
        review_url = str(
            body.get("google_review_url")
            or os.environ.get("GOOGLE_REVIEW_URL", "https://g.page/r/LiveRestro/review")
        ).strip()
        if raw_id.isdigit():
            raw_id = f"BILL-{raw_id}"
        if raw_id.startswith("BILL-"):
            bid = int(raw_id.replace("BILL-", ""))
            b_row = conn.execute("SELECT order_id FROM bills WHERE bill_id = ?", (bid,)).fetchone()
            if b_row:
                conn.execute(
                    "UPDATE bills SET customer_mobile = ?, customer_name = CASE WHEN ? != '' THEN ? ELSE customer_name END WHERE bill_id = ?",
                    (phone, name, name, bid),
                )
                if b_row["order_id"]:
                    conn.execute(
                        "UPDATE orders SET customer_phone = ?, customer_name = CASE WHEN ? != '' THEN ? ELSE customer_name END WHERE order_id = ?",
                        (phone, name, name, b_row["order_id"]),
                    )
                conn.commit()

        order_dict, rest_name = self._load_order_dict_for_pdf(conn, raw_id)
        if order_dict is None:
            order_dict = {
                "id": raw_id,
                "bill_number": raw_id,
                "customer_name": name or "Guest",
                "customer_phone": phone,
                "items": body.get("items") or [],
                "subtotal": float(body.get("subtotal") or 0.0),
                "discount": float(body.get("discount") or 0.0),
                "tax": float(body.get("tax") or 0.0),
                "total": float(body.get("total") or 0.0),
                "payment_method": body.get("payment_method") or "due",
                "created_at": now_str(),
            }
        else:
            if name:
                order_dict["customer_name"] = name
            if phone:
                order_dict["customer_phone"] = phone

        pdf_bytes = generate_bill_pdf_bytes(
            order_dict,
            restaurant_name=rest_name,
            google_review_url=review_url,
        )
        ebills_dir = _HERE / "ebills"
        ebills_dir.mkdir(parents=True, exist_ok=True)
        safe_bill = str(order_dict["bill_number"]).replace("/", "-")
        fname = f"LiveRestro-{safe_bill}.pdf"
        pdf_path = ebills_dir / fname
        pdf_path.write_bytes(pdf_bytes)

        caption = msg or (
            f"Thank you for dining with {rest_name}! "
            f"Here is your E-Bill PDF ({order_dict['bill_number']}) for Rs.{order_dict['total']:.2f}.\n"
            f"Please share your feedback & leave a Google Review: {review_url}"
        )
        wa_api_res = send_pdf_via_whatsapp_cloud_api(
            phone=phone,
            pdf_bytes=pdf_bytes,
            filename=fname,
            caption=caption,
        )
        wa_phone = phone if len(phone) > 10 else f"91{phone}"
        from urllib.parse import quote
        wa_url = f"https://wa.me/{wa_phone}?text={quote(caption)}"
        EVENT_BUS.notify("ebill_sent", f"E-Bill PDF processed for {phone}")
        self._send_json(
            {
                "ok": True,
                "phone": phone,
                "customer_name": name,
                "pdf_url": f"/api/v1/bills/{raw_id}/pdf",
                "pdf_file": str(pdf_path),
                "whatsapp_url": wa_url,
                **wa_api_res,
            }
        )

    def _handle_list_held_orders(self, conn: sqlite3.Connection, outlet_id: int | None) -> None:
        o_sql, o_params = outlet_clause("h.outlet_id", outlet_id)
        rows = conn.execute(
            f"""
            SELECT h.id, h.outlet_id, h.table_id, h.items_json, h.guest_count, h.notes, h.held_at,
                   t.table_number, t.zone_name
            FROM held_orders h
            LEFT JOIN admin_tables t ON t.id = h.table_id
            WHERE {o_sql} AND h.resumed_at IS NULL AND h.discarded_at IS NULL
            ORDER BY h.held_at DESC, h.id DESC
            """,
            o_params,
        ).fetchall()
        held_list = []
        for r in rows:
            try:
                raw_items = json.loads(r["items_json"] or "[]")
            except Exception:
                raw_items = []
            z_name = (r["zone_name"] or "").strip()
            t_num = (r["table_number"] or "").strip()
            t_display = f"{z_name} - {t_num}" if (z_name and t_num) else (t_num or f"Table {r['table_id']}")
            held_list.append(
                {
                    "id": str(r["id"]),
                    "outlet_id": r["outlet_id"],
                    "table_id": r["table_id"],
                    "table_name": t_display,
                    "guest_count": int(r["guest_count"] or 1),
                    "held_by": (r["notes"] or "Staff").strip() or "Staff",
                    "held_at": r["held_at"],
                    "items": raw_items if isinstance(raw_items, list) else [],
                }
            )
        self._send_json({"ok": True, "held_orders": held_list})

    def _handle_hold_cart_order(self, conn: sqlite3.Connection, body: dict) -> None:
        outlet_id = int(body.get("outlet_id") or 79)
        if outlet_id <= 0:
            outlet_id = 79
        table_id = body.get("table_id")
        table_name = str(body.get("table_name") or "").strip()
        resolved_tid = None
        if table_id is not None:
            t_check = conn.execute(
                "SELECT id FROM admin_tables WHERE id = ? AND RestroID = ?",
                (int(table_id), outlet_id),
            ).fetchone()
            if t_check:
                resolved_tid = int(t_check["id"])
        if resolved_tid is None and table_name:
            short = table_name.split(" - ")[-1].strip()
            t_row = conn.execute(
                "SELECT id FROM admin_tables WHERE RestroID = ? AND LOWER(table_number) = LOWER(?) LIMIT 1",
                (outlet_id, short),
            ).fetchone()
            if t_row:
                resolved_tid = int(t_row["id"])
        if resolved_tid is None:
            t_any = conn.execute(
                "SELECT id FROM admin_tables WHERE RestroID = ? ORDER BY id LIMIT 1",
                (outlet_id,),
            ).fetchone()
            resolved_tid = int(t_any["id"]) if t_any else 0

        items = body.get("items") or []
        guest_count = int(body.get("guest_count") or 1)
        held_by = str(body.get("held_by") or body.get("notes") or "Staff").strip() or "Staff"
        ts = now_str()
        cur = conn.execute(
            """
            INSERT INTO held_orders (outlet_id, table_id, items_json, guest_count, notes, held_at)
            VALUES (?, ?, ?, ?, ?, ?)
            """,
            (outlet_id, resolved_tid, json.dumps(items), guest_count, held_by, ts),
        )
        hold_id = int(cur.lastrowid)
        conn.commit()
        EVENT_BUS.notify("order_held", f"Order #{hold_id} placed on hold")
        t_row = conn.execute(
            """
            SELECT t.table_number, t.zone_name
            FROM admin_tables t
            WHERE t.id = ?
            """,
            (resolved_tid,),
        ).fetchone()
        z_name = (t_row["zone_name"] or "").strip() if t_row else ""
        t_num = (t_row["table_number"] or "").strip() if t_row else ""
        t_display = f"{z_name} - {t_num}" if (z_name and t_num) else (table_name or t_num or "Table")
        self._send_json(
            {
                "ok": True,
                "held_order": {
                    "id": str(hold_id),
                    "outlet_id": outlet_id,
                    "table_id": resolved_tid,
                    "table_name": t_display,
                    "guest_count": guest_count,
                    "held_by": held_by,
                    "held_at": ts,
                    "items": items,
                },
            },
            status=201,
        )

    def _handle_resume_held_order(self, conn: sqlite3.Connection, raw_id: str) -> None:
        if not raw_id.isdigit():
            self._send_json({"error": "Invalid held order id"}, status=400)
            return
        conn.execute("UPDATE held_orders SET resumed_at = ? WHERE id = ?", (now_str(), int(raw_id)))
        conn.commit()
        EVENT_BUS.notify("order_resumed", f"Held order #{raw_id} resumed")
        self._send_json({"ok": True})

    def _handle_discard_held_order(self, conn: sqlite3.Connection, raw_id: str) -> None:
        if not raw_id.isdigit():
            self._send_json({"error": "Invalid held order id"}, status=400)
            return
        conn.execute("UPDATE held_orders SET discarded_at = ? WHERE id = ?", (now_str(), int(raw_id)))
        conn.commit()
        EVENT_BUS.notify("order_discarded", f"Held order #{raw_id} discarded")
        self._send_json({"ok": True})

    def _handle_move_held_order(self, conn: sqlite3.Connection, raw_id: str, body: dict) -> None:
        if not raw_id.isdigit():
            self._send_json({"error": "Invalid held order id"}, status=400)
            return
        target_tid = body.get("target_table_id") or body.get("table_id")
        if target_tid is None:
            self._send_json({"error": "target_table_id is required"}, status=400)
            return
        conn.execute("UPDATE held_orders SET table_id = ? WHERE id = ?", (int(target_tid), int(raw_id)))
        conn.commit()
        EVENT_BUS.notify("order_moved", f"Held order #{raw_id} moved")
        self._send_json({"ok": True})

    def _handle_hold_bill(self, conn: sqlite3.Connection, raw_id: str) -> None:
        if raw_id.isdigit():
            raw_id = f"BILL-{raw_id}"
        if raw_id.startswith("BILL-"):
            bill_id = int(raw_id.replace("BILL-", ""))
            b_row = conn.execute("SELECT order_id FROM bills WHERE bill_id = ?", (bill_id,)).fetchone()
            conn.execute("UPDATE bills SET bill_status = 'due' WHERE bill_id = ?", (bill_id,))
            if b_row and b_row["order_id"]:
                o_row = conn.execute("SELECT table_id FROM orders WHERE order_id = ?", (b_row["order_id"],)).fetchone()
                if o_row:
                    refresh_table_state(conn, o_row["table_id"], preferred_status="hold")
            conn.commit()
            EVENT_BUS.notify("bill_held", f"Bill {raw_id} placed on hold")
        self._send_json({"ok": True})

    def _handle_create_qr_order(self, conn: sqlite3.Connection, body: dict) -> None:
        outlet_id = int(body.get("outlet_id") or 79)
        table_name = str(body.get("table_name") or "Ac hall - Table 1")
        t_row = conn.execute(
            "SELECT id FROM admin_tables WHERE RestroID = ? AND table_number = ?",
            (outlet_id, table_name),
        ).fetchone()
        table_id = t_row["id"] if t_row else None
        customer_name = str(body.get("customer_name") or "QR Guest")
        items = body.get("items") or [{"name": "Pizza Margherita", "quantity": 1, "unit_price": 200.0}]
        subtotal = round(
            sum(
                float(i.get("unit_price") if i.get("unit_price") is not None else i.get("price", 0))
                * int(i.get("quantity", 1))
                for i in items
            ),
            2,
        )
        tax = round(subtotal * 0.05, 2)
        total = round(subtotal + tax, 2)
        ts = now_str()
        cur_o = conn.execute(
            """
            INSERT INTO orders (
              outlet_id, table_id, order_number, status, order_type,
              created_at, updated_at, total_items, subtotal, customer_name,
              total, tax_amount, qr_order
            ) VALUES (?, ?, ?, 'pending', 'dine-in', ?, ?, ?, ?, ?, ?, ?, 1)
            """,
            (outlet_id, table_id, f"QR-{datetime.now().strftime('%H%M%S')}", ts, ts, sum(int(i.get("quantity", 1)) for i in items), subtotal, customer_name, total, tax),
        )
        oid = cur_o.lastrowid
        for item in items:
            conn.execute(
                "INSERT INTO order_items (order_id, ItemName, Price, quantity, status, created_at) VALUES (?, ?, ?, ?, 'pending', ?)",
                (oid, str(item.get("name", "Item")), float(item.get("unit_price", 0.0)), int(item.get("quantity", 1)), ts),
            )
        conn.commit()
        EVENT_BUS.notify("new_qr_order", f"New QR order from {table_name}")
        self._send_json({"ok": True, "order_id": oid}, status=201)

    def _handle_create_table(self, conn: sqlite3.Connection, body: dict) -> None:
        outlet_id = int(body.get("outlet_id") or 79)
        zone = str(body.get("zone") or "DINING HALL").strip()
        tname = str(body.get("table_name") or "").strip()
        if not tname:
            self._send_json({"error": "Table name is required"}, status=400)
            return
        cap = int(body.get("capacity") or 4)
        full_name = tname if " - " in tname else f"{zone.title()} - {tname}"
        ts = now_str()
        cur_t = conn.execute(
            """
            INSERT INTO admin_tables (
              RestroID, zone_name, table_number, table_capacity, table_status,
              running_bill, created_at, updated_at
            ) VALUES (?, ?, ?, ?, 'available', 0.0, ?, ?)
            """,
            (outlet_id, zone.upper(), full_name, cap, ts, ts),
        )
        conn.commit()
        EVENT_BUS.notify("table_added", f"Added {full_name}")
        self._send_json(
            {
                "ok": True,
                "table": {
                    "id": cur_t.lastrowid,
                    "name": full_name,
                    "short_name": tname,
                    "zone": zone.upper(),
                    "capacity": cap,
                    "status": "available",
                    "running_bill": 0.0,
                    "active_order_id": None,
                    "elapsed_minutes": 0,
                },
            },
            status=201,
        )

    def _handle_list_bogo_offers(self, conn: sqlite3.Connection, outlet_id: int | None) -> None:
        o_sql, o_params = outlet_clause("outlet_id", outlet_id)
        rows = conn.execute(
            f"SELECT id, outlet_id, name, buy_qty, get_qty, item_ids_json, enabled FROM bogo_offers WHERE {o_sql} ORDER BY updated_at DESC",
            o_params,
        ).fetchall()
        offers = []
        for r in rows:
            try:
                item_ids = json.loads(r["item_ids_json"] or "[]")
            except Exception:
                item_ids = []
            offers.append(
                {
                    "id": r["id"],
                    "outlet_id": r["outlet_id"],
                    "name": r["name"],
                    "buyQty": int(r["buy_qty"] or 1),
                    "getQty": int(r["get_qty"] or 1),
                    "itemIds": [int(x) for x in item_ids],
                    "enabled": bool(r["enabled"]),
                }
            )
        self._send_json({"offers": offers})

    def _handle_upsert_bogo_offer(self, conn: sqlite3.Connection, body: dict) -> None:
        oid = int(body.get("outlet_id") or 79)
        offer_id = str(body.get("id") or f"bogo_{int(time.time() * 1000)}").strip()
        name = str(body.get("name") or "Buy 1 Get 1").strip()
        buy_qty = max(1, int(body.get("buyQty") or body.get("buy_qty") or 1))
        get_qty = max(1, int(body.get("getQty") or body.get("get_qty") or 1))
        item_ids = [int(x) for x in (body.get("itemIds") or body.get("item_ids") or [])]
        enabled = 1 if body.get("enabled", True) else 0
        ts = now_str()
        conn.execute(
            """
            INSERT INTO bogo_offers (id, outlet_id, name, buy_qty, get_qty, item_ids_json, enabled, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
              name = excluded.name,
              buy_qty = excluded.buy_qty,
              get_qty = excluded.get_qty,
              item_ids_json = excluded.item_ids_json,
              enabled = excluded.enabled,
              updated_at = excluded.updated_at
            """,
            (offer_id, oid, name, buy_qty, get_qty, json.dumps(item_ids), enabled, ts),
        )
        conn.commit()
        EVENT_BUS.notify("bogo_updated", f"BOGO offer {name} updated")
        self._send_json(
            {
                "ok": True,
                "offer": {
                    "id": offer_id,
                    "outlet_id": oid,
                    "name": name,
                    "buyQty": buy_qty,
                    "getQty": get_qty,
                    "itemIds": item_ids,
                    "enabled": bool(enabled),
                },
            }
        )

    def _handle_delete_bogo_offer(self, conn: sqlite3.Connection, offer_id: str) -> None:
        conn.execute("DELETE FROM bogo_offers WHERE id = ?", (offer_id,))
        conn.commit()
        EVENT_BUS.notify("bogo_updated", f"BOGO offer {offer_id} removed")
        self._send_json({"ok": True})

    def _ensure_category_id(self, conn: sqlite3.Connection, outlet_id: int, category_name: str) -> int:
        cname = category_name.strip() or "Menu"
        row = conn.execute(
            "SELECT id FROM admin_menu_categories WHERE RestroID = ? AND LOWER(category_name) = LOWER(?) LIMIT 1",
            (outlet_id, cname),
        ).fetchone()
        if row:
            return int(row["id"])
        cur = conn.execute(
            "INSERT INTO admin_menu_categories (RestroID, category_name, display_order, is_active) VALUES (?, ?, 99, 1)",
            (outlet_id, cname),
        )
        return int(cur.lastrowid)

    def _handle_create_menu_item(self, conn: sqlite3.Connection, body: dict) -> None:
        oid = int(body.get("outlet_id") or 79)
        name = str(body.get("name") or "").strip()
        if not name:
            self._send_json({"error": "Item name is required"}, status=400)
            return
        price = max(1.0, float(body.get("price") or 0.0))
        cost_price = max(0.0, float(body.get("cost_price") or 0.0))
        prep_time = max(1, int(body.get("prep_time") or 15))
        display_order = int(body.get("display_order") or 0)
        item_code = str(body.get("item_code") or "").strip()
        food_type = str(body.get("food_type") or ("veg" if body.get("is_veg", True) else "non_veg")).strip().lower()
        is_veg = 1 if food_type == "veg" or (body.get("food_type") is None and body.get("is_veg", True)) else 0
        pricing_mode = str(body.get("pricing_mode") or "fixed").strip().lower()
        description = str(body.get("description") or "").strip()
        is_favorite = 1 if body.get("is_favorite", False) else 0
        is_available = 1 if body.get("is_available", True) else 0
        variants = body.get("variants") if isinstance(body.get("variants"), list) else []
        addon_ids = [str(x) for x in (body.get("addon_ids") or [])]
        category = str(body.get("category") or "Menu").strip()
        cat_id = self._ensure_category_id(conn, oid, category)
        cur = conn.execute(
            """
            INSERT INTO admin_menu_items (
              RestroID, category_id, item_name, item_price, is_veg, is_available,
              display_order, item_code, cost_price, prep_time, food_type,
              pricing_mode, description, is_favorite, variants_json, addon_ids_json
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                oid,
                cat_id,
                name,
                price,
                is_veg,
                is_available,
                display_order,
                item_code,
                cost_price,
                prep_time,
                food_type,
                pricing_mode,
                description,
                is_favorite,
                json.dumps(variants),
                json.dumps(addon_ids),
            ),
        )
        conn.commit()
        EVENT_BUS.notify("menu_updated", f"Added menu item {name}")
        self._send_json(
            {
                "ok": True,
                "item": {
                    "id": cur.lastrowid,
                    "name": name,
                    "price": price,
                    "cost_price": cost_price,
                    "prep_time": prep_time,
                    "item_code": item_code,
                    "food_type": food_type,
                    "pricing_mode": pricing_mode,
                    "description": description,
                    "is_favorite": bool(is_favorite),
                    "display_order": display_order,
                    "variants": variants,
                    "addon_ids": addon_ids,
                    "is_veg": bool(is_veg),
                    "is_available": bool(is_available),
                    "category": category,
                },
            },
            status=201,
        )

    def _handle_update_menu_item(self, conn: sqlite3.Connection, raw_id: str, body: dict) -> None:
        try:
            item_id = int(raw_id)
        except ValueError:
            self._send_json({"error": "Invalid item id"}, status=400)
            return
        row = conn.execute("SELECT * FROM admin_menu_items WHERE id = ?", (item_id,)).fetchone()
        if not row:
            self._send_json({"error": "Menu item not found"}, status=404)
            return
        oid = int(row["RestroID"] or 79)
        name = str(body.get("name") or row["item_name"]).strip()
        price = float(body["price"]) if body.get("price") is not None else float(row["item_price"] or 0.0)
        cost_price = float(body["cost_price"]) if body.get("cost_price") is not None else float(row["cost_price"] or 0.0)
        prep_time = int(body["prep_time"]) if body.get("prep_time") is not None else int(row["prep_time"] or 15)
        display_order = int(body["display_order"]) if body.get("display_order") is not None else int(row["display_order"] or 0)
        item_code = str(body["item_code"]) if body.get("item_code") is not None else str(row["item_code"] or "")
        food_type = str(body["food_type"]).strip().lower() if body.get("food_type") is not None else str(row["food_type"] or ("veg" if row["is_veg"] else "non_veg"))
        if body.get("food_type") is not None:
            is_veg = 1 if food_type == "veg" else 0
        else:
            is_veg = 1 if body.get("is_veg", bool(row["is_veg"])) else 0
        pricing_mode = str(body["pricing_mode"]).strip().lower() if body.get("pricing_mode") is not None else str(row["pricing_mode"] or "fixed")
        description = str(body["description"]) if body.get("description") is not None else str(row["description"] or "")
        is_favorite = 1 if body.get("is_favorite", bool(row["is_favorite"] or 0)) else 0
        is_available = 1 if body.get("is_available", bool(row["is_available"])) else 0
        variants_json = json.dumps(body["variants"]) if isinstance(body.get("variants"), list) else str(row["variants_json"] or "[]")
        addon_ids_json = json.dumps([str(x) for x in body["addon_ids"]]) if isinstance(body.get("addon_ids"), list) else str(row["addon_ids_json"] or "[]")
        cat_id = row["category_id"]
        if body.get("category"):
            cat_id = self._ensure_category_id(conn, oid, str(body["category"]))
        conn.execute(
            """
            UPDATE admin_menu_items
            SET item_name = ?, item_price = ?, is_veg = ?, is_available = ?, category_id = ?,
                display_order = ?, item_code = ?, cost_price = ?, prep_time = ?,
                food_type = ?, pricing_mode = ?, description = ?, is_favorite = ?,
                variants_json = ?, addon_ids_json = ?
            WHERE id = ?
            """,
            (
                name,
                price,
                is_veg,
                is_available,
                cat_id,
                display_order,
                item_code,
                cost_price,
                prep_time,
                food_type,
                pricing_mode,
                description,
                is_favorite,
                variants_json,
                addon_ids_json,
                item_id,
            ),
        )
        conn.commit()
        EVENT_BUS.notify("menu_updated", f"Updated menu item {name}")
        self._send_json({"ok": True})

    def _handle_shift_table(self, conn: sqlite3.Connection, body: dict) -> None:
        src_id = int(body.get("source_table_id") or 0)
        dst_id = int(body.get("target_table_id") or 0)
        if src_id <= 0 or dst_id <= 0 or src_id == dst_id:
            self._send_json({"error": "Invalid source or target table"}, status=400)
            return
        src_order = conn.execute(
            """
            SELECT o.*, b.bill_id, b.total AS b_tot
            FROM orders o
            LEFT JOIN bills b ON b.order_id = o.order_id
            WHERE o.table_id = ?
              AND ((b.bill_id IS NOT NULL AND b.bill_status IN ('open', 'due'))
                   OR (b.bill_id IS NULL AND COALESCE(o.status, 'open') NOT IN ('completed', 'settled', 'cancelled', 'served')))
            ORDER BY o.created_at DESC, o.order_id DESC LIMIT 1
            """,
            (src_id,),
        ).fetchone()
        if not src_order:
            self._send_json({"error": "Source table has no active order"}, status=400)
            return
        src_oid = src_order["order_id"]
        conn.execute("UPDATE orders SET table_id = ? WHERE order_id = ?", (dst_id, src_oid))
        amt = float(src_order["b_tot"] if src_order["b_tot"] is not None else (src_order["total"] or 0.0))
        conn.execute("UPDATE admin_tables SET table_status = 'available', running_bill = 0.0 WHERE id = ?", (src_id,))
        conn.execute("UPDATE admin_tables SET table_status = 'running_kot', running_bill = ? WHERE id = ?", (round(amt, 2), dst_id))
        conn.commit()
        EVENT_BUS.notify("tables_shifted", f"Shifted table {src_id} to {dst_id}")
        self._send_json({"ok": True})

    def _handle_merge_tables(self, conn: sqlite3.Connection, body: dict) -> None:
        dst_id = int(body.get("target_table_id") or 0)
        raw_ids = body.get("source_table_ids")
        src_ids = [int(x) for x in raw_ids] if isinstance(raw_ids, list) else []
        if not src_ids and body.get("source_table_id"):
            src_ids = [int(body.get("source_table_id"))]
        src_ids = [sid for sid in src_ids if sid > 0 and sid != dst_id]
        if dst_id <= 0 or not src_ids:
            self._send_json({"error": "Invalid source or target table"}, status=400)
            return
        dst_row = conn.execute("SELECT id, table_number FROM admin_tables WHERE id = ?", (dst_id,)).fetchone()
        if not dst_row:
            self._send_json({"error": "Target table not found"}, status=404)
            return
        for src_id in src_ids:
            src_order = conn.execute(
                """
                SELECT o.*, b.bill_id, b.bill_status, b.subtotal AS b_sub, b.cgst AS b_cgst,
                       b.sgst AS b_sgst, b.discount_amount AS b_disc, b.total AS b_tot
                FROM orders o
                LEFT JOIN bills b ON b.order_id = o.order_id
                WHERE o.table_id = ?
                  AND ((b.bill_id IS NOT NULL AND b.bill_status IN ('open', 'due'))
                       OR (b.bill_id IS NULL AND COALESCE(o.status, 'open') NOT IN ('completed', 'settled', 'cancelled', 'served')))
                ORDER BY o.created_at DESC, o.order_id DESC LIMIT 1
                """,
                (src_id,),
            ).fetchone()
            if not src_order:
                continue
            src_oid = src_order["order_id"]
            src_bid = src_order["bill_id"]
            dst_order = conn.execute(
                """
                SELECT o.*, b.bill_id, b.bill_status, b.subtotal AS b_sub, b.cgst AS b_cgst,
                       b.sgst AS b_sgst, b.discount_amount AS b_disc, b.total AS b_tot
                FROM orders o
                LEFT JOIN bills b ON b.order_id = o.order_id
                WHERE o.table_id = ?
                  AND ((b.bill_id IS NOT NULL AND b.bill_status IN ('open', 'due'))
                       OR (b.bill_id IS NULL AND COALESCE(o.status, 'open') NOT IN ('completed', 'settled', 'cancelled', 'served')))
                ORDER BY o.created_at DESC, o.order_id DESC LIMIT 1
                """,
                (dst_id,),
            ).fetchone()
            if dst_order:
                dst_oid = dst_order["order_id"]
                dst_bid = dst_order["bill_id"]
                conn.execute("UPDATE order_items SET order_id = ? WHERE order_id = ?", (dst_oid, src_oid))
                conn.execute("UPDATE kots SET order_id = ? WHERE order_id = ?", (dst_oid, src_oid))
                new_sub = float(dst_order["subtotal"] or 0) + float(src_order["subtotal"] or 0)
                new_disc = float(dst_order["discount_amount"] or 0) + float(src_order["discount_amount"] or 0)
                new_tax = float(dst_order["tax_amount"] or 0) + float(src_order["tax_amount"] or 0)
                new_tot = float(dst_order["total"] or 0) + float(src_order["total"] or 0)
                conn.execute(
                    "UPDATE orders SET subtotal = ?, discount_amount = ?, tax_amount = ?, total = ? WHERE order_id = ?",
                    (new_sub, new_disc, new_tax, new_tot, dst_oid),
                )
                conn.execute("UPDATE orders SET status = 'cancelled' WHERE order_id = ?", (src_oid,))
                if dst_bid and src_bid:
                    conn.execute("UPDATE bill_items SET bill_id = ? WHERE bill_id = ?", (dst_bid, src_bid))
                    b_sub = float(dst_order["b_sub"] or 0) + float(src_order["b_sub"] or 0)
                    b_disc = float(dst_order["b_disc"] or 0) + float(src_order["b_disc"] or 0)
                    b_cgst = float(dst_order["b_cgst"] or 0) + float(src_order["b_cgst"] or 0)
                    b_sgst = float(dst_order["b_sgst"] or 0) + float(src_order["b_sgst"] or 0)
                    b_tot = float(dst_order["b_tot"] or 0) + float(src_order["b_tot"] or 0)
                    conn.execute(
                        "UPDATE bills SET subtotal = ?, cgst = ?, sgst = ?, discount_amount = ?, total = ? WHERE bill_id = ?",
                        (b_sub, b_cgst, b_sgst, b_disc, b_tot, dst_bid),
                    )
                    conn.execute("UPDATE bills SET bill_status = 'cancelled' WHERE bill_id = ?", (src_bid,))
                elif src_bid:
                    conn.execute("UPDATE bills SET order_id = ? WHERE bill_id = ?", (dst_oid, src_bid))
                merged_total = new_tot
            else:
                conn.execute("UPDATE orders SET table_id = ? WHERE order_id = ?", (dst_id, src_oid))
                merged_total = float(src_order["b_tot"] if src_order["b_tot"] is not None else (src_order["total"] or 0.0))
            conn.execute("UPDATE admin_tables SET table_status = 'available', running_bill = 0.0 WHERE id = ?", (src_id,))
            conn.execute("UPDATE admin_tables SET table_status = 'running_kot', running_bill = ? WHERE id = ?", (round(merged_total, 2), dst_id))
        conn.commit()
        EVENT_BUS.notify("tables_merged", f"Merged {len(src_ids)} table(s) into {dst_row['table_number']}")
        self._send_json({"ok": True})

    def _handle_delete_menu_item(self, conn: sqlite3.Connection, raw_id: str) -> None:
        try:
            item_id = int(raw_id)
        except ValueError:
            self._send_json({"error": "Invalid item id"}, status=400)
            return
        conn.execute("DELETE FROM admin_menu_items WHERE id = ?", (item_id,))
        conn.commit()
        EVENT_BUS.notify("menu_updated", f"Deleted menu item {item_id}")
        self._send_json({"ok": True})

    def _handle_list_menu_addons(self, conn: sqlite3.Connection, outlet_id: int | None) -> None:
        o_sql, o_params = outlet_clause("outlet_id", outlet_id)
        rows = conn.execute(
            f"SELECT id, outlet_id, name, price, cost FROM menu_addons WHERE {o_sql} ORDER BY name COLLATE NOCASE",
            o_params,
        ).fetchall()
        self._send_json(
            {
                "addons": [
                    {
                        "id": r["id"],
                        "outlet_id": r["outlet_id"],
                        "name": r["name"],
                        "price": float(r["price"] or 0.0),
                        "cost": float(r["cost"] or 0.0),
                    }
                    for r in rows
                ]
            }
        )

    def _handle_upsert_menu_addon(self, conn: sqlite3.Connection, body: dict) -> None:
        oid = int(body.get("outlet_id") or 79)
        name = str(body.get("name") or "").strip()
        if not name:
            self._send_json({"error": "Add-on name is required"}, status=400)
            return
        addon_id = str(body.get("id") or f"addon_{int(time.time() * 1000)}").strip()
        price = max(0.0, float(body.get("price") or 0.0))
        cost = max(0.0, float(body.get("cost") or 0.0))
        ts = now_str()
        conn.execute(
            """
            INSERT INTO menu_addons (id, outlet_id, name, price, cost, updated_at)
            VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
              name = excluded.name,
              price = excluded.price,
              cost = excluded.cost,
              updated_at = excluded.updated_at
            """,
            (addon_id, oid, name, price, cost, ts),
        )
        conn.commit()
        EVENT_BUS.notify("menu_updated", f"Updated add-on {name}")
        self._send_json({"ok": True, "addon": {"id": addon_id, "outlet_id": oid, "name": name, "price": price, "cost": cost}})

    def _handle_delete_menu_addon(self, conn: sqlite3.Connection, addon_id: str) -> None:
        conn.execute("DELETE FROM menu_addons WHERE id = ?", (addon_id,))
        conn.commit()
        EVENT_BUS.notify("menu_updated", f"Deleted add-on {addon_id}")
        self._send_json({"ok": True})

    def _handle_create_menu_category(self, conn: sqlite3.Connection, body: dict) -> None:
        oid = int(body.get("outlet_id") or 79)
        name = str(body.get("name") or body.get("category_name") or "").strip()
        if not name:
            self._send_json({"error": "Category name is required"}, status=400)
            return
        cat_id = self._ensure_category_id(conn, oid, name)
        conn.commit()
        EVENT_BUS.notify("menu_updated", f"Created category {name}")
        self._send_json({"ok": True, "category": {"id": cat_id, "category_name": name}})

    def _handle_delete_menu_category(self, conn: sqlite3.Connection, raw_id: str) -> None:
        try:
            cat_id = int(raw_id)
        except ValueError:
            self._send_json({"error": "Invalid category id"}, status=400)
            return
        conn.execute("DELETE FROM admin_menu_categories WHERE id = ?", (cat_id,))
        conn.commit()
        EVENT_BUS.notify("menu_updated", f"Deleted category {cat_id}")
        self._send_json({"ok": True})

    def _handle_bulk_menu_sizes(self, conn: sqlite3.Connection, body: dict) -> None:
        item_ids = [int(x) for x in (body.get("item_ids") or [])]
        variants = body.get("variants") if isinstance(body.get("variants"), list) else []
        if not item_ids or not variants:
            self._send_json({"error": "item_ids and variants are required"}, status=400)
            return
        for item_id in item_ids:
            conn.execute(
                "UPDATE admin_menu_items SET variants_json = ? WHERE id = ?",
                (json.dumps(variants), item_id),
            )
        conn.commit()
        EVENT_BUS.notify("menu_updated", f"Applied bulk sizes to {len(item_ids)} items")
        self._send_json({"ok": True, "updated": len(item_ids)})

    def _handle_import_menu_items(self, conn: sqlite3.Connection, body: dict) -> None:
        oid = int(body.get("outlet_id") or 79)
        items = body.get("items") if isinstance(body.get("items"), list) else []
        imported = 0
        for item in items:
            if not isinstance(item, dict):
                continue
            name = str(item.get("name") or "").strip()
            if not name:
                continue
            price = max(1.0, float(item.get("price") or 0.0))
            cost = max(0.0, float(item.get("cost_price") or 0.0))
            category = str(item.get("category") or "Menu").strip()
            cat_id = self._ensure_category_id(conn, oid, category)
            is_veg = 1 if item.get("is_veg", True) else 0
            conn.execute(
                """
                INSERT INTO admin_menu_items (
                  RestroID, category_id, item_name, item_price, cost_price, is_veg, is_available, display_order
                ) VALUES (?, ?, ?, ?, ?, ?, 1, 99)
                """,
                (oid, cat_id, name, price, cost, is_veg),
            )
            imported += 1
        conn.commit()
        EVENT_BUS.notify("menu_updated", f"Imported {imported} menu items")
        self._send_json({"ok": True, "imported": imported})

    def _handle_list_staff(self, conn: sqlite3.Connection, outlet_id: int | None) -> None:
        o_sql, o_params = outlet_clause("RestroID", outlet_id)
        rows = conn.execute(
            f"SELECT UserID, role, UserName, Email, FirstName, LastName, Status, phone_number FROM users WHERE {o_sql} ORDER BY UserID DESC",
            o_params,
        ).fetchall()
        staff = [
            {
                "id": r["UserID"],
                "name": f"{r['FirstName'] or ''} {r['LastName'] or ''}".strip() or r["UserName"],
                "username": r["UserName"],
                "email": r["Email"],
                "role": (r["role"] or "Staff").title(),
                "phone": r["phone_number"] or "",
                "status": r["Status"] or "active",
            }
            for r in rows
        ]
        self._send_json({"staff": staff})

    def _handle_create_staff(self, conn: sqlite3.Connection, body: dict) -> None:
        oid = int(body.get("outlet_id") or 79)
        name = str(body.get("name") or "").strip()
        if not name:
            self._send_json({"error": "Staff name required"}, status=400)
            return
        parts = name.split(" ", 1)
        first = parts[0]
        last = parts[1] if len(parts) > 1 else ""
        role = str(body.get("role") or "Waiter").strip()
        phone = str(body.get("phone") or "").strip()
        email = str(body.get("email") or f"{first.lower()}@liverestro.com").strip()
        uname = str(body.get("username") or first.lower()).strip()
        cur = conn.execute(
            """
            INSERT INTO users (role, RestroID, UserName, Email, pin, FirstName, LastName, Status, phone_number)
            VALUES (?, ?, ?, ?, '1234', ?, ?, 'active', ?)
            """,
            (role.lower(), oid, uname, email, first, last, phone),
        )
        conn.commit()
        self._send_json({"ok": True, "id": cur.lastrowid}, status=201)

    def _handle_update_staff(self, conn: sqlite3.Connection, raw_id: str, body: dict) -> None:
        try:
            uid = int(raw_id)
        except ValueError:
            self._send_json({"error": "Invalid staff id"}, status=400)
            return
        status = str(body.get("status") or "active")
        role = str(body.get("role") or "").strip()
        if role:
            conn.execute("UPDATE users SET Status = ?, role = ? WHERE UserID = ?", (status, role.lower(), uid))
        else:
            conn.execute("UPDATE users SET Status = ? WHERE UserID = ?", (status, uid))
        conn.commit()
        self._send_json({"ok": True})

    def _handle_list_banquets(self, conn: sqlite3.Connection, outlet_id: int | None) -> None:
        o_sql, o_params = outlet_clause("outlet_id", outlet_id)
        rows = conn.execute(
            f"SELECT * FROM banquet_bookings WHERE {o_sql} ORDER BY event_date ASC, created_at DESC",
            o_params,
        ).fetchall()
        self._send_json({"bookings": [dict(r) for r in rows]})

    def _handle_create_banquet(self, conn: sqlite3.Connection, body: dict) -> None:
        oid = int(body.get("outlet_id") or 79)
        bid = str(body.get("id") or f"BNQ-{int(time.time() * 1000)}").strip()
        cust = str(body.get("customer_name") or "").strip()
        if not cust:
            self._send_json({"error": "Customer name required"}, status=400)
            return
        phone = str(body.get("customer_phone") or "").strip()
        event_date = str(body.get("event_date") or today_str()).strip()
        hall = str(body.get("hall_name") or "Grand Banquet Hall").strip()
        guests = max(1, int(body.get("guest_count") or 50))
        pkg = float(body.get("package_amount") or 0.0)
        adv = float(body.get("advance_paid") or 0.0)
        status = str(body.get("status") or "Confirmed").strip()
        conn.execute(
            """
            INSERT INTO banquet_bookings (
              id, outlet_id, customer_name, customer_phone, event_date,
              hall_name, guest_count, package_amount, advance_paid, status, created_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (bid, oid, cust, phone, event_date, hall, guests, pkg, adv, status, now_str()),
        )
        conn.commit()
        self._send_json({"ok": True, "id": bid}, status=201)

    def _handle_update_banquet(self, conn: sqlite3.Connection, bid: str, body: dict) -> None:
        status = str(body.get("status") or "Confirmed").strip()
        conn.execute("UPDATE banquet_bookings SET status = ? WHERE id = ?", (status, bid))
        conn.commit()
        self._send_json({"ok": True})


def run_server(port: int = 8080) -> None:
    if not DB_PATH.exists():
        raise RuntimeError(f"Database not found at {DB_PATH}. Run import_sql.py first.")
    ensure_schema()
    start_db_watcher()
    server = ThreadingHTTPServer(("0.0.0.0", port), LiveRestroHandler)
    print(f"LiveRestro API listening on http://0.0.0.0:{port} (DB: {DB_PATH})")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nShutting down LiveRestro API.")
        server.shutdown()


if __name__ == "__main__":
    run_server(int(os.environ.get("PORT", "8080")))
