import json
import os
from unittest.mock import patch

import pytest
from fastapi.testclient import TestClient

os.environ["SKIP_OCR_WARMUP"] = "1"

from app.main import app  # noqa: E402
from app.schemas import (  # noqa: E402
    GeminiReceiptSchema,
    GeminiRestockSchema,
    GeminiStockActionsSchema,
    GeminiUsageItemsSchema,
    ItemBarang,
    ParsedStockActionSchema,
    ParsedUsageItemSchema,
    RestockSuggestionSchema,
    ScannedReceiptItem,
)

client = TestClient(app)


def test_health_endpoint():
    resp = client.get("/health")
    assert resp.status_code == 200
    data = resp.json()
    assert data["status"] == "ok"
    assert "ocr_ready" in data
    assert "gemini_configured" in data
    assert "gemini_model" in data


def test_scan_receipt_with_mocked_ocr_and_gemini():
    fake_jpeg = b"\xff\xd8\xff\xe0" + b"\x00" * 64
    fake_ocr_items = [
        ItemBarang(nama_barang="INDOMILK UHT FC 1L", jumlah_barang=2, harga_terdeteksi=34000)
    ]
    fake_gemini = GeminiReceiptSchema(
        purchase_date="2026-12-21",
        items=[
            ScannedReceiptItem(
                detected_name="INDOMILK UHT FC 1L",
                normalized_name="Susu UHT Full Cream 1L",
                matched_item_id=10,
                quantity=2.0,
                unit="carton",
                category="Food & Beverages",
                price=34000.0,
                estimated_expiry_days=180,
                estimated_expiry_date="2027-06-19",
            )
        ],
    )

    with (
        patch("app.main.is_ocr_available", return_value=True),
        patch("app.main.run_receipt_ocr", return_value=("21/12/2026", fake_ocr_items, "INDOMILK UHT FC 1L 2 34000")),
        patch("app.gemini_service.is_gemini_configured", return_value=True),
        patch("app.gemini_service._generate_structured", return_value=fake_gemini),
    ):
        resp = client.post(
            "/api/v1/receipt/scan",
            files={"file": ("receipt.jpg", fake_jpeg, "application/octet-stream")},
            data={
                "inventory_json": json.dumps([{"id": 10, "name": "Susu UHT Full Cream 1L", "category": "Food & Beverages", "unit": "carton"}]),
                "categories_json": json.dumps(["Kitchen", "Cleaning", "Bathroom", "Essentials", "Food & Beverages"]),
            },
        )

    assert resp.status_code == 200
    body = resp.json()
    assert body["ai_enriched"] is True
    assert body["purchase_date"] == "2026-12-21"
    assert len(body["items"]) == 1
    assert body["items"][0]["matched_item_id"] == 10
    assert body["items"][0]["normalized_name"] == "Susu UHT Full Cream 1L"
    assert body["items"][0]["estimated_expiry_date"] == "2027-06-19"


def test_scan_receipt_fallback_without_gemini():
    fake_jpeg = b"\xff\xd8\xff\xe0" + b"\x00" * 64
    fake_ocr_items = [
        ItemBarang(nama_barang="MINYAK GORENG 2L", jumlah_barang=1, harga_terdeteksi=38000)
    ]

    with (
        patch("app.main.is_ocr_available", return_value=True),
        patch("app.main.run_receipt_ocr", return_value=("21/12/2026", fake_ocr_items, "MINYAK GORENG 2L 1 38000")),
        patch("app.gemini_service.is_gemini_configured", return_value=False),
    ):
        resp = client.post(
            "/api/v1/receipt/scan",
            files={"file": ("receipt.jpg", fake_jpeg, "image/jpeg")},
        )

    assert resp.status_code == 200
    body = resp.json()
    assert body["ai_enriched"] is False
    assert len(body["items"]) == 1
    assert body["items"][0]["category"] == "Kitchen"
    assert body["items"][0]["estimated_expiry_date"] is not None


def test_parse_stock_nl_with_gemini_and_fallback():
    payload = {
        "text": "Bought 1 tray of eggs and used 500ml of cooking oil",
        "inventory_items": [
            {"id": 1, "name": "Eggs", "category": "Food & Beverages", "unit": "tray", "quantity": 0.0, "minimum_stock": 1.0},
            {"id": 2, "name": "Cooking Oil", "category": "Kitchen", "unit": "L", "quantity": 2.0, "minimum_stock": 0.5},
        ],
        "categories": ["Kitchen", "Cleaning", "Bathroom", "Essentials", "Food & Beverages"],
    }

    fake_ai = GeminiStockActionsSchema(
        actions=[
            ParsedStockActionSchema(
                type="IN",
                name="Eggs",
                matched_item_id=1,
                quantity=1.0,
                unit="tray",
                category="Food & Beverages",
                estimated_expiry_date="2027-01-04",
            ),
            ParsedStockActionSchema(
                type="OUT",
                name="Cooking Oil",
                matched_item_id=2,
                quantity=0.5,
                unit="L",
                category="Kitchen",
            ),
        ]
    )

    with (
        patch("app.gemini_service.is_gemini_configured", return_value=True),
        patch("app.gemini_service._generate_structured", return_value=fake_ai),
    ):
        resp = client.post("/api/v1/stock/parse-nl", json=payload)

    assert resp.status_code == 200
    data = resp.json()
    assert data["ai_powered"] is True
    assert len(data["actions"]) == 2
    assert data["actions"][1]["quantity"] == 0.5
    assert data["actions"][1]["unit"] == "L"

    # Also verify deterministic fallback converts 500ml -> 0.5 L
    with patch("app.gemini_service.is_gemini_configured", return_value=False):
        resp_fb = client.post("/api/v1/stock/parse-nl", json=payload)
    assert resp_fb.status_code == 200
    fb_data = resp_fb.json()
    assert fb_data["ai_powered"] is False
    assert len(fb_data["actions"]) == 2
    assert fb_data["actions"][1]["type"] == "OUT"
    assert fb_data["actions"][1]["quantity"] == 0.5
    assert fb_data["actions"][1]["unit"] == "L"


def test_parse_usage_nl():
    payload = {
        "text": "Finished cooking using 3 eggs and 200ml of cooking oil",
        "inventory_items": [
            {"id": 1, "name": "Eggs", "category": "Food & Beverages", "unit": "pcs", "quantity": 12.0, "minimum_stock": 4.0},
            {"id": 2, "name": "Cooking Oil", "category": "Kitchen", "unit": "L", "quantity": 1.5, "minimum_stock": 0.5},
        ],
    }
    fake_ai = GeminiUsageItemsSchema(
        items=[
            ParsedUsageItemSchema(name="Eggs", matched_item_id=1, used_quantity=3.0, unit="pcs"),
            ParsedUsageItemSchema(name="Cooking Oil", matched_item_id=2, used_quantity=0.2, unit="L"),
        ]
    )
    with (
        patch("app.gemini_service.is_gemini_configured", return_value=True),
        patch("app.gemini_service._generate_structured", return_value=fake_ai),
    ):
        resp = client.post("/api/v1/usage/parse-nl", json=payload)

    assert resp.status_code == 200
    data = resp.json()
    assert data["ai_powered"] is True
    assert len(data["items"]) == 2
    assert data["items"][0]["matched_item_id"] == 1
    assert data["items"][1]["used_quantity"] == 0.2


def test_suggest_restock_excludes_existing_and_uses_gemini():
    payload = {
        "inventory_items": [
            {"id": 1, "name": "Fresh Milk UHT", "category": "Food & Beverages", "unit": "box", "quantity": 1.0, "minimum_stock": 2.0, "used_last_30_days": 15.0, "days_observed": 30},
            {"id": 2, "name": "Dish Soap", "category": "Cleaning", "unit": "pouch", "quantity": 0.0, "minimum_stock": 1.0, "used_last_30_days": 2.0, "days_observed": 30},
            {"id": 3, "name": "Rice", "category": "Food & Beverages", "unit": "kg", "quantity": 10.0, "minimum_stock": 2.0, "used_last_30_days": 2.0, "days_observed": 30},
        ],
        "existing_shopping_names": ["Dish Soap"],
    }
    fake_ai = GeminiRestockSchema(
        suggestions=[
            RestockSuggestionSchema(
                item_id=1,
                name="Fresh Milk UHT",
                reason="Predicted to run out in 2 days",
                suggested_quantity=3.0,
                unit="box",
                priority="high",
            )
        ]
    )
    with (
        patch("app.gemini_service.is_gemini_configured", return_value=True),
        patch("app.gemini_service._generate_structured", return_value=fake_ai),
    ):
        resp = client.post("/api/v1/restock/suggest", json=payload)

    assert resp.status_code == 200
    data = resp.json()
    assert data["ai_powered"] is True
    assert len(data["suggestions"]) == 1
    assert data["suggestions"][0]["item_id"] == 1
    assert data["suggestions"][0]["name"] == "Fresh Milk UHT"
