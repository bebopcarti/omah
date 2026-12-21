import json
import logging
import re
from datetime import date, datetime, timedelta
from typing import Any, Optional, TypeVar

from pydantic import BaseModel

from .config import (
    DEFAULT_CATEGORIES,
    get_gemini_api_key,
    get_gemini_model,
    is_gemini_configured,
)
from .schemas import (
    GeminiReceiptSchema,
    GeminiRestockSchema,
    GeminiStockActionsSchema,
    GeminiUsageItemsSchema,
    InventoryContextItem,
    ItemBarang,
    NaturalLanguageStockRequest,
    NaturalLanguageStockResponse,
    ParsedStockActionSchema,
    ParsedUsageItemSchema,
    ReceiptScanResponse,
    RestockSuggestRequest,
    RestockSuggestionSchema,
    RestockSuggestResponse,
    ScannedReceiptItem,
    UsageParseRequest,
    UsageParseResponse,
)

logger = logging.getLogger(__name__)
T = TypeVar("T", bound=BaseModel)


def _get_client() -> Any:
    api_key = get_gemini_api_key()
    if not api_key:
        return None
    from google import genai

    return genai.Client(api_key=api_key)


def _generate_structured(contents: Any, schema: type[T]) -> Optional[T]:
    client = _get_client()
    if client is None:
        return None

    from google.genai import types

    response = client.models.generate_content(
        model=get_gemini_model(),
        contents=contents,
        config=types.GenerateContentConfig(
            response_mime_type="application/json",
            response_schema=schema,
            temperature=0.1,
        ),
    )

    if getattr(response, "parsed", None) is not None:
        parsed = response.parsed
        if isinstance(parsed, schema):
            return parsed
        return schema.model_validate(parsed)

    raw_text = getattr(response, "text", None) or ""
    if not raw_text.strip():
        return None
    return schema.model_validate_json(raw_text)


def _validate_matched_id(
    matched_id: Optional[int],
    inventory_items: list[InventoryContextItem],
) -> Optional[int]:
    if matched_id is None:
        return None
    valid_ids = {item.id for item in inventory_items}
    return matched_id if matched_id in valid_ids else None


def _normalize_category(category: Optional[str], allowed: list[str]) -> str:
    categories = allowed or DEFAULT_CATEGORIES
    if category:
        lowered = category.strip().lower()
        for cat in categories:
            if cat.lower() == lowered:
                return cat
        # Common semantic aliases
        alias_map = {
            "food": "Food & Beverages",
            "dairy": "Food & Beverages",
            "grains": "Food & Beverages",
            "protein": "Food & Beverages",
            "beverage": "Food & Beverages",
            "drink": "Food & Beverages",
            "snack": "Food & Beverages",
            "pantry": "Food & Beverages",
            "cook": "Kitchen",
            "kitchen": "Kitchen",
            "clean": "Cleaning",
            "laundry": "Cleaning",
            "detergent": "Cleaning",
            "bath": "Bathroom",
            "toilet": "Bathroom",
            "soap": "Bathroom",
        }
        for key, target in alias_map.items():
            if key in lowered:
                for cat in categories:
                    if cat.lower() == target.lower():
                        return cat
    for cat in categories:
        if cat.lower() == "essentials":
            return cat
    return categories[0]


def _parse_iso_or_receipt_date(raw: Optional[str]) -> Optional[str]:
    if not raw:
        return None
    cleaned = raw.strip()
    for fmt in ("%Y-%m-%d", "%d/%m/%Y", "%d-%m-%Y", "%d.%m.%Y", "%d/%m/%y", "%d-%m-%y", "%d.%m.%y"):
        try:
            return datetime.strptime(cleaned, fmt).date().isoformat()
        except ValueError:
            continue
    return None


def _infer_category_heuristic(name: str, allowed: list[str]) -> str:
    low = name.lower()
    if any(k in low for k in ("sabun cuci", "detergen", "deterjen", "pewangi", "pel", "sunlight", "rinso", "soklin", "clean", "dish")):
        return _normalize_category("Cleaning", allowed)
    if any(k in low for k in ("shampoo", "sampo", "odol", "pasta gigi", "sabun mandi", "tisu", "tissue", "sikat gigi", "bath", "toothpaste")):
        return _normalize_category("Bathroom", allowed)
    if any(k in low for k in ("minyak", "oil", "kecap", "garam", "gula", "bumbu", "tepung", "gas", "saus", "saos", "cook")):
        return _normalize_category("Kitchen", allowed)
    if any(k in low for k in ("susu", "milk", "telur", "egg", "beras", "rice", "roti", "bread", "mie", "indomie", "kopi", "teh", "air", "aqua", "ayam", "ikan", "sayur", "buah", "yogurt", "keju")):
        return _normalize_category("Food & Beverages", allowed)
    return _normalize_category("Essentials", allowed)


def _default_shelf_life_days(name: str, category: str) -> int:
    low = name.lower()
    if any(k in low for k in ("roti", "bread", "sayur", "vegetable", "daging", "ayam", "ikan")):
        return 5
    if any(k in low for k in ("telur", "egg", "fresh milk", "pasteur")):
        return 14
    if any(k in low for k in ("susu", "uht", "milk", "beras", "rice", "mie")):
        return 120
    if any(k in low for k in ("minyak", "oil", "kecap", "gula", "garam")):
        return 270
    cat_defaults = {
        "food & beverages": 30,
        "kitchen": 180,
        "cleaning": 365,
        "bathroom": 365,
        "essentials": 180,
    }
    return cat_defaults.get(category.lower(), 180)


def _infer_unit_from_name(name: str) -> str:
    low = name.lower()
    if re.search(r"\b\d+(?:[.,]\d+)?\s*(kg|kilo)\b", low):
        return "pack"
    if re.search(r"\b\d+(?:[.,]\d+)?\s*(l|liter|ltr)\b", low):
        return "bottle"
    if any(k in low for k in ("pouch", "refill")):
        return "pouch"
    if any(k in low for k in ("uht", "carton", "kotak")):
        return "carton"
    if any(k in low for k in ("tray", "rak")):
        return "tray"
    return "pcs"


def _fuzzy_match_inventory(
    name: str,
    inventory_items: list[InventoryContextItem],
) -> Optional[InventoryContextItem]:
    if not inventory_items:
        return None
    norm = re.sub(r"[^a-z0-9\s]", " ", name.lower()).strip()
    tokens = {t for t in norm.split() if len(t) >= 2}
    if not tokens:
        return None

    best_item: Optional[InventoryContextItem] = None
    best_score = 0.0
    for item in inventory_items:
        inv_norm = re.sub(r"[^a-z0-9\s]", " ", item.name.lower()).strip()
        if inv_norm == norm:
            return item
        inv_tokens = {t for t in inv_norm.split() if len(t) >= 2}
        if not inv_tokens:
            continue
        overlap = len(tokens & inv_tokens)
        if overlap == 0:
            continue
        score = overlap / max(len(tokens), len(inv_tokens))
        if inv_norm in norm or norm in inv_norm:
            score += 0.35
        if score > best_score:
            best_score = score
            best_item = item

    return best_item if best_score >= 0.45 else None


def _convert_unit_if_compatible(qty: float, src_unit: str, dst_unit: str) -> tuple[float, str]:
    s = src_unit.strip().lower()
    d = dst_unit.strip().lower()
    if s == d:
        return round(qty, 3), dst_unit
    if s in ("ml", "milliliter", "mililiter") and d in ("l", "liter", "litre", "ltr"):
        return round(qty / 1000.0, 3), dst_unit
    if s in ("l", "liter", "litre", "ltr") and d in ("ml", "milliliter", "mililiter"):
        return round(qty * 1000.0, 3), dst_unit
    if s in ("g", "gr", "gram", "grams") and d in ("kg", "kilogram", "kilo"):
        return round(qty / 1000.0, 3), dst_unit
    if s in ("kg", "kilogram", "kilo") and d in ("g", "gr", "gram", "grams"):
        return round(qty * 1000.0, 3), dst_unit
    return round(qty, 3), src_unit


# ------------------------------------------------------------ 1. Scan Receipt
def enrich_receipt(
    *,
    image_bytes: bytes,
    mime_type: str,
    ocr_date: Optional[str],
    ocr_items: list[ItemBarang],
    raw_text: str,
    inventory_items: list[InventoryContextItem],
    categories: list[str],
) -> ReceiptScanResponse:
    allowed_categories = categories or DEFAULT_CATEGORIES
    today_str = date.today().isoformat()
    base_purchase_iso = _parse_iso_or_receipt_date(ocr_date) or today_str

    if is_gemini_configured():
        try:
            from google.genai import types

            prompt = (
                "You are an intelligent household inventory assistant for the OmahSaya Android app.\n"
                f"Today's date is {today_str}.\n"
                "Analyze the attached receipt image together with the local RapidOCR extraction below.\n"
                f"RapidOCR raw text:\n{raw_text or '(not available)'}\n\n"
                f"RapidOCR parsed items JSON:\n{json.dumps([i.model_dump() for i in ocr_items], ensure_ascii=False)}\n"
                f"RapidOCR detected date: {ocr_date}\n\n"
                f"Allowed categories (choose strictly one per item): {json.dumps(allowed_categories)}\n"
                f"Existing household inventory JSON:\n"
                f"{json.dumps([i.model_dump(include={'id', 'name', 'category', 'unit'}) for i in inventory_items], ensure_ascii=False)}\n\n"
                "Rules:\n"
                "1. Extract ONLY actual purchased household products (ignore store headers, addresses, cashier, subtotal, total, tax/PPN, discounts, cash/change).\n"
                "2. Keep `detected_name` close to the receipt text and expand cryptic Indonesian/English abbreviations into a clean, human-readable `normalized_name`.\n"
                "3. If a product matches an item in Existing household inventory, set `matched_item_id` to its exact `id` and align `unit` when compatible; otherwise set `matched_item_id` to null.\n"
                "4. Set `purchase_date` as ISO YYYY-MM-DD (or today if unreadable).\n"
                "5. Estimate realistic household shelf life in `estimated_expiry_days` (integer > 0) and compute `estimated_expiry_date` (YYYY-MM-DD) from `purchase_date`.\n"
                "6. `quantity` must be positive (> 0). `price` should be total line price in IDR as float or null."
            )
            contents = [
                types.Part.from_bytes(data=image_bytes, mime_type=mime_type),
                prompt,
            ]
            ai_res = _generate_structured(contents, GeminiReceiptSchema)
            if ai_res is not None:
                purchase_iso = _parse_iso_or_receipt_date(ai_res.purchase_date) or base_purchase_iso
                base_dt = date.fromisoformat(purchase_iso)
                cleaned_items: list[ScannedReceiptItem] = []
                for item in ai_res.items:
                    if item.quantity <= 0 or not item.normalized_name.strip():
                        continue
                    cat = _normalize_category(item.category, allowed_categories)
                    matched_id = _validate_matched_id(item.matched_item_id, inventory_items)
                    exp_days = item.estimated_expiry_days
                    exp_date = _parse_iso_or_receipt_date(item.estimated_expiry_date)
                    if exp_date is None and exp_days and exp_days > 0:
                        exp_date = (base_dt + timedelta(days=exp_days)).isoformat()
                    elif exp_date is None:
                        exp_days = _default_shelf_life_days(item.normalized_name, cat)
                        exp_date = (base_dt + timedelta(days=exp_days)).isoformat()
                    cleaned_items.append(
                        ScannedReceiptItem(
                            detected_name=item.detected_name.strip() or item.normalized_name.strip(),
                            normalized_name=item.normalized_name.strip(),
                            matched_item_id=matched_id,
                            quantity=round(item.quantity, 3),
                            unit=item.unit.strip() or "pcs",
                            category=cat,
                            price=item.price,
                            estimated_expiry_days=exp_days,
                            estimated_expiry_date=exp_date,
                        )
                    )
                return ReceiptScanResponse(
                    purchase_date=purchase_iso,
                    raw_text=raw_text,
                    ai_enriched=True,
                    items=cleaned_items,
                )
        except Exception as exc:
            logger.warning("Gemini receipt enrichment failed, falling back to RapidOCR heuristics: %s", exc)

    # Deterministic fallback from RapidOCR results
    base_dt = date.fromisoformat(base_purchase_iso)
    fallback_items: list[ScannedReceiptItem] = []
    for ocr_item in ocr_items:
        matched = _fuzzy_match_inventory(ocr_item.nama_barang, inventory_items)
        category = (
            _normalize_category(matched.category, allowed_categories)
            if matched
            else _infer_category_heuristic(ocr_item.nama_barang, allowed_categories)
        )
        unit = matched.unit if matched else _infer_unit_from_name(ocr_item.nama_barang)
        exp_days = _default_shelf_life_days(ocr_item.nama_barang, category)
        exp_date = (base_dt + timedelta(days=exp_days)).isoformat()
        fallback_items.append(
            ScannedReceiptItem(
                detected_name=ocr_item.nama_barang,
                normalized_name=matched.name if matched else ocr_item.nama_barang.title(),
                matched_item_id=matched.id if matched else None,
                quantity=float(max(ocr_item.jumlah_barang, 1)),
                unit=unit,
                category=category,
                price=float(ocr_item.harga_terdeteksi) if ocr_item.harga_terdeteksi else None,
                estimated_expiry_days=exp_days,
                estimated_expiry_date=exp_date,
            )
        )

    return ReceiptScanResponse(
        purchase_date=base_purchase_iso,
        raw_text=raw_text,
        ai_enriched=False,
        items=fallback_items,
    )


# ------------------------------------------------- 2. Natural Language Stock
def _fallback_parse_stock_nl(req: NaturalLanguageStockRequest) -> NaturalLanguageStockResponse:
    allowed_categories = req.categories or DEFAULT_CATEGORIES
    clauses = re.split(r"(?:\band\b|\bdan\b|,|&|;|\+)", req.text, flags=re.IGNORECASE)
    actions: list[ParsedStockActionSchema] = []
    current_type = "IN"

    out_verbs = re.compile(r"\b(use|used|pakai|dipakai|habis|masak|minum|consumed|spent|kurang|keluar)\b", re.IGNORECASE)
    in_verbs = re.compile(r"\b(buy|bought|beli|dibeli|restock|add|added|tambah|got|dapat|masuk)\b", re.IGNORECASE)
    qty_pattern = re.compile(
        r"(?P<qty>\d+(?:[.,]\d+)?)\s*(?P<unit>kg|kilo|g|gr|gram|ml|l|liter|ltr|pcs|pc|pack|packs|pouch|bottle|botol|carton|cartons|kotak|box|tray|loaf|butir|buah|item|kaleng)?\s+(?:of\s+)?(?P<name>[A-Za-z][A-Za-z0-9\s\-]{1,40})",
        re.IGNORECASE,
    )

    for raw_clause in clauses:
        clause = raw_clause.strip()
        if not clause:
            continue
        if out_verbs.search(clause):
            current_type = "OUT"
        elif in_verbs.search(clause):
            current_type = "IN"

        m = qty_pattern.search(clause)
        if not m:
            continue
        qty = float(m.group("qty").replace(",", "."))
        unit = (m.group("unit") or "pcs").lower()
        name = re.sub(r"\b(used up|habis|tadi|baru saja|just)\b", "", m.group("name"), flags=re.IGNORECASE).strip()
        if not name or qty <= 0:
            continue

        matched = _fuzzy_match_inventory(name, req.inventory_items)
        if matched:
            qty, unit = _convert_unit_if_compatible(qty, unit, matched.unit)
            cat = _normalize_category(matched.category, allowed_categories)
            display_name = matched.name
        else:
            cat = _infer_category_heuristic(name, allowed_categories)
            display_name = name.title()

        exp_date = None
        if current_type == "IN":
            exp_date = (date.today() + timedelta(days=_default_shelf_life_days(display_name, cat))).isoformat()

        actions.append(
            ParsedStockActionSchema(
                type="IN" if current_type == "IN" else "OUT",
                name=display_name,
                matched_item_id=matched.id if matched else None,
                quantity=round(qty, 3),
                unit=unit,
                category=cat,
                estimated_expiry_date=exp_date,
                note=req.text.strip(),
            )
        )

    return NaturalLanguageStockResponse(actions=actions, ai_powered=False)


def parse_stock_nl(req: NaturalLanguageStockRequest) -> NaturalLanguageStockResponse:
    allowed_categories = req.categories or DEFAULT_CATEGORIES
    today_str = date.today().isoformat()

    if is_gemini_configured():
        try:
            prompt = (
                "You are an AI stock logger for the OmahSaya household inventory Android app.\n"
                f"Today's date is {today_str}.\n"
                f"User input: \"{req.text}\"\n"
                f"Allowed categories: {json.dumps(allowed_categories)}\n"
                f"Existing inventory JSON:\n"
                f"{json.dumps([i.model_dump(include={'id', 'name', 'category', 'unit', 'quantity'}) for i in req.inventory_items], ensure_ascii=False)}\n\n"
                "Rules:\n"
                "1. Support Indonesian, English, or mixed casual sentences.\n"
                "2. Classify each item action as `IN` (buying, restocking, adding) or `OUT` (using, cooking, consuming, running out).\n"
                "3. Split compound sentences into separate actions.\n"
                "4. Match `matched_item_id` to an existing inventory item when referring to the same product. If matched, convert compatible units (e.g., 500ml -> 0.5 L, 500g -> 0.5 kg) into the matched item's `unit`!\n"
                "5. Pick `category` strictly from Allowed categories.\n"
                "6. For `IN` actions, estimate `estimated_expiry_date` as YYYY-MM-DD based on typical household shelf life; for `OUT` actions set `estimated_expiry_date` to null."
            )
            ai_res = _generate_structured(prompt, GeminiStockActionsSchema)
            if ai_res is not None:
                cleaned: list[ParsedStockActionSchema] = []
                for act in ai_res.actions:
                    if act.quantity <= 0 or not act.name.strip():
                        continue
                    matched_id = _validate_matched_id(act.matched_item_id, req.inventory_items)
                    cleaned.append(
                        ParsedStockActionSchema(
                            type=act.type,
                            name=act.name.strip(),
                            matched_item_id=matched_id,
                            quantity=round(act.quantity, 3),
                            unit=act.unit.strip() or "pcs",
                            category=_normalize_category(act.category, allowed_categories),
                            estimated_expiry_date=(
                                _parse_iso_or_receipt_date(act.estimated_expiry_date)
                                if act.type == "IN"
                                else None
                            ),
                            note=act.note or req.text.strip(),
                        )
                    )
                return NaturalLanguageStockResponse(actions=cleaned, ai_powered=True)
        except Exception as exc:
            logger.warning("Gemini stock NL parse failed, using fallback parser: %s", exc)

    return _fallback_parse_stock_nl(req)


# ---------------------------------------------------- 3. Daily Usage AI Text
def parse_usage_nl(req: UsageParseRequest) -> UsageParseResponse:
    if is_gemini_configured():
        try:
            prompt = (
                "You are a daily household consumption parser for OmahSaya.\n"
                f"User usage note: \"{req.text}\"\n"
                f"Existing inventory JSON:\n"
                f"{json.dumps([i.model_dump(include={'id', 'name', 'category', 'unit', 'quantity'}) for i in req.inventory_items], ensure_ascii=False)}\n\n"
                "Rules:\n"
                "1. Extract every item consumed or used (Indonesian, English, or mixed).\n"
                "2. Match `matched_item_id` strictly to an item in Existing inventory when referring to the same product; otherwise null.\n"
                "3. When matched, convert compatible units (e.g., 200ml -> 0.2 L, 250g -> 0.25 kg) to match the inventory item's `unit`.\n"
                "4. `used_quantity` must be > 0."
            )
            ai_res = _generate_structured(prompt, GeminiUsageItemsSchema)
            if ai_res is not None:
                cleaned = [
                    ParsedUsageItemSchema(
                        name=u.name.strip(),
                        matched_item_id=_validate_matched_id(u.matched_item_id, req.inventory_items),
                        used_quantity=round(u.used_quantity, 3),
                        unit=u.unit.strip() or "pcs",
                    )
                    for u in ai_res.items
                    if u.used_quantity > 0 and u.name.strip()
                ]
                return UsageParseResponse(items=cleaned, ai_powered=True)
        except Exception as exc:
            logger.warning("Gemini usage NL parse failed, using fallback parser: %s", exc)

    # Fallback reuses stock NL parser forced to OUT
    nl_res = _fallback_parse_stock_nl(
        NaturalLanguageStockRequest(
            text=f"use {req.text}",
            inventory_items=req.inventory_items,
        )
    )
    return UsageParseResponse(
        items=[
            ParsedUsageItemSchema(
                name=act.name,
                matched_item_id=act.matched_item_id,
                used_quantity=act.quantity,
                unit=act.unit,
            )
            for act in nl_res.actions
        ],
        ai_powered=False,
    )


# ------------------------------------------------------- 4. Suggested Restock
def _build_restock_candidates(req: RestockSuggestRequest) -> list[dict[str, Any]]:
    existing_names = {n.strip().lower() for n in req.existing_shopping_names if n.strip()}
    today = date.today()
    candidates: list[dict[str, Any]] = []

    for item in req.inventory_items:
        if item.name.strip().lower() in existing_names:
            continue

        days_obs = max(item.days_observed, 1)
        burn_rate = item.used_last_30_days / days_obs if item.used_last_30_days > 0 else 0.0
        days_left: Optional[float] = None
        if burn_rate > 0 and item.quantity > 0:
            days_left = round(item.quantity / burn_rate, 1)

        days_to_expiry: Optional[int] = None
        if item.nearest_expiry_date:
            parsed_exp = _parse_iso_or_receipt_date(item.nearest_expiry_date[:10])
            if parsed_exp:
                days_to_expiry = (date.fromisoformat(parsed_exp) - today).days

        needs_attention = (
            item.quantity <= 0
            or item.quantity <= item.minimum_stock
            or (days_left is not None and days_left <= 5.0)
            or (days_to_expiry is not None and days_to_expiry <= 3)
        )
        if not needs_attention:
            continue

        target_stock = max(item.minimum_stock * 2, item.minimum_stock + 1, burn_rate * 7)
        suggested_qty = max(1.0, round(target_stock - max(item.quantity, 0.0), 1))
        if suggested_qty >= 1:
            suggested_qty = float(round(suggested_qty))

        candidates.append(
            {
                "item_id": item.id,
                "name": item.name,
                "category": item.category,
                "quantity": item.quantity,
                "minimum_stock": item.minimum_stock,
                "unit": item.unit,
                "burn_rate_per_day": round(burn_rate, 3),
                "estimated_days_left": days_left,
                "days_to_expiry": days_to_expiry,
                "default_suggested_qty": suggested_qty,
            }
        )

    return candidates


def _fallback_suggest_restock(candidates: list[dict[str, Any]]) -> RestockSuggestResponse:
    suggestions: list[RestockSuggestionSchema] = []
    for c in candidates:
        qty = c["quantity"]
        days_left = c["estimated_days_left"]
        days_exp = c["days_to_expiry"]
        if qty <= 0:
            reason = "Out of stock"
            priority = "high"
        elif days_exp is not None and days_exp <= 0:
            reason = "Current batch expired"
            priority = "high"
        elif days_left is not None and days_left <= 3:
            d = max(1, int(round(days_left)))
            reason = f"Predicted to run out in {d} day{'s' if d != 1 else ''}"
            priority = "high"
        elif qty <= c["minimum_stock"]:
            rem = int(qty) if qty == int(qty) else qty
            reason = f"Low stock • {rem} {c['unit']} left"
            priority = "medium"
        elif days_exp is not None and days_exp <= 3:
            reason = f"Batch expiring in {days_exp} day{'s' if days_exp != 1 else ''}"
            priority = "medium"
        else:
            d = max(1, int(round(days_left or 5)))
            reason = f"Predicted to run out in {d} days"
            priority = "low"

        suggestions.append(
            RestockSuggestionSchema(
                item_id=c["item_id"],
                name=c["name"],
                reason=reason,
                suggested_quantity=c["default_suggested_qty"],
                unit=c["unit"],
                priority=priority,
            )
        )

    priority_rank = {"high": 0, "medium": 1, "low": 2}
    suggestions.sort(key=lambda s: (priority_rank[s.priority], s.name.lower()))
    return RestockSuggestResponse(suggestions=suggestions[:6], ai_powered=False)


def suggest_restock(req: RestockSuggestRequest) -> RestockSuggestResponse:
    if not req.inventory_items:
        return RestockSuggestResponse(suggestions=[], ai_powered=is_gemini_configured())

    candidates = _build_restock_candidates(req)
    if not candidates:
        return RestockSuggestResponse(suggestions=[], ai_powered=is_gemini_configured())

    if is_gemini_configured():
        try:
            prompt = (
                "You are a smart household shopping planner for OmahSaya.\n"
                "Based on the inventory items below that need attention (out of stock, low stock, "
                "high burn rate, or expiring soon), return up to 6 prioritized restock suggestions.\n"
                f"Candidate items JSON:\n{json.dumps(candidates, ensure_ascii=False)}\n\n"
                "Rules:\n"
                "1. Only suggest items from Candidate items JSON, keeping exact `item_id`, `name`, and `unit`.\n"
                "2. Write a short, clear `reason` (max 40 chars, e.g., 'Out of stock', 'Low stock • 1 box left', 'Predicted to run out in 2 days').\n"
                "3. Choose a practical household `suggested_quantity` (> 0).\n"
                "4. Set `priority` to 'high', 'medium', or 'low'."
            )
            ai_res = _generate_structured(prompt, GeminiRestockSchema)
            if ai_res is not None:
                valid_by_id = {c["item_id"]: c for c in candidates}
                cleaned: list[RestockSuggestionSchema] = []
                seen_ids: set[int] = set()
                for s in ai_res.suggestions:
                    if s.item_id not in valid_by_id or s.item_id in seen_ids:
                        continue
                    seen_ids.add(s.item_id)
                    src = valid_by_id[s.item_id]
                    cleaned.append(
                        RestockSuggestionSchema(
                            item_id=s.item_id,
                            name=src["name"],
                            reason=s.reason.strip() or "Low stock",
                            suggested_quantity=max(0.5, round(s.suggested_quantity, 2)),
                            unit=src["unit"],
                            priority=s.priority,
                        )
                    )
                if cleaned:
                    return RestockSuggestResponse(suggestions=cleaned[:6], ai_powered=True)
        except Exception as exc:
            logger.warning("Gemini restock suggestion failed, using deterministic fallback: %s", exc)

    return _fallback_suggest_restock(candidates)
