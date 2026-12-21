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
    AppCategoryPayload,
    AppItemPayload,
    GeminiReceiptSchema,
    GeminiRestockSchema,
    GeminiStockActionsSchema,
    GeminiUsageItemsSchema,
    GeminiVoiceStockSchema,
    GeminiVoiceUsageSchema,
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
    VoiceStockParseResponse,
    VoiceUsageParseResponse,
)

logger = logging.getLogger(__name__)
T = TypeVar("T", bound=BaseModel)


def _default_app_categories() -> list[AppCategoryPayload]:
    return [
        AppCategoryPayload(id=idx + 1, name=name)
        for idx, name in enumerate(DEFAULT_CATEGORIES)
    ]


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


def _validate_item_id(
    item_id: Optional[int],
    items: list[AppItemPayload],
) -> Optional[AppItemPayload]:
    if item_id is None:
        return None
    for item in items:
        if item.id == item_id:
            return item
    return None


def _resolve_category(
    category_id: Optional[int],
    category_name: Optional[str],
    categories: list[AppCategoryPayload],
) -> AppCategoryPayload:
    cats = categories or _default_app_categories()
    if category_id is not None:
        for cat in cats:
            if cat.id == category_id:
                return cat
    if category_name:
        lowered = category_name.strip().lower()
        for cat in cats:
            if cat.name.lower() == lowered:
                return cat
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
                for cat in cats:
                    if cat.name.lower() == target.lower():
                        return cat
    for cat in cats:
        if cat.name.lower() == "essentials":
            return cat
    return cats[0]


def _parse_iso_or_receipt_date(raw: Optional[str]) -> Optional[str]:
    if not raw:
        return None
    cleaned = raw.strip()
    if len(cleaned) >= 10:
        try:
            return date.fromisoformat(cleaned[:10]).isoformat()
        except ValueError:
            pass
    for fmt in ("%d/%m/%Y", "%d-%m-%Y", "%d.%m.%Y", "%d/%m/%y", "%d-%m-%y", "%d.%m.%y"):
        try:
            return datetime.strptime(cleaned, fmt).date().isoformat()
        except ValueError:
            continue
    return None


def _infer_category_heuristic(
    name: str,
    categories: list[AppCategoryPayload],
) -> AppCategoryPayload:
    low = name.lower()
    if any(k in low for k in (
        "sabun cuci", "detergen", "deterjen", "pewangi", "pel", "sunlight",
        "rinso", "soklin", "clean", "dish", "pembersih", "wipol", "bayclin",
    )):
        return _resolve_category(None, "Cleaning", categories)
    if any(k in low for k in (
        "shampoo", "sampo", "odol", "pasta gigi", "sabun mandi", "tisu",
        "tissue", "sikat gigi", "bath", "toothpaste", "handwash", "deodoran",
    )):
        return _resolve_category(None, "Bathroom", categories)
    if any(k in low for k in (
        "minyak", "oil", "kecap", "garam", "gula", "bumbu", "tepung", "gas",
        "saus", "saos", "cook", "lada", "merica", "ketumbar", "kaldu", "royco",
        "masako", "cuka", "mentega", "margarin", "santan", "jahe", "kunyit",
    )):
        return _resolve_category(None, "Kitchen", categories)
    if any(k in low for k in (
        "susu", "milk", "telur", "egg", "beras", "rice", "roti", "bread",
        "mie", "indomie", "kopi", "teh", "air", "aqua", "ayam", "ikan",
        "sayur", "buah", "yogurt", "keju", "kol", "kubis", "wortel", "tomat",
        "bayam", "kangkung", "sawi", "brokoli", "kentang", "cabai", "cabe",
        "bawang", "tempe", "tahu", "daging", "sapi", "kambing", "apel",
        "pisang", "jeruk", "mangga", "semangka", "timun", "buncis", "jagung",
        "terong", "selada", "paprika", "jamur", "madu", "selai", "oat",
    )):
        return _resolve_category(None, "Food & Beverages", categories)
    return _resolve_category(None, "Essentials", categories)


def _default_shelf_life_days(name: str, category: str) -> int:
    low = name.lower()
    if any(k in low for k in (
        "roti", "bread", "sayur", "vegetable", "daging", "ayam", "ikan",
        "kol", "kubis", "wortel", "bayam", "kangkung", "sawi", "brokoli",
        "tomat", "tempe", "tahu", "selada", "jamur", "susu kambing", "susu segar",
    )):
        return 5
    if any(k in low for k in ("telur", "egg", "fresh milk", "pasteur", "kentang", "bawang", "apel", "jeruk")):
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
    items: list[AppItemPayload],
) -> Optional[AppItemPayload]:
    if not items:
        return None
    norm = re.sub(r"[^a-z0-9\s]", " ", name.lower()).strip()
    tokens = {t for t in norm.split() if len(t) >= 2}
    if not tokens:
        return None

    best_item: Optional[AppItemPayload] = None
    best_score = 0.0
    for item in items:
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
    items: list[AppItemPayload],
    categories: list[AppCategoryPayload],
) -> ReceiptScanResponse:
    app_categories = categories or _default_app_categories()
    today_str = date.today().isoformat()
    base_purchase_iso = _parse_iso_or_receipt_date(ocr_date) or today_str

    if is_gemini_configured():
        try:
            from google.genai import types

            prompt = (
                "You are an intelligent household inventory assistant for the OmahSaya Flutter Android app.\n"
                f"Today's date is {today_str}.\n"
                "Analyze the attached receipt image together with the local RapidOCR extraction below.\n"
                f"RapidOCR raw text:\n{raw_text or '(not available)'}\n\n"
                f"RapidOCR parsed items JSON:\n{json.dumps([i.model_dump() for i in ocr_items], ensure_ascii=False)}\n"
                f"RapidOCR detected date: {ocr_date}\n\n"
                f"App SQLite categories (choose strictly one id+name per item):\n"
                f"{json.dumps([c.model_dump() for c in app_categories], ensure_ascii=False)}\n\n"
                f"App SQLite existing items:\n"
                f"{json.dumps([i.model_dump(include={'id', 'name', 'category_id', 'category', 'unit', 'minimum_stock'}) for i in items], ensure_ascii=False)}\n\n"
                "Rules:\n"
                "1. Extract ONLY actual purchased household products (ignore store headers, addresses, cashier, subtotal, total, tax/PPN, discounts, cash/change).\n"
                "2. Keep `detected_name` close to the receipt text (for SQLite receipt_lines.detected_name) and expand Indonesian/English receipt abbreviations into a clean `name` (for SQLite items.name).\n"
                "3. If a product matches an item in App SQLite existing items, set `item_id` to its exact `id`, reuse its `name`, `category_id`, `category`, and align `unit` when compatible; otherwise set `item_id` to null.\n"
                "4. Set `purchase_date` as ISO YYYY-MM-DD (or today if unreadable).\n"
                "5. Estimate realistic household shelf life in `estimated_expiry_days` (integer > 0) and compute `expiry_date` (YYYY-MM-DD) from `purchase_date`.\n"
                "6. `quantity` must be > 0, `minimum_stock` defaults to 1.0, `price` is line total in IDR as float or null."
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
                for entry in ai_res.items:
                    if entry.quantity <= 0 or not entry.name.strip():
                        continue
                    matched = _validate_item_id(entry.item_id, items)
                    resolved_cat = _resolve_category(
                        matched.category_id if matched else entry.category_id,
                        matched.category if matched else entry.category,
                        app_categories,
                    )
                    exp_days = entry.estimated_expiry_days
                    exp_date = _parse_iso_or_receipt_date(entry.expiry_date)
                    if exp_date is None and exp_days and exp_days > 0:
                        exp_date = (base_dt + timedelta(days=exp_days)).isoformat()
                    elif exp_date is None:
                        exp_days = _default_shelf_life_days(entry.name, resolved_cat.name)
                        exp_date = (base_dt + timedelta(days=exp_days)).isoformat()

                    cleaned_items.append(
                        ScannedReceiptItem(
                            item_id=matched.id if matched else None,
                            detected_name=entry.detected_name.strip() or entry.name.strip(),
                            name=matched.name if matched else entry.name.strip(),
                            category_id=resolved_cat.id,
                            category=resolved_cat.name,
                            quantity=round(entry.quantity, 3),
                            unit=(entry.unit.strip() or (matched.unit if matched else "pcs")),
                            minimum_stock=matched.minimum_stock if matched else max(entry.minimum_stock, 1.0),
                            price=entry.price,
                            estimated_expiry_days=exp_days,
                            expiry_date=exp_date,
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
        matched = _fuzzy_match_inventory(ocr_item.nama_barang, items)
        resolved_cat = (
            _resolve_category(matched.category_id, matched.category, app_categories)
            if matched
            else _infer_category_heuristic(ocr_item.nama_barang, app_categories)
        )
        unit = matched.unit if matched else _infer_unit_from_name(ocr_item.nama_barang)
        exp_days = _default_shelf_life_days(ocr_item.nama_barang, resolved_cat.name)
        exp_date = (base_dt + timedelta(days=exp_days)).isoformat()
        fallback_items.append(
            ScannedReceiptItem(
                item_id=matched.id if matched else None,
                detected_name=ocr_item.nama_barang,
                name=matched.name if matched else ocr_item.nama_barang.title(),
                category_id=resolved_cat.id,
                category=resolved_cat.name,
                quantity=float(max(ocr_item.jumlah_barang, 1)),
                unit=unit,
                minimum_stock=matched.minimum_stock if matched else 1.0,
                price=float(ocr_item.harga_terdeteksi) if ocr_item.harga_terdeteksi else None,
                estimated_expiry_days=exp_days,
                expiry_date=exp_date,
            )
        )

    return ReceiptScanResponse(
        purchase_date=base_purchase_iso,
        raw_text=raw_text,
        ai_enriched=False,
        items=fallback_items,
    )


# ------------------------------------------------- 2. Natural Language Stock
_UNIT_ALT = (
    r"kilogram|kilo|kg|grams|gram|gr|g|ons|mililiter|milliliter|ml|liter|litre|ltr|l|"
    r"pieces|piece|pcs|pc|packs|pack|pak|pouch|bottles|bottle|botol|cartons|carton|karton|"
    r"kotak|boxes|box|trays|tray|rak|loaves|loaf|butir|buah|biji|items|item|"
    r"bungkus|bks|sachet|saset|kantong|ktg|ikat|iket|siung|batang|lembar|"
    r"rolls|roll|rol|galon|kaleng|toples|jar|tube|tub|cups|cup|gelas|sdm|sdt"
)
_UNIT_SET = set(_UNIT_ALT.split("|"))

_LEADING_NOISE_RE = re.compile(
    r"^(?:baru\s+saja|baru|just|sudah|udah|telah|tolong|please|habis\s+masak|finished\s+cooking|"
    r"buy|bought|beli|dibeli|restock|add|added|tambah|get|got|dapat|masuk|"
    r"use|used|using|consume|consumed|finish|finished|pakai|dipakai|terpakai|habis|masak|minum|kurang|keluar|"
    r"also|juga|lagi|dengan|with|sekitar|about|\+|\-|\s)+",
    re.IGNORECASE,
)
_TRAILING_NOISE_RE = re.compile(
    r"(?:\b(?:used\s+up|habis|terpakai|dipakai|tadi|baru\s+saja|just|aja|saja|dong|ya)\b|\s)+$",
    re.IGNORECASE,
)


def _extract_clause_item(clause: str) -> Optional[tuple[str, float, str]]:
    """Extract (name, qty, unit) supporting both '<name> <qty> [unit]' and '<qty> [unit] [of] <name>'."""
    cleaned = _LEADING_NOISE_RE.sub("", clause.strip())
    cleaned = _TRAILING_NOISE_RE.sub("", cleaned).strip()
    if not cleaned:
        return None

    # Pattern 1: Quantity FIRST -> "2 cartons of milk", "500ml cooking oil", "1 kg wortel"
    qty_first = re.match(
        rf"^(?P<qty>\d+(?:[.,]\d+)?)\s*(?:(?P<unit>{_UNIT_ALT})\b)?\s*(?:of\s+)?(?P<name>[A-Za-z][A-Za-z0-9\s\-]{{0,50}})$",
        cleaned,
        re.IGNORECASE,
    )
    if qty_first:
        cand_name = _TRAILING_NOISE_RE.sub("", qty_first.group("name")).strip()
        cand_unit = (qty_first.group("unit") or "").lower()
        # Only accept if cand_name isn't itself just a unit word
        if cand_name and cand_name.lower() not in _UNIT_SET:
            return (
                cand_name,
                float(qty_first.group("qty").replace(",", ".")),
                cand_unit or "pcs",
            )

    # Pattern 2: Item name FIRST -> "susu kambing 1 kantong", "kol merah 1 pcs", "wortel 1 kg", "telur 6"
    item_first = re.match(
        rf"^(?P<name>[A-Za-z][A-Za-z0-9\s\-]{{0,50}}?)\s+(?P<qty>\d+(?:[.,]\d+)?)\s*(?:(?P<unit>{_UNIT_ALT})\b)?$",
        cleaned,
        re.IGNORECASE,
    )
    if item_first:
        cand_name = _LEADING_NOISE_RE.sub("", item_first.group("name")).strip()
        cand_name = _TRAILING_NOISE_RE.sub("", cand_name).strip()
        cand_unit = (item_first.group("unit") or "pcs").lower()
        if cand_name and cand_name.lower() not in _UNIT_SET:
            return (
                cand_name,
                float(item_first.group("qty").replace(",", ".")),
                cand_unit,
            )

    # Pattern 3: Embedded "<qty> <unit>" inside a sentence -> "masak pakai 3 butir telur"
    embedded_qty_first = re.search(
        rf"(?P<qty>\d+(?:[.,]\d+)?)\s*(?P<unit>{_UNIT_ALT})\b\s+(?:of\s+)?(?P<name>[A-Za-z][A-Za-z0-9\s\-]{{1,40}})",
        cleaned,
        re.IGNORECASE,
    )
    if embedded_qty_first:
        cand_name = _TRAILING_NOISE_RE.sub("", embedded_qty_first.group("name")).strip()
        if cand_name and cand_name.lower() not in _UNIT_SET:
            return (
                cand_name,
                float(embedded_qty_first.group("qty").replace(",", ".")),
                embedded_qty_first.group("unit").lower(),
            )

    return None


def _fallback_parse_stock_nl(req: NaturalLanguageStockRequest) -> NaturalLanguageStockResponse:
    app_categories = req.categories or _default_app_categories()
    clauses = re.split(r"(?:\band\b|\bdan\b|,|&|;|\+|\n)", req.text, flags=re.IGNORECASE)
    actions: list[ParsedStockActionSchema] = []
    current_type = "IN"

    out_verbs = re.compile(r"\b(use|used|using|consume|consumed|finish|finished|pakai|dipakai|terpakai|habis|masak|minum|kurang|keluar)\b", re.IGNORECASE)
    in_verbs = re.compile(r"\b(buy|bought|beli|dibeli|restock|add|added|tambah|get|got|dapat|masuk)\b", re.IGNORECASE)

    for raw_clause in clauses:
        clause = raw_clause.strip()
        if not clause:
            continue
        if out_verbs.search(clause):
            current_type = "OUT"
        elif in_verbs.search(clause):
            current_type = "IN"

        extracted = _extract_clause_item(clause)
        if not extracted:
            continue
        name, qty, unit = extracted
        if not name or qty <= 0:
            continue

        matched = _fuzzy_match_inventory(name, req.items)
        if matched:
            qty, unit = _convert_unit_if_compatible(qty, unit, matched.unit)
            resolved_cat = _resolve_category(matched.category_id, matched.category, app_categories)
            display_name = matched.name
            if current_type == "OUT":
                if matched.quantity <= 0:
                    continue
                qty = round(min(qty, matched.quantity), 3)
        else:
            resolved_cat = _infer_category_heuristic(name, app_categories)
            display_name = name.title()

        exp_date = None
        if current_type == "IN":
            exp_date = (date.today() + timedelta(days=_default_shelf_life_days(display_name, resolved_cat.name))).isoformat()

        actions.append(
            ParsedStockActionSchema(
                type="IN" if current_type == "IN" else "OUT",
                item_id=matched.id if matched else None,
                name=display_name,
                category_id=resolved_cat.id,
                category=resolved_cat.name,
                quantity=round(qty, 3),
                unit=unit,
                minimum_stock=matched.minimum_stock if matched else 1.0,
                expiry_date=exp_date,
                note=req.text.strip(),
            )
        )

    return NaturalLanguageStockResponse(actions=actions, ai_powered=False)


def parse_stock_nl(req: NaturalLanguageStockRequest) -> NaturalLanguageStockResponse:
    app_categories = req.categories or _default_app_categories()
    today_str = date.today().isoformat()

    if is_gemini_configured():
        try:
            prompt = (
                "You are an AI stock logger for the OmahSaya Flutter household inventory app.\n"
                f"Today's date is {today_str}.\n"
                f"User input: \"{req.text}\"\n"
                f"App SQLite categories:\n{json.dumps([c.model_dump() for c in app_categories], ensure_ascii=False)}\n"
                f"App SQLite existing items:\n"
                f"{json.dumps([i.model_dump(include={'id', 'name', 'category_id', 'category', 'unit', 'quantity', 'minimum_stock'}) for i in req.items], ensure_ascii=False)}\n\n"
                "Rules:\n"
                "1. Support Indonesian, English, or mixed casual sentences.\n"
                "2. Classify each action as `IN` (buying/restocking/adding) or `OUT` (using/cooking/consuming/running out).\n"
                "3. Split compound sentences into separate actions.\n"
                "4. Match `item_id` to an existing item in App SQLite existing items when referring to the same product. If matched, reuse its `name`, `category_id`, `category`, and convert compatible units (e.g., 500ml -> 0.5 L/liter, 500g -> 0.5 kg) into the item's `unit`!\n"
                "5. For new `IN` items not in existing items, set `item_id` to null and choose `category_id` + `category` strictly from App SQLite categories.\n"
                "6. For `IN` actions, estimate `expiry_date` (YYYY-MM-DD); for `OUT` actions set `expiry_date` to null."
            )
            ai_res = _generate_structured(prompt, GeminiStockActionsSchema)
            if ai_res is not None:
                cleaned: list[ParsedStockActionSchema] = []
                for act in ai_res.actions:
                    if act.quantity <= 0 or not act.name.strip():
                        continue
                    matched = _validate_item_id(act.item_id, req.items)
                    resolved_cat = _resolve_category(
                        matched.category_id if matched else act.category_id,
                        matched.category if matched else act.category,
                        app_categories,
                    )
                    qty = round(act.quantity, 3)
                    if act.type == "OUT" and matched is not None and matched.quantity > 0:
                        qty = round(min(qty, matched.quantity), 3)
                    cleaned.append(
                        ParsedStockActionSchema(
                            type=act.type,
                            item_id=matched.id if matched else None,
                            name=matched.name if matched else act.name.strip(),
                            category_id=resolved_cat.id,
                            category=resolved_cat.name,
                            quantity=qty,
                            unit=(matched.unit if matched else act.unit.strip() or "pcs"),
                            minimum_stock=matched.minimum_stock if matched else max(act.minimum_stock, 1.0),
                            expiry_date=(
                                _parse_iso_or_receipt_date(act.expiry_date)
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
    available = [i for i in req.available_items if i.quantity > 0]
    if not available:
        return UsageParseResponse(items=[], ai_powered=is_gemini_configured())

    if is_gemini_configured():
        try:
            prompt = (
                "You are a daily household consumption parser for the OmahSaya Flutter app.\n"
                f"User usage note: \"{req.text}\"\n"
                f"Available items in app SQLite inventory (quantity > 0):\n"
                f"{json.dumps([i.model_dump(include={'id', 'name', 'category', 'unit', 'quantity'}) for i in available], ensure_ascii=False)}\n\n"
                "Rules:\n"
                "1. Extract every consumed/used item (Indonesian, English, or mixed) that matches an item in Available items.\n"
                "2. Set `item_id` strictly to the matching item's `id`, `name` to its exact `name`, and `unit` to its exact `unit`.\n"
                "3. Convert compatible units (e.g., 200ml -> 0.2 L/liter, 250g/gr -> 0.25 kg) to match the item's `unit`.\n"
                "4. `used_quantity` must be > 0 and <= the item's available `quantity`."
            )
            ai_res = _generate_structured(prompt, GeminiUsageItemsSchema)
            if ai_res is not None:
                cleaned: list[ParsedUsageItemSchema] = []
                for u in ai_res.items:
                    matched = _validate_item_id(u.item_id, available)
                    if matched is None or u.used_quantity <= 0:
                        continue
                    capped = round(min(u.used_quantity, matched.quantity), 3)
                    if capped <= 0:
                        continue
                    cleaned.append(
                        ParsedUsageItemSchema(
                            item_id=matched.id,
                            name=matched.name,
                            used_quantity=capped,
                            unit=matched.unit,
                        )
                    )
                return UsageParseResponse(items=cleaned, ai_powered=True)
        except Exception as exc:
            logger.warning("Gemini usage NL parse failed, using fallback parser: %s", exc)

    nl_res = _fallback_parse_stock_nl(
        NaturalLanguageStockRequest(
            text=f"use {req.text}",
            items=available,
        )
    )
    return UsageParseResponse(
        items=[
            ParsedUsageItemSchema(
                item_id=act.item_id,
                name=act.name,
                used_quantity=act.quantity,
                unit=act.unit,
            )
            for act in nl_res.actions
            if act.item_id is not None
        ],
        ai_powered=False,
    )


# --------------------------------------------------------- 3b. Voice Logging
def parse_stock_voice(
    *,
    audio_bytes: bytes,
    mime_type: str,
    items: list[AppItemPayload],
    categories: list[AppCategoryPayload],
) -> VoiceStockParseResponse:
    """Transcribe audio + parse IN/OUT stock actions via Gemini multimodal."""
    app_categories = categories or _default_app_categories()
    today_str = date.today().isoformat()

    if not is_gemini_configured():
        return VoiceStockParseResponse(transcript="", actions=[], ai_powered=False)

    try:
        from google.genai import types

        prompt = (
            "You are a voice-based AI stock logger for the OmahSaya Flutter household inventory app.\n"
            f"Today's date is {today_str}.\n"
            "Listen carefully to the attached audio (Indonesian, English, or mixed casual speech).\n"
            f"App SQLite categories:\n{json.dumps([c.model_dump() for c in app_categories], ensure_ascii=False)}\n"
            f"App SQLite existing items:\n"
            f"{json.dumps([i.model_dump(include={'id', 'name', 'category_id', 'category', 'unit', 'quantity', 'minimum_stock'}) for i in items], ensure_ascii=False)}\n\n"
            "Rules:\n"
            "1. Put the exact transcription of what the user said into `transcript`.\n"
            "2. Classify each action as `IN` (buying/restocking/adding) or `OUT` (using/cooking/consuming/running out).\n"
            "3. Convert spoken numbers (e.g., 'dua' -> 2, 'setengah' -> 0.5, 'seperempat' -> 0.25).\n"
            "4. Split compound sentences into separate actions.\n"
            "5. Match `item_id` to an existing item when referring to the same product. If matched, reuse its `name`, `category_id`, `category`, and convert compatible units (e.g., 500ml -> 0.5 L/liter, 500g -> 0.5 kg) into the item's `unit`.\n"
            "6. For new `IN` items not in existing items, set `item_id` to null and choose `category_id` + `category` strictly from App SQLite categories.\n"
            "7. For `IN` actions, estimate `expiry_date` (YYYY-MM-DD); for `OUT` actions set `expiry_date` to null.\n"
            "8. If the audio is silent or unintelligible, return empty `actions` and an empty or best-effort `transcript`."
        )
        contents = [
            types.Part.from_bytes(data=audio_bytes, mime_type=mime_type),
            prompt,
        ]
        ai_res = _generate_structured(contents, GeminiVoiceStockSchema)
        if ai_res is not None:
            transcript = (ai_res.transcript or "").strip()
            cleaned: list[ParsedStockActionSchema] = []
            for act in ai_res.actions:
                if act.quantity <= 0 or not act.name.strip():
                    continue
                matched = _validate_item_id(act.item_id, items)
                resolved_cat = _resolve_category(
                    matched.category_id if matched else act.category_id,
                    matched.category if matched else act.category,
                    app_categories,
                )
                qty = round(act.quantity, 3)
                if act.type == "OUT" and matched is not None and matched.quantity > 0:
                    qty = round(min(qty, matched.quantity), 3)
                cleaned.append(
                    ParsedStockActionSchema(
                        type=act.type,
                        item_id=matched.id if matched else None,
                        name=matched.name if matched else act.name.strip(),
                        category_id=resolved_cat.id,
                        category=resolved_cat.name,
                        quantity=qty,
                        unit=(matched.unit if matched else act.unit.strip() or "pcs"),
                        minimum_stock=matched.minimum_stock if matched else max(act.minimum_stock, 1.0),
                        expiry_date=(
                            _parse_iso_or_receipt_date(act.expiry_date)
                            if act.type == "IN"
                            else None
                        ),
                        note=act.note or transcript,
                    )
                )
            return VoiceStockParseResponse(
                transcript=transcript,
                actions=cleaned,
                ai_powered=True,
            )
    except Exception as exc:
        logger.warning("Gemini voice stock parse failed: %s", exc)

    return VoiceStockParseResponse(transcript="", actions=[], ai_powered=False)


def parse_usage_voice(
    *,
    audio_bytes: bytes,
    mime_type: str,
    available_items: list[AppItemPayload],
) -> VoiceUsageParseResponse:
    """Transcribe audio + parse daily OUT consumption items via Gemini multimodal."""
    available = [i for i in available_items if i.quantity > 0]
    if not available:
        return VoiceUsageParseResponse(
            transcript="",
            items=[],
            ai_powered=is_gemini_configured(),
        )

    if not is_gemini_configured():
        return VoiceUsageParseResponse(transcript="", items=[], ai_powered=False)

    try:
        from google.genai import types

        prompt = (
            "You are a voice-based daily household consumption parser for the OmahSaya Flutter app.\n"
            "Listen carefully to the attached audio (Indonesian, English, or mixed casual speech).\n"
            f"Available items in app SQLite inventory (quantity > 0):\n"
            f"{json.dumps([i.model_dump(include={'id', 'name', 'category', 'unit', 'quantity'}) for i in available], ensure_ascii=False)}\n\n"
            "Rules:\n"
            "1. Put the exact transcription of what the user said into `transcript`.\n"
            "2. Extract every consumed/used item that matches an item in Available items.\n"
            "3. Convert spoken numbers (e.g., 'dua' -> 2, 'setengah' -> 0.5, 'seperempat' -> 0.25).\n"
            "4. Set `item_id` strictly to the matching item's `id`, `name` to its exact `name`, and `unit` to its exact `unit`.\n"
            "5. Convert compatible units (e.g., 200ml -> 0.2 L/liter, 250g/gr -> 0.25 kg) to match the item's `unit`.\n"
            "6. `used_quantity` must be > 0 and <= the item's available `quantity`."
        )
        contents = [
            types.Part.from_bytes(data=audio_bytes, mime_type=mime_type),
            prompt,
        ]
        ai_res = _generate_structured(contents, GeminiVoiceUsageSchema)
        if ai_res is not None:
            transcript = (ai_res.transcript or "").strip()
            cleaned: list[ParsedUsageItemSchema] = []
            for u in ai_res.items:
                matched = _validate_item_id(u.item_id, available)
                if matched is None or u.used_quantity <= 0:
                    continue
                capped = round(min(u.used_quantity, matched.quantity), 3)
                if capped <= 0:
                    continue
                cleaned.append(
                    ParsedUsageItemSchema(
                        item_id=matched.id,
                        name=matched.name,
                        used_quantity=capped,
                        unit=matched.unit,
                    )
                )
            return VoiceUsageParseResponse(
                transcript=transcript,
                items=cleaned,
                ai_powered=True,
            )
    except Exception as exc:
        logger.warning("Gemini voice usage parse failed: %s", exc)

    return VoiceUsageParseResponse(transcript="", items=[], ai_powered=False)


# ------------------------------------------------------- 4. Suggested Restock
def _build_restock_candidates(req: RestockSuggestRequest) -> list[dict[str, Any]]:
    pending_ids = {
        s.item_id for s in req.shopping_list if not s.is_purchased and s.item_id is not None
    }
    pending_names = {
        s.name.strip().lower() for s in req.shopping_list if not s.is_purchased and s.name.strip()
    }
    usage_by_item = {u.item_id: u for u in req.usage_stats}

    earliest_exp_by_item: dict[int, date] = {}
    for batch in req.expiring_batches:
        if batch.quantity_remaining <= 0 or not batch.expiry_date:
            continue
        parsed = _parse_iso_or_receipt_date(batch.expiry_date)
        if not parsed:
            continue
        dt = date.fromisoformat(parsed)
        prev = earliest_exp_by_item.get(batch.item_id)
        if prev is None or dt < prev:
            earliest_exp_by_item[batch.item_id] = dt

    today = date.today()
    candidates: list[dict[str, Any]] = []

    for item in req.items:
        if item.id in pending_ids or item.name.strip().lower() in pending_names:
            continue

        stat = usage_by_item.get(item.id)
        used_30d = stat.used_last_30_days if stat else 0.0
        days_obs = max(stat.days_observed, 1) if stat else 30
        burn_rate = used_30d / days_obs if used_30d > 0 else 0.0
        days_left: Optional[float] = None
        if burn_rate > 0 and item.quantity > 0:
            days_left = round(item.quantity / burn_rate, 1)

        exp_dt = earliest_exp_by_item.get(item.id)
        if exp_dt is None and item.nearest_expiry_date:
            parsed = _parse_iso_or_receipt_date(item.nearest_expiry_date)
            if parsed:
                exp_dt = date.fromisoformat(parsed)
        days_to_expiry = (exp_dt - today).days if exp_dt is not None else None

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
            reason = (
                "Expiring today • restock fresh"
                if days_exp == 0
                else f"Expiring in {days_exp}d • restock fresh"
            )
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
    if not req.items:
        return RestockSuggestResponse(suggestions=[], ai_powered=is_gemini_configured())

    candidates = _build_restock_candidates(req)
    if not candidates:
        return RestockSuggestResponse(suggestions=[], ai_powered=is_gemini_configured())

    if is_gemini_configured():
        try:
            prompt = (
                "You are a smart household shopping planner for the OmahSaya Flutter app.\n"
                "Based on the app SQLite inventory items needing attention (out of stock, low stock, "
                "30-day OUT transaction burn rate, or FEFO batches expiring soon), return up to 6 prioritized restock suggestions.\n"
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