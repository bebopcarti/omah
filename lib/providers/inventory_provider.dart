import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';

import '../database/database_helper.dart';
import '../models/ai_models.dart';
import '../models/item.dart';
import '../models/receipt.dart';
import '../models/receipt_line.dart';
import '../models/shopping_item.dart';
import '../models/stock_batch.dart';
import '../models/stock_transaction.dart';
import '../services/ai_api_service.dart';
import '../services/stock_service.dart';

/// Penghubung antara UI, database SQLite v2, dan backend AI/OCR Docker.
class InventoryProvider extends ChangeNotifier {
  static const String _backendUrlKey = 'backend_url';
  static const String _cameraNameKey = 'camera_name';

  final DatabaseHelper _db;
  final AiApiService _aiService;

  InventoryProvider({
    DatabaseHelper? db,
    AiApiService? aiService,
  })  : _db = db ?? DatabaseHelper.instance,
        _aiService = aiService ?? AiApiService();

  List<Item> _items = [];
  List<ItemCategory> _categories = [];
  List<StockTransaction> _transactions = [];
  List<ShoppingItem> _shoppingItems = [];

  String _searchQuery = '';
  int? _selectedCategoryId; // null = All
  bool _isLoading = true;

  // AI & Backend state
  String _backendUrl = AiApiService.defaultBaseUrl;
  List<RestockSuggestion> _restockSuggestions = [];
  bool _isLoadingSuggestions = false;
  String? _suggestionsError;

  // Camera selection state (Android & Chrome Web)
  List<CameraDescription> _availableCameras = [];
  String? _selectedCameraName;
  bool _isLoadingCameras = false;
  String? _cameraError;

  // ------------------------------------------------------------------ Getters

  bool get isLoading => _isLoading;
  List<Item> get items => List.unmodifiable(_items);
  List<ItemCategory> get categories => List.unmodifiable(_categories);
  List<StockTransaction> get transactions => List.unmodifiable(_transactions);
  List<ShoppingItem> get shoppingItems => List.unmodifiable(_shoppingItems);
  String get searchQuery => _searchQuery;
  int? get selectedCategoryId => _selectedCategoryId;

  String get backendUrl => _backendUrl;
  List<RestockSuggestion> get restockSuggestions =>
      List.unmodifiable(_restockSuggestions);
  bool get isLoadingSuggestions => _isLoadingSuggestions;
  String? get suggestionsError => _suggestionsError;

  List<CameraDescription> get cameras => List.unmodifiable(_availableCameras);
  String? get selectedCameraName => _selectedCameraName;
  bool get isLoadingCameras => _isLoadingCameras;
  String? get cameraError => _cameraError;

  CameraDescription? get selectedCamera {
    if (_availableCameras.isEmpty) return null;
    if (_selectedCameraName != null) {
      for (final cam in _availableCameras) {
        if (cam.name == _selectedCameraName) return cam;
      }
    }
    for (final cam in _availableCameras) {
      if (cam.lensDirection == CameraLensDirection.back) return cam;
    }
    return _availableCameras.first;
  }

  /// Search dan Category Filter bekerja bersamaan.
  List<Item> get filteredItems {
    final query = _searchQuery.trim().toLowerCase();
    return _items.where((item) {
      final matchCategory =
          _selectedCategoryId == null || item.categoryId == _selectedCategoryId;
      final matchSearch =
          query.isEmpty || item.name.toLowerCase().contains(query);
      return matchCategory && matchSearch;
    }).toList();
  }

  // Dashboard: total = jumlah JENIS barang, bukan penjumlahan kuantitas.
  int get totalItems => _items.length;
  int get availableCount =>
      _items.where((i) => i.status == StockService.available).length;
  int get lowStockCount =>
      _items.where((i) => i.status == StockService.lowStock).length;
  int get outOfStockCount =>
      _items.where((i) => i.status == StockService.outOfStock).length;

  /// Barang yang membutuhkan perhatian (Out of Stock tampil lebih dulu).
  List<Item> get needsAttention {
    final list =
        _items.where((i) => i.status != StockService.available).toList();
    list.sort((a, b) {
      final aOut = a.status == StockService.outOfStock ? 0 : 1;
      final bOut = b.status == StockService.outOfStock ? 0 : 1;
      if (aOut != bOut) return aOut.compareTo(bOut);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  List<StockTransaction> recentActivity([int limit = 5]) =>
      _transactions.take(limit).toList();

  List<ShoppingItem> get pendingShopping =>
      _shoppingItems.where((s) => !s.isPurchased).toList();
  List<ShoppingItem> get purchasedShopping =>
      _shoppingItems.where((s) => s.isPurchased).toList();

  bool isInShoppingList(int? itemId) =>
      itemId != null &&
      _shoppingItems.any((s) => s.itemId == itemId && !s.isPurchased);

  // ------------------------------------------------------------------ Loading

  Future<void> load() async {
    _isLoading = true;
    notifyListeners();
    try {
      final savedUrl = await _db.getSetting(_backendUrlKey);
      if (savedUrl != null && savedUrl.trim().isNotEmpty) {
        _backendUrl = AiApiService.normalizeBaseUrl(savedUrl);
      }
      final savedCamera = await _db.getSetting(_cameraNameKey);
      if (savedCamera != null && savedCamera.trim().isNotEmpty) {
        _selectedCameraName = savedCamera.trim();
      }
      _categories = await _db.getCategories();
      await _reload();
      _restockSuggestions = await _computeLocalRestockFallback();
      notifyListeners();
      unawaited(refreshRestockSuggestions());
    } catch (e, st) {
      debugPrint('Failed to load database: $e\n$st');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _reload() async {
    _items = await _db.getItems();
    _transactions = await _db.getTransactions();
    _shoppingItems = await _db.getShoppingItems();
    notifyListeners();
  }

  // ---------------------------------------------------------- Backend Config

  Future<void> setBackendUrl(String url) async {
    final normalized = AiApiService.normalizeBaseUrl(url);
    _backendUrl = normalized;
    await _db.setSetting(_backendUrlKey, normalized);
    notifyListeners();
    unawaited(refreshRestockSuggestions());
  }

  Future<BackendHealthStatus> testBackendConnection([String? candidateUrl]) =>
      _aiService.checkHealth(candidateUrl ?? _backendUrl);

  // ----------------------------------------------------------- Camera Config

  Future<List<CameraDescription>> refreshCameras() async {
    _isLoadingCameras = true;
    _cameraError = null;
    notifyListeners();
    try {
      final found = await availableCameras();
      _availableCameras = found;
      if (found.isNotEmpty) {
        final hasSelected = _selectedCameraName != null &&
            found.any((c) => c.name == _selectedCameraName);
        if (!hasSelected) {
          final preferred = found.firstWhere(
            (c) => c.lensDirection == CameraLensDirection.back,
            orElse: () => found.first,
          );
          _selectedCameraName = preferred.name;
        }
      }
    } catch (e) {
      _cameraError = 'Unable to access cameras: $e';
    } finally {
      _isLoadingCameras = false;
      notifyListeners();
    }
    return _availableCameras;
  }

  Future<void> setSelectedCamera(String cameraName) async {
    final trimmed = cameraName.trim();
    if (trimmed.isEmpty) return;
    _selectedCameraName = trimmed;
    await _db.setSetting(_cameraNameKey, trimmed);
    notifyListeners();
  }

  // ----------------------------------------------------------- Helper Match

  ItemCategory resolveCategory({int? categoryId, String? categoryName}) {
    if (_categories.isEmpty) {
      return const ItemCategory(id: 1, name: 'Essentials');
    }
    if (categoryId != null) {
      for (final c in _categories) {
        if (c.id == categoryId) return c;
      }
    }
    if (categoryName != null && categoryName.trim().isNotEmpty) {
      final lowered = categoryName.trim().toLowerCase();
      for (final c in _categories) {
        if (c.name.toLowerCase() == lowered) return c;
      }
      const aliases = <String, String>{
        'food': 'Food & Beverages',
        'dairy': 'Food & Beverages',
        'grain': 'Food & Beverages',
        'beverage': 'Food & Beverages',
        'protein': 'Food & Beverages',
        'pantry': 'Food & Beverages',
        'cook': 'Kitchen',
        'kitchen': 'Kitchen',
        'clean': 'Cleaning',
        'laundry': 'Cleaning',
        'bath': 'Bathroom',
        'toilet': 'Bathroom',
      };
      for (final entry in aliases.entries) {
        if (lowered.contains(entry.key)) {
          for (final c in _categories) {
            if (c.name.toLowerCase() == entry.value.toLowerCase()) return c;
          }
        }
      }
    }
    for (final c in _categories) {
      if (c.name.toLowerCase() == 'essentials') return c;
    }
    return _categories.first;
  }

  Item? findMatchingItem({int? itemId, required String name}) {
    if (itemId != null) {
      for (final i in _items) {
        if (i.id == itemId) return i;
      }
    }
    final target = name.trim().toLowerCase();
    for (final i in _items) {
      if (i.name.trim().toLowerCase() == target) return i;
    }
    return null;
  }

  // ------------------------------------------------------------ Search/Filter

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  void setCategory(int? categoryId) {
    _selectedCategoryId = categoryId;
    notifyListeners();
  }

  // -------------------------------------------------------------------- Items

  Future<void> addItem({
    required String name,
    required int categoryId,
    required double quantity,
    required String unit,
    required double minimumStock,
    DateTime? expiryDate,
    String source = StockTransaction.sourceManual,
    String? note,
  }) async {
    final category = resolveCategory(categoryId: categoryId);
    await _db.insertItem(
      Item(
        name: name.trim(),
        categoryId: category.id,
        category: category.name,
        quantity: quantity,
        unit: unit.trim(),
        minimumStock: minimumStock,
      ),
      expiryDate: expiryDate,
      source: source,
      note: note,
    );
    await _reload();
    unawaited(refreshRestockSuggestions());
  }

  Future<void> updateItem(Item item) async {
    await _db.updateItem(item);
    await _reload();
  }

  Future<void> deleteItem(Item item) async {
    if (item.id == null) return;
    await _db.archiveItem(item.id!);
    await _reload();
    unawaited(refreshRestockSuggestions());
  }

  /// Quick Stock Adjustment (mendukung FEFO & sumber transaksi).
  /// Mengembalikan pesan error atau null jika sukses.
  Future<String?> adjustStock({
    required Item item,
    required String type,
    required double? change,
    DateTime? expiryDate,
    String source = StockTransaction.sourceManual,
    String? note,
  }) async {
    final error = StockService.validateStockAdjustment(
      current: item.quantity,
      change: change,
      type: type,
    );
    if (error != null) return error;

    await _db.adjustStock(
      itemId: item.id!,
      type: type,
      change: change!,
      expiryDate: expiryDate,
      source: source,
      note: note,
    );
    await _reload();
    unawaited(refreshRestockSuggestions());
    return null;
  }

  // --------------------------------------------------------- Batches & Radar

  Future<List<StockBatch>> getItemBatches(int itemId) =>
      _db.getBatchesByItem(itemId);

  Future<List<StockBatch>> getExpiringBatches({int withinDays = 7}) =>
      _db.getExpiringBatches(withinDays: withinDays);

  Future<List<StockTransaction>> getOutTransactionsForRadar(
    int itemId, {
    int days = 30,
  }) =>
      _db.getOutTransactionsByItem(itemId, days: days);

  // ----------------------------------------------------------------- Shopping

  /// Menambahkan barang Inventory ke Shopping List.
  /// Return false jika sudah ada di daftar (belum dibeli).
  Future<bool> addToShoppingList(Item item) async {
    if (isInShoppingList(item.id)) return false;
    final suggested = item.minimumStock - item.quantity;
    final quantity = suggested > 0 ? suggested : 1.0;
    await _db.insertShoppingItem(ShoppingItem(
      itemId: item.id,
      name: item.name,
      quantity: double.parse(quantity.toStringAsFixed(3)),
      unit: item.unit,
    ));
    _restockSuggestions.removeWhere((s) => s.itemId == item.id);
    await _reload();
    return true;
  }

  Future<void> addCustomShoppingItem({
    required String name,
    required double quantity,
    required String unit,
  }) async {
    await _db.insertShoppingItem(ShoppingItem(
      name: name.trim(),
      quantity: quantity,
      unit: unit.trim(),
    ));
    await _reload();
  }

  Future<void> updateShoppingQuantity(
      ShoppingItem item, double quantity) async {
    await _db.updateShoppingQuantity(item.id!, quantity);
    await _reload();
  }

  Future<void> removeShoppingItem(ShoppingItem item) async {
    await _db.deleteShoppingItem(item.id!);
    await _reload();
  }

  Future<void> clearPurchased() async {
    await _db.clearPurchasedShoppingItems();
    await _reload();
  }

  Future<void> purchaseShoppingItem(
    ShoppingItem item,
    double quantity, {
    DateTime? expiryDate,
    bool syncToInventory = true,
  }) async {
    final defaultCat = resolveCategory();
    await _db.purchaseShoppingItem(
      item,
      quantity,
      expiryDate: expiryDate,
      syncToInventory: syncToInventory,
      defaultCategoryId: defaultCat.id,
    );
    await _reload();
    unawaited(refreshRestockSuggestions());
  }

  // ------------------------------------------------------- AI Feature 1: OCR

  Future<ScannedReceiptResult> scanReceiptImage(
    Uint8List imageBytes, {
    required String fileName,
  }) =>
      _aiService.scanReceipt(
        baseUrl: _backendUrl,
        imageBytes: imageBytes,
        fileName: fileName,
        items: _items,
        categories: _categories,
      );

  Future<int> saveScannedReceipt({
    required Receipt receipt,
    required List<ReceiptLine> lines,
    List<DateTime?>? expiryDates,
  }) async {
    final receiptId = await _db.saveReceiptWithLines(
      receipt: receipt,
      lines: lines,
      expiryDates: expiryDates,
    );
    await _reload();
    unawaited(refreshRestockSuggestions());
    return receiptId;
  }

  /// Resolves/creates items and saves receipt lines + batches + transactions.
  Future<int> confirmScannedReceipt({
    DateTime? purchaseDate,
    required List<ScannedReceiptItemDraft> selectedItems,
  }) async {
    final lines = <ReceiptLine>[];
    final expiryDates = <DateTime?>[];

    for (final draft in selectedItems) {
      if (!draft.selected || draft.quantity <= 0) continue;

      final existing = findMatchingItem(
        itemId: draft.itemId,
        name: draft.name,
      );

      int itemId;
      if (existing?.id != null) {
        itemId = existing!.id!;
      } else {
        final category = resolveCategory(
          categoryId: draft.categoryId,
          categoryName: draft.category,
        );
        itemId = await _db.insertItem(
          Item(
            name: draft.name.trim(),
            categoryId: category.id,
            category: category.name,
            quantity: 0,
            unit: draft.unit.trim().isEmpty ? 'pcs' : draft.unit.trim(),
            minimumStock: draft.minimumStock > 0 ? draft.minimumStock : 1,
          ),
          source: StockTransaction.sourceReceipt,
        );
      }

      lines.add(
        ReceiptLine(
          receiptId: 0,
          itemId: itemId,
          detectedName: draft.detectedName.trim().isEmpty
              ? draft.name.trim()
              : draft.detectedName.trim(),
          quantity: draft.quantity,
          unit: draft.unit.trim().isEmpty ? 'pcs' : draft.unit.trim(),
          price: draft.price,
        ),
      );
      expiryDates.add(draft.expiryDate);
    }

    if (lines.isEmpty) return 0;

    return saveScannedReceipt(
      receipt: Receipt(
        purchaseDate: purchaseDate ?? DateTime.now(),
        createdAt: DateTime.now(),
      ),
      lines: lines,
      expiryDates: expiryDates,
    );
  }

  // ------------------------------------------------ AI Feature 2: Quick Log

  Future<List<ParsedStockAction>> parseStockNaturalLanguage(String text) =>
      _aiService.parseStockNaturalLanguage(
        baseUrl: _backendUrl,
        text: text,
        items: _items,
        categories: _categories,
      );

  Future<({int applied, List<String> warnings})> applyAiStockActions(
    List<ParsedStockAction> actions, {
    String? rawText,
  }) async {
    var applied = 0;
    final warnings = <String>[];

    for (final action in actions) {
      if (!action.selected || action.quantity <= 0) continue;

      final existing = findMatchingItem(
        itemId: action.itemId,
        name: action.name,
      );

      if (action.type == StockTransaction.typeIn) {
        if (existing?.id != null) {
          await _db.adjustStock(
            itemId: existing!.id!,
            type: StockTransaction.typeIn,
            change: action.quantity,
            expiryDate: action.expiryDate,
            source: StockTransaction.sourceAi,
            note: action.note ?? rawText,
          );
        } else {
          final category = resolveCategory(
            categoryId: action.categoryId,
            categoryName: action.category,
          );
          await _db.insertItem(
            Item(
              name: action.name.trim(),
              categoryId: category.id,
              category: category.name,
              quantity: action.quantity,
              unit: action.unit.trim().isEmpty ? 'pcs' : action.unit.trim(),
              minimumStock: action.minimumStock > 0 ? action.minimumStock : 1,
            ),
            expiryDate: action.expiryDate,
            source: StockTransaction.sourceAi,
            note: action.note ?? rawText,
          );
        }
        applied++;
      } else {
        if (existing?.id == null) {
          warnings.add('${action.name}: not found in inventory');
          continue;
        }
        if (existing!.quantity <= 0) {
          warnings.add('${existing.name}: out of stock');
          continue;
        }
        final deduct = action.quantity > existing.quantity
            ? existing.quantity
            : action.quantity;
        if (action.quantity > existing.quantity) {
          warnings.add(
            '${existing.name}: clamped to ${StockService.formatQuantity(deduct)} ${existing.unit}',
          );
        }
        await _db.adjustStock(
          itemId: existing.id!,
          type: StockTransaction.typeOut,
          change: deduct,
          source: StockTransaction.sourceAi,
          note: action.note ?? rawText,
        );
        applied++;
      }
      _items = await _db.getItems();
    }

    await _reload();
    if (applied > 0) {
      unawaited(refreshRestockSuggestions());
    }
    return (applied: applied, warnings: warnings);
  }

  // ------------------------------------------------ AI Feature 3: Usage Log

  Future<List<ParsedUsageItem>> parseUsageNaturalLanguage(
    String text, {
    List<Item>? availableItems,
  }) {
    final pool = availableItems ??
        _items.where((i) => i.id != null && i.quantity > 0).toList();
    return _aiService.parseUsageNaturalLanguage(
      baseUrl: _backendUrl,
      text: text,
      availableItems: pool,
    );
  }

  // ------------------------------------------------ AI Feature 3b: Voice Log

  Future<VoiceStockParseResult> parseStockVoice(
    Uint8List audioBytes, {
    required String fileName,
  }) =>
      _aiService.parseStockVoice(
        baseUrl: _backendUrl,
        audioBytes: audioBytes,
        fileName: fileName,
        items: _items,
        categories: _categories,
      );

  Future<VoiceUsageParseResult> parseUsageVoice(
    Uint8List audioBytes, {
    required String fileName,
    List<Item>? availableItems,
  }) {
    final pool = availableItems ??
        _items.where((i) => i.id != null && i.quantity > 0).toList();
    return _aiService.parseUsageVoice(
      baseUrl: _backendUrl,
      audioBytes: audioBytes,
      fileName: fileName,
      availableItems: pool,
    );
  }

  Future<({int applied, List<String> warnings})> applyUsageItems(
    List<ParsedUsageItem> usageItems, {
    required String source,
    String? note,
  }) async {
    var applied = 0;
    final warnings = <String>[];

    for (final usage in usageItems) {
      if (!usage.selected || usage.usedQuantity <= 0) continue;

      final existing = findMatchingItem(
        itemId: usage.itemId,
        name: usage.name,
      );
      if (existing?.id == null) {
        warnings.add('${usage.name}: not found in inventory');
        continue;
      }
      if (existing!.quantity <= 0) {
        warnings.add('${existing.name}: out of stock');
        continue;
      }

      final deduct = usage.usedQuantity > existing.quantity
          ? existing.quantity
          : usage.usedQuantity;
      if (usage.usedQuantity > existing.quantity) {
        warnings.add(
          '${existing.name}: clamped to ${StockService.formatQuantity(deduct)} ${existing.unit}',
        );
      }

      await _db.adjustStock(
        itemId: existing.id!,
        type: StockTransaction.typeOut,
        change: deduct,
        source: source,
        note: note,
      );
      applied++;
      _items = await _db.getItems();
    }

    await _reload();
    if (applied > 0) {
      unawaited(refreshRestockSuggestions());
    }
    return (applied: applied, warnings: warnings);
  }

  // ------------------------------------------- AI Feature 4: Restock Radar

  Future<void> refreshRestockSuggestions() async {
    if (_items.isEmpty) {
      _restockSuggestions = [];
      _suggestionsError = null;
      _isLoadingSuggestions = false;
      notifyListeners();
      return;
    }

    _isLoadingSuggestions = true;
    _suggestionsError = null;
    notifyListeners();

    try {
      final expiringBatches = await _db.getExpiringBatches(withinDays: 7);
      final usageMap = await _db.getUsageStats(days: 30);
      final usageStats = usageMap.entries
          .map(
            (e) => {
              'item_id': e.key,
              'used_last_30_days': e.value.totalUsed,
              'tx_count_last_30_days': e.value.txCount,
              'days_observed': e.value.daysObserved,
            },
          )
          .toList();

      _restockSuggestions = await _aiService.fetchRestockSuggestions(
        baseUrl: _backendUrl,
        items: _items,
        expiringBatches: expiringBatches,
        usageStats: usageStats,
        shoppingList: pendingShopping,
      );
    } catch (e) {
      _suggestionsError = e.toString();
      _restockSuggestions = await _computeLocalRestockFallback();
    } finally {
      _isLoadingSuggestions = false;
      notifyListeners();
    }
  }

  Future<List<RestockSuggestion>> _computeLocalRestockFallback() async {
    final expiringBatches = await _db.getExpiringBatches(withinDays: 3);
    final earliestExpByItem = <int, DateTime>{};
    for (final b in expiringBatches) {
      final exp = b.expiryDate;
      if (exp == null) continue;
      final existing = earliestExpByItem[b.itemId];
      if (existing == null || exp.isBefore(existing)) {
        earliestExpByItem[b.itemId] = exp;
      }
    }

    final usageStats = await _db.getUsageStats(days: 30);
    final pendingNames =
        pendingShopping.map((s) => s.name.trim().toLowerCase()).toSet();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final results = <RestockSuggestion>[];

    for (final item in _items) {
      if (item.id == null) continue;
      if (isInShoppingList(item.id) ||
          pendingNames.contains(item.name.trim().toLowerCase())) {
        continue;
      }

      final stat = usageStats[item.id!];
      final burnRate = stat != null && stat.totalUsed > 0
          ? stat.totalUsed / stat.daysObserved
          : 0.0;
      final daysLeft =
          burnRate > 0 && item.quantity > 0 ? item.quantity / burnRate : null;

      final expDate = earliestExpByItem[item.id!] ?? item.nearestExpiryDate;
      final daysToExp = expDate != null
          ? DateTime(expDate.year, expDate.month, expDate.day)
              .difference(today)
              .inDays
          : null;

      String? reason;
      var priority = 'medium';
      if (item.quantity <= 0) {
        reason = 'Out of stock';
        priority = 'high';
      } else if (daysToExp != null && daysToExp < 0) {
        reason = 'Current batch expired';
        priority = 'high';
      } else if (daysLeft != null && daysLeft <= 3) {
        final d = daysLeft.round().clamp(1, 30);
        reason = 'Predicted to run out in ${d}d';
        priority = 'high';
      } else if (item.quantity <= item.minimumStock) {
        reason =
            'Low stock • ${StockService.formatQuantity(item.quantity)} ${item.unit} left';
        priority = 'medium';
      } else if (daysToExp != null && daysToExp <= 3) {
        reason = 'Expiring soon • restock fresh';
        priority = 'medium';
      }

      if (reason != null) {
        final diff = item.minimumStock - item.quantity;
        final qty = diff > 0 ? diff : 1.0;
        results.add(
          RestockSuggestion(
            itemId: item.id!,
            name: item.name,
            reason: reason,
            suggestedQuantity: double.parse(qty.toStringAsFixed(3)),
            unit: item.unit,
            priority: priority,
          ),
        );
      }
    }

    const order = {'high': 0, 'medium': 1, 'low': 2};
    results.sort(
      (a, b) => (order[a.priority] ?? 1).compareTo(order[b.priority] ?? 1),
    );
    return results.take(6).toList();
  }

  Future<bool> acceptRestockSuggestion(RestockSuggestion suggestion) async {
    final matched = findMatchingItem(
      itemId: suggestion.itemId,
      name: suggestion.name,
    );
    final resolvedId = matched?.id ?? suggestion.itemId;
    if (resolvedId > 0 && isInShoppingList(resolvedId)) {
      _restockSuggestions.removeWhere((s) => s.itemId == suggestion.itemId);
      notifyListeners();
      return false;
    }

    await _db.insertShoppingItem(
      ShoppingItem(
        itemId: resolvedId > 0 ? resolvedId : null,
        name: suggestion.name.trim(),
        quantity: suggestion.suggestedQuantity,
        unit: suggestion.unit.trim().isEmpty ? 'pcs' : suggestion.unit.trim(),
      ),
    );
    _restockSuggestions.removeWhere((s) => s.itemId == suggestion.itemId);
    await _reload();
    return true;
  }
}
