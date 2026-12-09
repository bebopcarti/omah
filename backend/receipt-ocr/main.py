import re
from typing import Optional
import cv2
import numpy as np
import pytesseract
from fastapi import FastAPI, File, HTTPException, UploadFile
from pydantic import BaseModel

app = FastAPI(
    title="Receipt OCR Extraction API",
    description="Ekstraksi data struk pembelanjaan menggunakan Tesseract OCR",
    version="1.2.0",
)


class ItemBarang(BaseModel):
    nama_barang: str
    jumlah_barang: int
    harga_terdeteksi: int


class ReceiptResponse(BaseModel):
    tanggal_pembelian: Optional[str]
    items: list[ItemBarang]
    raw_text: str


def deskew_image(gray: np.ndarray) -> np.ndarray:
    """Meluruskan kemiringan struk agar kolom kiri dan kanan sejajar secara horizontal."""
    inverted = cv2.bitwise_not(gray)
    _, thresh = cv2.threshold(inverted, 0, 255, cv2.THRESH_BINARY + cv2.THRESH_OTSU)
    coords = np.column_stack(np.where(thresh > 0))
    if len(coords) < 50:
        return gray

    angle = cv2.minAreaRect(coords)[-1]
    if angle < -45:
        angle = -(90 + angle)
    else:
        angle = -angle

    # Hanya koreksi kemiringan ringan (0.5 - 15 derajat) agar tidak memutar gambar ekstrem
    if 0.5 < abs(angle) < 15.0:
        h, w = gray.shape
        center = (w // 2, h // 2)
        matrix = cv2.getRotationMatrix2D(center, angle, 1.0)
        return cv2.warpAffine(
            gray,
            matrix,
            (w, h),
            flags=cv2.INTER_CUBIC,
            borderMode=cv2.BORDER_REPLICATE,
        )
    return gray


def preprocess_image(image_bytes: bytes) -> np.ndarray:
    """Preprocessing khusus foto struk thermal resolusi rendah dan pencahayaan tidak merata."""
    np_arr = np.frombuffer(image_bytes, np.uint8)
    img = cv2.imdecode(np_arr, cv2.IMREAD_COLOR)
    if img is None:
        raise ValueError("File gambar tidak valid atau rusak.")

    gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
    gray = deskew_image(gray)

    # Upscale minimal 1800px (atau minimal 2.5x) sebelum thresholding agar stroke angka '1' tebal
    height, width = gray.shape
    scale = max(2.5, 1800 / width) if width < 1800 else 1.0
    if scale > 1.0:
        gray = cv2.resize(
            gray, None, fx=scale, fy=scale, interpolation=cv2.INTER_LANCZOS4
        )

    # CLAHE menormalkan kontras lokal tanpa terpengaruh tepi gelap di luar kertas struk
    clahe = cv2.createCLAHE(clipLimit=2.0, tileGridSize=(8, 8))
    contrast = clahe.apply(gray)

    # Unsharp mask mempertegas garis vertikal tipis (angka '1') dan tanda koma ribuan
    blurred = cv2.GaussianBlur(contrast, (0, 0), sigmaX=2.0)
    sharpened = cv2.addWeighted(contrast, 1.5, blurred, -0.5, 0)

    # Adaptive Gaussian dengan blockSize besar (61) menjaga keutuhan karakter hasil upscale
    thresh = cv2.adaptiveThreshold(
        sharpened,
        255,
        cv2.ADAPTIVE_THRESH_GAUSSIAN_C,
        cv2.THRESH_BINARY,
        61,
        15,
    )
    return thresh


def clean_price(price_str: str) -> int:
    """Mengubah string harga menjadi integer bersih."""
    cleaned = re.sub(r"(?i)rp|\s", "", price_str)
    cleaned = re.sub(r"[.,]00$", "", cleaned)
    digits = re.sub(r"[^\d]", "", cleaned)
    return int(digits) if digits else 0


def normalize_ocr_line(line: str) -> str:
    """Memperbaiki artefak umum OCR pada struk ritel (koma jadi spasi, angka 1 jadi huruf I/l)."""
    # Gabungkan kolom total yang komanya terbaca sebagai spasi: "13500 13 500" -> "13500 13500"
    line = re.sub(r"(\d{3,6})\s+(\d{1,2})\s+(\d{3})$", r"\1 \2\3", line)
    # Gabungkan kolom harga satuan yang komanya terbaca sebagai spasi
    line = re.sub(
        r"(\b(?:\d{1,2}|[Il|i\]\[])\s+)(\d{1,2})\s+(\d{3})\s+(\d{4,6})$",
        r"\1\2\3 \4",
        line,
    )
    # Konversi karakter mirip angka '1' pada kolom QTY di antara nama barang dan 2 kolom harga
    line = re.sub(
        r"^(.+?)\s+[Il|i\]\[]\s+((?:Rp\.?\s*)?\d[\d.,]*)\s+((?:Rp\.?\s*)?\d[\d.,]*)$",
        r"\g<1> 1 \2 \3",
        line,
    )
    return line


def split_merged_prices(qty: int, digits_str: str) -> Optional[tuple[int, int]]:
    """Memecah kolom harga_satuan dan total_harga jika terbaca menempel tanpa spasi."""
    if len(digits_str) < 7 or not digits_str.isdigit():
        return None

    for i in range(3, len(digits_str) - 2):
        left_val = int(digits_str[:i])
        right_val = int(digits_str[i:])
        if left_val > 0 and qty * left_val == right_val:
            return left_val, right_val
    return None


def reconcile_price(qty: int, unit_price: int, total_price: int) -> int:
    """Memulihkan digit '1' depan yang terpotong melalui validasi silang qty, harga satuan, dan total."""
    if unit_price <= 0:
        return total_price
    if total_price <= 0:
        return qty * unit_price

    expected_total = qty * unit_price
    if expected_total == total_price:
        return total_price

    # Kasus qty = 1 (misal unit=13500 & total=3500, atau unit=3500 & total=13500)
    if qty == 1:
        u_str, t_str = str(unit_price), str(total_price)
        if u_str.endswith(t_str) and len(u_str) > len(t_str):
            return unit_price
        if t_str.endswith(u_str) and len(t_str) > len(u_str):
            return total_price
        # Jika ada noise 1 digit di belakang (misal 9309 vs 9300), utamakan kolom total kanan
        return total_price

    # Kasus qty > 1 (misal 2 x 5500 = 11000, tetapi kolom total terbaca 1000 karena '1' depan hilang)
    exp_str, tot_str = str(expected_total), str(total_price)
    if exp_str.endswith(tot_str) or total_price < unit_price:
        return expected_total

    # Kasus harga_satuan kehilangan digit depan sementara total valid
    if total_price % qty == 0:
        implied_unit = total_price // qty
        if str(implied_unit).endswith(str(unit_price)):
            return total_price

    return total_price


def extract_date(text: str) -> Optional[str]:
    """Mendeteksi tanggal pembelian termasuk format DD.MM.YY-HH:MM (seperti 16.06.18-17:08)."""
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
    """Mengurangi atau menghapus item jika ditemukan baris 'CANCEL : (qty)(harga)'."""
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


def parse_items(text: str) -> list[ItemBarang]:
    """Mengekstrak daftar barang, jumlah, dan harga dari hasil OCR."""
    raw_lines = [line.strip() for line in text.splitlines() if line.strip()]
    items: list[ItemBarang] = []

    ignore_keywords = re.compile(
        r"\b(total|subtotal|sub\s*total|harga\s*jual|tunai|cash|kembali|kembalian|change|"
        r"ppn|tax|pajak|diskon|discount|hemat|voucher|debit|kredit|qris|"
        r"ovo|gopay|dana|telp|npwp|kasir|struk|tgl|tanggal|terima\s*kasih|anda\s*hemat)\b",
        re.IGNORECASE,
    )

    # Pola baris pembatalan: "CANCEL : (1)(26950) (26,950)"
    cancel_pattern = re.compile(
        r"CANCEL\s*:?\s*\(?(\d{1,3})\)?\s*\(?([\d.,]+)\)?",
        re.IGNORECASE,
    )

    price_token = r"(?:Rp\.?\s*)?(?:\d{1,3}(?:[.,]\d{3})+|\d{3,7})(?:[.,]00)?"

    # Pola 1 (3 kolom kanan Indomaret/Alfamart): "NAMA BARANG  1  13500  13,500"
    three_col_pattern = re.compile(
        rf"^(?P<name>.+?)\s+"
        rf"(?P<qty>\d{{1,3}})\s*(?:x|X|\*|pcs|PCS)?\s+"
        rf"(?P<unit_price>{price_token})\s+"
        rf"(?P<total_price>{price_token})$"
    )

    # Pola 2 (Kolom harga satuan & total menempel): "NAMA BARANG  2  550011000"
    merged_col_pattern = re.compile(
        r"^(?P<name>.+?)\s+"
        r"(?P<qty>\d{1,3})\s+"
        r"(?P<merged>\d{7,14})$"
    )

    # Pola 3 (2 kolom dengan qty): "NAMA BARANG  2 x 13500"
    two_col_qty_pattern = re.compile(
        rf"^(?P<name>.+?)\s+"
        rf"(?P<qty>\d{{1,3}})\s*(?:x|X|\*|pcs|PCS)?\s+"
        rf"(?P<price>{price_token})$"
    )

    # Pola 4 (1 harga tanpa qty eksplisit; mengizinkan nama diawali angka seperti '0REO')
    single_price_pattern = re.compile(
        rf"^(?P<name>[A-Za-z0-9].+?)\s+"
        rf"(?P<price>{price_token})$"
    )

    # Pola 5 (Format 2 baris): baris 1 nama barang, baris 2 "2 x 13500  27000"
    second_line_pattern = re.compile(
        rf"^(?P<qty>\d{{1,3}})\s*(?:x|X|\*|pcs|PCS)?\s*"
        rf"(?P<unit_price>{price_token})"
        rf"(?:\s*=?\s*(?P<total_price>{price_token}))?$"
    )

    i = 0
    while i < len(raw_lines):
        line = normalize_ocr_line(raw_lines[i])

        # Tangani baris CANCEL terlebih dahulu
        m_cancel = cancel_pattern.search(line)
        if m_cancel:
            c_qty = int(m_cancel.group(1))
            c_price = clean_price(m_cancel.group(2))
            if c_price > 0:
                apply_cancellation(items, c_qty, c_price)
            i += 1
            continue

        if ignore_keywords.search(line):
            i += 1
            continue

        # Cek format 2 baris
        if i + 1 < len(raw_lines):
            next_line = normalize_ocr_line(raw_lines[i + 1])
            m_next = second_line_pattern.match(next_line)
            if m_next and not re.search(r"\d{4,}", line) and re.search(r"[A-Za-z]{2,}", line):
                qty = int(m_next.group("qty"))
                u_price = clean_price(m_next.group("unit_price"))
                t_price = (
                    clean_price(m_next.group("total_price"))
                    if m_next.group("total_price")
                    else qty * u_price
                )
                final_price = reconcile_price(qty, u_price, t_price)
                if final_price > 0:
                    items.append(
                        ItemBarang(
                            nama_barang=line,
                            jumlah_barang=qty,
                            harga_terdeteksi=final_price,
                        )
                    )
                    i += 2
                    continue

        # Cek format 3 kolom kanan (NAMA | QTY | HARGA SATUAN | TOTAL)
        m_three = three_col_pattern.match(line)
        if m_three:
            name = m_three.group("name").strip()
            qty = int(m_three.group("qty"))
            u_price = clean_price(m_three.group("unit_price"))
            t_price = clean_price(m_three.group("total_price"))
            final_price = reconcile_price(qty, u_price, t_price)
            if final_price > 0 and re.search(r"[A-Za-z]{2,}", name) and not ignore_keywords.search(name):
                items.append(
                    ItemBarang(
                        nama_barang=name,
                        jumlah_barang=qty,
                        harga_terdeteksi=final_price,
                    )
                )
                i += 1
                continue

        # Cek format kolom harga satuan & total menempel
        m_merged = merged_col_pattern.match(line)
        if m_merged:
            name = m_merged.group("name").strip()
            qty = int(m_merged.group("qty"))
            split_res = split_merged_prices(qty, m_merged.group("merged"))
            if split_res and re.search(r"[A-Za-z]{2,}", name) and not ignore_keywords.search(name):
                _, t_price = split_res
                items.append(
                    ItemBarang(
                        nama_barang=name,
                        jumlah_barang=qty,
                        harga_terdeteksi=t_price,
                    )
                )
                i += 1
                continue

        # Cek format 2 kolom dengan qty
        m_two = two_col_qty_pattern.match(line)
        if m_two:
            name = m_two.group("name").strip()
            qty = int(m_two.group("qty"))
            price = clean_price(m_two.group("price"))
            if price > 0 and re.search(r"[A-Za-z]{2,}", name) and not ignore_keywords.search(name):
                items.append(
                    ItemBarang(
                        nama_barang=name,
                        jumlah_barang=qty,
                        harga_terdeteksi=price,
                    )
                )
                i += 1
                continue

        # Cek format 1 harga tanpa qty eksplisit
        m_single = single_price_pattern.match(line)
        if m_single:
            name = m_single.group("name").strip()
            price = clean_price(m_single.group("price"))
            # Pastikan baris metadata/kode pos (misal "... SLEMAN, 5558") tidak dianggap item
            if (
                price >= 500
                and re.search(r"[A-Za-z]{2,}", name)
                and not ignore_keywords.search(name)
                and not re.search(r"\b(?:RT|RW|KM|JL|KEC|KAB)\b", name, re.IGNORECASE)
            ):
                items.append(
                    ItemBarang(
                        nama_barang=name,
                        jumlah_barang=1,
                        harga_terdeteksi=price,
                    )
                )
                i += 1
                continue

        i += 1

    return items


@app.post("/extract", response_model=ReceiptResponse)
async def extract_receipt(file: UploadFile = File(...)):
    if not file.content_type or not file.content_type.startswith("image/"):
        raise HTTPException(
            status_code=400,
            detail="File yang diunggah harus berupa gambar (JPG, PNG, WEBP).",
        )

    image_bytes = await file.read()
    try:
        processed_img = preprocess_image(image_bytes)
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc

    tesseract_config = r"--oem 3 --psm 6 -c preserve_interword_spaces=1"
    raw_text = pytesseract.image_to_string(
        processed_img, lang="ind+eng", config=tesseract_config
    )

    tanggal = extract_date(raw_text)
    items = parse_items(raw_text)

    return ReceiptResponse(
        tanggal_pembelian=tanggal,
        items=items,
        raw_text=raw_text,
    )


@app.get("/health")
def health_check():
    return {"status": "ok"}