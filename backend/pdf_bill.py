"""Zero-dependency pure-Python PDF 1.4 GST Tax Invoice generator for LiveRestro E-Bills."""

from __future__ import annotations


def _pdf_escape(text: str) -> str:
    safe = (
        str(text or "")
        .replace("₹", "Rs.")
        .replace("•", "-")
        .replace("—", "-")
        .replace("–", "-")
        .replace("→", "->")
    )
    safe = "".join(ch if 32 <= ord(ch) <= 126 else "?" for ch in safe)
    return safe.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")


def generate_bill_pdf_bytes(
    order: dict,
    *,
    restaurant_name: str = "LiveRestro",
    google_review_url: str = "",
) -> bytes:
    """Renders a clean A5-sized restaurant GST Tax Invoice PDF as raw bytes."""
    page_w = 420  # points (~148mm)
    page_h = 595  # points (~210mm)
    margin = 28

    lines_cmds: list[str] = []
    y = page_h - 36

    def draw_text(x: float, y_pos: float, text: str, font: str = "F1", size: int = 10) -> None:
        lines_cmds.append(f"BT /{font} {size} Tf 1 0 0 1 {x:.1f} {y_pos:.1f} Tm ({_pdf_escape(text)}) Tj ET")

    def draw_center(y_pos: float, text: str, font: str = "F2", size: int = 14) -> None:
        est_w = len(str(text)) * size * 0.52
        x = max(margin, (page_w - est_w) / 2)
        draw_text(x, y_pos, text, font=font, size=size)

    def draw_rule(y_pos: float) -> None:
        lines_cmds.append(f"0.6 w {margin} {y_pos:.1f} m {page_w - margin} {y_pos:.1f} l S")

    # Header
    draw_center(y, restaurant_name.upper(), font="F2", size=16)
    y -= 16
    draw_center(y, "TAX INVOICE / E-BILL", font="F1", size=10)
    y -= 12
    draw_rule(y)
    y -= 16

    bill_no = str(order.get("bill_number") or order.get("id") or "BILL")
    table_name = str(order.get("table_name") or order.get("order_type") or "-")
    cust_name = str(order.get("customer_name") or "Walk-in Guest")
    cust_phone = str(order.get("customer_phone") or order.get("customer_mobile") or "")
    created_at = str(order.get("created_at") or "")[:19]
    payment = str(order.get("payment_method") or "due").upper()
    status = str(order.get("status_label") or order.get("bill_status") or "Open")

    draw_text(margin, y, f"Bill No: {bill_no}", font="F2", size=10)
    draw_text(220, y, f"Date: {created_at}", font="F1", size=9)
    y -= 14
    draw_text(margin, y, f"Table / Type: {table_name}", font="F1", size=9)
    draw_text(220, y, f"Payment: {payment} ({status})", font="F1", size=9)
    y -= 14
    cust_line = f"Customer: {cust_name}" + (f" ({cust_phone})" if cust_phone else "")
    draw_text(margin, y, cust_line[:68], font="F1", size=9)
    y -= 10
    draw_rule(y)
    y -= 15

    # Table header
    draw_text(margin, y, "ITEM", font="F2", size=9)
    draw_text(245, y, "QTY", font="F2", size=9)
    draw_text(290, y, "RATE", font="F2", size=9)
    draw_text(342, y, "AMOUNT", font="F2", size=9)
    y -= 6
    draw_rule(y)
    y -= 14

    items = order.get("items") or []
    for it in items[:20]:
        if y < 120:
            break
        name = str(it.get("name") or it.get("ItemName") or "Item")[:30]
        qty = int(it.get("quantity") or 1)
        rate = float(it.get("unit_price") if it.get("unit_price") is not None else it.get("price", 0.0))
        amt = round(qty * rate, 2)
        draw_text(margin, y, name, font="F1", size=9)
        draw_text(248, y, str(qty), font="F1", size=9)
        draw_text(286, y, f"{rate:.2f}", font="F1", size=9)
        draw_text(342, y, f"{amt:.2f}", font="F1", size=9)
        y -= 14

    y -= 4
    draw_rule(y)
    y -= 16

    subtotal = float(order.get("subtotal") or 0.0)
    discount = float(order.get("discount") or order.get("discount_amount") or 0.0)
    tax = float(order.get("tax") or order.get("tax_amount") or 0.0)
    cgst = round(tax / 2, 2)
    sgst = round(tax - cgst, 2)
    total = float(order.get("total") or max(0.0, subtotal - discount + tax))
    rounded_total = float(round(total))
    round_off = round(rounded_total - total, 2)
    ro_sign = "+" if round_off >= 0 else "-"

    draw_text(230, y, "Subtotal:", font="F1", size=9)
    draw_text(336, y, f"Rs.{subtotal:.2f}", font="F1", size=9)
    y -= 14
    if discount > 0:
        draw_text(230, y, "Discount:", font="F1", size=9)
        draw_text(332, y, f"-Rs.{discount:.2f}", font="F1", size=9)
        y -= 14
    draw_text(230, y, "CGST:", font="F1", size=9)
    draw_text(336, y, f"Rs.{cgst:.2f}", font="F1", size=9)
    y -= 14
    draw_text(230, y, "SGST:", font="F1", size=9)
    draw_text(336, y, f"Rs.{sgst:.2f}", font="F1", size=9)
    y -= 14
    draw_text(230, y, "Round Off:", font="F1", size=9)
    draw_text(336, y, f"{ro_sign}Rs.{abs(round_off):.2f}", font="F1", size=9)
    y -= 8
    draw_rule(y)
    y -= 16
    draw_text(220, y, "GRAND TOTAL:", font="F2", size=11)
    draw_text(328, y, f"Rs.{rounded_total:.2f}", font="F2", size=11)
    y -= 26

    draw_center(y, f"Thank you for dining with {restaurant_name}!", font="F2", size=10)
    if google_review_url.strip():
        y -= 14
        draw_center(y, "Please leave us a Google Review:", font="F1", size=8)
        y -= 12
        draw_center(y, google_review_url.strip()[:62], font="F1", size=8)

    stream_bytes = "\n".join(lines_cmds).encode("latin-1", "replace")

    objs: list[bytes] = []
    objs.append(b"1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n")
    objs.append(b"2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj\n")
    objs.append(
        f"3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 {page_w} {page_h}] "
        f"/Resources << /Font << /F1 4 0 R /F2 5 0 R >> >> /Contents 6 0 R >> endobj\n".encode("ascii")
    )
    objs.append(b"4 0 obj << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> endobj\n")
    objs.append(b"5 0 obj << /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >> endobj\n")
    objs.append(
        f"6 0 obj << /Length {len(stream_bytes)} >> stream\n".encode("ascii")
        + stream_bytes
        + b"\nendstream endobj\n"
    )

    out = bytearray(b"%PDF-1.4\n")
    offsets: list[int] = [0]
    for obj in objs:
        offsets.append(len(out))
        out.extend(obj)
    xref_pos = len(out)
    out.extend(f"xref\n0 {len(objs) + 1}\n".encode("ascii"))
    out.extend(b"0000000000 65535 f \n")
    for off in offsets[1:]:
        out.extend(f"{off:010d} 00000 n \n".encode("ascii"))
    out.extend(
        f"trailer << /Size {len(objs) + 1} /Root 1 0 R >>\nstartxref\n{xref_pos}\n%%EOF\n".encode("ascii")
    )
    return bytes(out)
