"""Imports core restaurant POS tables from liverestro.sql into SQLite."""

from __future__ import annotations

import os
import re
import sqlite3
from pathlib import Path

DEFAULT_SQL_PATH = Path(r"C:\Users\meetm\Downloads\liverestro.sql")
DB_PATH = Path(__file__).resolve().parent / "liverestro.db"

TARGET_TABLES = {
    "restaurants",
    "admin_tables",
    "admin_menu_categories",
    "admin_menu_items",
    "orders",
    "order_items",
    "bills",
    "bill_items",
    "payments",
    "held_orders",
    "kots",
    "users",
}

SCHEMA_SQL = """
PRAGMA journal_mode = WAL;
PRAGMA synchronous = NORMAL;

DROP TABLE IF EXISTS store_state;
DROP TABLE IF EXISTS restaurants;
DROP TABLE IF EXISTS admin_tables;
DROP TABLE IF EXISTS admin_menu_categories;
DROP TABLE IF EXISTS admin_menu_items;
DROP TABLE IF EXISTS orders;
DROP TABLE IF EXISTS order_items;
DROP TABLE IF EXISTS bills;
DROP TABLE IF EXISTS bill_items;
DROP TABLE IF EXISTS payments;
DROP TABLE IF EXISTS held_orders;
DROP TABLE IF EXISTS kots;
DROP TABLE IF EXISTS users;

CREATE TABLE store_state (
  outlet_id INTEGER PRIMARY KEY,
  is_online INTEGER NOT NULL DEFAULT 1,
  updated_at TEXT NOT NULL
);

CREATE TABLE restaurants (
  RestroID INTEGER PRIMARY KEY,
  parent_outlet_id INTEGER,
  RestroName TEXT NOT NULL,
  RestroEmail TEXT,
  RestroPhone TEXT,
  RestroAddress TEXT,
  City TEXT,
  State TEXT,
  Status TEXT
);

CREATE TABLE admin_tables (
  id INTEGER PRIMARY KEY,
  RestroID INTEGER NOT NULL,
  tenant_id INTEGER DEFAULT 1,
  zone_id INTEGER,
  table_number TEXT NOT NULL,
  table_capacity INTEGER DEFAULT 4,
  table_status TEXT DEFAULT 'available',
  running_bill REAL DEFAULT 0.0,
  order_count INTEGER DEFAULT 0,
  guest_count INTEGER DEFAULT 0,
  created_at TEXT,
  updated_at TEXT
);

CREATE TABLE admin_menu_categories (
  id INTEGER PRIMARY KEY,
  RestroID INTEGER NOT NULL,
  category_name TEXT NOT NULL,
  display_order INTEGER DEFAULT 0,
  is_active INTEGER DEFAULT 1
);

CREATE TABLE admin_menu_items (
  id INTEGER PRIMARY KEY,
  RestroID INTEGER NOT NULL,
  category_id INTEGER NOT NULL,
  display_order INTEGER DEFAULT 0,
  item_name TEXT NOT NULL,
  item_code TEXT,
  item_description TEXT,
  item_cost REAL DEFAULT 0.0,
  item_price REAL DEFAULT 0.0,
  item_discount REAL DEFAULT 0.0,
  item_tax REAL DEFAULT 0.0,
  is_veg INTEGER DEFAULT 1,
  is_available INTEGER DEFAULT 1,
  preparation_time INTEGER DEFAULT 15
);

CREATE TABLE orders (
  order_id INTEGER PRIMARY KEY AUTOINCREMENT,
  outlet_id INTEGER NOT NULL,
  table_id INTEGER,
  order_number TEXT NOT NULL,
  guest_count INTEGER DEFAULT 1,
  status TEXT DEFAULT 'open',
  is_archived INTEGER DEFAULT 0,
  order_type TEXT DEFAULT 'dine-in',
  source TEXT,
  staff_id INTEGER,
  created_at TEXT NOT NULL,
  updated_at TEXT,
  total_items INTEGER DEFAULT 0,
  subtotal REAL DEFAULT 0.0,
  customer_name TEXT,
  customer_phone TEXT,
  discount_type TEXT,
  discount_amount REAL DEFAULT 0.0,
  discount_reason TEXT,
  total REAL DEFAULT 0.0,
  tax_amount REAL DEFAULT 0.0,
  service_charge REAL DEFAULT 0.0,
  settled_at TEXT,
  tenant_id INTEGER DEFAULT 1,
  qr_session_id INTEGER,
  qr_order INTEGER DEFAULT 0,
  is_duplicate INTEGER DEFAULT 0
);

CREATE TABLE order_items (
  order_item_id INTEGER PRIMARY KEY AUTOINCREMENT,
  order_id INTEGER NOT NULL,
  item_id INTEGER,
  ItemName TEXT,
  Price REAL DEFAULT 0.0,
  quantity INTEGER DEFAULT 1,
  status TEXT DEFAULT 'pending',
  created_at TEXT,
  is_deleted INTEGER DEFAULT 0,
  is_item_void INTEGER DEFAULT 0
);

CREATE TABLE bills (
  bill_id INTEGER PRIMARY KEY AUTOINCREMENT,
  outlet_id INTEGER NOT NULL,
  order_id INTEGER,
  bill_number TEXT NOT NULL,
  bill_date TEXT,
  subtotal REAL DEFAULT 0.0,
  cgst REAL DEFAULT 0.0,
  sgst REAL DEFAULT 0.0,
  service_charge REAL DEFAULT 0.0,
  discount_type TEXT,
  discount_amount REAL DEFAULT 0.0,
  total REAL DEFAULT 0.0,
  amount_paid REAL DEFAULT 0.0,
  amount_due REAL DEFAULT 0.0,
  bill_status TEXT DEFAULT 'open',
  settled_amount REAL,
  settlement_payment_method TEXT,
  created_at TEXT NOT NULL,
  settled_at TEXT,
  waived_off_amount REAL DEFAULT 0.0,
  customer_name TEXT,
  customer_mobile TEXT,
  is_complimentary INTEGER DEFAULT 0
);

CREATE TABLE bill_items (
  bill_item_id INTEGER PRIMARY KEY AUTOINCREMENT,
  bill_id INTEGER NOT NULL,
  order_item_id INTEGER,
  item_id INTEGER,
  ItemName TEXT,
  quantity INTEGER NOT NULL,
  price REAL NOT NULL,
  total REAL NOT NULL,
  is_deleted INTEGER DEFAULT 0
);

CREATE TABLE payments (
  payment_id INTEGER PRIMARY KEY AUTOINCREMENT,
  outlet_id INTEGER NOT NULL,
  bill_id INTEGER,
  amount REAL NOT NULL,
  payment_method TEXT DEFAULT 'cash',
  status TEXT DEFAULT 'completed',
  reference_id TEXT,
  created_at TEXT NOT NULL
);

CREATE TABLE held_orders (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  outlet_id INTEGER NOT NULL,
  table_id INTEGER NOT NULL,
  items_json TEXT NOT NULL,
  guest_count INTEGER DEFAULT 1,
  notes TEXT,
  held_at TEXT NOT NULL,
  resumed_at TEXT,
  discarded_at TEXT
);

CREATE TABLE kots (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  outlet_id INTEGER NOT NULL,
  order_id INTEGER,
  kot_number TEXT,
  status TEXT DEFAULT 'pending',
  created_at TEXT NOT NULL
);

CREATE TABLE users (
  UserID INTEGER PRIMARY KEY,
  role TEXT,
  RestroID INTEGER,
  UserName TEXT NOT NULL,
  Email TEXT NOT NULL,
  pin TEXT,
  FirstName TEXT,
  LastName TEXT,
  Status TEXT DEFAULT 'active',
  phone_number TEXT
);

CREATE INDEX idx_orders_outlet_created ON orders(outlet_id, created_at);
CREATE INDEX idx_bills_outlet_created ON bills(outlet_id, created_at);
CREATE INDEX idx_payments_bill ON payments(bill_id);
CREATE INDEX idx_order_items_order ON order_items(order_id);
CREATE INDEX idx_bill_items_bill ON bill_items(bill_id);
CREATE INDEX idx_tables_restro ON admin_tables(RestroID);
CREATE INDEX idx_menu_restro ON admin_menu_items(RestroID);
"""

# Column indices in original liverestro.sql INSERT statements
INSERT_PREFIX_RE = re.compile(
    r"^INSERT INTO `([a-zA-Z0-9_]+)`\s*\(([^)]+)\)\s*VALUES\s*(.*)$"
)


def parse_mysql_tuple(line: str) -> list[str | None] | None:
    """Parse a single MySQL VALUES tuple `(...)` into Python values."""
    s = line.strip()
    if not s.startswith("("):
        return None
    if s.endswith(";"):
        s = s[:-1].rstrip()
    if s.endswith(","):
        s = s[:-1].rstrip()
    if not (s.startswith("(") and s.endswith(")")):
        return None

    inner = s[1:-1]
    values: list[str | None] = []
    i = 0
    n = len(inner)

    while i < n:
        while i < n and inner[i] in " \t":
            i += 1
        if i >= n:
            break

        if inner[i] == "'":
            i += 1
            buf: list[str] = []
            while i < n:
                ch = inner[i]
                if ch == "\\" and i + 1 < n:
                    nxt = inner[i + 1]
                    if nxt == "n":
                        buf.append("\n")
                    elif nxt == "r":
                        buf.append("\r")
                    elif nxt == "t":
                        buf.append("\t")
                    else:
                        buf.append(nxt)
                    i += 2
                elif ch == "'":
                    if i + 1 < n and inner[i + 1] == "'":
                        buf.append("'")
                        i += 2
                    else:
                        i += 1
                        break
                else:
                    buf.append(ch)
                    i += 1
            values.append("".join(buf))
            while i < n and inner[i] in " \t":
                i += 1
            if i < n and inner[i] == ",":
                i += 1
        else:
            start = i
            while i < n and inner[i] != ",":
                i += 1
            token = inner[start:i].strip()
            if token.upper() == "NULL":
                values.append(None)
            else:
                values.append(token)
            if i < n and inner[i] == ",":
                i += 1

    return values


def _to_int(val: str | None, default: int = 0) -> int:
    if val is None or val == "":
        return default
    try:
        return int(float(val))
    except ValueError:
        return default


def _to_float(val: str | None, default: float = 0.0) -> float:
    if val is None or val == "":
        return default
    try:
        return float(val)
    except ValueError:
        return default


def import_sql(sql_path: Path = DEFAULT_SQL_PATH, db_path: Path = DB_PATH) -> dict[str, int]:
    if not sql_path.exists():
        raise FileNotFoundError(f"SQL file not found: {sql_path}")

    if db_path.exists():
        db_path.unlink()

    conn = sqlite3.connect(str(db_path))
    conn.executescript(SCHEMA_SQL)

    counts: dict[str, int] = {t: 0 for t in TARGET_TABLES}
    current_table: str | None = None
    col_map: dict[str, int] = {}
    batches: dict[str, list[tuple]] = {t: [] for t in TARGET_TABLES}

    def flush(table: str) -> None:
        rows = batches[table]
        if not rows:
            return
        placeholders = ",".join("?" for _ in rows[0])
        conn.executemany(f"INSERT OR IGNORE INTO {table} VALUES ({placeholders})", rows)
        counts[table] += len(rows)
        rows.clear()

    def pick(row: list[str | None], col: str, default=None):
        idx = col_map.get(col)
        if idx is None or idx >= len(row):
            return default
        return row[idx] if row[idx] is not None else default

    with sql_path.open("r", encoding="utf-8", errors="replace") as f:
        for raw_line in f:
            line = raw_line.strip()
            if not line:
                continue

            if current_table is None:
                if line.startswith("INSERT INTO `"):
                    m = INSERT_PREFIX_RE.match(line)
                    if m:
                        tbl = m.group(1)
                        if tbl in TARGET_TABLES:
                            cols = [c.strip().strip("`") for c in m.group(2).split(",")]
                            col_map = {c: idx for idx, c in enumerate(cols)}
                            current_table = tbl
                            rest = m.group(3).strip()
                            if rest:
                                line = rest
                            else:
                                continue
                        else:
                            continue
                    else:
                        continue
                else:
                    continue

            # Parse tuple lines inside active INSERT block
            if line.startswith("("):
                parsed = parse_mysql_tuple(line)
                if parsed is not None:
                    t = current_table
                    if t == "restaurants":
                        batches[t].append((
                            _to_int(pick(parsed, "RestroID")),
                            _to_int(pick(parsed, "parent_outlet_id")) if pick(parsed, "parent_outlet_id") is not None else None,
                            pick(parsed, "RestroName", "LiveRestro"),
                            pick(parsed, "RestroEmail"),
                            pick(parsed, "RestroPhone"),
                            pick(parsed, "RestroAddress"),
                            pick(parsed, "City"),
                            pick(parsed, "State"),
                            pick(parsed, "Status", "Active"),
                        ))
                    elif t == "admin_tables":
                        batches[t].append((
                            _to_int(pick(parsed, "id")),
                            _to_int(pick(parsed, "RestroID")),
                            _to_int(pick(parsed, "tenant_id"), 1),
                            _to_int(pick(parsed, "zone_id")),
                            pick(parsed, "table_number", "Table"),
                            _to_int(pick(parsed, "table_capacity"), 4),
                            pick(parsed, "table_status", "available"),
                            _to_float(pick(parsed, "running_bill")),
                            _to_int(pick(parsed, "order_count")),
                            _to_int(pick(parsed, "guest_count")),
                            pick(parsed, "created_at"),
                            pick(parsed, "updated_at"),
                        ))
                    elif t == "admin_menu_categories":
                        batches[t].append((
                            _to_int(pick(parsed, "id")),
                            _to_int(pick(parsed, "RestroID")),
                            pick(parsed, "category_name", "General"),
                            _to_int(pick(parsed, "display_order")),
                            _to_int(pick(parsed, "is_active"), 1),
                        ))
                    elif t == "admin_menu_items":
                        price = _to_float(pick(parsed, "item_price"))
                        if price <= 0:
                            price = _to_float(pick(parsed, "base_price_per_unit"))
                        batches[t].append((
                            _to_int(pick(parsed, "id")),
                            _to_int(pick(parsed, "RestroID")),
                            _to_int(pick(parsed, "category_id")),
                            _to_int(pick(parsed, "display_order")),
                            pick(parsed, "item_name", "Item"),
                            pick(parsed, "item_code"),
                            pick(parsed, "item_description"),
                            _to_float(pick(parsed, "item_cost")),
                            price,
                            _to_float(pick(parsed, "item_discount")),
                            _to_float(pick(parsed, "item_tax")),
                            _to_int(pick(parsed, "is_veg"), 1),
                            _to_int(pick(parsed, "is_available"), 1),
                            _to_int(pick(parsed, "preparation_time"), 15),
                        ))
                    elif t == "orders":
                        batches[t].append((
                            _to_int(pick(parsed, "order_id")),
                            _to_int(pick(parsed, "outlet_id")),
                            _to_int(pick(parsed, "table_id")) if pick(parsed, "table_id") is not None else None,
                            pick(parsed, "order_number", ""),
                            _to_int(pick(parsed, "guest_count"), 1),
                            pick(parsed, "status", "open"),
                            _to_int(pick(parsed, "is_archived")),
                            pick(parsed, "order_type", "dine-in"),
                            pick(parsed, "source"),
                            _to_int(pick(parsed, "staff_id")) if pick(parsed, "staff_id") is not None else None,
                            pick(parsed, "created_at", ""),
                            pick(parsed, "updated_at"),
                            _to_int(pick(parsed, "total_items")),
                            _to_float(pick(parsed, "subtotal")),
                            pick(parsed, "customer_name"),
                            pick(parsed, "customer_phone"),
                            pick(parsed, "discount_type"),
                            _to_float(pick(parsed, "discount_amount")),
                            pick(parsed, "discount_reason"),
                            _to_float(pick(parsed, "total")),
                            _to_float(pick(parsed, "tax_amount")),
                            _to_float(pick(parsed, "service_charge")),
                            pick(parsed, "settled_at"),
                            _to_int(pick(parsed, "tenant_id"), 1),
                            _to_int(pick(parsed, "qr_session_id")) if pick(parsed, "qr_session_id") is not None else None,
                            _to_int(pick(parsed, "qr_order")),
                            _to_int(pick(parsed, "is_duplicate")),
                        ))
                    elif t == "order_items":
                        batches[t].append((
                            _to_int(pick(parsed, "order_item_id")),
                            _to_int(pick(parsed, "order_id")),
                            _to_int(pick(parsed, "item_id")) if pick(parsed, "item_id") is not None else None,
                            pick(parsed, "ItemName", "Item"),
                            _to_float(pick(parsed, "Price")),
                            _to_int(pick(parsed, "quantity"), 1),
                            pick(parsed, "status", "pending"),
                            pick(parsed, "created_at"),
                            _to_int(pick(parsed, "is_deleted")),
                            _to_int(pick(parsed, "is_item_void")),
                        ))
                    elif t == "bills":
                        batches[t].append((
                            _to_int(pick(parsed, "bill_id")),
                            _to_int(pick(parsed, "outlet_id")),
                            _to_int(pick(parsed, "order_id")) if pick(parsed, "order_id") is not None else None,
                            pick(parsed, "bill_number", ""),
                            pick(parsed, "bill_date"),
                            _to_float(pick(parsed, "subtotal")),
                            _to_float(pick(parsed, "cgst")),
                            _to_float(pick(parsed, "sgst")),
                            _to_float(pick(parsed, "service_charge")),
                            pick(parsed, "discount_type"),
                            _to_float(pick(parsed, "discount_amount")),
                            _to_float(pick(parsed, "total")),
                            _to_float(pick(parsed, "amount_paid")),
                            _to_float(pick(parsed, "amount_due")),
                            pick(parsed, "bill_status", "open"),
                            _to_float(pick(parsed, "settled_amount")) if pick(parsed, "settled_amount") is not None else None,
                            pick(parsed, "settlement_payment_method"),
                            pick(parsed, "created_at", ""),
                            pick(parsed, "settled_at"),
                            _to_float(pick(parsed, "waived_off_amount")),
                            pick(parsed, "customer_name"),
                            pick(parsed, "customer_mobile"),
                            _to_int(pick(parsed, "is_complimentary")),
                        ))
                    elif t == "bill_items":
                        batches[t].append((
                            _to_int(pick(parsed, "bill_item_id")),
                            _to_int(pick(parsed, "bill_id")),
                            _to_int(pick(parsed, "order_item_id")) if pick(parsed, "order_item_id") is not None else None,
                            _to_int(pick(parsed, "item_id")) if pick(parsed, "item_id") is not None else None,
                            pick(parsed, "ItemName", "Item"),
                            _to_int(pick(parsed, "quantity"), 1),
                            _to_float(pick(parsed, "price")),
                            _to_float(pick(parsed, "total")),
                            _to_int(pick(parsed, "is_deleted")),
                        ))
                    elif t == "payments":
                        batches[t].append((
                            _to_int(pick(parsed, "payment_id")),
                            _to_int(pick(parsed, "outlet_id")),
                            _to_int(pick(parsed, "bill_id")) if pick(parsed, "bill_id") is not None else None,
                            _to_float(pick(parsed, "amount")),
                            pick(parsed, "payment_method", "cash"),
                            pick(parsed, "status", "completed"),
                            pick(parsed, "reference_id"),
                            pick(parsed, "created_at", ""),
                        ))
                    elif t == "held_orders":
                        batches[t].append((
                            _to_int(pick(parsed, "id")),
                            _to_int(pick(parsed, "outlet_id")),
                            _to_int(pick(parsed, "table_id")),
                            pick(parsed, "items_json", "[]"),
                            _to_int(pick(parsed, "guest_count"), 1),
                            pick(parsed, "notes"),
                            pick(parsed, "held_at", ""),
                            pick(parsed, "resumed_at"),
                            pick(parsed, "discarded_at"),
                        ))
                    elif t == "kots":
                        batches[t].append((
                            _to_int(pick(parsed, "id")),
                            _to_int(pick(parsed, "outlet_id")),
                            _to_int(pick(parsed, "order_id")) if pick(parsed, "order_id") is not None else None,
                            pick(parsed, "kot_number"),
                            pick(parsed, "status", "pending"),
                            pick(parsed, "created_at", ""),
                        ))
                    elif t == "users":
                        batches[t].append((
                            _to_int(pick(parsed, "UserID")),
                            pick(parsed, "role", "staff"),
                            _to_int(pick(parsed, "RestroID")) if pick(parsed, "RestroID") is not None else None,
                            pick(parsed, "UserName", ""),
                            pick(parsed, "Email", ""),
                            pick(parsed, "pin"),
                            pick(parsed, "FirstName", ""),
                            pick(parsed, "LastName", ""),
                            pick(parsed, "Status", "active"),
                            pick(parsed, "phone_number"),
                        ))

                    if len(batches[t]) >= 500:
                        flush(t)

            if line.endswith(";"):
                flush(current_table)
                current_table = None
                col_map = {}

    # Seed store_state for each restaurant
    conn.execute(
        """
        INSERT OR IGNORE INTO store_state (outlet_id, is_online, updated_at)
        SELECT RestroID, 1, datetime('now', 'localtime') FROM restaurants
        """
    )
    conn.execute(
        "INSERT OR IGNORE INTO store_state (outlet_id, is_online, updated_at) VALUES (0, 1, datetime('now', 'localtime'))"
    )

    conn.commit()
    conn.close()
    return counts


if __name__ == "__main__":
    sql_env = os.environ.get("LIVERESTRO_SQL")
    sql_file = Path(sql_env) if sql_env else DEFAULT_SQL_PATH
    summary = import_sql(sql_file, DB_PATH)
    print(f"Imported into {DB_PATH}:")
    for k, v in sorted(summary.items()):
        print(f"  {k}: {v} rows")
