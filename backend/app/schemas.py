from typing import Literal, Optional

from pydantic import BaseModel, Field


# ------------------------------------------------------------------ Legacy OCR
class ItemBarang(BaseModel):
    nama_barang: str
    jumlah_barang: int
    harga_terdeteksi: int


class LegacyReceiptResponse(BaseModel):
    tanggal_pembelian: Optional[str] = None
    items: list[ItemBarang] = Field(default_factory=list)
    raw_text: str = ""


# -------------------------------------------------------------- Shared Context
class InventoryContextItem(BaseModel):
    id: int
    name: str
    category: str = "Essentials"
    unit: str = "pcs"
    quantity: float = 0.0
    minimum_stock: float = 0.0
    nearest_expiry_date: Optional[str] = None
    used_last_30_days: float = 0.0
    days_observed: int = 30


# ----------------------------------------------------------- 1. Scan Receipt
class ScannedReceiptItem(BaseModel):
    detected_name: str
    normalized_name: str
    matched_item_id: Optional[int] = None
    quantity: float = 1.0
    unit: str = "pcs"
    category: str = "Essentials"
    price: Optional[float] = None
    estimated_expiry_days: Optional[int] = None
    estimated_expiry_date: Optional[str] = None


class GeminiReceiptSchema(BaseModel):
    purchase_date: Optional[str] = None
    items: list[ScannedReceiptItem] = Field(default_factory=list)


class ReceiptScanResponse(BaseModel):
    purchase_date: Optional[str] = None
    raw_text: str = ""
    ai_enriched: bool = False
    items: list[ScannedReceiptItem] = Field(default_factory=list)


# ------------------------------------------------- 2. Natural Language Stock
class NaturalLanguageStockRequest(BaseModel):
    text: str = Field(..., min_length=1)
    inventory_items: list[InventoryContextItem] = Field(default_factory=list)
    categories: list[str] = Field(default_factory=list)


class ParsedStockActionSchema(BaseModel):
    type: Literal["IN", "OUT"]
    name: str
    matched_item_id: Optional[int] = None
    quantity: float = 1.0
    unit: str = "pcs"
    category: str = "Essentials"
    estimated_expiry_date: Optional[str] = None
    note: Optional[str] = None


class GeminiStockActionsSchema(BaseModel):
    actions: list[ParsedStockActionSchema] = Field(default_factory=list)


class NaturalLanguageStockResponse(BaseModel):
    actions: list[ParsedStockActionSchema] = Field(default_factory=list)
    ai_powered: bool = True


# ---------------------------------------------------- 3. Daily Usage AI Text
class UsageParseRequest(BaseModel):
    text: str = Field(..., min_length=1)
    inventory_items: list[InventoryContextItem] = Field(default_factory=list)


class ParsedUsageItemSchema(BaseModel):
    name: str
    matched_item_id: Optional[int] = None
    used_quantity: float = 1.0
    unit: str = "pcs"


class GeminiUsageItemsSchema(BaseModel):
    items: list[ParsedUsageItemSchema] = Field(default_factory=list)


class UsageParseResponse(BaseModel):
    items: list[ParsedUsageItemSchema] = Field(default_factory=list)
    ai_powered: bool = True


# ------------------------------------------------------- 4. Suggested Restock
class RestockSuggestRequest(BaseModel):
    inventory_items: list[InventoryContextItem] = Field(default_factory=list)
    existing_shopping_names: list[str] = Field(default_factory=list)


class RestockSuggestionSchema(BaseModel):
    item_id: Optional[int] = None
    name: str
    reason: str
    suggested_quantity: float = 1.0
    unit: str = "pcs"
    priority: Literal["high", "medium", "low"] = "medium"


class GeminiRestockSchema(BaseModel):
    suggestions: list[RestockSuggestionSchema] = Field(default_factory=list)


class RestockSuggestResponse(BaseModel):
    suggestions: list[RestockSuggestionSchema] = Field(default_factory=list)
    ai_powered: bool = True


# --------------------------------------------------------------------- Health
class HealthResponse(BaseModel):
    status: str = "ok"
    ocr_ready: bool
    gemini_configured: bool
    gemini_model: str
