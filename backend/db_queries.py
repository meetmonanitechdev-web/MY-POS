"""SQLite query helpers and schema utilities for the LiveRestro API server."""

from __future__ import annotations

import json
import sqlite3
from datetime import datetime, timedelta
from pathlib import Path

DB_PATH = Path(__file__).resolve().parent / "liverestro.db"


def get_conn(db_path: Path | None = None) -> sqlite3.Connection:
    target = db_path or DB_PATH
    conn = sqlite3.connect(str(target), timeout=10.0, check_same_thread=False)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA busy_timeout = 5000")
    return conn


def ensure_schema(db_path: Path | None = None) -> None:
    """Enables WAL mode and safely adds optional columns if missing."""
    target = db_path or DB_PATH
    if not target.exists():
        return
    conn = get_conn(target)
    try:
        conn.execute("PRAGMA journal_mode = WAL")
        for table, col, ddl in (
            ("admin_tables", "zone_name", "TEXT"),
            ("order_items", "modifications_json", "TEXT"),
            ("order_items", "special_instructions", "TEXT"),
            ("bill_items", "modifications_json", "TEXT"),
            ("bill_items", "special_instructions", "TEXT"),
            ("orders", "is_loyalty", "INTEGER DEFAULT 0"),
            ("bills", "is_loyalty", "INTEGER DEFAULT 0"),
            ("orders", "kot_sent", "INTEGER DEFAULT 0"),
            ("bills", "kot_sent", "INTEGER DEFAULT 0"),
            ("orders", "split_payments_json", "TEXT DEFAULT '[]'"),
            ("bills", "split_payments_json", "TEXT DEFAULT '[]'"),
            ("kots", "items_json", "TEXT"),
            ("admin_menu_items", "item_code", "TEXT DEFAULT ''"),
            ("admin_menu_items", "cost_price", "REAL DEFAULT 0"),
            ("admin_menu_items", "prep_time", "INTEGER DEFAULT 15"),
            ("admin_menu_items", "food_type", "TEXT DEFAULT 'veg'"),
            ("admin_menu_items", "pricing_mode", "TEXT DEFAULT 'fixed'"),
            ("admin_menu_items", "description", "TEXT DEFAULT ''"),
            ("admin_menu_items", "is_favorite", "INTEGER DEFAULT 0"),
            ("admin_menu_items", "variants_json", "TEXT DEFAULT '[]'"),
            ("admin_menu_items", "addon_ids_json", "TEXT DEFAULT '[]'"),
        ):
            cols = {
                r["name"]
                for r in conn.execute(f"PRAGMA table_info({table})").fetchall()
            }
            if col not in cols:
                conn.execute(f"ALTER TABLE {table} ADD COLUMN {col} {ddl}")
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS order_audit_events (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              outlet_id INTEGER NOT NULL,
              order_ref TEXT NOT NULL,
              bill_number TEXT,
              table_name TEXT,
              event_type TEXT NOT NULL,
              item_name TEXT NOT NULL,
              old_qty INTEGER NOT NULL,
              new_qty INTEGER NOT NULL,
              unit_price REAL NOT NULL,
              removed_amount REAL NOT NULL,
              reason TEXT,
              created_at TEXT NOT NULL
            )
            """
        )
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS bogo_offers (
              id TEXT PRIMARY KEY,
              outlet_id INTEGER NOT NULL DEFAULT 79,
              name TEXT NOT NULL,
              buy_qty INTEGER NOT NULL DEFAULT 1,
              get_qty INTEGER NOT NULL DEFAULT 1,
              item_ids_json TEXT NOT NULL DEFAULT '[]',
              enabled INTEGER NOT NULL DEFAULT 1,
              updated_at TEXT NOT NULL
            )
            """
        )
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS banquet_bookings (
              id TEXT PRIMARY KEY,
              outlet_id INTEGER NOT NULL DEFAULT 79,
              customer_name TEXT NOT NULL,
              customer_phone TEXT,
              event_date TEXT NOT NULL,
              hall_name TEXT NOT NULL,
              guest_count INTEGER NOT NULL DEFAULT 50,
              package_amount REAL NOT NULL DEFAULT 0.0,
              advance_paid REAL NOT NULL DEFAULT 0.0,
              status TEXT NOT NULL DEFAULT 'Confirmed',
              created_at TEXT NOT NULL
            )
            """
        )
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS menu_addons (
              id TEXT PRIMARY KEY,
              outlet_id INTEGER NOT NULL DEFAULT 79,
              name TEXT NOT NULL,
              price REAL NOT NULL DEFAULT 0.0,
              cost REAL NOT NULL DEFAULT 0.0,
              updated_at TEXT NOT NULL
            )
            """
        )
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS qr_tokens (
              token TEXT PRIMARY KEY,
              outlet_id INTEGER NOT NULL DEFAULT 79,
              table_id INTEGER NOT NULL,
              table_number TEXT NOT NULL,
              zone_name TEXT NOT NULL DEFAULT 'DINING HALL',
              created_at TEXT NOT NULL,
              expires_at TEXT NOT NULL
            )
            """
        )
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS app_settings (
              key TEXT PRIMARY KEY,
              value TEXT NOT NULL,
              updated_at TEXT NOT NULL
            )
            """
        )
        ts_init = now_str()
        conn.execute(
            "INSERT OR IGNORE INTO app_settings (key, value, updated_at) VALUES ('opening_time', '09:00', ?)",
            (ts_init,),
        )
        conn.execute(
            "INSERT OR IGNORE INTO app_settings (key, value, updated_at) VALUES ('closing_time', '23:00', ?)",
            (ts_init,),
        )
        conn.commit()
    finally:
        conn.close()


def record_audit_events(
    conn: sqlite3.Connection,
    outlet_id: int,
    order_ref: str,
    bill_number: str,
    table_name: str,
    events: list[dict],
) -> None:
    """Persists item cancellation / modification events for dashboard metrics."""
    if not events:
        return
    ts = now_str()
    for ev in events:
        if not isinstance(ev, dict):
            continue
        old_qty = int(ev.get("old_qty") or 0)
        new_qty = int(ev.get("new_qty") or 0)
        unit_price = float(ev.get("unit_price") or 0.0)
        removed_amount = float(
            ev.get("removed_amount")
            if ev.get("removed_amount") is not None
            else max(0, old_qty - new_qty) * unit_price
        )
        conn.execute(
            """
            INSERT INTO order_audit_events (
              outlet_id, order_ref, bill_number, table_name, event_type,
              item_name, old_qty, new_qty, unit_price, removed_amount, reason, created_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                outlet_id,
                str(ev.get("order_ref") or order_ref),
                str(ev.get("bill_number") or bill_number),
                str(ev.get("table_name") or table_name),
                str(ev.get("event_type") or "kot_cancelled"),
                str(ev.get("item_name") or "Item"),
                old_qty,
                new_qty,
                unit_price,
                round(removed_amount, 2),
                str(ev.get("reason") or ""),
                str(ev.get("created_at") or ts),
            ),
        )


def parse_mods(raw: str | None) -> list[str]:
    if not raw:
        return []
    try:
        parsed = json.loads(raw)
        if isinstance(parsed, list):
            return [str(x) for x in parsed if str(x).strip()]
    except Exception:
        pass
    return []


def parse_kot_items(raw: str | None) -> list[dict]:
    if not raw:
        return []
    try:
        parsed = json.loads(raw)
        if isinstance(parsed, list):
            out = []
            for it in parsed:
                if not isinstance(it, dict):
                    continue
                out.append(
                    {
                        "item_id": it.get("item_id"),
                        "name": str(it.get("name", "Item")),
                        "quantity": int(it.get("quantity", 1)),
                        "unit_price": float(it.get("unit_price", 0.0)),
                        "modifications": it.get("modifications") or [],
                        "special_instructions": str(it.get("special_instructions") or ""),
                    }
                )
            return out
    except Exception:
        pass
    return []


def now_str() -> str:
    return datetime.now().strftime("%Y-%m-%d %H:%M:%S")


DEFAULT_OPENING_TIME = "09:00"
DEFAULT_CLOSING_TIME = "23:00"


def _parse_hhmm_minutes(val: str | None, fallback: int) -> int:
    if not val:
        return fallback
    parts = str(val).strip().split(":")
    if len(parts) != 2:
        return fallback
    try:
        h = max(0, min(23, int(parts[0])))
        m = max(0, min(59, int(parts[1])))
        return h * 60 + m
    except Exception:
        return fallback


def get_operating_hours(conn: sqlite3.Connection) -> tuple[str, str]:
    """Returns global default (opening_time, closing_time) in HH:MM format."""
    try:
        rows = conn.execute(
            "SELECT key, value FROM app_settings WHERE key IN ('opening_time', 'closing_time')"
        ).fetchall()
        m = {str(r["key"]): str(r["value"]).strip() for r in rows}
        o = m.get("opening_time") or DEFAULT_OPENING_TIME
        c = m.get("closing_time") or DEFAULT_CLOSING_TIME
        return o, c
    except Exception:
        return DEFAULT_OPENING_TIME, DEFAULT_CLOSING_TIME


def set_operating_hours(
    conn: sqlite3.Connection,
    opening_time: str | None = None,
    closing_time: str | None = None,
) -> tuple[str, str]:
    cur_o, cur_c = get_operating_hours(conn)
    ts = now_str()
    if opening_time is not None and str(opening_time).strip():
        om = _parse_hhmm_minutes(opening_time, 9 * 60)
        cur_o = f"{om // 60:02d}:{om % 60:02d}"
        conn.execute(
            """
            INSERT INTO app_settings (key, value, updated_at) VALUES ('opening_time', ?, ?)
            ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at
            """,
            (cur_o, ts),
        )
    if closing_time is not None and str(closing_time).strip():
        cm = _parse_hhmm_minutes(closing_time, 23 * 60)
        cur_c = f"{cm // 60:02d}:{cm % 60:02d}"
        conn.execute(
            """
            INSERT INTO app_settings (key, value, updated_at) VALUES ('closing_time', ?, ?)
            ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at
            """,
            (cur_c, ts),
        )
    conn.commit()
    return cur_o, cur_c


def business_date_for(dt: datetime, open_hhmm: str, close_hhmm: str) -> datetime.date:
    """Maps any timestamp to its logical business day based on operating hours."""
    om = _parse_hhmm_minutes(open_hhmm, 9 * 60)
    cm = _parse_hhmm_minutes(close_hhmm, 23 * 60)
    overnight = cm <= om
    if not overnight:
        return dt.date()
    mins = dt.hour * 60 + dt.minute
    if mins < cm or (mins == cm and dt.second == 0):
        return (dt - timedelta(days=1)).date()
    return dt.date()


def business_window_for(
    filter_name: str,
    open_hhmm: str = DEFAULT_OPENING_TIME,
    close_hhmm: str = DEFAULT_CLOSING_TIME,
) -> tuple[str | None, str | None, str | None, str | None]:
    """Returns (from_date, to_date, from_time, to_time) for a full operating-hours day cycle."""
    om = _parse_hhmm_minutes(open_hhmm, 9 * 60)
    cm = _parse_hhmm_minutes(close_hhmm, 23 * 60)
    overnight = cm <= om
    o_str = f"{om // 60:02d}:{om % 60:02d}"
    c_str = f"{cm // 60:02d}:{cm % 60:02d}"
    biz_today = business_date_for(datetime.now(), o_str, c_str)
    f = (filter_name or "today").lower().strip()

    if f in ("today", "today's overview"):
        end_d = biz_today + timedelta(days=1) if overnight else biz_today
        return biz_today.strftime("%Y-%m-%d"), end_d.strftime("%Y-%m-%d"), o_str, c_str
    if f == "yesterday":
        y = biz_today - timedelta(days=1)
        end_d = y + timedelta(days=1) if overnight else y
        return y.strftime("%Y-%m-%d"), end_d.strftime("%Y-%m-%d"), o_str, c_str
    if f in ("7days", "last 7 days"):
        start_d = biz_today - timedelta(days=6)
        end_d = biz_today + timedelta(days=1) if overnight else biz_today
        return start_d.strftime("%Y-%m-%d"), end_d.strftime("%Y-%m-%d"), o_str, c_str
    if f in ("month", "this month"):
        start_d = biz_today.replace(day=1)
        end_d = biz_today + timedelta(days=1) if overnight else biz_today
        return start_d.strftime("%Y-%m-%d"), end_d.strftime("%Y-%m-%d"), o_str, c_str
    return None, None, None, None


def date_bounds(filter_name: str) -> tuple[str | None, str | None]:
    today = datetime.now().date()
    f = (filter_name or "today").lower().strip()
    if f in ("today", "today's overview"):
        d = today.strftime("%Y-%m-%d")
        return d, d
    if f == "yesterday":
        d = (today - timedelta(days=1)).strftime("%Y-%m-%d")
        return d, d
    if f in ("7days", "last 7 days"):
        return (today - timedelta(days=6)).strftime("%Y-%m-%d"), today.strftime("%Y-%m-%d")
    if f in ("month", "this month"):
        return today.replace(day=1).strftime("%Y-%m-%d"), today.strftime("%Y-%m-%d")
    return None, None


def normalize_payment(method: str | None) -> str:
    m = (method or "due").lower().strip()
    if m in ("cash",):
        return "cash"
    if m in ("upi", "qr", "upi / qr", "gpay", "phonepe", "paytm"):
        return "upi"
    if m in ("card", "credit", "debit"):
        return "card"
    if m in ("online", "wallet", "bank_transfer", "zomato", "swiggy", "online / aggregator"):
        return "online"
    return "due"


def outlet_clause(col: str, outlet_id: int | None) -> tuple[str, list]:
    if outlet_id is None or outlet_id <= 0:
        return "1=1", []
    return f"{col} = ?", [outlet_id]


def map_kitchen_status(order_status: str | None, bill_status: str | None) -> str:
    os_low = (order_status or "").lower().strip()
    bs_low = (bill_status or "").lower().strip()
    if bs_low in ("settled", "cancelled") or os_low in ("served", "settled", "completed", "cancelled", "declined"):
        return "completed"
    if os_low in ("open", "pending", "accepted"):
        return "newOrder"
    if os_low in ("in_progress", "preparing", "cooking"):
        return "cooking"
    if os_low == "ready":
        return "ready"
    return "newOrder"


def resolve_item_id(
    conn: sqlite3.Connection,
    outlet_id: int | None,
    item_name: str,
    explicit_item_id: int | None = None,
) -> int | None:
    if explicit_item_id is not None:
        return int(explicit_item_id)
    if outlet_id and outlet_id > 0:
        row = conn.execute(
            "SELECT id FROM admin_menu_items WHERE RestroID = ? AND LOWER(item_name) = LOWER(?) LIMIT 1",
            (outlet_id, item_name.strip()),
        ).fetchone()
    else:
        row = conn.execute(
            "SELECT id FROM admin_menu_items WHERE LOWER(item_name) = LOWER(?) LIMIT 1",
            (item_name.strip(),),
        ).fetchone()
    return int(row["id"]) if row else None


def refresh_table_state(
    conn: sqlite3.Connection,
    table_id: int | None,
    preferred_status: str | None = None,
) -> None:
    """Keeps admin_tables.table_status and running_bill synchronized with open bills."""
    if table_id is None:
        return
    rem = conn.execute(
        """
        SELECT b.bill_status, b.total AS b_total, o.total AS o_total
        FROM orders o
        LEFT JOIN bills b ON b.order_id = o.order_id
        WHERE o.table_id = ?
          AND NOT (COALESCE(o.qr_order, 0) = 1 AND LOWER(COALESCE(o.status, '')) = 'pending')
          AND (
            (b.bill_id IS NOT NULL AND b.bill_status IN ('open', 'due'))
            OR (b.bill_id IS NULL AND COALESCE(o.status, 'open') NOT IN ('cancelled', 'settled', 'served', 'completed', 'declined'))
          )
        ORDER BY o.created_at DESC, o.order_id DESC
        LIMIT 1
        """,
        (table_id,),
    ).fetchone()
    if rem is None:
        conn.execute(
            "UPDATE admin_tables SET table_status = 'available', running_bill = 0.0 WHERE id = ?",
            (table_id,),
        )
        return
    amt = float(rem["b_total"] if rem["b_total"] is not None else (rem["o_total"] or 0.0))
    status = preferred_status or ("hold" if rem["bill_status"] == "due" else "running_kot")
    conn.execute(
        "UPDATE admin_tables SET table_status = ?, running_bill = ? WHERE id = ?",
        (status, round(amt, 2), table_id),
    )


def query_tables(conn: sqlite3.Connection, outlet_id: int | None) -> list[dict]:
    o_sql, o_params = outlet_clause("RestroID", outlet_id)
    rows = conn.execute(
        f"""
        SELECT id, zone_id, zone_name, table_number, table_capacity,
               table_status, running_bill
        FROM admin_tables
        WHERE {o_sql}
        ORDER BY COALESCE(zone_id, 999999), id
        """,
        o_params,
    ).fetchall()

    zone_map: dict[int, str] = {}
    for r in rows:
        zid = r["zone_id"]
        zname = (r["zone_name"] or "").strip()
        tnum = (r["table_number"] or "").strip()
        if not zname and " - " in tnum:
            zname = tnum.split(" - ", 1)[0].strip()
        if zid is not None and zname and zid not in zone_map:
            zone_map[zid] = zname.upper()

    o_sql_act, o_params_act = outlet_clause("o.outlet_id", outlet_id)
    active_by_table: dict[int, dict] = {}
    for ar in conn.execute(
        f"""
        SELECT o.order_id, o.table_id, o.created_at, o.total AS o_total,
               b.bill_id, b.total AS b_total, b.bill_status
        FROM orders o
        LEFT JOIN bills b ON b.order_id = o.order_id
        WHERE {o_sql_act}
          AND o.table_id IS NOT NULL
          AND NOT (COALESCE(o.qr_order, 0) = 1 AND LOWER(COALESCE(o.status, '')) = 'pending')
          AND (
            (b.bill_id IS NOT NULL AND b.bill_status IN ('open', 'due'))
            OR (b.bill_id IS NULL AND COALESCE(o.status, 'open') NOT IN ('cancelled', 'settled', 'served', 'completed', 'declined'))
          )
        ORDER BY o.created_at DESC, o.order_id DESC
        """,
        o_params_act,
    ).fetchall():
        tid = ar["table_id"]
        if tid in active_by_table:
            continue
        created_str = ar["created_at"] or now_str()
        elapsed_min = 0
        try:
            dt = datetime.strptime(created_str[:19], "%Y-%m-%d %H:%M:%S")
            elapsed_min = max(0, int((datetime.now() - dt).total_seconds() // 60))
        except Exception:
            pass
        active_by_table[tid] = {
            "active_order_id": f"BILL-{ar['bill_id']}" if ar["bill_id"] else f"ORD-{ar['order_id']}",
            "elapsed_minutes": elapsed_min,
            "bill_status": ar["bill_status"],
            "total": float(ar["b_total"] if ar["b_total"] is not None else (ar["o_total"] or 0.0)),
        }

    tables_out = []
    for r in rows:
        tnum = (r["table_number"] or "Table").strip()
        zname = (r["zone_name"] or "").strip().upper()
        if not zname and " - " in tnum:
            zname = tnum.split(" - ", 1)[0].strip().upper()
        if not zname and r["zone_id"] in zone_map:
            zname = zone_map[r["zone_id"]]
        if not zname:
            zname = "DINING HALL"
        short_name = tnum.split(" - ", 1)[1].strip() if " - " in tnum else tnum
        act = active_by_table.get(r["id"])
        running_bill = act["total"] if act is not None else 0.0
        raw_status = r["table_status"] or "available"
        if act is None and raw_status in ("running_kot", "bill_requested", "hold", "occupied", "saved"):
            resolved_status = "available"
        elif act is not None and act.get("bill_status") == "due":
            resolved_status = "hold"
        elif act is not None and raw_status == "available":
            resolved_status = "running_kot"
        else:
            resolved_status = raw_status

        tables_out.append(
            {
                "id": r["id"],
                "name": tnum,
                "short_name": short_name,
                "zone": zname,
                "capacity": int(r["table_capacity"] or 4),
                "status": resolved_status,
                "running_bill": round(running_bill, 2),
                "active_order_id": act["active_order_id"] if act else None,
                "elapsed_minutes": act["elapsed_minutes"] if act else 0,
            }
        )
    return tables_out


def _safe_json_list(raw: object) -> list:
    if isinstance(raw, list):
        return raw
    if not raw or not isinstance(raw, str):
        return []
    try:
        parsed = json.loads(raw)
        return parsed if isinstance(parsed, list) else []
    except Exception:
        return []


def query_menu(
    conn: sqlite3.Connection,
    outlet_id: int | None,
    include_unavailable: bool = False,
) -> list[dict]:
    o_sql, o_params = outlet_clause("m.RestroID", outlet_id)
    avail_sql = "" if include_unavailable else "AND m.is_available = 1"
    rows = conn.execute(
        f"""
        SELECT m.id, m.item_name, m.item_price, m.is_veg, m.is_available,
               m.display_order,
               COALESCE(m.item_code, '') AS item_code,
               COALESCE(m.cost_price, 0) AS cost_price,
               COALESCE(m.prep_time, 15) AS prep_time,
               COALESCE(m.food_type, CASE WHEN m.is_veg = 1 THEN 'veg' ELSE 'non_veg' END) AS food_type,
               COALESCE(m.pricing_mode, 'fixed') AS pricing_mode,
               COALESCE(m.description, '') AS description,
               COALESCE(m.is_favorite, 0) AS is_favorite,
               COALESCE(m.variants_json, '[]') AS variants_json,
               COALESCE(m.addon_ids_json, '[]') AS addon_ids_json,
               COALESCE(c.category_name, 'Menu') AS category_name
        FROM admin_menu_items m
        LEFT JOIN admin_menu_categories c ON c.id = m.category_id
        WHERE {o_sql} {avail_sql} AND m.item_price > 0
        ORDER BY m.display_order, m.id
        """,
        o_params,
    ).fetchall()
    return [
        {
            "id": r["id"],
            "name": r["item_name"],
            "price": float(r["item_price"] or 0.0),
            "cost_price": float(r["cost_price"] or 0.0),
            "prep_time": int(r["prep_time"] or 15),
            "item_code": r["item_code"] or "",
            "food_type": r["food_type"] or ("veg" if r["is_veg"] else "non_veg"),
            "pricing_mode": r["pricing_mode"] or "fixed",
            "description": r["description"] or "",
            "is_favorite": bool(r["is_favorite"]),
            "display_order": int(r["display_order"] or 0),
            "variants": _safe_json_list(r["variants_json"]),
            "addon_ids": [str(x) for x in _safe_json_list(r["addon_ids_json"])],
            "is_veg": bool(r["is_veg"]),
            "is_available": bool(r["is_available"]),
            "category": r["category_name"],
        }
        for r in rows
    ]


def _norm_order_type(raw: str | None) -> str:
    v = (raw or "").strip().lower()
    if v in ("takeaway", "pickup"):
        return "pickup"
    if v == "delivery":
        return "delivery"
    if v in ("dine-in", "dine_in", "dinein"):
        return "dine_in"
    return ""


def query_dashboard(
    conn: sqlite3.Connection,
    outlet_id: int | None,
    filter_name: str,
    start_date: str | None = None,
    end_date: str | None = None,
    from_time: str | None = None,
    to_time: str | None = None,
    order_type: str | None = None,
    payment_method: str | None = None,
) -> dict:
    open_hhmm, close_hhmm = get_operating_hours(conn)
    if start_date and end_date:
        from_d, to_d = start_date, end_date
    else:
        from_d, to_d, w_from_t, w_to_t = business_window_for(
            filter_name, open_hhmm, close_hhmm
        )
        if not from_time and w_from_t:
            from_time = w_from_t
        if not to_time and w_to_t:
            to_time = w_to_t
    o_sql_b, o_params_b = outlet_clause("b.outlet_id", outlet_id)
    o_sql_o, o_params_o = outlet_clause("o.outlet_id", outlet_id)

    # 1. Floor Status derived from live query_tables() + held_orders / due bills
    live_tables = query_tables(conn, outlet_id)
    total_tables = len(live_tables)
    available_tables = sum(1 for t in live_tables if t["status"] == "available")
    bill_requested = sum(1 for t in live_tables if t["status"] == "bill_requested")
    occupied_tables = sum(
        1 for t in live_tables if t["status"] in ("occupied", "running_kot", "saved")
    )
    reserved_tables = sum(1 for t in live_tables if t["status"] == "reserved")
    expecting_vacant = bill_requested

    h_sql, h_params = outlet_clause("outlet_id", outlet_id)
    legacy_held = conn.execute(
        f"SELECT COUNT(*) FROM held_orders WHERE {h_sql} AND resumed_at IS NULL AND discarded_at IS NULL",
        h_params,
    ).fetchone()[0]
    due_bill_count = conn.execute(
        f"SELECT COUNT(*) FROM bills b WHERE {o_sql_b} AND b.bill_status = 'due'",
        o_params_b,
    ).fetchone()[0]
    hold_tables = legacy_held + due_bill_count

    active_tables = occupied_tables + bill_requested
    occupancy_rate = round((active_tables / total_tables) * 100) if total_tables > 0 else 0

    # 2. Bills + linked Orders for Sales Metrics
    date_cond_b = ""
    date_params_b: list = []
    if from_d and to_d:
        if from_time and to_time:
            date_cond_b = " AND substr(replace(b.created_at, 'T', ' '), 1, 16) BETWEEN ? AND ?"
            date_params_b = [f"{from_d} {from_time}", f"{to_d} {to_time}"]
        else:
            date_cond_b = " AND substr(b.created_at, 1, 10) BETWEEN ? AND ?"
            date_params_b = [from_d, to_d]

    bill_rows = conn.execute(
        f"""
        SELECT
          b.bill_id,
          b.outlet_id,
          b.order_id,
          b.subtotal,
          b.cgst,
          b.sgst,
          b.service_charge,
          b.discount_amount,
          b.total,
          b.amount_paid,
          b.amount_due,
          b.bill_status,
          b.settlement_payment_method,
          b.waived_off_amount,
          b.is_complimentary,
          b.created_at,
          COALESCE(o.order_type, 'dine-in') AS order_type,
          (
            SELECT p.payment_method
            FROM payments p
            WHERE p.bill_id = b.bill_id AND p.status = 'completed'
            ORDER BY p.payment_id DESC
            LIMIT 1
          ) AS payment_tbl_method
        FROM bills b
        LEFT JOIN orders o ON o.order_id = b.order_id
        WHERE {o_sql_b}{date_cond_b}
        """,
        o_params_b + date_params_b,
    ).fetchall()

    date_cond_o = ""
    date_params_o: list = []
    if from_d and to_d:
        if from_time and to_time:
            date_cond_o = " AND substr(replace(o.created_at, 'T', ' '), 1, 16) BETWEEN ? AND ?"
            date_params_o = [f"{from_d} {from_time}", f"{to_d} {to_time}"]
        else:
            date_cond_o = " AND substr(o.created_at, 1, 10) BETWEEN ? AND ?"
            date_params_o = [from_d, to_d]

    unbilled_orders = conn.execute(
        f"""
        SELECT o.order_id, o.order_type, o.status, o.subtotal, o.discount_amount, o.tax_amount, o.total, o.created_at
        FROM orders o
        LEFT JOIN bills b ON b.order_id = o.order_id
        WHERE {o_sql_o} AND o.is_duplicate = 0 AND b.bill_id IS NULL
          AND NOT (COALESCE(o.qr_order, 0) = 1 AND LOWER(COALESCE(o.status, '')) = 'pending')
          AND LOWER(COALESCE(o.status, '')) != 'declined'{date_cond_o}
        """,
        o_params_o + date_params_o,
    ).fetchall()

    total_revenue = 0.0
    total_discount = 0.0
    total_tax = 0.0
    dine_in_rev = 0.0
    dine_in_cnt = 0
    pickup_rev = 0.0
    pickup_cnt = 0
    delivery_rev = 0.0
    delivery_cnt = 0
    comp_cnt = 0
    comp_waived = 0.0
    cancelled_cnt = 0
    cancelled_amt = 0.0
    due_rev = 0.0
    due_cnt = 0

    pay_totals = {k: {"amount": 0.0, "count": 0} for k in ("cash", "upi", "card", "online", "due")}

    want_otype = _norm_order_type(order_type)
    want_pay = (payment_method or "").strip().lower()

    for r in bill_rows:
        status = (r["bill_status"] or "open").lower()
        is_comp = int(r["is_complimentary"] or 0) == 1
        otype = (r["order_type"] or "dine-in").lower()
        if want_otype and _norm_order_type(otype) != want_otype:
            continue
        raw_pay = (
            r["settlement_payment_method"]
            or r["payment_tbl_method"]
            or ("due" if status in ("open", "due") else "cash")
        ).lower()
        pay_key = (
            "upi"
            if "upi" in raw_pay or "qr" in raw_pay
            else ("card" if "card" in raw_pay else ("online" if "online" in raw_pay else ("due" if "due" in raw_pay else "cash")))
        )
        if want_pay and pay_key != want_pay:
            continue
        b_total = float(r["total"] or 0.0)
        b_disc = float(r["discount_amount"] or 0.0) + float(r["waived_off_amount"] or 0.0)
        b_tax = float(r["cgst"] or 0.0) + float(r["sgst"] or 0.0)

        if status == "cancelled":
            cancelled_cnt += 1
            cancelled_amt += b_total
            continue
        if is_comp:
            comp_cnt += 1
            comp_waived += float(r["subtotal"] or b_total)
            continue

        total_revenue += b_total
        total_discount += b_disc
        total_tax += b_tax

        if otype in ("takeaway", "pickup"):
            pickup_rev += b_total
            pickup_cnt += 1
        elif otype == "delivery":
            delivery_rev += b_total
            delivery_cnt += 1
        else:
            dine_in_rev += b_total
            dine_in_cnt += 1

        if status in ("open", "due") or float(r["amount_due"] or 0.0) > 0:
            due_amt = float(r["amount_due"] or b_total)
            due_rev += due_amt
            due_cnt += 1
            pay_totals["due"]["amount"] += due_amt
            pay_totals["due"]["count"] += 1
            if float(r["amount_paid"] or 0.0) > 0:
                pm = normalize_payment(r["payment_tbl_method"] or r["settlement_payment_method"])
                if pm != "due":
                    pay_totals[pm]["amount"] += float(r["amount_paid"] or 0.0)
                    pay_totals[pm]["count"] += 1
        else:
            pm = normalize_payment(r["settlement_payment_method"] or r["payment_tbl_method"] or "cash")
            pay_totals[pm]["amount"] += b_total
            pay_totals[pm]["count"] += 1

    for o in unbilled_orders:
        ostatus = (o["status"] or "open").lower()
        otype = (o["order_type"] or "dine-in").lower()
        ototal = float(o["total"] or 0.0)
        if ostatus in ("cancelled", "declined"):
            cancelled_cnt += 1
            cancelled_amt += ototal
            continue
        total_revenue += ototal
        total_discount += float(o["discount_amount"] or 0.0)
        total_tax += float(o["tax_amount"] or 0.0)
        if otype in ("takeaway", "pickup"):
            pickup_rev += ototal
            pickup_cnt += 1
        elif otype == "delivery":
            delivery_rev += ototal
            delivery_cnt += 1
        else:
            dine_in_rev += ototal
            dine_in_cnt += 1
        if ototal > 0:
            due_rev += ototal
            due_cnt += 1
            pay_totals["due"]["amount"] += ototal
            pay_totals["due"]["count"] += 1

    total_orders = len(bill_rows) + len(unbilled_orders)

    # 3. Daily / Hourly Trend Chart
    f_lower = (filter_name or "today").lower().strip()
    trend: list[dict] = []
    if f_lower in ("today", "today's overview", "yesterday"):
        hour_buckets: dict[int, dict] = {}
        for r in bill_rows:
            if (r["bill_status"] or "").lower() == "cancelled":
                continue
            c_at = r["created_at"] or ""
            try:
                hr = int(c_at[11:13])
            except (ValueError, IndexError):
                hr = 12
            bkt = hour_buckets.setdefault(hr, {"revenue": 0.0, "orders": 0})
            bkt["revenue"] += float(r["total"] or 0.0)
            bkt["orders"] += 1
        for o in unbilled_orders:
            c_at = o["created_at"] or ""
            try:
                hr = int(c_at[11:13])
            except (ValueError, IndexError):
                hr = 12
            bkt = hour_buckets.setdefault(hr, {"revenue": 0.0, "orders": 0})
            bkt["revenue"] += float(o["total"] or 0.0)
            bkt["orders"] += 1
        for hr in sorted(hour_buckets.keys()):
            h12 = 12 if hr % 12 == 0 else hr % 12
            ampm = "PM" if hr >= 12 else "AM"
            trend.append(
                {
                    "label": f"{h12} {ampm}",
                    "revenue": round(hour_buckets[hr]["revenue"], 2),
                    "orders": hour_buckets[hr]["orders"],
                }
            )
    else:
        day_buckets: dict[str, dict] = {}
        for r in bill_rows:
            if (r["bill_status"] or "").lower() == "cancelled":
                continue
            day = (r["created_at"] or "")[:10]
            bkt = day_buckets.setdefault(day, {"revenue": 0.0, "orders": 0})
            bkt["revenue"] += float(r["total"] or 0.0)
            bkt["orders"] += 1
        for o in unbilled_orders:
            day = (o["created_at"] or "")[:10]
            bkt = day_buckets.setdefault(day, {"revenue": 0.0, "orders": 0})
            bkt["revenue"] += float(o["total"] or 0.0)
            bkt["orders"] += 1
        for day in sorted(day_buckets.keys())[-7:]:
            label = day[5:] if len(day) >= 10 else day
            trend.append(
                {
                    "label": label,
                    "revenue": round(day_buckets[day]["revenue"], 2),
                    "orders": day_buckets[day]["orders"],
                }
            )

    if not trend:
        trend = [{"label": "No Data", "revenue": 0.0, "orders": 0}]

    state_row = conn.execute(
        "SELECT is_online FROM store_state WHERE outlet_id = ?",
        (outlet_id or 0,),
    ).fetchone()
    is_online = bool(state_row["is_online"]) if state_row else True

    rest_name = "All Outlets"
    if outlet_id and outlet_id > 0:
        r_row = conn.execute(
            "SELECT RestroName FROM restaurants WHERE RestroID = ?",
            (outlet_id,),
        ).fetchone()
        if r_row:
            rest_name = r_row["RestroName"]

    ae_sql, ae_params = outlet_clause("outlet_id", outlet_id)
    ae_date_cond = ""
    ae_date_params: list = []
    if from_d and to_d:
        ae_date_cond = " AND substr(created_at, 1, 10) BETWEEN ? AND ?"
        ae_date_params = [from_d, to_d]
    audit_rows = conn.execute(
        f"""
        SELECT order_ref, bill_number, table_name, event_type, item_name,
               old_qty, new_qty, unit_price, removed_amount, reason, created_at
        FROM order_audit_events
        WHERE {ae_sql}{ae_date_cond}
        ORDER BY created_at DESC, id DESC
        LIMIT 100
        """,
        ae_params + ae_date_params,
    ).fetchall()
    mod_events: list[dict] = []
    kot_events: list[dict] = []
    for ar in audit_rows:
        ev_dict = {
            "order_ref": ar["order_ref"],
            "bill_number": ar["bill_number"] or ar["order_ref"],
            "table_name": ar["table_name"] or "",
            "event_type": ar["event_type"],
            "item_name": ar["item_name"],
            "old_qty": int(ar["old_qty"] or 0),
            "new_qty": int(ar["new_qty"] or 0),
            "unit_price": float(ar["unit_price"] or 0.0),
            "removed_amount": float(ar["removed_amount"] or 0.0),
            "reason": ar["reason"] or "",
            "created_at": ar["created_at"],
        }
        if ar["event_type"] == "modified_order":
            mod_events.append(ev_dict)
        else:
            kot_events.append(ev_dict)

    return {
        "outlet_id": outlet_id or 0,
        "restaurant_name": rest_name,
        "opening_time": open_hhmm,
        "closing_time": close_hhmm,
        "is_online": is_online,
        "filter": filter_name,
        "server_time": now_str(),
        "floor_status": {
            "total_tables": total_tables,
            "available_tables": available_tables,
            "bill_requested": bill_requested,
            "expecting_vacant": expecting_vacant,
            "occupied_tables": occupied_tables,
            "occupancy_rate": occupancy_rate,
            "hold_tables": hold_tables,
            "reserved_tables": reserved_tables,
        },
        "sales_metrics": {
            "total_revenue": round(total_revenue, 2),
            "total_orders": total_orders,
            "dine_in_revenue": round(dine_in_rev, 2),
            "dine_in_orders": dine_in_cnt,
            "pickup_revenue": round(pickup_rev, 2),
            "pickup_orders": pickup_cnt,
            "delivery_revenue": round(delivery_rev, 2),
            "delivery_orders": delivery_cnt,
            "total_discount": round(total_discount, 2),
            "complimentary_orders": comp_cnt,
            "complimentary_waived": round(comp_waived, 2),
            "cancelled_orders": cancelled_cnt,
            "cancelled_amount": round(cancelled_amt, 2),
            "due_revenue": round(due_rev, 2),
            "due_orders": due_cnt,
            "total_tax": round(total_tax, 2),
        },
        "payment_methods": {
            k: {"amount": round(v["amount"], 2), "count": v["count"]}
            for k, v in pay_totals.items()
        },
        "daily_trend": trend,
        "modified_orders": {
            "orders_count": len({e["order_ref"] for e in mod_events}),
            "changes_count": len(mod_events),
            "amount": round(sum(e["removed_amount"] for e in mod_events), 2),
            "events": mod_events,
        },
        "cancelled_kot": {
            "orders_count": len({e["order_ref"] for e in kot_events}),
            "changes_count": len(kot_events),
            "removed_amount": round(sum(e["removed_amount"] for e in kot_events), 2),
            "events": kot_events,
        },
    }


def query_orders(
    conn: sqlite3.Connection,
    outlet_id: int | None,
    bucket: str | None = None,
    from_date: str | None = None,
    to_date: str | None = None,
    table_filter: str | None = None,
    status_filter: str | None = None,
    search_q: str | None = None,
    limit: int = 120,
) -> list[dict]:
    o_sql_b, o_params_b = outlet_clause("b.outlet_id", outlet_id)
    o_sql_o, o_params_o = outlet_clause("o.outlet_id", outlet_id)
    o_sql_h, o_params_h = outlet_clause("h.outlet_id", outlet_id)

    records: list[dict] = []

    bill_rows_raw = conn.execute(
        f"""
        SELECT
          b.bill_id,
          b.outlet_id,
          b.order_id,
          b.bill_number,
          b.subtotal,
          b.cgst,
          b.sgst,
          b.discount_amount,
          b.waived_off_amount,
          b.total,
          b.bill_status,
          b.settlement_payment_method,
          b.customer_name AS b_cust_name,
          b.customer_mobile AS b_cust_phone,
          b.is_complimentary,
          COALESCE(b.is_loyalty, 0) AS is_loyalty,
          COALESCE(b.kot_sent, 0) AS kot_sent,
          COALESCE(b.split_payments_json, '[]') AS split_payments_json,
          b.created_at,
          o.status AS order_status,
          o.order_type,
          o.total_items,
          o.customer_name AS o_cust_name,
          o.customer_phone AS o_cust_phone,
          o.table_id,
          t.table_number,
          (
            SELECT k.kot_number
            FROM kots k
            WHERE k.order_id = o.order_id
            ORDER BY k.id DESC
            LIMIT 1
          ) AS kot_number,
          (
            SELECT k.items_json
            FROM kots k
            WHERE k.order_id = o.order_id
            ORDER BY k.id DESC
            LIMIT 1
          ) AS kot_items_json,
          (
            SELECT p.payment_method
            FROM payments p
            WHERE p.bill_id = b.bill_id AND p.status = 'completed'
            ORDER BY p.payment_id DESC
            LIMIT 1
          ) AS pay_method
        FROM bills b
        LEFT JOIN orders o ON o.order_id = b.order_id
        LEFT JOIN admin_tables t ON t.id = o.table_id
        WHERE {o_sql_b} AND b.bill_status IN ('open', 'due')
        ORDER BY b.created_at DESC, b.bill_id DESC
        LIMIT ?
        """,
        o_params_b + [limit],
    ).fetchall()
    bill_rows_recent = conn.execute(
        f"""
        SELECT
          b.bill_id,
          b.outlet_id,
          b.order_id,
          b.bill_number,
          b.subtotal,
          b.cgst,
          b.sgst,
          b.discount_amount,
          b.waived_off_amount,
          b.total,
          b.bill_status,
          b.settlement_payment_method,
          b.customer_name AS b_cust_name,
          b.customer_mobile AS b_cust_phone,
          b.is_complimentary,
          COALESCE(b.is_loyalty, 0) AS is_loyalty,
          COALESCE(b.kot_sent, 0) AS kot_sent,
          COALESCE(b.split_payments_json, '[]') AS split_payments_json,
          b.created_at,
          o.status AS order_status,
          o.order_type,
          o.total_items,
          o.customer_name AS o_cust_name,
          o.customer_phone AS o_cust_phone,
          o.table_id,
          t.table_number,
          (
            SELECT k.kot_number
            FROM kots k
            WHERE k.order_id = o.order_id
            ORDER BY k.id DESC
            LIMIT 1
          ) AS kot_number,
          (
            SELECT k.items_json
            FROM kots k
            WHERE k.order_id = o.order_id
            ORDER BY k.id DESC
            LIMIT 1
          ) AS kot_items_json,
          (
            SELECT p.payment_method
            FROM payments p
            WHERE p.bill_id = b.bill_id AND p.status = 'completed'
            ORDER BY p.payment_id DESC
            LIMIT 1
          ) AS pay_method
        FROM bills b
        LEFT JOIN orders o ON o.order_id = b.order_id
        LEFT JOIN admin_tables t ON t.id = o.table_id
        WHERE {o_sql_b}
        ORDER BY b.created_at DESC, b.bill_id DESC
        LIMIT ?
        """,
        o_params_b + [limit],
    ).fetchall()
    seen_bids: set[int] = set()
    bill_rows = []
    for br in (*bill_rows_raw, *bill_rows_recent):
        bid = int(br["bill_id"])
        if bid not in seen_bids:
            seen_bids.add(bid)
            bill_rows.append(br)

    bill_ids = [r["bill_id"] for r in bill_rows]
    items_by_bill: dict[int, list[dict]] = {}
    if bill_ids:
        placeholders = ",".join("?" for _ in bill_ids)
        for bi in conn.execute(
            f"""
            SELECT bill_id, item_id, ItemName, quantity, price, total,
                   modifications_json, special_instructions
            FROM bill_items
            WHERE bill_id IN ({placeholders}) AND is_deleted = 0
            """,
            bill_ids,
        ).fetchall():
            items_by_bill.setdefault(bi["bill_id"], []).append(
                {
                    "item_id": bi["item_id"],
                    "name": bi["ItemName"] or "Item",
                    "quantity": int(bi["quantity"] or 1),
                    "unit_price": float(bi["price"] or 0.0),
                    "modifications": parse_mods(bi["modifications_json"]),
                    "special_instructions": bi["special_instructions"] or "",
                }
            )

    order_ids_from_bills = [r["order_id"] for r in bill_rows if r["order_id"]]
    kots_by_order: dict[int, list[dict]] = {}
    if order_ids_from_bills:
        kp = ",".join("?" for _ in order_ids_from_bills)
        for kr in conn.execute(
            f"""
            SELECT order_id, kot_number, status, items_json, created_at
            FROM kots
            WHERE order_id IN ({kp})
            ORDER BY id ASC
            """,
            order_ids_from_bills,
        ).fetchall():
            kots_by_order.setdefault(kr["order_id"], []).append(
                {
                    "kot_number": kr["kot_number"] or f"KOT-{kr['order_id']}",
                    "status": kr["status"] or "pending",
                    "created_at": kr["created_at"] or now_str(),
                    "items": parse_kot_items(kr["items_json"]),
                }
            )

    def _build_kot_batches(oid: int | None, fallback_items: list[dict]) -> list[dict]:
        if oid is None or oid not in kots_by_order:
            return []
        batches = []
        for idx, kb in enumerate(kots_by_order[oid]):
            b_items = kb["items"] or (fallback_items if idx == 0 else [])
            batches.append(
                {
                    "kot_number": f"KOT #{idx + 1}",
                    "status": kb["status"],
                    "created_at": kb["created_at"],
                    "items": b_items,
                }
            )
        return batches

    for r in bill_rows:
        b_status = (r["bill_status"] or "open").lower()
        is_comp = int(r["is_complimentary"] or 0) == 1
        is_cancelled = b_status == "cancelled"
        otype_raw = (r["order_type"] or "dine-in").lower()
        otype = "pickup" if otype_raw in ("takeaway", "pickup") else ("delivery" if otype_raw == "delivery" else "dineIn")

        if is_cancelled:
            mapped_bucket = "recent"
            status_label = "Cancelled"
        elif is_comp:
            mapped_bucket = "settled"
            status_label = "Complimentary"
        elif b_status == "settled":
            mapped_bucket = "settled"
            status_label = "Settled"
        elif b_status == "due":
            mapped_bucket = "hold"
            status_label = "Hold"
        else:
            mapped_bucket = "recent"
            status_label = "Open"

        table_name = r["table_number"] or (
            "Pickup" if otype == "pickup" else ("Delivery" if otype == "delivery" else "Counter")
        )
        line_items = items_by_bill.get(r["bill_id"], [])
        items_count = sum(i["quantity"] for i in line_items) if line_items else int(r["total_items"] or max(1, len(line_items)))
        cust_name = r["b_cust_name"] or r["o_cust_name"] or "Walk-in Guest"
        cust_phone = r["b_cust_phone"] or r["o_cust_phone"]

        kot_batches = _build_kot_batches(r["order_id"], line_items)
        latest_kot = kot_batches[-1]["items"] if kot_batches else parse_kot_items(r["kot_items_json"])
        records.append(
            {
                "id": f"BILL-{r['bill_id']}",
                "bill_id": r["bill_id"],
                "order_id": r["order_id"],
                "bill_number": r["bill_number"] or f"BILL-{r['bill_id']}",
                "kot_number": r["kot_number"] or f"KOT-{r['order_id'] or r['bill_id']}",
                "kitchen_status": map_kitchen_status(r["order_status"], b_status),
                "table_name": table_name,
                "customer_name": cust_name,
                "customer_phone": cust_phone,
                "order_type": otype,
                "bucket": mapped_bucket,
                "status_label": status_label,
                "payment_method": normalize_payment(r["settlement_payment_method"] or r["pay_method"]),
                "items_count": items_count,
                "subtotal": float(r["subtotal"] or 0.0),
                "discount": float(r["discount_amount"] or 0.0) + float(r["waived_off_amount"] or 0.0),
                "tax": float(r["cgst"] or 0.0) + float(r["sgst"] or 0.0),
                "total": float(r["total"] or 0.0),
                "created_at": r["created_at"] or now_str(),
                "items": line_items,
                "kot_items": latest_kot,
                "kots": kot_batches,
                "is_complimentary": is_comp,
                "is_cancelled": is_cancelled,
                "is_loyalty": int(r["is_loyalty"] or 0) == 1,
                "kot_sent": int(r["kot_sent"] or 0) == 1 or bool(r["kot_number"]),
                "split_payments": _safe_json_list(r["split_payments_json"]) if "split_payments_json" in r.keys() else [],
            }
        )

    unbilled = conn.execute(
        f"""
        SELECT
          o.order_id, o.order_number, o.order_type, o.status, o.total_items,
          o.subtotal, o.discount_amount, o.tax_amount, o.total,
          o.customer_name, o.customer_phone, COALESCE(o.is_loyalty, 0) AS is_loyalty,
          COALESCE(o.kot_sent, 0) AS kot_sent,
          o.created_at,
          t.table_number,
          (
            SELECT k.kot_number
            FROM kots k
            WHERE k.order_id = o.order_id
            ORDER BY k.id DESC
            LIMIT 1
          ) AS kot_number,
          (
            SELECT k.items_json
            FROM kots k
            WHERE k.order_id = o.order_id
            ORDER BY k.id DESC
            LIMIT 1
          ) AS kot_items_json
        FROM orders o
        LEFT JOIN bills b ON b.order_id = o.order_id
        LEFT JOIN admin_tables t ON t.id = o.table_id
        WHERE {o_sql_o} AND o.is_duplicate = 0 AND b.bill_id IS NULL
          AND NOT (COALESCE(o.qr_order, 0) = 1 AND LOWER(COALESCE(o.status, '')) = 'pending')
          AND LOWER(COALESCE(o.status, '')) != 'declined'
        ORDER BY o.created_at DESC, o.order_id DESC
        LIMIT 50
        """,
        o_params_o,
    ).fetchall()

    u_ids = [u["order_id"] for u in unbilled]
    items_by_order: dict[int, list[dict]] = {}
    if u_ids:
        placeholders = ",".join("?" for _ in u_ids)
        for kr in conn.execute(
            f"""
            SELECT order_id, kot_number, status, items_json, created_at
            FROM kots
            WHERE order_id IN ({placeholders})
            ORDER BY id ASC
            """,
            u_ids,
        ).fetchall():
            kots_by_order.setdefault(kr["order_id"], []).append(
                {
                    "kot_number": kr["kot_number"] or f"KOT-{kr['order_id']}",
                    "status": kr["status"] or "pending",
                    "created_at": kr["created_at"] or now_str(),
                    "items": parse_kot_items(kr["items_json"]),
                }
            )
        for oi in conn.execute(
            f"""
            SELECT order_id, item_id, ItemName, quantity, Price,
                   modifications_json, special_instructions
            FROM order_items
            WHERE order_id IN ({placeholders}) AND is_deleted = 0 AND is_item_void = 0
            """,
            u_ids,
        ).fetchall():
            items_by_order.setdefault(oi["order_id"], []).append(
                {
                    "item_id": oi["item_id"],
                    "name": oi["ItemName"] or "Item",
                    "quantity": int(oi["quantity"] or 1),
                    "unit_price": float(oi["Price"] or 0.0),
                    "modifications": parse_mods(oi["modifications_json"]),
                    "special_instructions": oi["special_instructions"] or "",
                }
            )

    for u in unbilled:
        ostatus = (u["status"] or "open").lower()
        is_cancelled = ostatus in ("cancelled", "declined")
        otype_raw = (u["order_type"] or "dine-in").lower()
        otype = "pickup" if otype_raw in ("takeaway", "pickup") else ("delivery" if otype_raw == "delivery" else "dineIn")
        mapped_bucket = "settled" if ostatus == "settled" else "recent"
        status_label = ostatus.replace("_", " ").title()
        table_name = u["table_number"] or (
            "Pickup" if otype == "pickup" else ("Delivery" if otype == "delivery" else "Counter")
        )
        line_items = items_by_order.get(u["order_id"], [])
        u_kot_batches = _build_kot_batches(u["order_id"], line_items)
        u_latest_kot = u_kot_batches[-1]["items"] if u_kot_batches else parse_kot_items(u["kot_items_json"])
        items_count = sum(i["quantity"] for i in line_items) if line_items else int(u["total_items"] or 1)
        records.append(
            {
                "id": f"ORD-{u['order_id']}",
                "bill_id": None,
                "order_id": u["order_id"],
                "bill_number": u["order_number"] or f"ORD-{u['order_id']}",
                "kot_number": u["kot_number"] or f"KOT-{u['order_id']}",
                "kitchen_status": map_kitchen_status(ostatus, None),
                "table_name": table_name,
                "customer_name": u["customer_name"] or "Walk-in Guest",
                "customer_phone": u["customer_phone"],
                "order_type": otype,
                "bucket": mapped_bucket,
                "status_label": status_label,
                "payment_method": "due",
                "items_count": items_count,
                "subtotal": float(u["subtotal"] or 0.0),
                "discount": float(u["discount_amount"] or 0.0),
                "tax": float(u["tax_amount"] or 0.0),
                "total": float(u["total"] or 0.0),
                "created_at": u["created_at"] or now_str(),
                "items": line_items,
                "kot_items": u_latest_kot,
                "kots": u_kot_batches,
                "is_complimentary": False,
                "is_cancelled": is_cancelled,
                "is_loyalty": int(u["is_loyalty"] or 0) == 1,
                "kot_sent": int(u["kot_sent"] or 0) == 1 or bool(u["kot_number"]),
            }
        )

    held_rows = conn.execute(
        f"""
        SELECT h.id, h.table_id, h.items_json, h.notes, h.held_at, t.table_number
        FROM held_orders h
        LEFT JOIN admin_tables t ON t.id = h.table_id
        WHERE {o_sql_h} AND h.resumed_at IS NULL AND h.discarded_at IS NULL
        ORDER BY h.held_at DESC
        """,
        o_params_h,
    ).fetchall()

    for h in held_rows:
        try:
            raw_items = json.loads(h["items_json"] or "[]")
        except json.JSONDecodeError:
            raw_items = []
        line_items = [
            {
                "item_id": it.get("item_id"),
                "name": str(it.get("name", "Item")),
                "quantity": int(it.get("quantity", 1)),
                "unit_price": float(it.get("price", 0.0)),
                "modifications": it.get("modifications") or [],
                "special_instructions": str(it.get("special_instructions") or ""),
            }
            for it in raw_items
            if isinstance(it, dict)
        ]
        sub = sum(i["quantity"] * i["unit_price"] for i in line_items)
        tax = round(sub * 0.05, 2)
        records.append(
            {
                "id": f"HOLD-{h['id']}",
                "bill_id": None,
                "order_id": None,
                "bill_number": f"HOLD-{h['id']}",
                "kot_number": f"KOT-H{h['id']}",
                "kitchen_status": "newOrder",
                "table_name": h["table_number"] or f"Table {h['table_id']}",
                "customer_name": h["notes"] or "Held Order",
                "customer_phone": None,
                "order_type": "dineIn",
                "bucket": "hold",
                "status_label": "Hold",
                "payment_method": "due",
                "items_count": sum(i["quantity"] for i in line_items) or 1,
                "subtotal": round(sub, 2),
                "discount": 0.0,
                "tax": tax,
                "total": round(sub + tax, 2),
                "created_at": h["held_at"] or now_str(),
                "items": line_items,
                "is_complimentary": False,
                "is_cancelled": False,
                "is_loyalty": False,
            }
        )

    records.sort(key=lambda x: x["created_at"], reverse=True)
    filtered = []
    for rec in records:
        if bucket and rec["bucket"] != bucket:
            continue
        rec_date = (rec["created_at"] or "")[:10]
        if from_date and rec_date < from_date:
            continue
        if to_date and rec_date > to_date:
            continue
        if table_filter and table_filter != "All Tables" and rec["table_name"] != table_filter:
            continue
        if status_filter and status_filter != "All Status" and rec["status_label"] != status_filter:
            continue
        if search_q:
            q = search_q.lower()
            hay = f"{rec['bill_number']} {rec['table_name']} {rec['customer_name']}".lower()
            if q not in hay:
                continue
        filtered.append(rec)

    return filtered[:limit]
