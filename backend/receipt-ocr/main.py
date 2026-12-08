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
    version="1.0.0",
)


class ItemBarang(BaseModel):
    nama_barang: str
    jumlah_barang: int
    harga_terdeteksi: int


class ReceiptResponse(BaseModel):
    tanggal_pembelian: Optional[str]
    items: list[ItemBarang]
    raw_text: str


def preprocess_image(image_bytes: bytes) -> np.ndarray:
    """Membersihkan noise dan meningkatkan kontras gambar struk sebelum proses OCR."""
    np_arr = np.frombuffer(image_bytes, np.uint8)
    img = cv2.imdecode(np_arr, cv2.IMREAD_COLOR)
    if img is None:
        raise ValueError("File gambar tidak valid atau rusak.")

    gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)

    # Perbesar resolusi jika gambar terlalu kecil agar karakter angka terbaca jelas
    height, width = gray.shape
    if width < 1000:
        scale = 1000 / width
        gray = cv2.resize(
            gray, None, fx=scale, fy=scale, interpolation=cv2.INTER_CUBIC
        )

    # Kurangi bintik noise kertas sambil mempertahankan ketajaman tepi huruf
    denoised = cv2.bilateralFilter(gray, 9, 75, 75)

    # Binarisasi adaptif untuk mengatasi pencahayaan foto yang tidak merata
    thresh = cv2.adaptiveThreshold(
        denoised,
        255,
        cv2.ADAPTIVE_THRESH_GAUSSIAN_C,
        cv2.THRESH_BINARY,
        31,
        10,
    )
    return thresh


def clean_price(price_str: str) -> int:
    """Mengubah string harga (misal '15.000', 'Rp 15,000.00') menjadi integer."""
    cleaned = re.sub(r"(?i)rp|\s", "", price_str)
    # Hapus sen di belakang (,00 atau .00)
    cleaned = re.sub(r"[.,]00$", "", cleaned)
    # Hapus pemisah ribuan
    digits = re.sub(r"[^\d]", "", cleaned)
    return int(digits) if digits else 0


def extract_date(text: str) -> Optional[str]:
    """Mendeteksi tanggal pembelian dari berbagai format umum di struk."""
    date_patterns = [
        # DD/MM/YYYY, DD-MM-YYYY, DD.MM.YYYY atau tahun 2 digit
        r"\b(\d{1,2}[/-]\d{1,2}[/-]\d{2,4})\b",
        r"\b(\d{1,2}\.\d{1,2}\.\d{2,4})\b",
        # YYYY-MM-DD
        r"\b(\d{4}[/-]\d{1,2}[/-]\d{1,2})\b",
        # Format nama bulan (misal: 08 Des 2026, 08 Dec 2026)
        r"\b(\d{1,2}\s+(?:Jan|Feb|Mar|Apr|Mei|May|Jun|Jul|Agu|Aug|Sep|Okt|Oct|Nov|Des|Dec)[a-z]*\s+\d{2,4})\b",
    ]
    for pattern in date_patterns:
        match = re.search(pattern, text, re.IGNORECASE)
        if match:
            return match.group(1)
    return None


def parse_items(text: str) -> list[ItemBarang]:
    """Mengekstrak daftar barang, jumlah, dan harga dari hasil mentah OCR."""
    lines = [line.strip() for line in text.splitlines() if line.strip()]
    items: list[ItemBarang] = []

    # Kata kunci baris non-produk yang harus diabaikan
    ignore_keywords = re.compile(
        r"\b(total|subtotal|sub\s*total|tunai|cash|kembali|kembalian|change|"
        r"ppn|tax|pajak|diskon|discount|hemat|voucher|debit|kredit|qris|"
        r"ovo|gopay|dana|telp|npwp|kasir|struk|tgl|tanggal|terima\s*kasih)\b",
        re.IGNORECASE,
    )

    # Pola 1: Satu baris -> "NAMA BARANG 2 x 15.000 30.000" atau "NAMA BARANG 2 15.000"
    single_line_qty_price = re.compile(
        r"^(?P<name>[A-Za-z0-9\s\-\./\(\)&]+?)\s+"
        r"(?P<qty>\d{1,3})\s*(?:x|X|\*|pcs|PCS)?\s*"
        r"(?:Rp\.?\s*)?(?P<unit_price>\d{1,3}(?:[.,]\d{3})+(?:[.,]00)?)"
        r"(?:\s+(?:Rp\.?\s*)?(?P<total_price>\d{1,3}(?:[.,]\d{3})+(?:[.,]00)?))?$"
    )

    # Pola 2: Satu baris tanpa qty eksplisit (asumsi qty = 1) -> "NAMA BARANG 15.000"
    single_line_no_qty = re.compile(
        r"^(?P<name>[A-Za-z][A-Za-z0-9\s\-\./\(\)&]{2,}?)\s+"
        r"(?:Rp\.?\s*)?(?P<price>\d{1,3}(?:[.,]\d{3})+(?:[.,]00)?)$"
    )

    # Pola 3: Baris kedua pada format 2 baris -> "2 x 15.000  30.000" atau "2  15.000  30.000"
    second_line_qty_price = re.compile(
        r"^(?P<qty>\d{1,3})\s*(?:x|X|\*|pcs|PCS)?\s*"
        r"(?:Rp\.?\s*)?(?P<unit_price>\d{1,3}(?:[.,]\d{3})+(?:[.,]00)?)"
        r"(?:\s*=?\s*(?:Rp\.?\s*)?(?P<total_price>\d{1,3}(?:[.,]\d{3})+(?:[.,]00)?))?$"
    )

    i = 0
    while i < len(lines):
        line = lines[i]

        if ignore_keywords.search(line):
            i += 1
            continue

        # Cek apakah baris ini nama barang dan baris berikutnya adalah qty + harga
        if i + 1 < len(lines):
            next_line = lines[i + 1]
            m_next = second_line_qty_price.match(next_line)
            if m_next and not re.search(r"\d{1,3}[.,]\d{3}", line):
                qty = int(m_next.group("qty"))
                price_raw = m_next.group("total_price") or m_next.group("unit_price")
                price = clean_price(price_raw)
                if price > 0:
                    items.append(
                        ItemBarang(
                            nama_barang=line,
                            jumlah_barang=qty,
                            harga_terdeteksi=price,
                        )
                    )
                    i += 2
                    continue

        # Cek format satu baris dengan kuantitas
        m_single_qty = single_line_qty_price.match(line)
        if m_single_qty:
            name = m_single_qty.group("name").strip()
            qty = int(m_single_qty.group("qty"))
            price_raw = m_single_qty.group("total_price") or m_single_qty.group("unit_price")
            price = clean_price(price_raw)
            if price > 0 and not ignore_keywords.search(name):
                items.append(
                    ItemBarang(
                        nama_barang=name,
                        jumlah_barang=qty,
                        harga_terdeteksi=price,
                    )
                )
                i += 1
                continue

        # Cek format satu baris tanpa kuantitas (default qty = 1)
        m_single_no_qty = single_line_no_qty.match(line)
        if m_single_no_qty:
            name = m_single_no_qty.group("name").strip()
            price = clean_price(m_single_no_qty.group("price"))
            if price > 0 and not ignore_keywords.search(name):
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

    # PSM 6 mengasumsikan satu blok teks seragam agar kolom pada struk tetap sejajar
    tesseract_config = r"--oem 3 --psm 6"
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