import json
import logging
import os
from contextlib import asynccontextmanager

from fastapi import FastAPI, File, Form, HTTPException, UploadFile
from fastapi.middleware.cors import CORSMiddleware

from .config import DEFAULT_CATEGORIES, get_gemini_model, is_gemini_configured
from .gemini_service import (
    enrich_receipt,
    parse_stock_nl,
    parse_usage_nl,
    suggest_restock,
)
from .ocr_engine import (
    detect_image_mime_type,
    get_ocr_engine,
    is_ocr_available,
    run_receipt_ocr,
)
from .schemas import (
    AppCategoryPayload,
    AppItemPayload,
    HealthResponse,
    LegacyReceiptResponse,
    NaturalLanguageStockRequest,
    NaturalLanguageStockResponse,
    ReceiptScanResponse,
    RestockSuggestRequest,
    RestockSuggestResponse,
    UsageParseRequest,
    UsageParseResponse,
)

logger = logging.getLogger(__name__)


@asynccontextmanager
async def lifespan(_app: FastAPI):
    if os.getenv("SKIP_OCR_WARMUP", "0") != "1" and is_ocr_available():
        try:
            get_ocr_engine()
        except Exception as exc:
            logger.warning("RapidOCR warmup skipped: %s", exc)
    yield


app = FastAPI(
    title="OmahSaya Integrated AI & OCR Backend",
    description=(
        "Stateless Dockerized FastAPI backend configured directly around OmahSaya "
        "Flutter SQLite v2 models (Item, ItemCategory, StockBatch, StockTransaction, "
        "ShoppingItem, Receipt, ReceiptLine) using RapidOCR + Google Gemini."
    ),
    version="4.1.0",
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)


def _validate_image_upload(file: UploadFile, image_bytes: bytes) -> str:
    if not image_bytes:
        raise HTTPException(status_code=400, detail="Uploaded image file is empty.")
    ct = (file.content_type or "").lower()
    if ct and not (ct.startswith("image/") or ct == "application/octet-stream"):
        raise HTTPException(
            status_code=400,
            detail="Uploaded file must be an image (JPG, PNG, WEBP).",
        )
    return detect_image_mime_type(image_bytes)


def _parse_categories_payload(raw_json: str) -> list[AppCategoryPayload]:
    if not raw_json.strip():
        return [
            AppCategoryPayload(id=idx + 1, name=name)
            for idx, name in enumerate(DEFAULT_CATEGORIES)
        ]
    raw = json.loads(raw_json)
    result: list[AppCategoryPayload] = []
    for idx, entry in enumerate(raw):
        if isinstance(entry, dict):
            result.append(AppCategoryPayload.model_validate(entry))
        elif isinstance(entry, str) and entry.strip():
            result.append(AppCategoryPayload(id=idx + 1, name=entry.strip()))
    return result or [
        AppCategoryPayload(id=idx + 1, name=name)
        for idx, name in enumerate(DEFAULT_CATEGORIES)
    ]


@app.get("/health", response_model=HealthResponse)
def health_check() -> HealthResponse:
    return HealthResponse(
        status="ok",
        ocr_ready=is_ocr_available(),
        gemini_configured=is_gemini_configured(),
        gemini_model=get_gemini_model(),
    )


@app.post("/extract", response_model=LegacyReceiptResponse)
async def extract_receipt_legacy(file: UploadFile = File(...)) -> LegacyReceiptResponse:
    """Backward-compatible RapidOCR endpoint."""
    image_bytes = await file.read()
    _validate_image_upload(file, image_bytes)

    if not is_ocr_available():
        raise HTTPException(
            status_code=503,
            detail="Local RapidOCR runtime is not installed in this environment. Run inside Docker.",
        )

    try:
        tanggal, items, raw_text = run_receipt_ocr(image_bytes)
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc

    return LegacyReceiptResponse(
        tanggal_pembelian=tanggal,
        items=items,
        raw_text=raw_text,
    )


@app.post("/api/v1/receipt/scan", response_model=ReceiptScanResponse)
async def scan_receipt(
    file: UploadFile = File(...),
    items_json: str = Form("[]"),
    inventory_json: str = Form("[]"),
    categories_json: str = Form("[]"),
) -> ReceiptScanResponse:
    """Feature 1: Receipt OCR (RapidOCR) + Gemini multimodal enrichment using app SQLite items & categories."""
    image_bytes = await file.read()
    mime_type = _validate_image_upload(file, image_bytes)

    raw_items_str = items_json if items_json.strip() not in ("", "[]") else inventory_json
    try:
        raw_inv = json.loads(raw_items_str) if raw_items_str.strip() else []
        app_items = [AppItemPayload.model_validate(x) for x in raw_inv]
    except Exception as exc:
        raise HTTPException(status_code=400, detail=f"Invalid items_json: {exc}") from exc

    try:
        app_categories = _parse_categories_payload(categories_json)
    except Exception as exc:
        raise HTTPException(status_code=400, detail=f"Invalid categories_json: {exc}") from exc

    ocr_date = None
    ocr_items = []
    raw_text = ""

    if is_ocr_available():
        try:
            ocr_date, ocr_items, raw_text = run_receipt_ocr(image_bytes)
        except ValueError as exc:
            raise HTTPException(status_code=422, detail=str(exc)) from exc
    elif not is_gemini_configured():
        raise HTTPException(
            status_code=503,
            detail="Neither RapidOCR nor GEMINI_API_KEY is available.",
        )

    return enrich_receipt(
        image_bytes=image_bytes,
        mime_type=mime_type,
        ocr_date=ocr_date,
        ocr_items=ocr_items,
        raw_text=raw_text,
        items=app_items,
        categories=app_categories,
    )


@app.post("/api/v1/stock/parse-nl", response_model=NaturalLanguageStockResponse)
def parse_stock_natural_language(
    req: NaturalLanguageStockRequest,
) -> NaturalLanguageStockResponse:
    """Feature 2: Natural-language IN/OUT stock logging using app SQLite items & categories."""
    return parse_stock_nl(req)


@app.post("/api/v1/usage/parse-nl", response_model=UsageParseResponse)
def parse_usage_natural_language(
    req: UsageParseRequest,
) -> UsageParseResponse:
    """Feature 3: Natural-language daily consumption (OUT) logging using app available_items."""
    return parse_usage_nl(req)


@app.post("/api/v1/restock/suggest", response_model=RestockSuggestResponse)
def suggest_restock_items(
    req: RestockSuggestRequest,
) -> RestockSuggestResponse:
    """Feature 4: AI-assisted restock predictions from app items, expiring_batches, usage_stats, and shopping_list."""
    return suggest_restock(req)
