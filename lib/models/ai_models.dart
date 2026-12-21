// Data models for OmahSaya Dockerized AI & OCR Backend responses.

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
  final String detectedName;
  String normalizedName;
  final int? matchedItemId;
  double quantity;
  String unit;
  String category;
  final double? price;
  DateTime? expiryDate;
  bool selected;

  ScannedReceiptItemDraft({
    required this.detectedName,
    required this.normalizedName,
    this.matchedItemId,
    required this.quantity,
    required this.unit,
    required this.category,
    this.price,
    this.expiryDate,
    this.selected = true,
  });

  factory ScannedReceiptItemDraft.fromJson(Map<String, dynamic> json) =>
      ScannedReceiptItemDraft(
        detectedName: (json['detected_name'] as String?) ?? '',
        normalizedName: (json['normalized_name'] as String?) ??
            (json['detected_name'] as String?) ??
            'Item',
        matchedItemId: json['matched_item_id'] as int?,
        quantity: ((json['quantity'] as num?) ?? 1).toDouble(),
        unit: (json['unit'] as String?) ?? 'pcs',
        category: (json['category'] as String?) ?? 'Essentials',
        price: (json['price'] as num?)?.toDouble(),
        expiryDate: json['estimated_expiry_date'] != null
            ? DateTime.tryParse(json['estimated_expiry_date'] as String)
            : null,
      );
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
  final String name;
  final int? matchedItemId;
  final double quantity;
  final String unit;
  final String category;
  final DateTime? expiryDate;
  final String? note;
  bool selected;

  ParsedStockAction({
    required this.type,
    required this.name,
    this.matchedItemId,
    required this.quantity,
    required this.unit,
    required this.category,
    this.expiryDate,
    this.note,
    this.selected = true,
  });

  factory ParsedStockAction.fromJson(Map<String, dynamic> json) =>
      ParsedStockAction(
        type: ((json['type'] as String?) ?? 'IN').toUpperCase(),
        name: (json['name'] as String?) ?? 'Item',
        matchedItemId: json['matched_item_id'] as int?,
        quantity: ((json['quantity'] as num?) ?? 1).toDouble(),
        unit: (json['unit'] as String?) ?? 'pcs',
        category: (json['category'] as String?) ?? 'Essentials',
        expiryDate: json['estimated_expiry_date'] != null
            ? DateTime.tryParse(json['estimated_expiry_date'] as String)
            : null,
        note: json['note'] as String?,
      );
}

class ParsedUsageItem {
  final String name;
  final int? matchedItemId;
  final double usedQuantity;
  final String unit;
  bool selected;

  ParsedUsageItem({
    required this.name,
    this.matchedItemId,
    required this.usedQuantity,
    required this.unit,
    this.selected = true,
  });

  factory ParsedUsageItem.fromJson(Map<String, dynamic> json) =>
      ParsedUsageItem(
        name: (json['name'] as String?) ?? 'Item',
        matchedItemId: json['matched_item_id'] as int?,
        usedQuantity: ((json['used_quantity'] as num?) ?? 1).toDouble(),
        unit: (json['unit'] as String?) ?? 'pcs',
      );
}

class RestockSuggestion {
  final int? itemId;
  final String name;
  final String reason;
  final double suggestedQuantity;
  final String unit;
  final String priority;

  const RestockSuggestion({
    this.itemId,
    required this.name,
    required this.reason,
    required this.suggestedQuantity,
    required this.unit,
    this.priority = 'medium',
  });

  factory RestockSuggestion.fromJson(Map<String, dynamic> json) =>
      RestockSuggestion(
        itemId: json['item_id'] as int?,
        name: (json['name'] as String?) ?? 'Item',
        reason: (json['reason'] as String?) ?? 'Low stock',
        suggestedQuantity:
            ((json['suggested_quantity'] as num?) ?? 1).toDouble(),
        unit: (json['unit'] as String?) ?? 'pcs',
        priority: (json['priority'] as String?) ?? 'medium',
      );
}
