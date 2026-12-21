import importlib.util
import re
from typing import Any, Optional

from .schemas import ItemBarang

_ocr_engine: Any = None


def is_ocr_available() -> bool:
    """Return True if rapidocr_onnxruntime, cv2, and numpy are installed."""
    return (
        importlib.util.find_spec("rapidocr_onnxruntime") is not None
        and importlib.util.find_spec("cv2") is not None
        and importlib.util.find_spec("numpy") is not None
    )


def get_ocr_engine() -> Any:
    """Lazily initialize and cache the RapidOCR engine singleton."""
    global _ocr_engine
    if _ocr_engine is None:
        from rapidocr_onnxruntime import RapidOCR

        _ocr_engine = RapidOCR()
    return _ocr_engine


def detect_image_mime_type(image_bytes: bytes) -> str:
    """Detect image MIME type from magic bytes."""
    if image_bytes.startswith(b"\xff\xd8\xff"):
        return "image/jpeg"
    if image_bytes.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png"
    if len(image_bytes) >= 12 and image_bytes[:4] == b"RIFF" and image_bytes[8:12] == b"WEBP":
        return "image/webp"
    return "image/jpeg"


def decode_and_enhance(image_bytes: bytes) -> Any:
    """Decode image bytes and lightly upscale low-resolution receipts."""
    import cv2
    import numpy as np

    np_arr = np.frombuffer(image_bytes, np.uint8)
    img = cv2.imdecode(np_arr, cv2.IMREAD_COLOR)
    if img is None:
        raise ValueError("File gambar tidak valid atau rusak.")

    _, w = img.shape[:2]
    if w < 1000:
        scale = 1000 / w
        img = cv2.resize(img, None, fx=scale, fy=scale, interpolation=cv2.INTER_CUBIC)

    return img


def group_boxes_into_lines(ocr_result: list) -> list[str]:
    """Group OCR text boxes by vertical alignment (Y) and sort left-to-right (X)."""
    if not ocr_result:
        return []

    boxes_info = []
    for item in ocr_result:
        coords, text, conf = item
        if conf < 0.45 or not text.strip():
            continue
        xs = [pt[0] for pt in coords]
        ys = [pt[1] for pt in coords]
        x_min, x_max = min(xs), max(xs)
        y_center = sum(ys) / 4.0
        height = max(ys) - min(ys)
        boxes_info.append(
            {
                "x_min": x_min,
                "x_max": x_max,
                "y_center": y_center,
                "height": height,
                "text": text.strip(),
            }
        )

    if not boxes_info:
        return []

    boxes_info.sort(key=lambda b: b["y_center"])

    rows: list[list[dict]] = []
    for box in boxes_info:
        placed = False
        for row in rows:
            avg_y = sum(b["y_center"] for b in row) / len(row)
            avg_h = sum(b["height"] for b in row) / len(row)
            if abs(box["y_center"] - avg_y) <= max(avg_h * 0.55, 8.0):
                row.append(box)
                placed = True
                break
        if not placed:
            rows.append([box])

    rows.sort(key=lambda r: sum(b["y_center"] for b in r) / len(r))
    lines: list[str] = []
    for row in rows:
        row.sort(key=lambda b: b["x_min"])
        lines.append(" ".join(b["text"] for b in row))

    return lines


def clean_price(price_str: str) -> int:
    """Convert price string into clean integer."""
    cleaned = re.sub(r"(?i)rp|\s", "", price_str)
    cleaned = re.sub(r"[.,]00$", "", cleaned)
    digits = re.sub(r"[^\d]", "", cleaned)
    return int(digits) if digits else 0


def normalize_ocr_line(line: str) -> str:
    """Normalize thousand separators and numeric OCR artifacts."""
    line = re.sub(r"(?i)\bRp\.?\s*", "", line)
    line = re.sub(r"(\d)[.,]00(?=\s|$)", r"\1", line)
    line = re.sub(r"(?<=\d)[.,](?=\d{3}(?:\s|$))", "", line)
    line = re.sub(r"(\b\d{3,6})\s+(\d{1,2})\s+(\d{3})$", r"\1 \2\3", line)
    line = re.sub(
        r"(\b(?:\d{1,2}|[Il|i\]\[])\s+)(\d{1,2})\s+(\d{3})\s+(\d{4,6})$",
        r"\1\2\3 \4",
        line,
    )
    line = re.sub(
        r"^(.+?)\s+[Il|i\]\[]\s+(\d{3,7})\s+(\d{3,7})$",
        r"\g<1> 1 \2 \3",
        line,
    )
    return line.strip()


def split_merged_price_token(digits_str: str) -> Optional[tuple[int, int]]:
    """Split two adjacent merged price columns."""
    if len(digits_str) < 8 or not digits_str.isdigit():
        return None
    for i in range(3, len(digits_str) - 2):
        left_val = int(digits_str[:i])
        right_val = int(digits_str[i:])
        if left_val >= 500 and right_val >= 500:
            if left_val == right_val or right_val % left_val == 0:
                return left_val, right_val
    return None


def reconcile_price(qty: int, unit_price: int, total_price: int) -> int:
    """Recover clipped leading digits via qty * unit_price cross-check."""
    if unit_price <= 0:
        return total_price
    if total_price <= 0:
        return qty * unit_price

    expected_total = qty * unit_price
    if expected_total == total_price:
        return total_price

    if qty == 1:
        u_str, t_str = str(unit_price), str(total_price)
        if u_str.endswith(t_str) and len(u_str) > len(t_str):
            return unit_price
        if t_str.endswith(u_str) and len(t_str) > len(u_str):
            return total_price
        return total_price

    exp_str, tot_str = str(expected_total), str(total_price)
    if exp_str.endswith(tot_str) or total_price < unit_price:
        return expected_total

    if total_price % qty == 0:
        implied_unit = total_price // qty
        if str(implied_unit).endswith(str(unit_price)):
            return total_price

    return total_price


def resolve_two_prices(unit_price: int, total_price: int) -> tuple[int, int]:
    """Infer (qty, total_price) when QTY column is missing and two prices remain."""
    if unit_price == total_price:
        return 1, total_price

    if total_price > unit_price and total_price % unit_price == 0:
        inferred_qty = total_price // unit_price
        if 2 <= inferred_qty <= 50:
            return inferred_qty, total_price

    if str(unit_price).endswith(str(total_price)) and len(str(unit_price)) > len(str(total_price)):
        return 1, unit_price
    if str(total_price).endswith(str(unit_price)) and len(str(total_price)) > len(str(unit_price)):
        return 1, total_price

    if unit_price >= 1000 and total_price < unit_price:
        for k in range(2, 10):
            candidate_total = k * unit_price
            if str(candidate_total).endswith(str(total_price)) and len(str(candidate_total)) > len(str(total_price)):
                return k, candidate_total

    return 1, reconcile_price(1, unit_price, total_price)


def parse_single_line_item(line: str) -> Optional[ItemBarang]:
    """Separate item name from trailing numeric columns."""
    tokens = line.split()
    if len(tokens) < 2:
        return None

    trailing: list[tuple[int, bool]] = []
    idx = len(tokens) - 1
    while idx >= 0:
        tok = tokens[idx]
        if tok.isdigit():
            trailing.append((int(tok), False))
            idx -= 1
        elif re.fullmatch(r"(\d{1,2})[xX*]", tok):
            trailing.append((int(tok[:-1]), True))
            idx -= 1
        elif re.fullmatch(r"[xX*](\d{1,2})", tok):
            trailing.append((int(tok[1:]), True))
            idx -= 1
        else:
            break

    if not trailing:
        return None

    trailing.reverse()
    name_tokens = tokens[: idx + 1]

    if len(str(trailing[-1][0])) >= 8:
        split_res = split_merged_price_token(str(trailing[-1][0]))
        if split_res:
            u_val, t_val = split_res
            trailing = trailing[:-1] + [(u_val, False), (t_val, False)]

    if len(trailing) >= 4:
        extra = [str(v) for v, _ in trailing[:-3]]
        name_tokens.extend(extra)
        trailing = trailing[-3:]

    if len(trailing) == 3:
        (v1, m1), (v2, _), (v3, _) = trailing
        is_v1_product_size = (
            v1 > 99
            or (
                v1 > 1
                and not m1
                and v2 >= 500
                and v3 >= 500
                and (v2 == v3 or str(v2).endswith(str(v3)) or str(v3).endswith(str(v2)))
            )
        )
        if is_v1_product_size and v2 >= 500 and v3 >= 500:
            name_tokens.append(str(v1))
            qty, final_price = resolve_two_prices(v2, v3)
        elif 1 <= v1 <= 99 and (v2 >= 500 or v3 >= 500):
            qty = v1
            final_price = reconcile_price(qty, v2, v3)
        else:
            return None

    elif len(trailing) == 2:
        (v1, m1), (v2, m2) = trailing
        if not m1 and not m2 and v1 >= 500 and v2 >= 500:
            qty, final_price = resolve_two_prices(v1, v2)
        elif 1 <= v1 <= 99 and v2 >= 500:
            qty = v1
            final_price = v1 * v2
        elif v1 >= 500 and 1 <= v2 <= 99:
            qty = v2
            final_price = v1 * v2
        else:
            return None

    else:
        v1, m1 = trailing[0]
        if m1 or v1 < 500:
            return None
        qty = 1
        final_price = v1

    nama_barang = " ".join(name_tokens).strip()
    if not nama_barang or not re.search(r"[A-Za-z]{2,}", nama_barang):
        return None
    if final_price < 500:
        return None

    return ItemBarang(
        nama_barang=nama_barang,
        jumlah_barang=qty,
        harga_terdeteksi=final_price,
    )


def extract_date(text: str) -> Optional[str]:
    """Detect receipt purchase date from common receipt formats."""
    date_patterns = [
        r"\b(\d{1,2}\.\d{1,2}\.\d{2,4})(?:-\d{1,2}:\d{2})?\b",
        r"\b(\d{1,2}[/-]\d{1,2}[/-]\d{2,4})\b",
        r"\b(\d{4}[/-]\d{1,2}[/-]\d{1,2})\b",
        r"\b(\d{1,2}\s+(?:Jan|Feb|Mar|Apr|Mei|May|Jun|Jul|Agu|Aug|Sep|Okt|Oct|Nov|Des|Dec)[a-z]*\s+\d{2,4})\b",
    ]
    for pattern in date_patterns:
        match = re.search(pattern, text, re.IGNORECASE)
        if match:
            return match.group(1)
    return None


def apply_cancellation(items: list[ItemBarang], cancel_qty: int, cancel_price: int) -> None:
    """Decrement or remove item if a 'CANCEL : (qty)(price)' line is present."""
    for idx in range(len(items) - 1, -1, -1):
        item = items[idx]
        if item.harga_terdeteksi == cancel_price and item.jumlah_barang >= cancel_qty:
            if item.jumlah_barang == cancel_qty:
                items.pop(idx)
            else:
                unit_p = item.harga_terdeteksi // item.jumlah_barang
                item.jumlah_barang -= cancel_qty
                item.harga_terdeteksi = unit_p * item.jumlah_barang
            return


def parse_items(raw_lines: list[str]) -> list[ItemBarang]:
    """Extract items, quantities, and prices from spatially grouped lines."""
    items: list[ItemBarang] = []

    ignore_keywords = re.compile(
        r"\b(total|subtotal|sub\s*total|harga\s*jual|tunai|cash|kembali|kembalian|change|"
        r"ppn|tax|pajak|diskon|discount|hemat|voucher|debit|kredit|qris|"
        r"ovo|gopay|dana|telp|npwp|kasir|struk|tgl|tanggal|terima\s*kasih|anda\s*hemat)\b",
        re.IGNORECASE,
    )

    address_keywords = re.compile(
        r"\b(RT|RW|KM|JL|KEC|KAB|DESA|KEL)\b",
        re.IGNORECASE,
    )

    cancel_pattern = re.compile(
        r"CANCEL\s*:?\s*\(?(\d{1,3})\)?\s*\(?([\d.,]+)\)?",
        re.IGNORECASE,
    )

    second_line_pattern = re.compile(
        r"^(?P<qty>\d{1,2})\s*(?:x|X|\*|pcs|PCS)?\s*"
        r"(?P<unit_price>\d{3,7})"
        r"(?:\s*=?\s*(?P<total_price>\d{3,7}))?$"
    )

    i = 0
    while i < len(raw_lines):
        line = normalize_ocr_line(raw_lines[i])

        m_cancel = cancel_pattern.search(line)
        if m_cancel:
            c_qty = int(m_cancel.group(1))
            c_price = clean_price(m_cancel.group(2))
            if c_price > 0:
                apply_cancellation(items, c_qty, c_price)
            i += 1
            continue

        if ignore_keywords.search(line) or address_keywords.search(line):
            i += 1
            continue

        if i + 1 < len(raw_lines):
            next_line = normalize_ocr_line(raw_lines[i + 1])
            m_next = second_line_pattern.match(next_line)
            if m_next and not re.search(r"\d{3,}", line) and re.search(r"[A-Za-z]{2,}", line):
                qty = int(m_next.group("qty"))
                u_price = int(m_next.group("unit_price"))
                t_price = (
                    int(m_next.group("total_price"))
                    if m_next.group("total_price")
                    else qty * u_price
                )
                final_price = reconcile_price(qty, u_price, t_price)
                if final_price >= 500:
                    items.append(
                        ItemBarang(
                            nama_barang=line,
                            jumlah_barang=qty,
                            harga_terdeteksi=final_price,
                        )
                    )
                    i += 2
                    continue

        parsed = parse_single_line_item(line)
        if parsed and not ignore_keywords.search(parsed.nama_barang):
            items.append(parsed)

        i += 1

    return items


def run_receipt_ocr(image_bytes: bytes) -> tuple[Optional[str], list[ItemBarang], str]:
    """Run RapidOCR + spatial line grouping + receipt item parsing."""
    img = decode_and_enhance(image_bytes)
    engine = get_ocr_engine()
    ocr_result, _ = engine(img)
    lines = group_boxes_into_lines(ocr_result or [])
    raw_text = "\n".join(lines)
    tanggal = extract_date(raw_text)
    items = parse_items(lines)
    return tanggal, items, raw_text
