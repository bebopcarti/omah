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


# -------------------------------------------- Flutter App SQLite Input Models
class AppCategoryPayload(BaseModel):
    """Mirrors Flutter ItemCategory (lib/models/item.dart)."""

    id: int
    name: str


class AppItemPayload(BaseModel):
    """Mirrors Flutter Item (lib/models/item.dart)."""

    id: int
    name: str
    category_id: Optional[int] = None
    category: str = "Essentials"
    quantity: float = 0.0
    unit: str = "pcs"
    minimum_stock: float = 0.0
    status: Optional[str] = None
    nearest_expiry_date: Optional[str] = None


class AppStockBatchPayload(BaseModel):
    """Mirrors Flutter StockBatch (lib/models/stock_batch.dart)."""

    id: Optional[int] = None
    item_id: int
    quantity_remaining: float
    purchase_date: Optional[str] = None
    expiry_date: Optional[str] = None
    source: str = "Manual"


class AppUsageStatPayload(BaseModel):
    """Aggregated 30-day OUT transaction summary from Flutter SQLite transactions."""

    item_id: int
    used_last_30_days: float = 0.0
    tx_count_last_30_days: int = 0
    days_observed: int = 30


class AppShoppingItemPayload(BaseModel):
    """Mirrors Flutter ShoppingItem (lib/models/shopping_item.dart)."""

    id: Optional[int] = None
    item_id: Optional[int] = None
    name: str
    quantity: float = 1.0
    unit: str = "pcs"
    is_purchased: bool = False


# ----------------------------------------------------------- 1. Scan Receipt
class ScannedReceiptItem(BaseModel):
    """Maps to Flutter ReceiptLine + Item + StockBatch."""

    item_id: Optional[int] = None
    detected_name: str
    name: str
    category_id: Optional[int] = None
    category: str = "Essentials"
    quantity: float = 1.0
    unit: str = "pcs"
    minimum_stock: float = 1.0
    price: Optional[float] = None
    estimated_expiry_days: Optional[int] = None
    expiry_date: Optional[str] = None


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
    items: list[AppItemPayload] = Field(default_factory=list)
    categories: list[AppCategoryPayload] = Field(default_factory=list)


class ParsedStockActionSchema(BaseModel):
    """Maps to Flutter StockTransaction (type IN/OUT) + Item + StockBatch."""

    type: Literal["IN", "OUT"]
    item_id: Optional[int] = None
    name: str
    category_id: Optional[int] = None
    category: str = "Essentials"
    quantity: float = 1.0
    unit: str = "pcs"
    minimum_stock: float = 1.0
    expiry_date: Optional[str] = None
    note: Optional[str] = None


class GeminiStockActionsSchema(BaseModel):
    actions: list[ParsedStockActionSchema] = Field(default_factory=list)


class NaturalLanguageStockResponse(BaseModel):
    actions: list[ParsedStockActionSchema] = Field(default_factory=list)
    ai_powered: bool = True


# ---------------------------------------------------- 3. Daily Usage AI Text
class UsageParseRequest(BaseModel):
    text: str = Field(..., min_length=1)
    available_items: list[AppItemPayload] = Field(default_factory=list)


class ParsedUsageItemSchema(BaseModel):
    """Maps to Flutter log_usage.dart _UsagePreviewItem -> FEFO OUT adjustStock."""

    item_id: int
    name: str
    used_quantity: float = 1.0
    unit: str = "pcs"


class GeminiUsageItemsSchema(BaseModel):
    items: list[ParsedUsageItemSchema] = Field(default_factory=list)


class UsageParseResponse(BaseModel):
    items: list[ParsedUsageItemSchema] = Field(default_factory=list)
    ai_powered: bool = True


# --------------------------------------------------------- 3b. Voice Logging
class VoiceStockParseResponse(BaseModel):
    transcript: str = ""
    actions: list[ParsedStockActionSchema] = Field(default_factory=list)
    ai_powered: bool = True


class VoiceUsageParseResponse(BaseModel):
    transcript: str = ""
    items: list[ParsedUsageItemSchema] = Field(default_factory=list)
    ai_powered: bool = True


class GeminiVoiceStockSchema(BaseModel):
    transcript: str = ""
    actions: list[ParsedStockActionSchema] = Field(default_factory=list)


class GeminiVoiceUsageSchema(BaseModel):
    transcript: str = ""
    items: list[ParsedUsageItemSchema] = Field(default_factory=list)


# ------------------------------------------------------- 4. Suggested Restock
class RestockSuggestRequest(BaseModel):
    items: list[AppItemPayload] = Field(default_factory=list)
    expiring_batches: list[AppStockBatchPayload] = Field(default_factory=list)
    usage_stats: list[AppUsageStatPayload] = Field(default_factory=list)
    shopping_list: list[AppShoppingItemPayload] = Field(default_factory=list)


class RestockSuggestionSchema(BaseModel):
    """Maps to Flutter ShoppingScreen Suggested Restock -> ShoppingItem."""

    item_id: int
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