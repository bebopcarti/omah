// Data models for OmahSaya Dockerized AI & OCR Backend responses aligned with SQLite v2.

class BackendHealthStatus {
  final bool ok;
  final bool ocrReady;
  final bool geminiConfigured;
  final String geminiModel;
  final String? errorMessage;

  const BackendHealthStatus({
    required this.ok,
    this.ocrReady = false,
    this.geminiConfigured = false,
    this.geminiModel = '',
    this.errorMessage,
  });

  factory BackendHealthStatus.fromJson(Map<String, dynamic> json) =>
      BackendHealthStatus(
        ok: json['status'] == 'ok',
        ocrReady: json['ocr_ready'] as bool? ?? false,
        geminiConfigured: json['gemini_configured'] as bool? ?? false,
        geminiModel: json['gemini_model'] as String? ?? '',
      );

  factory BackendHealthStatus.error(String message) => BackendHealthStatus(
        ok: false,
        errorMessage: message,
      );
}

class ScannedReceiptItemDraft {
  final int? itemId;
  final String detectedName;
  String name;
  final int? categoryId;
  String category;
  double quantity;
  String unit;
  final double minimumStock;
  final double? price;
  DateTime? expiryDate;
  bool selected;

  ScannedReceiptItemDraft({
    this.itemId,
    required this.detectedName,
    required this.name,
    this.categoryId,
    required this.category,
    required this.quantity,
    required this.unit,
    this.minimumStock = 1.0,
    this.price,
    this.expiryDate,
    this.selected = true,
  });

  factory ScannedReceiptItemDraft.fromJson(Map<String, dynamic> json) {
    final rawName = (json['name'] as String?) ??
        (json['normalized_name'] as String?) ??
        (json['detected_name'] as String?) ??
        'Item';
    final rawExpiry =
        (json['expiry_date'] as String?) ?? (json['estimated_expiry_date'] as String?);
    return ScannedReceiptItemDraft(
      itemId: (json['item_id'] as int?) ?? (json['matched_item_id'] as int?),
      detectedName: (json['detected_name'] as String?) ?? rawName,
      name: rawName,
      categoryId: json['category_id'] as int?,
      category: (json['category'] as String?) ?? 'Essentials',
      quantity: ((json['quantity'] as num?) ?? 1).toDouble(),
      unit: (json['unit'] as String?) ?? 'pcs',
      minimumStock: ((json['minimum_stock'] as num?) ?? 1).toDouble(),
      price: (json['price'] as num?)?.toDouble(),
      expiryDate: rawExpiry != null ? DateTime.tryParse(rawExpiry) : null,
    );
  }
}

class ScannedReceiptResult {
  final DateTime? purchaseDate;
  final String rawText;
  final bool aiEnriched;
  final List<ScannedReceiptItemDraft> items;

  const ScannedReceiptResult({
    this.purchaseDate,
    required this.rawText,
    required this.aiEnriched,
    required this.items,
  });

  factory ScannedReceiptResult.fromJson(Map<String, dynamic> json) =>
      ScannedReceiptResult(
        purchaseDate: json['purchase_date'] != null
            ? DateTime.tryParse(json['purchase_date'] as String)
            : null,
        rawText: (json['raw_text'] as String?) ?? '',
        aiEnriched: json['ai_enriched'] as bool? ?? false,
        items: ((json['items'] as List<dynamic>?) ?? const [])
            .map((e) =>
                ScannedReceiptItemDraft.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class ParsedStockAction {
  final String type; // 'IN' or 'OUT'
  final int? itemId;
  final String name;
  final int? categoryId;
  final String category;
  double quantity;
  final String unit;
  final double minimumStock;
  DateTime? expiryDate;
  final String? note;
  bool selected;

  ParsedStockAction({
    required this.type,
    this.itemId,
    required this.name,
    this.categoryId,
    required this.category,
    required this.quantity,
    required this.unit,
    this.minimumStock = 1.0,
    this.expiryDate,
    this.note,
    this.selected = true,
  });

  factory ParsedStockAction.fromJson(Map<String, dynamic> json) {
    final rawExpiry =
        (json['expiry_date'] as String?) ?? (json['estimated_expiry_date'] as String?);
    return ParsedStockAction(
      type: ((json['type'] as String?) ?? 'IN').toUpperCase(),
      itemId: (json['item_id'] as int?) ?? (json['matched_item_id'] as int?),
      name: (json['name'] as String?) ?? 'Item',
      categoryId: json['category_id'] as int?,
      category: (json['category'] as String?) ?? 'Essentials',
      quantity: ((json['quantity'] as num?) ?? 1).toDouble(),
      unit: (json['unit'] as String?) ?? 'pcs',
      minimumStock: ((json['minimum_stock'] as num?) ?? 1).toDouble(),
      expiryDate: rawExpiry != null ? DateTime.tryParse(rawExpiry) : null,
      note: json['note'] as String?,
    );
  }
}

class ParsedUsageItem {
  final int? itemId;
  final String name;
  double usedQuantity;
  final String unit;
  bool selected;

  ParsedUsageItem({
    this.itemId,
    required this.name,
    required this.usedQuantity,
    required this.unit,
    this.selected = true,
  });

  factory ParsedUsageItem.fromJson(Map<String, dynamic> json) =>
      ParsedUsageItem(
        itemId: (json['item_id'] as int?) ?? (json['matched_item_id'] as int?),
        name: (json['name'] as String?) ?? 'Item',
        usedQuantity: ((json['used_quantity'] as num?) ?? 1).toDouble(),
        unit: (json['unit'] as String?) ?? 'pcs',
      );
}

class VoiceStockParseResult {
  final String transcript;
  final List<ParsedStockAction> actions;
  final bool aiPowered;

  const VoiceStockParseResult({
    required this.transcript,
    required this.actions,
    required this.aiPowered,
  });

  factory VoiceStockParseResult.fromJson(Map<String, dynamic> json) =>
      VoiceStockParseResult(
        transcript: (json['transcript'] as String?) ?? '',
        aiPowered: json['ai_powered'] as bool? ?? false,
        actions: ((json['actions'] as List<dynamic>?) ?? const [])
            .map((e) => ParsedStockAction.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class VoiceUsageParseResult {
  final String transcript;
  final List<ParsedUsageItem> items;
  final bool aiPowered;

  const VoiceUsageParseResult({
    required this.transcript,
    required this.items,
    required this.aiPowered,
  });

  factory VoiceUsageParseResult.fromJson(Map<String, dynamic> json) =>
      VoiceUsageParseResult(
        transcript: (json['transcript'] as String?) ?? '',
        aiPowered: json['ai_powered'] as bool? ?? false,
        items: ((json['items'] as List<dynamic>?) ?? const [])
            .map((e) => ParsedUsageItem.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class RestockSuggestion {
  final int itemId;
  final String name;
  final String reason;
  final double suggestedQuantity;
  final String unit;
  final String priority;

  const RestockSuggestion({
    required this.itemId,
    required this.name,
    required this.reason,
    required this.suggestedQuantity,
    required this.unit,
    this.priority = 'medium',
  });

  factory RestockSuggestion.fromJson(Map<String, dynamic> json) =>
      RestockSuggestion(
        itemId: (json['item_id'] as int?) ?? 0,
        name: (json['name'] as String?) ?? 'Item',
        reason: (json['reason'] as String?) ?? 'Low stock',
        suggestedQuantity:
            ((json['suggested_quantity'] as num?) ?? 1).toDouble(),
        unit: (json['unit'] as String?) ?? 'pcs',
        priority: (json['priority'] as String?) ?? 'medium',
      );
}
