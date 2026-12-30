"""LiveRestro REST API & SSE HTTP server backed by SQLite."""

from __future__ import annotations

import html
import json
import os
import secrets
import socket
import sqlite3
import subprocess
import sys
import threading
import time
from datetime import datetime, timedelta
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
    get_operating_hours,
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
    set_operating_hours,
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

    def _verify_qr_token(
        self, conn: sqlite3.Connection, token: str
    ) -> tuple[int, int, str, str] | None:
        tok = (token or "").strip()
        if not tok:
            return None
        row = conn.execute(
            "SELECT outlet_id, table_id, table_number, zone_name, expires_at FROM qr_tokens WHERE token = ?",
            (tok,),
        ).fetchone()
        if not row:
            return None
        exp = str(row["expires_at"] or "").strip()
        if exp and exp < now_str():
            return None
        return (
            int(row["outlet_id"]),
            int(row["table_id"]),
            str(row["table_number"] or "Table"),
            str(row["zone_name"] or ""),
        )

    def _send_qr_forbidden(self, message: str) -> None:
        body = (
            "<!DOCTYPE html><html><head><meta charset='utf-8'/>"
            "<meta name='viewport' content='width=device-width,initial-scale=1'/>"
            "<title>Invalid Table QR</title>"
            "<style>body{font-family:system-ui,sans-serif;background:#f8fafc;color:#111827;"
            "display:flex;align-items:center;justify-content:center;min-height:100vh;margin:0;padding:16px;}"
            ".box{max-width:400px;background:#fff;border:1px solid #fecaca;border-radius:16px;padding:24px;text-align:center;}"
            "h2{color:#991b1b;margin:0 0 8px;font-size:18px;}p{color:#4b5563;font-size:14px;margin:0;}</style>"
            f"</head><body><div class='box'><h2>QR Verification Failed</h2><p>{html.escape(message)}</p></div></body></html>"
        ).encode("utf-8")
        self.send_response(403)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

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
            if path == "/customer-menu/logo.png":
                logo_path = Path(__file__).resolve().parent.parent / "assets" / "images" / "logo.png"
                if logo_path.exists():
                    data = logo_path.read_bytes()
                    self.send_response(200)
                    self.send_header("Content-Type", "image/png")
                    self.send_header("Cache-Control", "public, max-age=86400")
                    self.send_header("Content-Length", str(len(data)))
                    self.end_headers()
                    self.wfile.write(data)
                    return
                self._send_json({"error": "logo not found"}, status=404)
                return
            if path in ("/customer-menu", "/qr-order"):
                token = str(qs.get("token", [""])[0] or "").strip()
                resolved = self._verify_qr_token(conn, token)
                if resolved is None:
                    self._send_qr_forbidden(
                        "Invalid or tampered Table QR link. Please scan the QR code placed on your table."
                    )
                    return
                tok_oid, tok_tid, tok_tnum, tok_zone = resolved
                self._handle_qr_order_page(
                    conn,
                    tok_oid,
                    {
                        "table": [tok_tnum],
                        "table_id": [str(tok_tid)],
                        "zone": [tok_zone],
                        "token": [token],
                    },
                )
                return
            if path == "/api/v1/qr-codes/restaurant-info":
                dash = query_dashboard(conn, outlet_id, "today")
                r_row = conn.execute(
                    "SELECT * FROM restaurants WHERE RestroID = ?",
                    (dash["outlet_id"],),
                ).fetchone()
                phone = ""
                if r_row:
                    keys = r_row.keys()
                    phone = str(
                        (r_row["PhoneNumber"] if "PhoneNumber" in keys else None)
                        or (r_row["phone_number"] if "phone_number" in keys else None)
                        or "+91 81280 10202"
                    )
                self._send_json(
                    {
                        "success": True,
                        "data": {
                            "restaurant_name": dash["restaurant_name"],
                            "phone_number": phone or "+91 81280 10202",
                        },
                    }
                )
                return
            if path == "/api/v1/qr-codes/customer-menu/all":
                base_url = str(qs.get("baseUrl", ["https://pos.liverestro.com"])[0] or "https://pos.liverestro.com").rstrip("/")
                oid = outlet_id or 79
                rows = query_tables(conn, oid)
                zones_map: dict[str, dict] = {}
                ts_now = now_str()
                perm_exp = "2099-12-31 23:59:59"
                changed = False
                for idx_t, t in enumerate(rows):
                    z_name = str(t.get("zone") or "DINING HALL")
                    t_id = int(t.get("id") or (idx_t + 1))
                    t_num = str(t.get("short_name") or t.get("name") or f"Table {idx_t + 1}")
                    existing = conn.execute(
                        """
                        SELECT token, table_number, zone_name, expires_at
                        FROM qr_tokens
                        WHERE outlet_id = ? AND table_id = ?
                        ORDER BY created_at DESC, rowid DESC
                        LIMIT 1
                        """,
                        (oid, t_id),
                    ).fetchone()
                    if existing:
                        tok = str(existing["token"])
                        if (
                            str(existing["table_number"] or "") != t_num
                            or str(existing["zone_name"] or "") != z_name
                            or str(existing["expires_at"] or "") < perm_exp
                        ):
                            conn.execute(
                                """
                                UPDATE qr_tokens
                                SET table_number = ?, zone_name = ?, expires_at = ?
                                WHERE token = ?
                                """,
                                (t_num, z_name, perm_exp, tok),
                            )
                            changed = True
                    else:
                        tok = secrets.token_hex(16)
                        conn.execute(
                            """
                            INSERT INTO qr_tokens (
                              token, outlet_id, table_id, table_number, zone_name, created_at, expires_at
                            ) VALUES (?, ?, ?, ?, ?, ?, ?)
                            """,
                            (tok, oid, t_id, t_num, z_name, ts_now, perm_exp),
                        )
                        changed = True
                    z_entry = zones_map.setdefault(
                        z_name,
                        {"zone_id": len(zones_map) + 1, "table_count": 0, "tables": []},
                    )
                    z_entry["table_count"] += 1
                    z_entry["tables"].append(
                        {
                            "table_id": t_id,
                            "table_number": t_num,
                            "capacity": int(t.get("capacity") or 4),
                            "zone_name": z_name,
                            "token": tok,
                            "url": f"{base_url}/customer-menu?token={tok}",
                            "qr_code": "",
                        }
                    )
                if changed:
                    conn.commit()
                self._send_json(
                    {
                        "success": True,
                        "data": {
                            "RestroID": oid,
                            "baseUrl": base_url,
                            "generatedAt": ts_now,
                            "zones": zones_map,
                        },
                    }
                )
                return
            if path.startswith("/api/v1/qr-codes/validate-token/"):
                tok = path.rsplit("/", 1)[-1].strip()
                row = conn.execute("SELECT * FROM qr_tokens WHERE token = ?", (tok,)).fetchone()
                if not row:
                    self._send_json({"success": False, "error": "Invalid token"}, status=404)
                    return
                dash = query_dashboard(conn, int(row["outlet_id"]), "today")
                self._send_json(
                    {
                        "success": True,
                        "data": {
                            "RestroID": int(row["outlet_id"]),
                            "table_id": int(row["table_id"]),
                            "zone_name": str(row["zone_name"]),
                            "table_name": str(row["table_number"]),
                            "restaurant_name": dash["restaurant_name"],
                        },
                    }
                )
                return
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
                op_open, op_close = get_operating_hours(conn)
                self._send_json(
                    {
                        "ok": True,
                        "outlet_id": dash["outlet_id"],
                        "restaurant_name": dash["restaurant_name"],
                        "is_online": dash["is_online"],
                        "opening_time": op_open,
                        "closing_time": op_close,
                        "settings": {
                            "is_online": dash["is_online"],
                            "opening_time": op_open,
                            "closing_time": op_close,
                        },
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
            elif path == "/api/v1/auth/register":
                self._handle_register(conn, body)
            elif path == "/api/v1/auth/login/identify":
                self._handle_auth_identify(conn, body)
            elif path == "/api/v1/auth/verify-pin":
                self._handle_verify_pin(conn, body)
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
            elif len(parts) == 5 and parts[:3] == ["api", "v1", "tables"] and parts[4] == "merge":
                merged_body = dict(body)
                merged_body.setdefault("target_table_id", int(parts[3]) if parts[3].isdigit() else parts[3])
                self._handle_merge_tables(conn, merged_body)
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
            elif path in ("/api/v1/orders/qr", "/api/qr-orders", "/api/v1/orders/public/create"):
                self._handle_create_qr_order(conn, body)
            elif (
                (len(parts) == 6 and parts[:3] == ["api", "v1", "orders"] and parts[4:] == ["qr", "accept"])
                or (len(parts) == 4 and parts[:2] == ["api", "qr-orders"] and parts[3] == "accept")
            ):
                order_id = int(parts[3] if parts[1] == "v1" else parts[2])
                o_row = conn.execute(
                    "SELECT outlet_id, table_id FROM orders WHERE order_id = ?",
                    (order_id,),
                ).fetchone()
                ts = now_str()
                conn.execute(
                    "UPDATE orders SET status = 'accepted', kot_sent = 1, updated_at = ? WHERE order_id = ?",
                    (ts, order_id),
                )
                if o_row:
                    existing_kot = conn.execute(
                        "SELECT id FROM kots WHERE order_id = ? LIMIT 1",
                        (order_id,),
                    ).fetchone()
                    if existing_kot is None:
                        oi_rows = conn.execute(
                            "SELECT ItemName, quantity, Price, modifications_json, special_instructions FROM order_items WHERE order_id = ? AND COALESCE(is_deleted, 0) = 0",
                            (order_id,),
                        ).fetchall()
                        kot_items = [
                            {
                                "name": r["ItemName"] or "Item",
                                "quantity": int(r["quantity"] or 1),
                                "unit_price": float(r["Price"] or 0.0),
                                "modifications": json.loads(r["modifications_json"]) if r["modifications_json"] else [],
                                "special_instructions": r["special_instructions"] or "",
                            }
                            for r in oi_rows
                        ]
                        conn.execute(
                            "INSERT INTO kots (outlet_id, order_id, kot_number, status, items_json, created_at) VALUES (?, ?, ?, 'pending', ?, ?)",
                            (o_row["outlet_id"] or 79, order_id, f"KOT-{order_id}", json.dumps(kot_items), ts),
                        )
                    refresh_table_state(conn, o_row["table_id"], preferred_status="running_kot")
                conn.commit()
                EVENT_BUS.notify("qr_accepted", f"QR order #{order_id} accepted")
                self._send_json({"ok": True})
            elif (
                (len(parts) == 6 and parts[:3] == ["api", "v1", "orders"] and parts[4:] == ["qr", "decline"])
                or (len(parts) == 4 and parts[:2] == ["api", "qr-orders"] and parts[3] == "decline")
            ):
                order_id = int(parts[3] if parts[1] == "v1" else parts[2])
                o_row = conn.execute(
                    "SELECT table_id FROM orders WHERE order_id = ?",
                    (order_id,),
                ).fetchone()
                conn.execute("UPDATE orders SET status = 'declined', updated_at = ? WHERE order_id = ?", (now_str(), order_id))
                if o_row:
                    refresh_table_state(conn, o_row["table_id"])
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
        new_open = body.get("opening_time", settings.get("opening_time"))
        new_close = body.get("closing_time", settings.get("closing_time"))
        has_hours = new_open is not None or new_close is not None
        op_open, op_close = (
            set_operating_hours(conn, new_open, new_close)
            if has_hours
            else get_operating_hours(conn)
        )
        has_online = "is_online" in body or "is_online" in settings
        if has_online:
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
        else:
            row = conn.execute(
                "SELECT is_online FROM store_state WHERE outlet_id = ?",
                (outlet_id,),
            ).fetchone()
            is_online = int(row["is_online"]) if row else 1
        if has_hours and not has_online:
            EVENT_BUS.notify("settings_updated", f"Operating hours updated: {op_open} - {op_close}")
        else:
            EVENT_BUS.notify("store_status", "Store is now Online" if is_online else "Store is now Offline")
        self._send_json(
            {
                "ok": True,
                "is_online": bool(is_online),
                "opening_time": op_open,
                "closing_time": op_close,
            }
        )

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
        upi_id = str(order.get("merchant_upi_id") or "").strip()
        if upi_id:
            ro_tot = float(round(tot))
            pay_ln = f"SCAN / PAY UPI: Rs.{ro_tot:.2f}"
            upi_ln = f"UPI ID: {upi_id}"
            raw.extend(f"{sep}\r\n{pay_ln}\r\n{upi_ln}\r\n".encode("ascii", "replace"))
            lines.extend([sep, pay_ln.center(cols), upi_ln.center(cols)])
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

    def _outlet_name_for(self, conn: sqlite3.Connection, oid: int) -> str:
        row = conn.execute(
            "SELECT RestroName FROM restaurants WHERE RestroID = ? LIMIT 1",
            (oid,),
        ).fetchone()
        return str(row["RestroName"]) if row and row["RestroName"] else "LiveRestro"

    def _handle_register(self, conn: sqlite3.Connection, body: dict) -> None:
        biz = str(body.get("business_name") or body.get("restaurant_name") or "").strip()
        name = str(body.get("name") or "").strip()
        raw_phone = str(body.get("phone") or body.get("phone_number") or "")
        digits = "".join(ch for ch in raw_phone if ch.isdigit())[-10:]
        pin = str(body.get("pin") or "").strip()
        if not biz or not name:
            self._send_json({"ok": False, "error": "Business name and your name are required"}, status=400)
            return
        if len(digits) != 10:
            self._send_json({"ok": False, "error": "Enter a valid 10-digit mobile number"}, status=400)
            return
        if len(pin) != 4 or not pin.isdigit():
            self._send_json({"ok": False, "error": "Enter a 4-digit PIN"}, status=400)
            return
        dup = self._find_user_by_identifier(conn, digits)
        if dup is not None:
            self._send_json({"ok": False, "error": "Phone number already registered"}, status=409)
            return
        max_row = conn.execute("SELECT COALESCE(MAX(RestroID), 79) FROM restaurants").fetchone()
        new_oid = int(max_row[0] or 79) + 1
        conn.execute(
            """
            INSERT INTO restaurants (RestroID, RestroName, RestroEmail, RestroPhone, Status)
            VALUES (?, ?, ?, ?, 'active')
            """,
            (new_oid, biz, f"+91{digits}@liverestro.local", digits),
        )
        conn.execute(
            "INSERT OR IGNORE INTO store_state (outlet_id, is_online, updated_at) VALUES (?, 1, ?)",
            (new_oid, now_str()),
        )
        cur = conn.execute(
            """
            INSERT INTO users (role, RestroID, UserName, Email, pin, FirstName, LastName, Status, phone_number)
            VALUES ('owner', ?, ?, ?, ?, ?, '', 'active', ?)
            """,
            (new_oid, digits, f"+91{digits}@liverestro.local", pin, name, digits),
        )
        conn.commit()
        new_uid = int(cur.lastrowid or 0)
        self._send_json(
            {
                "ok": True,
                "token": f"lr-session-{new_uid}",
                "refreshToken": f"lr-refresh-{new_uid}",
                "user": {
                    "id": new_uid,
                    "name": name,
                    "role": "owner",
                    "outlet_id": new_oid,
                    "business_name": biz,
                    "phone_number": digits,
                },
            },
            status=201,
        )

    def _handle_login(self, conn: sqlite3.Connection, body: dict) -> None:
        identifier = str(
            body.get("identifier") or body.get("email") or body.get("phone_number") or ""
        ).strip()
        digits = "".join(ch for ch in identifier if ch.isdigit())
        pin = str(body.get("pin") or body.get("password") or "").strip()
        user = conn.execute(
            """
            SELECT UserID, role, RestroID, UserName, Email, pin, FirstName, LastName, Status, phone_number
            FROM users
            WHERE (LOWER(UserName) = LOWER(?) OR LOWER(Email) = LOWER(?) OR phone_number = ? OR phone_number = ? OR LOWER(FirstName) = LOWER(?))
              AND (Status IS NULL OR Status = 'active')
            LIMIT 1
            """,
            (identifier, identifier, identifier, digits or identifier, identifier),
        ).fetchone()

        if user is None:
            self._send_json({"ok": False, "error": "Invalid user or PIN"}, status=401)
            return

        stored_pin = (user["pin"] or "").strip()
        if not stored_pin or pin != stored_pin:
            self._send_json({"ok": False, "error": "Incorrect PIN"}, status=401)
            return

        oid = int(user["RestroID"] or 79)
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
                    "outlet_id": oid,
                    "business_name": self._outlet_name_for(conn, oid),
                    "phone_number": str(user["phone_number"] or ""),
                },
            }
        )

    def _find_user_by_identifier(self, conn: sqlite3.Connection, identifier: str):
        ident = identifier.strip()
        digits = "".join(ch for ch in ident if ch.isdigit())
        return conn.execute(
            """
            SELECT UserID, role, RestroID, UserName, Email, pin, FirstName, LastName, Status, phone_number
            FROM users
            WHERE (LOWER(UserName) = LOWER(?) OR LOWER(Email) = LOWER(?) OR phone_number = ? OR phone_number = ? OR LOWER(FirstName) = LOWER(?))
              AND (Status IS NULL OR Status = 'active')
            LIMIT 1
            """,
            (ident, ident, ident, digits or ident, ident),
        ).fetchone()

    def _handle_auth_identify(self, conn: sqlite3.Connection, body: dict) -> None:
        phone = str(body.get("phone_number") or body.get("identifier") or "").strip()
        user = self._find_user_by_identifier(conn, phone)
        if user is None:
            self._send_json({"ok": False, "exists": False, "error": "Account not found"}, status=404)
            return
        oid = int(user["RestroID"] or 79)
        full_name = f"{user['FirstName'] or ''} {user['LastName'] or ''}".strip() or user["UserName"]
        self._send_json(
            {
                "ok": True,
                "exists": True,
                "user": {
                    "id": user["UserID"],
                    "name": full_name,
                    "role": user["role"] or "staff",
                    "outlet_id": oid,
                    "business_name": self._outlet_name_for(conn, oid),
                    "phone_number": str(user["phone_number"] or ""),
                },
            }
        )

    def _handle_verify_pin(self, conn: sqlite3.Connection, body: dict) -> None:
        pin = str(body.get("pin") or "").strip()
        if not pin:
            self._send_json({"ok": False, "verified": False, "error": "PIN required"}, status=400)
            return
        row = conn.execute(
            "SELECT UserID FROM users WHERE pin = ? AND (Status IS NULL OR Status = 'active') LIMIT 1",
            (pin,),
        ).fetchone()
        if row is not None:
            self._send_json({"ok": True, "verified": True})
            return
        self._send_json({"ok": False, "verified": False, "error": "Incorrect PIN"}, status=401)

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

    def _resolve_qr_item_price(
        self, conn: sqlite3.Connection, outlet_id: int, item: dict, fallback: float
    ) -> float:
        raw_iid = item.get("item_id")
        if raw_iid is None or not str(raw_iid).isdigit():
            return max(0.0, float(fallback))
        m_row = conn.execute(
            "SELECT item_price, variants_json FROM admin_menu_items WHERE id = ? AND RestroID = ?",
            (int(raw_iid), outlet_id),
        ).fetchone()
        if not m_row:
            return max(0.0, float(fallback))
        base = float(m_row["item_price"] or 0.0)
        iname = str(item.get("name") or "")
        variants = db._safe_json_list(m_row["variants_json"])
        for v in variants:
            if isinstance(v, dict):
                vname = str(v.get("name") or v.get("label") or "").strip()
                if vname and f"({vname})" in iname:
                    base = float(v.get("price") or base)
                    break
        mods = item.get("modifications") or []
        addon_sum = 0.0
        if isinstance(mods, list) and mods:
            addon_rows = conn.execute(
                "SELECT name, price FROM menu_addons WHERE outlet_id = ? OR outlet_id IS NULL",
                (outlet_id,),
            ).fetchall()
            addon_prices = {str(r["name"]).strip().lower(): float(r["price"] or 0.0) for r in addon_rows}
            for m in mods:
                ms = str(m).strip()
                if ms.startswith("+ "):
                    aname = ms[2:].split(" (", 1)[0].strip().lower()
                    addon_sum += addon_prices.get(aname, 0.0)
        return round(base + addon_sum, 2)

    def _handle_create_qr_order(self, conn: sqlite3.Connection, body: dict) -> None:
        token = str(body.get("token") or body.get("qr_token") or "").strip()
        resolved = self._verify_qr_token(conn, token)
        if resolved is None:
            self._send_json(
                {"ok": False, "error": "Invalid or expired QR token. Please scan your table QR again."},
                status=403,
            )
            return
        outlet_id, table_id, tok_tnum, _tok_zone = resolved
        t_row = conn.execute(
            "SELECT table_number FROM admin_tables WHERE id = ? AND RestroID = ?",
            (table_id, outlet_id),
        ).fetchone()
        table_name = str(t_row["table_number"]) if t_row else tok_tnum
        customer_name = str(body.get("customer_name") or "QR Guest")
        items = body.get("items") or []
        if not items:
            self._send_json({"ok": False, "error": "At least one item is required"}, status=400)
            return
        ts = now_str()

        # Check if this table already has an active / pending order to append repeat QR items to
        existing = None
        if table_id is not None:
            existing = conn.execute(
                """
                SELECT * FROM orders
                WHERE outlet_id = ? AND table_id = ?
                  AND LOWER(COALESCE(status, '')) NOT IN ('settled', 'completed', 'cancelled', 'declined')
                ORDER BY order_id DESC
                LIMIT 1
                """,
                (outlet_id, table_id),
            ).fetchone()

        if existing:
            oid = int(existing["order_id"])
            kot_batch_items = []
            for item in items:
                q = max(1, int(item.get("quantity") if item.get("quantity") is not None else item.get("qty", 1)))
                raw_p = float(item.get("unit_price") if item.get("unit_price") is not None else item.get("price", 0.0))
                p = self._resolve_qr_item_price(conn, outlet_id, item, raw_p)
                iname = str(item.get("name") or item.get("ItemName") or "Item")
                iid = resolve_item_id(conn, outlet_id, iname, item.get("item_id"))
                mods = item.get("modifications") or []
                mods_json = json.dumps(mods if isinstance(mods, list) else [])
                notes = str(item.get("special_instructions") or "").strip()
                item_status = "pending" if str(existing["status"]).lower() == "pending" else "sent_to_kitchen"
                cur_oi = conn.execute(
                    """
                    INSERT INTO order_items (
                      order_id, item_id, ItemName, Price, quantity, status,
                      created_at, modifications_json, special_instructions
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (oid, iid, iname, p, q, item_status, ts, mods_json, notes),
                )
                kot_batch_items.append({
                    "name": iname,
                    "quantity": q,
                    "unit_price": p,
                    "modifications": mods if isinstance(mods, list) else [],
                    "special_instructions": notes,
                })
                b_row = conn.execute("SELECT bill_id FROM bills WHERE order_id = ?", (oid,)).fetchone()
                if b_row:
                    conn.execute(
                        """
                        INSERT INTO bill_items (
                          bill_id, order_item_id, item_id, ItemName, quantity, price, total,
                          modifications_json, special_instructions
                        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                        (b_row["bill_id"], cur_oi.lastrowid, iid, iname, q, p, round(q * p, 2), mods_json, notes),
                    )

            all_oi = conn.execute(
                "SELECT Price, quantity FROM order_items WHERE order_id = ? AND COALESCE(is_deleted, 0) = 0",
                (oid,),
            ).fetchall()
            new_qty = sum(int(r["quantity"] or 1) for r in all_oi)
            new_sub = round(sum(float(r["Price"] or 0.0) * int(r["quantity"] or 1) for r in all_oi), 2)
            prev_sub = float(existing["subtotal"] or 0.0)
            prev_tax = float(existing["tax_amount"] or 0.0)
            tax_ratio = (prev_tax / prev_sub) if prev_sub > 0 else 0.05
            new_tax = round(new_sub * tax_ratio, 2)
            new_total = round(new_sub + new_tax, 2)
            conn.execute(
                """
                UPDATE orders
                SET total_items = ?, subtotal = ?, tax_amount = ?, total = ?, updated_at = ?
                WHERE order_id = ?
                """,
                (new_qty, new_sub, new_tax, new_total, ts, oid),
            )
            b_row = conn.execute("SELECT bill_id, discount_amount FROM bills WHERE order_id = ?", (oid,)).fetchone()
            if b_row:
                disc = float(b_row["discount_amount"] or 0.0)
                b_total = round(max(0.0, new_sub - disc) + new_tax, 2)
                cgst = round(new_tax / 2, 2)
                sgst = round(new_tax - cgst, 2)
                conn.execute(
                    "UPDATE bills SET subtotal = ?, cgst = ?, sgst = ?, total = ?, amount_due = ? WHERE bill_id = ?",
                    (new_sub, cgst, sgst, b_total, b_total, b_row["bill_id"]),
                )
            if str(existing["status"]).lower() != "pending" and kot_batch_items:
                kot_seq = conn.execute("SELECT COUNT(*) FROM kots WHERE order_id = ?", (oid,)).fetchone()[0] + 1
                conn.execute(
                    "INSERT INTO kots (outlet_id, order_id, kot_number, status, items_json, created_at) VALUES (?, ?, ?, 'pending', ?, ?)",
                    (outlet_id, oid, f"KOT-{oid}-{kot_seq}", json.dumps(kot_batch_items), ts),
                )
            conn.commit()
            EVENT_BUS.notify("qr_repeat_order", f"Added more items to {table_name} (Order #{oid})")
            self._send_json({"ok": True, "order_id": oid, "is_repeat_order": True}, status=201)
            return

        priced_items = []
        for item in items:
            q = max(1, int(item.get("quantity") if item.get("quantity") is not None else item.get("qty", 1)))
            raw_p = float(item.get("unit_price") if item.get("unit_price") is not None else item.get("price", 0.0))
            p = self._resolve_qr_item_price(conn, outlet_id, item, raw_p)
            priced_items.append((item, q, p))

        subtotal = round(sum(p * q for _, q, p in priced_items), 2)
        tax = round(subtotal * 0.05, 2)
        total = round(subtotal + tax, 2)
        total_qty = sum(q for _, q, _ in priced_items)
        cur_o = conn.execute(
            """
            INSERT INTO orders (
              outlet_id, table_id, order_number, status, order_type,
              created_at, updated_at, total_items, subtotal, customer_name,
              total, tax_amount, qr_order
            ) VALUES (?, ?, ?, 'pending', 'dine-in', ?, ?, ?, ?, ?, ?, ?, 1)
            """,
            (outlet_id, table_id, f"QR-{datetime.now().strftime('%H%M%S')}", ts, ts, total_qty, subtotal, customer_name, total, tax),
        )
        oid = cur_o.lastrowid
        for item, q, p in priced_items:
            iname = str(item.get("name") or item.get("ItemName") or "Item")
            iid = resolve_item_id(conn, outlet_id, iname, item.get("item_id"))
            mods = item.get("modifications") or []
            mods_json = json.dumps(mods if isinstance(mods, list) else [])
            notes = str(item.get("special_instructions") or "").strip()
            conn.execute(
                """
                INSERT INTO order_items (
                  order_id, item_id, ItemName, Price, quantity, status,
                  created_at, modifications_json, special_instructions
                ) VALUES (?, ?, ?, ?, ?, 'pending', ?, ?, ?)
                """,
                (oid, iid, iname, p, q, ts, mods_json, notes),
            )
        conn.commit()
        EVENT_BUS.notify("new_qr_order", f"New QR order from {table_name}")
        self._send_json({"ok": True, "order_id": oid, "is_repeat_order": False}, status=201)

    def _handle_qr_order_page(self, conn: sqlite3.Connection, outlet_id: int, qs: dict) -> None:
        table_name = str(qs.get("table", ["Table 1"])[0] or "Table 1")
        zone_name = str(qs.get("zone", [""])[0] or "")
        token = str(qs.get("token", [""])[0] or "")
        dash = query_dashboard(conn, outlet_id, "today")
        r_name = html.escape(str(dash.get("restaurant_name") or "LiveRestro POS"))
        z_esc = html.escape(zone_name)
        t_only_esc = html.escape(table_name)
        t_label = f"{zone_name} • {table_name}" if zone_name else table_name
        t_esc = html.escape(t_label)
        items = query_menu(conn, outlet_id)
        addon_rows = conn.execute(
            "SELECT id, name, price FROM menu_addons WHERE outlet_id = ? OR outlet_id IS NULL ORDER BY name COLLATE NOCASE",
            (outlet_id,),
        ).fetchall()
        addons = [
            {"id": str(r["id"]), "name": str(r["name"]), "price": float(r["price"] or 0.0)}
            for r in addon_rows
        ]
        # Read CGST/SGST tax settings if configured, default to 2.5% + 2.5% (5% GST)
        cgst_pct = 2.5
        sgst_pct = 2.5
        try:
            s_rows = conn.execute(
                "SELECT setting_key, setting_value FROM restaurant_settings WHERE outlet_id = ?",
                (outlet_id,),
            ).fetchall()
            s_map = {str(r["setting_key"]).lower(): str(r["setting_value"]) for r in s_rows}
            if "cgst_rate" in s_map:
                cgst_pct = float(s_map["cgst_rate"])
            if "sgst_rate" in s_map:
                sgst_pct = float(s_map["sgst_rate"])
        except Exception:
            pass
        items_json = json.dumps(items)
        addons_json = json.dumps(addons)
        zone_pill_html = (
            f'<span class="pill pill-zone"><span class="pill-ico">📍</span>{z_esc}</span>'
            if zone_name
            else ""
        )
        page = f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,viewport-fit=cover" />
<title>{r_name} — {t_esc}</title>
<style>
  :root {{
    --plum: #734866;
    --plum-dark: #5b3650;
    --plum-soft: #f5eff3;
    --plum-border: #e5d6e0;
    --green: #16a34a;
    --green-soft: #ecfdf3;
    --green-border: #86efac;
    --ink: #111827;
    --muted: #6b7280;
    --bg: #f6f4f7;
    --card: #ffffff;
    --line: #eae6ec;
    --radius: 16px;
    --shadow-sm: 0 2px 8px rgba(17, 24, 39, 0.05);
    --shadow-md: 0 8px 24px rgba(115, 72, 102, 0.14);
  }}
  * {{ box-sizing: border-box; -webkit-tap-highlight-color: transparent; }}
  html, body {{ margin: 0; padding: 0; }}
  body {{
    font-family: 'Inter', system-ui, -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
    background: var(--bg);
    color: var(--ink);
    padding-bottom: calc(96px + env(safe-area-inset-bottom));
    min-height: 100vh;
  }}

  /* Pending Order Status Banner */
  .order-banner {{
    display: none;
    background: linear-gradient(90deg, #fffbeb 0%, #fef3c7 100%);
    border-bottom: 1px solid #fde68a;
    padding: 10px 14px;
    align-items: center;
    justify-content: space-between;
    gap: 10px;
  }}
  .order-banner.show {{ display: flex; }}
  .ob-left {{ display: flex; flex-direction: column; gap: 2px; }}
  .ob-title {{ font-size: 13.5px; font-weight: 800; color: #1f2937; }}
  .ob-sub {{ font-size: 12px; font-weight: 600; color: #92400e; display: flex; align-items: center; gap: 6px; }}
  .ob-right {{ display: flex; align-items: center; gap: 8px; }}
  .ob-timer {{
    font-variant-numeric: tabular-nums;
    font-size: 12.5px;
    font-weight: 800;
    color: #1d4ed8;
    background: #eff6ff;
    border: 1px solid #bfdbfe;
    border-radius: 999px;
    padding: 4px 10px;
  }}
  .ob-close {{
    width: 28px; height: 28px;
    border-radius: 8px;
    border: none;
    background: #ef4444;
    color: #fff;
    font-size: 16px;
    font-weight: 700;
    cursor: pointer;
    display: inline-flex; align-items: center; justify-content: center;
  }}

  /* Sticky Top Header */
  header {{
    position: sticky;
    top: 0;
    z-index: 20;
    background: rgba(255, 255, 255, 0.94);
    backdrop-filter: blur(12px);
    -webkit-backdrop-filter: blur(12px);
    border-bottom: 1px solid var(--line);
    box-shadow: 0 2px 12px rgba(17, 24, 39, 0.04);
  }}
  .hdr-inner {{
    max-width: 680px;
    margin: 0 auto;
    padding: 10px 14px 12px;
  }}
  .hdr-top {{
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 10px;
  }}
  .brand-wrap {{ display: flex; align-items: center; gap: 8px; min-width: 0; }}
  .brand-logo {{
    height: 30px;
    width: auto;
    max-width: 126px;
    object-fit: contain;
    display: block;
  }}
  .brand-fallback {{
    display: none;
    font-size: 20px;
    font-weight: 900;
    color: var(--plum);
    letter-spacing: -0.02em;
  }}
  .hdr-meta {{
    display: flex;
    flex-direction: column;
    align-items: flex-end;
    gap: 4px;
    min-width: 0;
  }}
  .restro-name {{
    font-size: 14.5px;
    font-weight: 800;
    color: var(--ink);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
    max-width: 210px;
  }}
  .pill-row {{ display: flex; gap: 6px; flex-wrap: wrap; justify-content: flex-end; }}
  .pill {{
    display: inline-flex;
    align-items: center;
    gap: 4px;
    font-size: 11px;
    font-weight: 700;
    padding: 3px 9px;
    border-radius: 999px;
    white-space: nowrap;
  }}
  .pill-zone {{ background: #eff6ff; color: #1e40af; border: 1px solid #dbeafe; }}
  .pill-table {{ background: var(--plum-soft); color: var(--plum-dark); border: 1px solid var(--plum-border); }}

  /* Search & Quick Actions */
  .search-row {{
    display: flex;
    align-items: center;
    gap: 8px;
    margin-top: 10px;
  }}
  .search-box {{
    position: relative;
    flex: 1;
    min-width: 0;
  }}
  .search-box svg {{
    position: absolute;
    left: 12px;
    top: 50%;
    transform: translateY(-50%);
    width: 16px;
    height: 16px;
    color: #9ca3af;
    pointer-events: none;
  }}
  .search-input {{
    width: 100%;
    height: 40px;
    padding: 0 34px 0 36px;
    border-radius: 12px;
    border: 1.5px solid #e5e7eb;
    background: #faf9fb;
    font-size: 13.5px;
    color: var(--ink);
    outline: none;
    transition: border-color .15s, background .15s, box-shadow .15s;
  }}
  .search-input:focus {{
    border-color: var(--plum);
    background: #fff;
    box-shadow: 0 0 0 3px rgba(115, 72, 102, 0.12);
  }}
  .search-clear {{
    position: absolute;
    right: 8px;
    top: 50%;
    transform: translateY(-50%);
    width: 22px; height: 22px;
    border: none;
    border-radius: 50%;
    background: #e5e7eb;
    color: #4b5563;
    font-size: 13px;
    line-height: 1;
    cursor: pointer;
    display: none;
    align-items: center; justify-content: center;
  }}
  .search-clear.show {{ display: inline-flex; }}
  .hdr-cart-btn {{
    position: relative;
    width: 42px; height: 40px;
    border-radius: 12px;
    border: 1.5px solid var(--plum-border);
    background: #fff;
    color: var(--plum);
    display: inline-flex;
    align-items: center;
    justify-content: center;
    cursor: pointer;
    flex-shrink: 0;
    transition: transform .12s, background .15s;
  }}
  .hdr-cart-btn:active {{ transform: scale(0.95); }}
  .hdr-cart-badge {{
    position: absolute;
    top: -6px;
    right: -6px;
    min-width: 19px;
    height: 19px;
    padding: 0 5px;
    border-radius: 999px;
    background: var(--plum);
    color: #fff;
    font-size: 10.5px;
    font-weight: 800;
    display: none;
    align-items: center;
    justify-content: center;
    border: 2px solid #fff;
  }}
  .hdr-cart-badge.show {{ display: inline-flex; }}

  /* Filter strip */
  .filter-strip {{
    display: flex;
    align-items: center;
    gap: 8px;
    margin-top: 8px;
  }}
  .veg-toggle {{
    display: inline-flex;
    align-items: center;
    gap: 6px;
    padding: 5px 11px;
    border-radius: 999px;
    border: 1.5px solid #e5e7eb;
    background: #fff;
    font-size: 12px;
    font-weight: 700;
    color: #374151;
    cursor: pointer;
    transition: all .15s;
  }}
  .veg-toggle.active {{
    border-color: var(--green);
    background: var(--green-soft);
    color: #166534;
  }}
  .veg-sq {{
    width: 14px; height: 14px;
    border-radius: 3px;
    border: 1.5px solid var(--green);
    display: inline-flex; align-items: center; justify-content: center;
    flex-shrink: 0;
    background: #fff;
  }}
  .veg-sq::after {{
    content: '';
    width: 6px; height: 6px;
    border-radius: 50%;
    background: var(--green);
  }}
  .veg-sq.nonveg {{ border-color: #dc2626; }}
  .veg-sq.nonveg::after {{
    border-radius: 0;
    width: 0; height: 0;
    background: transparent;
    border-left: 4px solid transparent;
    border-right: 4px solid transparent;
    border-bottom: 7px solid #dc2626;
  }}

  /* Main Container */
  .wrap {{
    max-width: 680px;
    margin: 0 auto;
    padding: 12px 12px 24px;
  }}

  /* Category Cards */
  .cats {{
    display: flex;
    gap: 10px;
    overflow-x: auto;
    padding: 2px 2px 12px;
    scroll-snap-type: x proximity;
    scrollbar-width: none;
  }}
  .cats::-webkit-scrollbar {{ display: none; }}
  .cat-card {{
    flex: 0 0 auto;
    min-width: 82px;
    scroll-snap-align: start;
    background: #fff;
    border: 1.5px solid var(--line);
    border-radius: 16px;
    padding: 10px 10px 9px;
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 5px;
    cursor: pointer;
    box-shadow: var(--shadow-sm);
    transition: all .16s ease;
  }}
  .cat-card:active {{ transform: scale(0.96); }}
  .cat-card.active {{
    background: var(--green-soft);
    border-color: var(--green);
    box-shadow: 0 4px 12px rgba(22, 163, 74, 0.14);
  }}
  .cat-ico {{
    width: 40px; height: 40px;
    border-radius: 12px;
    background: #f3f1f5;
    display: flex; align-items: center; justify-content: center;
    font-size: 21px;
  }}
  .cat-card.active .cat-ico {{ background: #dcfce7; }}
  .cat-name {{
    font-size: 12px;
    font-weight: 800;
    color: var(--ink);
    text-align: center;
    max-width: 84px;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }}
  .cat-count {{
    font-size: 11px;
    font-weight: 600;
    color: var(--muted);
  }}
  .cat-card.active .cat-count {{ color: #15803d; }}

  /* Menu Section Title */
  .section-bar {{
    display: flex;
    align-items: center;
    justify-content: space-between;
    margin: 4px 2px 10px;
  }}
  .section-bar h2 {{
    margin: 0;
    font-size: 15.5px;
    font-weight: 800;
    color: var(--ink);
  }}
  .section-bar span {{
    font-size: 12px;
    font-weight: 600;
    color: var(--muted);
  }}

  /* Menu Item Card */
  .item-card {{
    background: var(--card);
    border: 1px solid var(--line);
    border-radius: var(--radius);
    padding: 13px 13px 12px;
    margin-bottom: 12px;
    display: flex;
    justify-content: space-between;
    align-items: stretch;
    gap: 12px;
    box-shadow: var(--shadow-sm);
    transition: box-shadow .16s, border-color .16s;
  }}
  .item-card:hover {{ border-color: var(--plum-border); box-shadow: 0 4px 14px rgba(115, 72, 102, 0.08); }}
  .item-info {{
    flex: 1;
    min-width: 0;
    display: flex;
    flex-direction: column;
    justify-content: space-between;
  }}
  .item-meta-row {{
    display: flex;
    align-items: center;
    gap: 7px;
    margin-bottom: 5px;
  }}
  .item-tag {{
    font-size: 10.5px;
    font-weight: 700;
    color: var(--plum-dark);
    background: var(--plum-soft);
    border-radius: 6px;
    padding: 2px 7px;
  }}
  .item-name {{
    font-size: 15.5px;
    font-weight: 800;
    color: var(--ink);
    line-height: 1.25;
    margin-bottom: 3px;
  }}
  .item-sub {{
    font-size: 12.2px;
    color: var(--muted);
    margin-bottom: 6px;
  }}
  .item-price {{
    font-size: 16px;
    font-weight: 900;
    color: var(--ink);
    letter-spacing: -0.01em;
  }}
  .opt-tags {{
    margin-top: 6px;
    font-size: 11px;
    font-weight: 700;
    color: var(--plum-dark);
    background: var(--plum-soft);
    border: 1px solid var(--plum-border);
    border-radius: 8px;
    padding: 4px 8px;
    line-height: 1.35;
  }}
  .item-foot-actions {{
    margin-top: 8px;
    display: flex;
    align-items: center;
    gap: 8px;
  }}
  .customize-link {{
    background: none;
    border: none;
    padding: 0;
    font-size: 11.5px;
    font-weight: 700;
    color: var(--plum);
    cursor: pointer;
    text-decoration: underline;
    text-underline-offset: 2px;
  }}

  /* Right Visual + ADD Control */
  .item-right {{
    width: 104px;
    flex-shrink: 0;
    display: flex;
    flex-direction: column;
    align-items: center;
  }}
  .dish-art {{
    width: 104px;
    height: 86px;
    border-radius: 14px;
    padding: 8px;
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    text-align: center;
    color: #fff;
    position: relative;
    overflow: hidden;
    box-shadow: inset 0 1px 0 rgba(255,255,255,.35), 0 4px 10px rgba(0,0,0,.08);
  }}
  .dish-art::before {{
    content: '';
    position: absolute;
    inset: -30% -20% auto auto;
    width: 72px; height: 72px;
    border-radius: 50%;
    background: rgba(255,255,255,0.18);
  }}
  .art-cat {{
    font-size: 9.5px;
    font-weight: 800;
    text-transform: uppercase;
    letter-spacing: 0.06em;
    opacity: 0.92;
    margin-bottom: 3px;
    position: relative;
  }}
  .art-title {{
    font-size: 11.5px;
    font-weight: 800;
    line-height: 1.2;
    display: -webkit-box;
    -webkit-line-clamp: 2;
    -webkit-box-orient: vertical;
    overflow: hidden;
    text-shadow: 0 1px 2px rgba(0,0,0,.18);
    position: relative;
  }}
  .grad-0 {{ background: linear-gradient(135deg, #f59e0b 0%, #ea580c 100%); }}
  .grad-1 {{ background: linear-gradient(135deg, #ec4899 0%, #be185d 100%); }}
  .grad-2 {{ background: linear-gradient(135deg, #10b981 0%, #047857 100%); }}
  .grad-3 {{ background: linear-gradient(135deg, #8b5cf6 0%, #5b21b6 100%); }}
  .grad-4 {{ background: linear-gradient(135deg, #3b82f6 0%, #1d4ed8 100%); }}
  .grad-5 {{ background: linear-gradient(135deg, #1f2937 0%, #374151 100%); }}

  .add-btn {{
    margin-top: -12px;
    position: relative;
    z-index: 2;
    width: 88px;
    height: 32px;
    border-radius: 10px;
    border: 1.5px solid var(--green-border);
    background: #fff;
    color: #15803d;
    font-size: 12.5px;
    font-weight: 900;
    letter-spacing: 0.02em;
    cursor: pointer;
    box-shadow: 0 3px 10px rgba(22, 163, 74, 0.16);
    transition: all .14s;
  }}
  .add-btn:active {{ transform: scale(0.94); background: var(--green-soft); }}
  .qty-pill {{
    margin-top: -12px;
    position: relative;
    z-index: 2;
    width: 92px;
    height: 32px;
    border-radius: 10px;
    background: var(--plum);
    color: #fff;
    display: flex;
    align-items: center;
    justify-content: space-between;
    padding: 0 4px;
    font-weight: 800;
    font-size: 13px;
    box-shadow: 0 4px 12px rgba(115, 72, 102, 0.3);
  }}
  .qty-pill button {{
    width: 26px; height: 24px;
    border: none;
    background: rgba(255,255,255,.16);
    color: #fff;
    border-radius: 7px;
    font-size: 16px;
    font-weight: 800;
    cursor: pointer;
    line-height: 1;
    display: inline-flex; align-items: center; justify-content: center;
  }}
  .cust-hint {{
    margin-top: 4px;
    font-size: 10px;
    font-weight: 600;
    color: var(--muted);
  }}

  /* Empty Search */
  .empty-state {{
    background: #fff;
    border: 1px dashed #d1d5db;
    border-radius: 16px;
    padding: 36px 20px;
    text-align: center;
    color: var(--muted);
  }}

  /* Floating Bottom Cart Bar */
  .bar-wrap {{
    position: fixed;
    left: 0; right: 0; bottom: 0;
    padding: 10px 12px calc(12px + env(safe-area-inset-bottom));
    pointer-events: none;
    z-index: 25;
  }}
  .bar {{
    max-width: 656px;
    margin: 0 auto;
    pointer-events: auto;
    background: linear-gradient(135deg, #693f5d 0%, #835174 100%);
    color: #fff;
    border-radius: 16px;
    padding: 12px 16px;
    display: flex;
    justify-content: space-between;
    align-items: center;
    box-shadow: 0 10px 26px rgba(91, 54, 80, 0.36);
    cursor: pointer;
    transition: transform .15s, opacity .18s;
  }}
  .bar:active {{ transform: scale(0.985); }}
  .bar.hidden {{ opacity: 0; pointer-events: none; transform: translateY(20px); }}
  .bar-left {{ display: flex; flex-direction: column; gap: 1px; }}
  .bar-cnt {{ font-size: 12px; font-weight: 600; opacity: 0.9; }}
  .bar-tot {{ font-size: 16.5px; font-weight: 900; }}
  .bar-cta {{
    display: inline-flex; align-items: center; gap: 6px;
    font-size: 14px; font-weight: 800;
    background: rgba(255,255,255,.18);
    padding: 8px 14px;
    border-radius: 11px;
  }}

  /* Bottom Sheet Modals */
  .backdrop {{
    position: fixed;
    inset: 0;
    background: rgba(17, 24, 39, 0.52);
    backdrop-filter: blur(2px);
    display: none;
    align-items: flex-end;
    justify-content: center;
    z-index: 40;
  }}
  .backdrop.open {{ display: flex; }}
  .sheet {{
    background: #fff;
    width: 100%;
    max-width: 600px;
    max-height: 92vh;
    border-radius: 24px 24px 0 0;
    overflow: hidden;
    display: flex;
    flex-direction: column;
    box-shadow: 0 -10px 36px rgba(0,0,0,.22);
    animation: slideUp .22s ease-out;
  }}
  @keyframes slideUp {{
    from {{ transform: translateY(28px); opacity: 0.7; }}
    to {{ transform: translateY(0); opacity: 1; }}
  }}
  .sheet-hdr {{
    background: linear-gradient(135deg, #693f5d 0%, #855275 100%);
    color: #fff;
    padding: 15px 18px;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 10px;
    flex-shrink: 0;
  }}
  .sheet-hdr h3 {{
    margin: 0;
    font-size: 17.5px;
    font-weight: 800;
    display: flex;
    align-items: center;
    gap: 8px;
  }}
  .icon-close {{
    width: 32px; height: 32px;
    border-radius: 50%;
    border: none;
    background: rgba(255,255,255,.18);
    color: #fff;
    font-size: 20px;
    cursor: pointer;
    display: inline-flex; align-items: center; justify-content: center;
  }}
  .sheet-body {{
    padding: 14px 16px 16px;
    overflow-y: auto;
    flex: 1;
  }}
  .sheet-ftr {{
    border-top: 1px solid var(--line);
    padding: 12px 16px calc(14px + env(safe-area-inset-bottom));
    background: #fff;
    flex-shrink: 0;
  }}

  /* 2-Step Stepper */
  .stepper {{
    display: flex;
    align-items: center;
    padding: 12px 18px 8px;
    background: #fff;
    border-bottom: 1px solid var(--line);
    flex-shrink: 0;
  }}
  .step-node {{
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 4px;
    flex-shrink: 0;
  }}
  .step-circle {{
    width: 28px; height: 28px;
    border-radius: 50%;
    background: #e5e7eb;
    color: #6b7280;
    font-size: 12.5px;
    font-weight: 800;
    display: flex; align-items: center; justify-content: center;
    transition: all .18s;
  }}
  .step-node.active .step-circle {{ background: var(--plum); color: #fff; box-shadow: 0 0 0 4px rgba(115, 72, 102, 0.14); }}
  .step-node.done .step-circle {{ background: var(--green); color: #fff; }}
  .step-label {{ font-size: 11px; font-weight: 700; color: var(--muted); }}
  .step-node.active .step-label {{ color: var(--plum-dark); }}
  .step-node.done .step-label {{ color: #15803d; }}
  .step-line {{
    flex: 1;
    height: 3px;
    margin: -16px 10px 0;
    border-radius: 99px;
    background: #e5e7eb;
    transition: background .2s;
  }}
  .step-line.done {{ background: var(--plum); }}

  /* Cart Item Row */
  .cart-line {{
    display: flex;
    align-items: center;
    gap: 11px;
    background: #fff;
    border: 1px solid var(--line);
    border-radius: 14px;
    padding: 10px 11px;
    margin-bottom: 10px;
    box-shadow: var(--shadow-sm);
  }}
  .mini-art {{
    width: 52px; height: 52px;
    border-radius: 11px;
    flex-shrink: 0;
    display: flex; align-items: center; justify-content: center;
    color: #fff;
    font-size: 10px;
    font-weight: 800;
    text-align: center;
    padding: 4px;
    line-height: 1.15;
  }}
  .cart-line-info {{ flex: 1; min-width: 0; }}
  .cart-line-name {{ font-size: 14px; font-weight: 800; color: var(--ink); }}
  .cart-line-cat {{ font-size: 11.5px; color: var(--muted); margin-top: 1px; }}
  .cart-line-price {{ font-size: 14px; font-weight: 900; color: var(--plum-dark); margin-top: 4px; }}
  .cart-qty {{
    display: flex;
    align-items: center;
    gap: 6px;
    background: #f5eff3;
    border: 1px solid var(--plum-border);
    border-radius: 10px;
    padding: 3px 5px;
    font-weight: 800;
    font-size: 13px;
  }}
  .cart-qty button {{
    width: 24px; height: 24px;
    border: none;
    background: #fff;
    color: var(--plum-dark);
    border-radius: 7px;
    font-size: 15px;
    font-weight: 800;
    cursor: pointer;
    box-shadow: 0 1px 2px rgba(0,0,0,.06);
  }}
  .trash-btn {{
    width: 30px; height: 30px;
    border-radius: 8px;
    border: 1px solid #fee2e2;
    background: #fef2f2;
    color: #dc2626;
    cursor: pointer;
    display: inline-flex; align-items: center; justify-content: center;
    flex-shrink: 0;
  }}

  /* Summary Box */
  .summary-box {{
    background: #faf9fb;
    border: 1px solid var(--line);
    border-radius: 14px;
    padding: 12px 14px;
    margin-bottom: 12px;
  }}
  .sum-row {{
    display: flex;
    justify-content: space-between;
    font-size: 13px;
    color: #4b5563;
    font-weight: 600;
    margin-bottom: 5px;
  }}
  .sum-row.total {{
    margin-top: 8px;
    padding-top: 8px;
    border-top: 1px dashed #d1d5db;
    font-size: 17px;
    font-weight: 900;
    color: var(--ink);
    margin-bottom: 0;
  }}
  .sum-row.total span:last-child {{ color: var(--plum-dark); }}

  /* Buttons */
  .btn-primary {{
    width: 100%;
    height: 48px;
    border: none;
    border-radius: 13px;
    background: linear-gradient(135deg, #693f5d 0%, #835174 100%);
    color: #fff;
    font-size: 15px;
    font-weight: 800;
    cursor: pointer;
    display: inline-flex; align-items: center; justify-content: center; gap: 8px;
    box-shadow: 0 6px 16px rgba(115, 72, 102, 0.28);
    transition: transform .12s, opacity .15s;
  }}
  .btn-primary:active {{ transform: scale(0.985); }}
  .btn-primary:disabled {{ opacity: 0.65; cursor: not-allowed; }}
  .btn-secondary {{
    height: 48px;
    padding: 0 20px;
    border: 1.5px solid #e5e7eb;
    border-radius: 13px;
    background: #fff;
    color: var(--ink);
    font-size: 14.5px;
    font-weight: 700;
    cursor: pointer;
    display: inline-flex; align-items: center; justify-content: center; gap: 6px;
  }}

  /* Checkout Form */
  .almost-card {{
    background: #fff;
    border: 1px solid var(--line);
    border-radius: 14px;
    padding: 12px 13px;
    display: flex;
    align-items: center;
    gap: 11px;
    margin-bottom: 12px;
    box-shadow: var(--shadow-sm);
  }}
  .almost-ico {{
    width: 40px; height: 40px;
    border-radius: 12px;
    background: #fdf2f8;
    display: flex; align-items: center; justify-content: center;
    font-size: 20px;
    flex-shrink: 0;
  }}
  .form-card {{
    background: #fff;
    border: 1px solid var(--line);
    border-radius: 14px;
    padding: 14px;
    margin-bottom: 12px;
    box-shadow: var(--shadow-sm);
  }}
  .form-card-title {{
    display: flex;
    align-items: center;
    gap: 8px;
    font-size: 14.5px;
    font-weight: 800;
    color: var(--ink);
    margin-bottom: 12px;
  }}
  .field {{ margin-bottom: 12px; }}
  .field:last-child {{ margin-bottom: 0; }}
  .field label {{
    display: flex;
    justify-content: space-between;
    font-size: 12.5px;
    font-weight: 700;
    color: #374151;
    margin-bottom: 5px;
  }}
  .req {{ color: #dc2626; }}
  .opt-label {{ font-weight: 600; color: #9ca3af; font-size: 11.5px; }}
  input, textarea {{
    width: 100%;
    padding: 11px 12px;
    border: 1.5px solid #e5e7eb;
    border-radius: 11px;
    font-size: 14px;
    font-family: inherit;
    color: var(--ink);
    background: #faf9fb;
    outline: none;
    transition: border-color .15s, background .15s, box-shadow .15s;
  }}
  input:focus, textarea:focus {{
    border-color: var(--plum);
    background: #fff;
    box-shadow: 0 0 0 3px rgba(115, 72, 102, 0.12);
  }}
  .form-err {{
    display: none;
    color: #dc2626;
    font-size: 12px;
    font-weight: 700;
    margin-top: 4px;
  }}
  .form-err.show {{ display: block; }}
  .two-btn {{ display: flex; gap: 10px; }}
  .two-btn .btn-secondary {{ flex: 0 0 34%; }}
  .two-btn .btn-primary {{ flex: 1; }}

  /* Customization Chips */
  .sec-title {{ font-size: 13px; font-weight: 800; color: #374151; margin: 14px 0 7px; }}
  .sec-title:first-child {{ margin-top: 2px; }}
  .chip-row {{ display: flex; flex-wrap: wrap; gap: 7px; }}
  .chip {{
    border: 1.5px solid #e5e7eb;
    background: #fff;
    color: #374151;
    border-radius: 999px;
    padding: 7px 13px;
    font-size: 12.5px;
    font-weight: 700;
    cursor: pointer;
    transition: all .14s;
  }}
  .chip.sel {{
    background: var(--plum);
    color: #fff;
    border-color: var(--plum);
    box-shadow: 0 3px 10px rgba(115, 72, 102, 0.24);
  }}

  /* Order Received Screen */
  .done-wrap {{
    max-width: 440px;
    margin: 28px auto;
    padding: 0 14px;
  }}
  .done-card {{
    background: #fff;
    border: 1px solid var(--line);
    border-radius: 24px;
    padding: 30px 22px 24px;
    text-align: center;
    box-shadow: 0 12px 32px rgba(17, 24, 39, 0.08);
    animation: slideUp .26s ease-out;
  }}
  .done-circle {{
    width: 74px; height: 74px;
    border-radius: 50%;
    background: linear-gradient(135deg, #693f5d 0%, #835174 100%);
    margin: 0 auto 14px;
    display: flex; align-items: center; justify-content: center;
    box-shadow: 0 8px 22px rgba(115, 72, 102, 0.3);
  }}
  .done-check {{
    width: 38px; height: 38px;
    border-radius: 10px;
    background: #22c55e;
    color: #fff;
    font-size: 24px;
    font-weight: 900;
    display: flex; align-items: center; justify-content: center;
  }}
  .done-card h2 {{
    margin: 0 0 6px;
    font-size: 25px;
    font-weight: 900;
    color: var(--ink);
  }}
  .done-sub {{ font-size: 14px; color: var(--muted); margin: 0 0 14px; }}
  .order-id-pill {{
    display: inline-block;
    font-size: 12.5px;
    font-weight: 800;
    color: var(--plum-dark);
    background: var(--plum-soft);
    border: 1px solid var(--plum-border);
    padding: 4px 12px;
    border-radius: 999px;
    margin-bottom: 14px;
  }}
  .est-box {{
    background: var(--plum-soft);
    border: 1px solid var(--plum-border);
    border-radius: 14px;
    padding: 13px 14px;
    margin-bottom: 14px;
  }}
  .est-box .est-lbl {{ font-size: 12.5px; color: #4b5563; margin-bottom: 4px; }}
  .est-box .est-val {{ font-size: 17px; font-weight: 900; color: var(--plum-dark); }}
  .next-box {{
    background: #f0f7ff;
    border: 1px solid #dbeafe;
    border-left: 4px solid #3b82f6;
    border-radius: 12px;
    padding: 13px 14px;
    text-align: left;
    margin-bottom: 18px;
  }}
  .next-box h4 {{ margin: 0 0 8px; font-size: 13px; color: #1e3a8a; }}
  .next-box div {{ font-size: 12.5px; color: #1e40af; font-weight: 600; margin-bottom: 5px; display: flex; gap: 7px; }}
  .next-box div:last-child {{ margin-bottom: 0; }}
  .done-note {{ margin-top: 12px; font-size: 12px; color: var(--muted); }}
</style>
</head>
<body>

<div class="order-banner" id="orderBanner">
  <div class="ob-left">
    <div class="ob-title" id="obTitle">Order #—</div>
    <div class="ob-sub">⏳ <span id="obStatus">Pending confirmation</span></div>
  </div>
  <div class="ob-right">
    <span class="ob-timer" id="obTimer">15:00</span>
    <button class="ob-close" title="Dismiss" onclick="document.getElementById('orderBanner').classList.remove('show')">×</button>
  </div>
</div>

<header id="topHeader">
  <div class="hdr-inner">
    <div class="hdr-top">
      <div class="brand-wrap">
        <img class="brand-logo" src="/customer-menu/logo.png" alt="LiveRestro" onerror="this.style.display='none';this.nextElementSibling.style.display='block';" />
        <div class="brand-fallback">LiveRestro</div>
      </div>
      <div class="hdr-meta">
        <div class="restro-name">{r_name}</div>
        <div class="pill-row">
          {zone_pill_html}
          <span class="pill pill-table">🪑 {t_only_esc}</span>
        </div>
      </div>
    </div>
    <div class="search-row">
      <div class="search-box">
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><circle cx="11" cy="11" r="8"/><path d="m21 21-4.3-4.3"/></svg>
        <input id="searchInput" class="search-input" type="search" placeholder="Search in {r_name}..." oninput="onSearch(this.value)" />
        <button id="searchClear" class="search-clear" type="button" onclick="clearSearch()">×</button>
      </div>
      <button class="hdr-cart-btn" type="button" aria-label="Open Cart" onclick="openCartModal(1)">
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><circle cx="9" cy="21" r="1"/><circle cx="20" cy="21" r="1"/><path d="M1 1h4l2.68 13.39a2 2 0 0 0 2 1.61h9.72a2 2 0 0 0 2-1.61L23 6H6"/></svg>
        <span class="hdr-cart-badge" id="hdrCartBadge">0</span>
      </button>
    </div>
    <div class="filter-strip">
      <button id="vegToggle" class="veg-toggle" type="button" onclick="toggleVegOnly()">
        <span class="veg-sq"></span> Veg Only
      </button>
    </div>
  </div>
</header>

<main class="wrap" id="appWrap">
  <div id="cats" class="cats"></div>
  <div class="section-bar">
    <h2 id="catHeading">All Items</h2>
    <span id="catCountLbl">0 dishes</span>
  </div>
  <div id="menu"></div>
</main>

<div id="doneWrap" class="done-wrap" style="display:none;"></div>

<div class="bar-wrap" id="cartBarWrap">
  <div class="bar hidden" id="cartBar" onclick="openCartModal(1)">
    <div class="bar-left">
      <span class="bar-cnt" id="barCnt">0 items</span>
      <span class="bar-tot" id="barTot">₹0</span>
    </div>
    <div class="bar-cta">View Cart →</div>
  </div>
</div>

<!-- 2-Step Cart & Checkout Bottom Sheet -->
<div class="backdrop" id="cartBackdrop" onclick="if(event.target===this)closeCartModal()">
  <div class="sheet">
    <div class="sheet-hdr">
      <h3 id="cartHdrTitle">🛒 Your Cart</h3>
      <button class="icon-close" type="button" onclick="closeCartModal()">×</button>
    </div>
    <div class="stepper">
      <div class="step-node active" id="stepNode1">
        <div class="step-circle" id="stepCir1">1</div>
        <div class="step-label">Review Cart</div>
      </div>
      <div class="step-line" id="stepLine"></div>
      <div class="step-node" id="stepNode2">
        <div class="step-circle" id="stepCir2">2</div>
        <div class="step-label">Checkout</div>
      </div>
    </div>

    <!-- Step 1 -->
    <div class="sheet-body" id="cartStep1Body">
      <div id="cartItemsList"></div>
    </div>
    <div class="sheet-ftr" id="cartStep1Ftr">
      <div class="summary-box">
        <div class="sum-row"><span>Subtotal</span><span id="sumSub">₹0</span></div>
        <div class="sum-row"><span id="sumTaxLbl">Tax (CGST {cgst_pct:g}% + SGST {sgst_pct:g}%)</span><span id="sumTax">₹0</span></div>
        <div class="sum-row total"><span>Total</span><span id="sumTot">₹0</span></div>
      </div>
      <button id="toCheckoutBtn" class="btn-primary" type="button" onclick="goCartStep(2)">Proceed to Checkout →</button>
    </div>

    <!-- Step 2 -->
    <div class="sheet-body" id="cartStep2Body" style="display:none;">
      <div class="almost-card">
        <div class="almost-ico">📍</div>
        <div>
          <div style="font-size:15px;font-weight:900;color:var(--ink);">Almost There!</div>
          <div style="font-size:12.5px;font-weight:700;color:var(--plum-dark);">{t_only_esc} @ {r_name}</div>
          <div style="font-size:11.5px;color:var(--muted);">We need your details to confirm the order</div>
        </div>
      </div>
      <div class="form-card">
        <div class="form-card-title"><span>👤</span> Your Details</div>
        <div class="field">
          <label for="guest"><span>Full Name <span class="req">*</span></span></label>
          <input id="guest" required autocomplete="name" placeholder="Enter your full name" oninput="clearErr('errGuest')" />
          <div class="form-err" id="errGuest">Please enter your full name.</div>
        </div>
        <div class="field">
          <label for="phone"><span>Phone Number <span class="req">*</span></span></label>
          <input id="phone" type="tel" required maxlength="10" inputmode="numeric" autocomplete="tel" placeholder="10-digit phone number" oninput="this.value=this.value.replace(/\\D/g,'').slice(0,10);clearErr('errPhone')" />
          <div class="form-err" id="errPhone">Please enter a valid 10-digit phone number.</div>
        </div>
        <div class="field">
          <label for="guestAddr"><span>📍 Address</span><span class="opt-label">Optional for dine-in</span></label>
          <textarea id="guestAddr" rows="2" placeholder="Optional: Your address for our records"></textarea>
        </div>
      </div>
      <div class="form-card">
        <div class="form-card-title"><span>📝</span> Special Instructions <span class="opt-label" style="margin-left:auto;">Optional</span></div>
        <textarea id="orderNote" rows="2" placeholder="e.g., Serve starters first, less spicy overall..."></textarea>
      </div>
    </div>
    <div class="sheet-ftr" id="cartStep2Ftr" style="display:none;">
      <div class="two-btn">
        <button class="btn-secondary" type="button" onclick="goCartStep(1)">← Back</button>
        <button id="placeBtn" class="btn-primary" type="button" onclick="placeOrder()">✓ Place Order</button>
      </div>
    </div>
  </div>
</div>

<!-- Item Customization Sheet -->
<div class="backdrop" id="optBackdrop" onclick="if(event.target===this)closeOptModal()">
  <div class="sheet">
    <div class="sheet-hdr">
      <h3 id="optTitle">Customize Item</h3>
      <button class="icon-close" type="button" onclick="closeOptModal()">×</button>
    </div>
    <div class="sheet-body" id="optBody"></div>
    <div class="sheet-ftr">
      <button id="optAddBtn" class="btn-primary" type="button" onclick="confirmOptModal()">Add to Order</button>
    </div>
  </div>
</div>

<script>
const QR_TOKEN = {json.dumps(token)};
const CGST_PCT = {cgst_pct};
const SGST_PCT = {sgst_pct};
try {{ if (window.history && window.history.replaceState) window.history.replaceState({{}}, '', '/customer-menu'); }} catch (_) {{}}
const ITEMS = {items_json};
const ADDONS = {addons_json};
const PREP_OPTS = ['Less Spicy', 'Extra Spicy', 'No Onion', 'No Garlic', 'Jain', 'Extra Cheese'];
const CART_LINES = [];
let ACTIVE_CAT = 'All';
let SEARCH_Q = '';
let VEG_ONLY = false;
let MODAL_STATE = null;
let CART_STEP = 1;
let TIMER_HANDLE = null;
let REMAIN_SEC = 15 * 60;

const CATS = ['All', ...Array.from(new Set(ITEMS.map(x => x.category || 'Menu')))];

function escHtml(s) {{
  return String(s || '').replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;');
}}

function fmtMoney(n) {{
  const v = Number(n || 0);
  return Number.isInteger(v) ? String(v) : v.toFixed(2).replace(/\\.00$/, '');
}}

function catIcon(name) {{
  const s = String(name || '').toLowerCase();
  if (s === 'all') return '✨';
  if (s.includes('combo') || s.includes('offer') || s.includes('thali')) return '🎁';
  if (s.includes('pizza')) return '🍕';
  if (s.includes('burger')) return '🍔';
  if (s.includes('pasta') || s.includes('italian')) return '🍝';
  if (s.includes('gujarati') || s.includes('punjabi') || s.includes('indian') || s.includes('sabji') || s.includes('curry')) return '🍛';
  if (s.includes('chinese') || s.includes('noodle') || s.includes('momos')) return '🥡';
  if (s.includes('south') || s.includes('dosa') || s.includes('idli')) return '🥞';
  if (s.includes('drink') || s.includes('bev') || s.includes('juice') || s.includes('shake') || s.includes('mocktail')) return '🥤';
  if (s.includes('coffee') || s.includes('tea') || s.includes('chai') || s.includes('cafe')) return '☕';
  if (s.includes('dessert') || s.includes('sweet') || s.includes('cake') || s.includes('ice')) return '🍨';
  if (s.includes('salad') || s.includes('healthy')) return '🥗';
  if (s.includes('soup')) return '🍲';
  if (s.includes('bread') || s.includes('roti') || s.includes('naan')) return '🫓';
  if (s.includes('rice') || s.includes('biryani')) return '🍚';
  if (s.includes('starter') || s.includes('snack') || s.includes('fries')) return '🍟';
  return '🍽️';
}}

function catGrad(name) {{
  const s = String(name || '').toLowerCase();
  if (s.includes('combo') || s.includes('dessert') || s.includes('sweet')) return 'grad-3';
  if (s.includes('italian') || s.includes('pizza') || s.includes('chinese')) return 'grad-1';
  if (s.includes('drink') || s.includes('bev') || s.includes('shake') || s.includes('juice') || s.includes('mocktail')) return 'grad-4';
  if (s.includes('veg') || s.includes('salad') || s.includes('healthy')) return 'grad-2';
  if (s.includes('coffee') || s.includes('tea') || s.includes('chai')) return 'grad-5';
  return 'grad-0';
}}

function renderCats() {{
  const countMap = {{}};
  ITEMS.forEach(it => {{
    if (VEG_ONLY && !it.is_veg) return;
    const c = it.category || 'Menu';
    countMap[c] = (countMap[c] || 0) + 1;
  }});
  const allCnt = Object.values(countMap).reduce((a, b) => a + b, 0);
  document.getElementById('cats').innerHTML = CATS.map(c => {{
    const cnt = c === 'All' ? allCnt : (countMap[c] || 0);
    return `<button class="cat-card ${{ACTIVE_CAT === c ? 'active' : ''}}" type="button" onclick="setCat('${{c.replace(/'/g, "\\\\'")}}')">
      <div class="cat-ico">${{catIcon(c)}}</div>
      <div class="cat-name">${{escHtml(c)}}</div>
      <div class="cat-count">${{cnt}}</div>
    </button>`;
  }}).join('');
}}

function setCat(c) {{ ACTIVE_CAT = c; renderCats(); render(); }}

function onSearch(val) {{
  SEARCH_Q = String(val || '').trim().toLowerCase();
  document.getElementById('searchClear').classList.toggle('show', SEARCH_Q.length > 0);
  render();
}}

function clearSearch() {{
  const inp = document.getElementById('searchInput');
  inp.value = '';
  onSearch('');
  inp.focus();
}}

function toggleVegOnly() {{
  VEG_ONLY = !VEG_ONLY;
  document.getElementById('vegToggle').classList.toggle('active', VEG_ONLY);
  renderCats();
  render();
}}

function itemQty(itemIdx) {{
  return CART_LINES.filter(l => l.itemIdx === itemIdx).reduce((s, l) => s + l.qty, 0);
}}

function itemSelectedSummary(itemIdx) {{
  return CART_LINES
    .filter(l => l.itemIdx === itemIdx && l.qty > 0)
    .map(l => {{
      const bits = [];
      if (l.variantName) bits.push(l.variantName);
      if (l.addons.length) bits.push('+ ' + l.addons.map(a => a.name).join(', '));
      if (l.mods.length) bits.push(l.mods.join(', '));
      if (l.note) bits.push(l.note);
      return bits.length ? `${{l.qty}}× (${{bits.join(' • ')}})` : '';
    }})
    .filter(Boolean)
    .join(' | ');
}}

function render() {{
  const filtered = ITEMS.map((it, i) => ({{ it, i }})).filter(x => {{
    if (ACTIVE_CAT !== 'All' && (x.it.category || 'Menu') !== ACTIVE_CAT) return false;
    if (VEG_ONLY && !x.it.is_veg) return false;
    if (SEARCH_Q) {{
      const hay = ((x.it.name || '') + ' ' + (x.it.category || '')).toLowerCase();
      if (!hay.includes(SEARCH_Q)) return false;
    }}
    return true;
  }});

  document.getElementById('catHeading').textContent = ACTIVE_CAT === 'All' ? 'All Items' : ACTIVE_CAT;
  document.getElementById('catCountLbl').textContent = filtered.length + (filtered.length === 1 ? ' dish' : ' dishes');

  const m = document.getElementById('menu');
  if (!filtered.length) {{
    m.innerHTML = `<div class="empty-state">
      <div style="font-size:32px;margin-bottom:6px;">🍽️</div>
      <div style="font-weight:800;color:#374151;margin-bottom:4px;">No dishes found</div>
      <div style="font-size:12.5px;">Try clearing your search or switching category.</div>
    </div>`;
  }} else {{
    m.innerHTML = filtered.map(({{ it, i }}) => {{
      const q = itemQty(i);
      const p = Number(it.price || 0);
      const isVeg = !!it.is_veg;
      const cat = it.category || 'Food';
      const hasVariants = Array.isArray(it.variants) && it.variants.length > 0;
      const hasAddons = (Array.isArray(it.addon_ids) && it.addon_ids.length > 0) || ADDONS.length > 0;
      const isCustomisable = hasVariants || hasAddons;
      const selSummary = itemSelectedSummary(i);
      const grad = catGrad(cat);
      const ctrlHtml = q > 0
        ? `<div class="qty-pill">
             <button type="button" onclick="quickChg(${{i}},-1)">−</button>
             <span>${{q}}</span>
             <button type="button" onclick="quickChg(${{i}},1)">+</button>
           </div>`
        : `<button class="add-btn" type="button" onclick="quickChg(${{i}},1)">ADD +</button>`;
      return `<div class="item-card">
        <div class="item-info">
          <div>
            <div class="item-meta-row">
              <span class="veg-sq ${{isVeg ? '' : 'nonveg'}}"></span>
              <span class="item-tag">${{escHtml(cat)}}</span>
            </div>
            <div class="item-name">${{escHtml(it.name)}}</div>
            ${{hasVariants ? `<div class="item-sub">${{it.variants.length}} sizes available</div>` : ''}}
            <div class="item-price">₹${{fmtMoney(p)}}</div>
            ${{selSummary ? `<div class="opt-tags">${{escHtml(selSummary)}}</div>` : ''}}
          </div>
          ${{isCustomisable ? `<div class="item-foot-actions"><button class="customize-link" type="button" onclick="openOptModal(${{i}})">Customize options</button></div>` : ''}}
        </div>
        <div class="item-right">
          <div class="dish-art ${{grad}}" onclick="${{hasVariants ? `openOptModal(${{i}})` : `quickChg(${{i}},1)`}}">
            <div class="art-cat">${{escHtml(cat)}}</div>
            <div class="art-title">${{escHtml(it.name)}}</div>
          </div>
          ${{ctrlHtml}}
          ${{isCustomisable ? `<div class="cust-hint">customisable</div>` : ''}}
        </div>
      </div>`;
    }}).join('');
  }}

  let cnt = 0, sub = 0;
  CART_LINES.forEach(l => {{
    if (l.qty > 0) {{
      cnt += l.qty;
      sub += l.qty * l.unitPrice;
    }}
  }});
  const badge = document.getElementById('hdrCartBadge');
  badge.textContent = String(cnt);
  badge.classList.toggle('show', cnt > 0);
  const bar = document.getElementById('cartBar');
  bar.classList.toggle('hidden', cnt === 0);
  document.getElementById('barCnt').textContent = cnt + (cnt === 1 ? ' item' : ' items');
  document.getElementById('barTot').textContent = '₹' + fmtMoney(sub);

  if (document.getElementById('cartBackdrop').classList.contains('open')) renderCartModal();
}}

function goCartStep(step) {{
  if (step === 2 && !CART_LINES.some(l => l.qty > 0)) return;
  CART_STEP = step;
  const s1 = step === 1;
  document.getElementById('cartHdrTitle').textContent = s1 ? '🛒 Your Cart' : 'Checkout';
  document.getElementById('cartStep1Body').style.display = s1 ? '' : 'none';
  document.getElementById('cartStep1Ftr').style.display = s1 ? '' : 'none';
  document.getElementById('cartStep2Body').style.display = s1 ? 'none' : '';
  document.getElementById('cartStep2Ftr').style.display = s1 ? 'none' : '';

  const n1 = document.getElementById('stepNode1');
  const n2 = document.getElementById('stepNode2');
  const c1 = document.getElementById('stepCir1');
  const ln = document.getElementById('stepLine');
  if (s1) {{
    n1.className = 'step-node active';
    n2.className = 'step-node';
    c1.textContent = '1';
    ln.className = 'step-line';
    renderCartModal();
  }} else {{
    n1.className = 'step-node done';
    n2.className = 'step-node active';
    c1.textContent = '✓';
    ln.className = 'step-line done';
  }}
}}

function openCartModal(step) {{
  goCartStep(step || 1);
  renderCartModal();
  document.getElementById('cartBackdrop').classList.add('open');
}}

function closeCartModal() {{
  document.getElementById('cartBackdrop').classList.remove('open');
}}

function chgCartLine(idx, d) {{
  if (!CART_LINES[idx]) return;
  CART_LINES[idx].qty += d;
  if (CART_LINES[idx].qty <= 0) CART_LINES.splice(idx, 1);
  render();
}}

function removeCartLine(idx) {{
  CART_LINES.splice(idx, 1);
  render();
}}

function renderCartModal() {{
  const body = document.getElementById('cartItemsList');
  let sub = 0;
  if (!CART_LINES.length) {{
    body.innerHTML = `<div class="empty-state" style="margin:12px 0;">
      <div style="font-size:32px;margin-bottom:6px;">🛒</div>
      <div style="font-weight:800;color:#374151;">Your cart is empty</div>
      <div style="font-size:12.5px;margin-top:3px;">Add some delicious dishes from the menu.</div>
    </div>`;
    document.getElementById('sumSub').textContent = '₹0';
    document.getElementById('sumTax').textContent = '₹0';
    document.getElementById('sumTot').textContent = '₹0';
    document.getElementById('toCheckoutBtn').disabled = true;
    return;
  }}
  document.getElementById('toCheckoutBtn').disabled = false;
  body.innerHTML = CART_LINES.map((l, idx) => {{
    const lineTot = l.qty * l.unitPrice;
    sub += lineTot;
    const cat = (ITEMS[l.itemIdx] && ITEMS[l.itemIdx].category) || 'Food';
    const grad = catGrad(cat);
    const bits = [];
    if (l.variantName) bits.push(l.variantName);
    if (l.addons && l.addons.length) bits.push('+ ' + l.addons.map(a => a.name).join(', '));
    if (l.mods && l.mods.length) bits.push(l.mods.join(', '));
    if (l.note) bits.push(l.note);
    return `<div class="cart-line">
      <div class="mini-art ${{grad}}">${{escHtml(cat)}}</div>
      <div class="cart-line-info">
        <div class="cart-line-name">${{escHtml(l.displayName)}}</div>
        <div class="cart-line-cat">${{escHtml(cat)}}${{bits.length ? ' • ' + escHtml(bits.join(' • ')) : ''}}</div>
        <div class="cart-line-price">₹${{fmtMoney(lineTot)}}</div>
      </div>
      <div class="cart-qty">
        <button type="button" onclick="chgCartLine(${{idx}},-1)">−</button>
        <span>${{l.qty}}</span>
        <button type="button" onclick="chgCartLine(${{idx}},1)">+</button>
      </div>
      <button class="trash-btn" type="button" title="Remove" onclick="removeCartLine(${{idx}})">
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 6h18"/><path d="M8 6V4h8v2"/><path d="M19 6l-1 14H6L5 6"/></svg>
      </button>
    </div>`;
  }}).join('');
  const tax = +(sub * ((CGST_PCT + SGST_PCT) / 100)).toFixed(2);
  const tot = +(sub + tax).toFixed(2);
  document.getElementById('sumSub').textContent = '₹' + fmtMoney(sub);
  document.getElementById('sumTax').textContent = '₹' + fmtMoney(tax);
  document.getElementById('sumTot').textContent = '₹' + fmtMoney(tot);
}}

function quickChg(i, d) {{
  const it = ITEMS[i];
  const hasVariants = Array.isArray(it.variants) && it.variants.length > 0;
  if (d > 0 && hasVariants) {{
    openOptModal(i);
    return;
  }}
  if (d < 0) {{
    for (let idx = CART_LINES.length - 1; idx >= 0; idx--) {{
      if (CART_LINES[idx].itemIdx === i && CART_LINES[idx].qty > 0) {{
        CART_LINES[idx].qty -= 1;
        if (CART_LINES[idx].qty <= 0) CART_LINES.splice(idx, 1);
        render();
        return;
      }}
    }}
    return;
  }}
  const existing = CART_LINES.find(l => l.itemIdx === i && !l.variantName && !l.addons.length && !l.mods.length && !l.note);
  if (existing) {{
    existing.qty += 1;
  }} else {{
    CART_LINES.push({{
      itemIdx: i,
      itemId: it.id,
      displayName: it.name,
      unitPrice: Number(it.price || 0),
      variantName: '',
      addons: [],
      mods: [],
      note: '',
      qty: 1
    }});
  }}
  render();
}}

function getItemAddons(it) {{
  if (Array.isArray(it.addon_ids) && it.addon_ids.length > 0) {{
    const set = new Set(it.addon_ids.map(String));
    const filtered = ADDONS.filter(a => set.has(String(a.id)));
    if (filtered.length > 0) return filtered;
  }}
  return ADDONS;
}}

function openOptModal(i) {{
  const it = ITEMS[i];
  const variants = Array.isArray(it.variants) ? it.variants : [];
  MODAL_STATE = {{
    itemIdx: i,
    variantIdx: variants.length ? 0 : -1,
    addonIds: new Set(),
    mods: new Set(),
    note: ''
  }};
  document.getElementById('optTitle').textContent = it.name;
  renderOptModal();
  document.getElementById('optBackdrop').classList.add('open');
}}

function closeOptModal() {{
  document.getElementById('optBackdrop').classList.remove('open');
  MODAL_STATE = null;
}}

function selectVariant(vIdx) {{ MODAL_STATE.variantIdx = vIdx; renderOptModal(); }}
function toggleAddon(aid) {{
  if (MODAL_STATE.addonIds.has(aid)) MODAL_STATE.addonIds.delete(aid);
  else MODAL_STATE.addonIds.add(aid);
  renderOptModal();
}}
function togglePrep(p) {{
  if (MODAL_STATE.mods.has(p)) MODAL_STATE.mods.delete(p);
  else MODAL_STATE.mods.add(p);
  renderOptModal();
}}

function renderOptModal() {{
  const st = MODAL_STATE;
  const it = ITEMS[st.itemIdx];
  const variants = Array.isArray(it.variants) ? it.variants : [];
  const itemAddons = getItemAddons(it);
  let basePrice = Number(it.price || 0);
  if (st.variantIdx >= 0 && variants[st.variantIdx]) {{
    basePrice = Number(variants[st.variantIdx].price || basePrice);
  }}
  let addonTotal = 0;
  itemAddons.forEach(a => {{
    if (st.addonIds.has(String(a.id))) addonTotal += Number(a.price || 0);
  }});
  const totalUnit = basePrice + addonTotal;

  let htmlStr = '';
  if (variants.length > 0) {{
    htmlStr += '<div class="sec-title">Select Variant</div><div class="chip-row">';
    variants.forEach((v, idx) => {{
      const vName = escHtml(v.name || v.label || ('Option ' + (idx + 1)));
      const vPrice = fmtMoney(v.price || it.price || 0);
      htmlStr += `<button class="chip ${{st.variantIdx === idx ? 'sel' : ''}}" type="button" onclick="selectVariant(${{idx}})">${{vName}} • ₹${{vPrice}}</button>`;
    }});
    htmlStr += '</div>';
  }}
  if (itemAddons.length > 0) {{
    htmlStr += '<div class="sec-title">Add-ons</div><div class="chip-row">';
    itemAddons.forEach(a => {{
      const aid = String(a.id);
      htmlStr += `<button class="chip ${{st.addonIds.has(aid) ? 'sel' : ''}}" type="button" onclick="toggleAddon('${{aid.replace(/'/g, "\\\\'")}}')">+ ${{escHtml(a.name)}} (₹${{fmtMoney(a.price || 0)}})</button>`;
    }});
    htmlStr += '</div>';
  }}
  htmlStr += '<div class="sec-title">Preparation Options</div><div class="chip-row">';
  PREP_OPTS.forEach(p => {{
    htmlStr += `<button class="chip ${{st.mods.has(p) ? 'sel' : ''}}" type="button" onclick="togglePrep('${{p}}')">${{p}}</button>`;
  }});
  htmlStr += '</div>';
  htmlStr += `<div class="sec-title">Cooking Note</div><textarea id="optNoteInput" rows="2" placeholder="e.g., Less oil, serve hot..." oninput="MODAL_STATE.note=this.value">${{escHtml(st.note)}}</textarea>`;
  document.getElementById('optBody').innerHTML = htmlStr;
  document.getElementById('optAddBtn').textContent = 'Add to Order • ₹' + fmtMoney(totalUnit);
}}

function confirmOptModal() {{
  const st = MODAL_STATE;
  if (!st) return;
  const it = ITEMS[st.itemIdx];
  const variants = Array.isArray(it.variants) ? it.variants : [];
  const itemAddons = getItemAddons(it);
  let basePrice = Number(it.price || 0);
  let variantName = '';
  if (st.variantIdx >= 0 && variants[st.variantIdx]) {{
    variantName = String(variants[st.variantIdx].name || variants[st.variantIdx].label || '');
    basePrice = Number(variants[st.variantIdx].price || basePrice);
  }}
  const selAddons = itemAddons.filter(a => st.addonIds.has(String(a.id)));
  const addonSum = selAddons.reduce((s, a) => s + Number(a.price || 0), 0);
  const unitPrice = basePrice + addonSum;
  const modsList = [
    ...selAddons.map(a => `+ ${{a.name}} (₹${{fmtMoney(a.price || 0)}})`),
    ...Array.from(st.mods)
  ];
  const noteText = (st.note || '').trim();
  const displayName = variantName ? `${{it.name}} (${{variantName}})` : it.name;
  const sig = [st.itemIdx, variantName, selAddons.map(a => a.id).sort().join(','), Array.from(st.mods).sort().join(','), noteText].join('|');
  const existing = CART_LINES.find(l => l.sig === sig);
  if (existing) {{
    existing.qty += 1;
  }} else {{
    CART_LINES.push({{
      sig,
      itemIdx: st.itemIdx,
      itemId: it.id,
      displayName,
      unitPrice,
      variantName,
      addons: selAddons,
      mods: Array.from(st.mods),
      modsPayload: modsList,
      note: noteText,
      qty: 1
    }});
  }}
  closeOptModal();
  render();
}}

function clearErr(id) {{
  const el = document.getElementById(id);
  if (el) el.classList.remove('show');
}}

function startBannerTimer(orderId, isRepeat) {{
  document.getElementById('obTitle').textContent = orderId ? `Order #${{orderId}}` : 'Active Order';
  document.getElementById('obStatus').textContent = isRepeat ? 'Added to kitchen order' : 'Pending confirmation';
  document.getElementById('orderBanner').classList.add('show');
  if (TIMER_HANDLE) clearInterval(TIMER_HANDLE);
  REMAIN_SEC = 15 * 60;
  const tick = () => {{
    const m = String(Math.floor(REMAIN_SEC / 60)).padStart(2, '0');
    const s = String(REMAIN_SEC % 60).padStart(2, '0');
    document.getElementById('obTimer').textContent = `${{m}}:${{s}}`;
    if (REMAIN_SEC > 0) REMAIN_SEC -= 1;
  }};
  tick();
  TIMER_HANDLE = setInterval(tick, 1000);
}}

function orderMoreItems() {{
  document.getElementById('doneWrap').style.display = 'none';
  document.getElementById('topHeader').style.display = '';
  document.getElementById('appWrap').style.display = '';
  document.getElementById('cartBarWrap').style.display = '';
  CART_LINES.length = 0;
  render();
  window.scrollTo({{ top: 0, behavior: 'smooth' }});
}}

async function placeOrder() {{
  const orderItems = CART_LINES.filter(l => l.qty > 0).map(l => {{
    const orderNote = (document.getElementById('orderNote').value || '').trim();
    const combinedNote = [l.note || '', orderNote].filter(Boolean).join(' • ');
    return {{
      item_id: l.itemId,
      name: l.displayName,
      quantity: l.qty,
      unit_price: Number(l.unitPrice || 0),
      modifications: l.modsPayload || l.mods || [],
      special_instructions: combinedNote
    }};
  }});
  if (!orderItems.length) {{ alert('Please add at least one item.'); return; }}
  const gEl = document.getElementById('guest');
  const phEl = document.getElementById('phone');
  const g = gEl.value.trim();
  const ph = phEl.value.replace(/\\D/g, '').trim();
  let hasErr = false;
  if (g.length < 2) {{
    document.getElementById('errGuest').classList.add('show');
    if (!hasErr) gEl.focus();
    hasErr = true;
  }}
  if (!/^\\d{{10}}$/.test(ph)) {{
    document.getElementById('errPhone').classList.add('show');
    if (!hasErr) phEl.focus();
    hasErr = true;
  }}
  if (hasErr) return;

  const btn = document.getElementById('placeBtn');
  btn.disabled = true; btn.textContent = 'Placing Order...';
  try {{
    const label = `${{g}} (${{ph}})`;
    const res = await fetch('/api/v1/orders/public/create', {{
      method: 'POST',
      headers: {{ 'Content-Type': 'application/json' }},
      body: JSON.stringify({{
        token: QR_TOKEN,
        customer_name: label,
        items: orderItems
      }})
    }});
    if (res.ok) {{
      const payload = await res.json();
      const oid = payload.order_id || '';
      const isRepeat = !!payload.is_repeat_order;
      closeCartModal();
      CART_LINES.length = 0;
      render();
      startBannerTimer(oid, isRepeat);
      document.getElementById('topHeader').style.display = 'none';
      document.getElementById('appWrap').style.display = 'none';
      document.getElementById('cartBarWrap').style.display = 'none';
      const subText = isRepeat
        ? 'Your new items have been added to your active table order'
        : 'Your order has been sent to the kitchen';
      const done = document.getElementById('doneWrap');
      done.innerHTML = `
        <div class="done-card">
          <div class="done-circle"><div class="done-check">✓</div></div>
          <h2>Order Received!</h2>
          <p class="done-sub">${{subText}}</p>
          ${{oid ? `<div class="order-id-pill">Order #${{escHtml(oid)}} • {t_only_esc}</div>` : ''}}
          <div class="est-box">
            <div class="est-lbl">Kitchen will prepare your food shortly</div>
            <div class="est-val">⏱ Est. 15–20 mins</div>
          </div>
          <div class="next-box">
            <h4>💡 What's Next:</h4>
            <div><span>✓</span><span>Your order is being reviewed &amp; prepared</span></div>
            <div><span>✓</span><span>Staff will serve directly to {t_esc}</span></div>
            <div><span>✓</span><span>You can order more items anytime</span></div>
          </div>
          <button class="btn-primary" type="button" onclick="orderMoreItems()">🍽 Order More Items</button>
          <div class="done-note">🔔 Staff will confirm when your food is ready</div>
        </div>`;
      done.style.display = '';
      window.scrollTo({{ top: 0, behavior: 'smooth' }});
    }} else {{
      alert('Could not place order. Please try again.');
    }}
  }} catch (e) {{
    alert('Network error. Please try again.');
  }} finally {{
    btn.disabled = false; btn.textContent = '✓ Place Order';
  }}
}}

renderCats();
render();
</script>
</body>
</html>"""
        raw = page.encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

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
        pin = str(body.get("pin") or "").strip()
        cur = conn.execute(
            """
            INSERT INTO users (role, RestroID, UserName, Email, pin, FirstName, LastName, Status, phone_number)
            VALUES (?, ?, ?, ?, ?, ?, ?, 'active', ?)
            """,
            (role.lower(), oid, uname, email, pin, first, last, phone),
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
