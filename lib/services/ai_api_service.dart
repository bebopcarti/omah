import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../models/ai_models.dart';
import '../models/item.dart';
import '../models/shopping_item.dart';
import '../models/stock_batch.dart';

class AiApiException implements Exception {
  final String message;
  final int? statusCode;

  const AiApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// HTTP client communicating with the stateless Dockerized OmahSaya AI & OCR backend.
/// Every request sends live SQLite v2 data from the Flutter app.
class AiApiService {
  static const String _envBackendUrl = String.fromEnvironment('BACKEND_URL');

  final http.Client _client;

  AiApiService({http.Client? client}) : _client = client ?? http.Client();

  /// Default backend URL: Android Emulator uses 10.0.2.2; others use 127.0.0.1.
  static String get defaultBaseUrl {
    if (_envBackendUrl.trim().isNotEmpty) {
      return normalizeBaseUrl(_envBackendUrl);
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:2323';
    }
    return 'http://127.0.0.1:2323';
  }

  static String normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return defaultBaseUrl;
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  List<Map<String, dynamic>> _serializeItems(List<Item> items) => items
      .where((i) => i.id != null)
      .map(
        (i) => {
          'id': i.id,
          'name': i.name,
          'category_id': i.categoryId,
          'category': i.category,
          'quantity': i.quantity,
          'unit': i.unit,
          'minimum_stock': i.minimumStock,
          'status': i.status,
          if (i.nearestExpiryDate != null)
            'nearest_expiry_date':
                i.nearestExpiryDate!.toIso8601String().split('T').first,
        },
      )
      .toList();

  List<Map<String, dynamic>> _serializeCategories(
          List<ItemCategory> categories) =>
      categories.map((c) => {'id': c.id, 'name': c.name}).toList();

  List<Map<String, dynamic>> _serializeBatches(List<StockBatch> batches) =>
      batches
          .map(
            (b) => {
              if (b.id != null) 'id': b.id,
              'item_id': b.itemId,
              'quantity_remaining': b.quantityRemaining,
              'purchase_date': b.purchaseDate.toIso8601String().split('T').first,
              if (b.expiryDate != null)
                'expiry_date': b.expiryDate!.toIso8601String().split('T').first,
              'source': b.source,
            },
          )
          .toList();

  List<Map<String, dynamic>> _serializeShoppingList(
          List<ShoppingItem> shoppingList) =>
      shoppingList
          .map(
            (s) => {
              if (s.id != null) 'id': s.id,
              'item_id': s.itemId,
              'name': s.name,
              'quantity': s.quantity,
              'unit': s.unit,
              'is_purchased': s.isPurchased,
            },
          )
          .toList();

  MediaType _mediaTypeForPath(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return MediaType('image', 'png');
    if (lower.endsWith('.webp')) return MediaType('image', 'webp');
    return MediaType('image', 'jpeg');
  }

  MediaType _audioMediaTypeForPath(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.wav')) return MediaType('audio', 'wav');
    if (lower.endsWith('.mp3')) return MediaType('audio', 'mpeg');
    if (lower.endsWith('.aac')) return MediaType('audio', 'aac');
    if (lower.endsWith('.ogg')) return MediaType('audio', 'ogg');
    if (lower.endsWith('.webm')) return MediaType('audio', 'webm');
    if (lower.endsWith('.flac')) return MediaType('audio', 'flac');
    return MediaType('audio', 'mp4');
  }

  String _extractErrorDetail(String body, int statusCode) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic> && decoded['detail'] != null) {
        return decoded['detail'].toString();
      }
    } catch (_) {
      // ignore non-JSON body
    }
    return 'Server returned HTTP $statusCode';
  }

  Future<BackendHealthStatus> checkHealth(String baseUrl) async {
    final url = normalizeBaseUrl(baseUrl);
    try {
      final response = await _client
          .get(Uri.parse('$url/health'))
          .timeout(const Duration(seconds: 6));
      if (response.statusCode != 200) {
        return BackendHealthStatus.error(
          _extractErrorDetail(response.body, response.statusCode),
        );
      }
      final map = jsonDecode(response.body) as Map<String, dynamic>;
      return BackendHealthStatus.fromJson(map);
    } on TimeoutException {
      return BackendHealthStatus.error(
        'Connection timed out at $url. Check Docker container or Server URL.',
      );
    } on http.ClientException {
      return BackendHealthStatus.error(
        'Cannot reach AI backend at $url. Check Docker container or Server URL.',
      );
    } catch (e) {
      return BackendHealthStatus.error('Connection failed: $e');
    }
  }

  Future<ScannedReceiptResult> scanReceipt({
    required String baseUrl,
    required Uint8List imageBytes,
    required String fileName,
    required List<Item> items,
    required List<ItemCategory> categories,
  }) async {
    final url = normalizeBaseUrl(baseUrl);
    final safeName = fileName.trim().isEmpty ? 'receipt.jpg' : fileName.trim();
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$url/api/v1/receipt/scan'),
      );
      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          imageBytes,
          filename: safeName,
          contentType: _mediaTypeForPath(safeName),
        ),
      );
      request.fields['items_json'] = jsonEncode(_serializeItems(items));
      request.fields['categories_json'] =
          jsonEncode(_serializeCategories(categories));

      final streamed =
          await _client.send(request).timeout(const Duration(seconds: 45));
      final response = await http.Response.fromStream(streamed);
      if (response.statusCode != 200) {
        throw AiApiException(
          _extractErrorDetail(response.body, response.statusCode),
          statusCode: response.statusCode,
        );
      }
      final map = jsonDecode(response.body) as Map<String, dynamic>;
      return ScannedReceiptResult.fromJson(map);
    } on AiApiException {
      rethrow;
    } on TimeoutException {
      throw AiApiException(
        'Receipt scan timed out at $url. Try again or check Server URL.',
      );
    } on http.ClientException {
      throw AiApiException(
        'Cannot reach AI backend at $url. Check Docker container or Server URL.',
      );
    } catch (e) {
      throw AiApiException('Failed to scan receipt: $e');
    }
  }

  Future<List<ParsedStockAction>> parseStockNaturalLanguage({
    required String baseUrl,
    required String text,
    required List<Item> items,
    required List<ItemCategory> categories,
  }) async {
    final url = normalizeBaseUrl(baseUrl);
    try {
      final response = await _client
          .post(
            Uri.parse('$url/api/v1/stock/parse-nl'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'text': text.trim(),
              'items': _serializeItems(items),
              'categories': _serializeCategories(categories),
            }),
          )
          .timeout(const Duration(seconds: 25));

      if (response.statusCode != 200) {
        throw AiApiException(
          _extractErrorDetail(response.body, response.statusCode),
          statusCode: response.statusCode,
        );
      }
      final map = jsonDecode(response.body) as Map<String, dynamic>;
      final list = (map['actions'] as List<dynamic>?) ?? const [];
      return list
          .map((e) => ParsedStockAction.fromJson(e as Map<String, dynamic>))
          .toList();
    } on AiApiException {
      rethrow;
    } on TimeoutException {
      throw AiApiException(
        'AI request timed out at $url. Check Docker container or Server URL.',
      );
    } on http.ClientException {
      throw AiApiException(
        'Cannot reach AI backend at $url. Check Docker container or Server URL.',
      );
    } catch (e) {
      throw AiApiException('Failed to parse stock activity: $e');
    }
  }

  Future<List<ParsedUsageItem>> parseUsageNaturalLanguage({
    required String baseUrl,
    required String text,
    required List<Item> availableItems,
  }) async {
    final url = normalizeBaseUrl(baseUrl);
    try {
      final response = await _client
          .post(
            Uri.parse('$url/api/v1/usage/parse-nl'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'text': text.trim(),
              'available_items': _serializeItems(availableItems),
            }),
          )
          .timeout(const Duration(seconds: 25));

      if (response.statusCode != 200) {
        throw AiApiException(
          _extractErrorDetail(response.body, response.statusCode),
          statusCode: response.statusCode,
        );
      }
      final map = jsonDecode(response.body) as Map<String, dynamic>;
      final list = (map['items'] as List<dynamic>?) ?? const [];
      return list
          .map((e) => ParsedUsageItem.fromJson(e as Map<String, dynamic>))
          .toList();
    } on AiApiException {
      rethrow;
    } on TimeoutException {
      throw AiApiException(
        'AI request timed out at $url. Check Docker container or Server URL.',
      );
    } on http.ClientException {
      throw AiApiException(
        'Cannot reach AI backend at $url. Check Docker container or Server URL.',
      );
    } catch (e) {
      throw AiApiException('Failed to parse usage text: $e');
    }
  }

  Future<VoiceStockParseResult> parseStockVoice({
    required String baseUrl,
    required Uint8List audioBytes,
    required String fileName,
    required List<Item> items,
    required List<ItemCategory> categories,
  }) async {
    final url = normalizeBaseUrl(baseUrl);
    final safeName = fileName.trim().isEmpty ? 'voice.m4a' : fileName.trim();
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$url/api/v1/voice/parse-stock'),
      );
      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          audioBytes,
          filename: safeName,
          contentType: _audioMediaTypeForPath(safeName),
        ),
      );
      request.fields['items_json'] = jsonEncode(_serializeItems(items));
      request.fields['categories_json'] =
          jsonEncode(_serializeCategories(categories));

      final streamed =
          await _client.send(request).timeout(const Duration(seconds: 45));
      final response = await http.Response.fromStream(streamed);
      if (response.statusCode != 200) {
        throw AiApiException(
          _extractErrorDetail(response.body, response.statusCode),
          statusCode: response.statusCode,
        );
      }
      final map = jsonDecode(response.body) as Map<String, dynamic>;
      return VoiceStockParseResult.fromJson(map);
    } on AiApiException {
      rethrow;
    } on TimeoutException {
      throw AiApiException(
        'Voice analysis timed out at $url. Try again or check Server URL.',
      );
    } on http.ClientException {
      throw AiApiException(
        'Cannot reach AI backend at $url. Check Docker container or Server URL.',
      );
    } catch (e) {
      throw AiApiException('Failed to analyze voice stock log: $e');
    }
  }

  Future<VoiceUsageParseResult> parseUsageVoice({
    required String baseUrl,
    required Uint8List audioBytes,
    required String fileName,
    required List<Item> availableItems,
  }) async {
    final url = normalizeBaseUrl(baseUrl);
    final safeName = fileName.trim().isEmpty ? 'voice.m4a' : fileName.trim();
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$url/api/v1/voice/parse-usage'),
      );
      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          audioBytes,
          filename: safeName,
          contentType: _audioMediaTypeForPath(safeName),
        ),
      );
      request.fields['available_items_json'] =
          jsonEncode(_serializeItems(availableItems));

      final streamed =
          await _client.send(request).timeout(const Duration(seconds: 45));
      final response = await http.Response.fromStream(streamed);
      if (response.statusCode != 200) {
        throw AiApiException(
          _extractErrorDetail(response.body, response.statusCode),
          statusCode: response.statusCode,
        );
      }
      final map = jsonDecode(response.body) as Map<String, dynamic>;
      return VoiceUsageParseResult.fromJson(map);
    } on AiApiException {
      rethrow;
    } on TimeoutException {
      throw AiApiException(
        'Voice analysis timed out at $url. Try again or check Server URL.',
      );
    } on http.ClientException {
      throw AiApiException(
        'Cannot reach AI backend at $url. Check Docker container or Server URL.',
      );
    } catch (e) {
      throw AiApiException('Failed to analyze voice usage log: $e');
    }
  }

  Future<List<RestockSuggestion>> fetchRestockSuggestions({
    required String baseUrl,
    required List<Item> items,
    required List<StockBatch> expiringBatches,
    required List<Map<String, dynamic>> usageStats,
    required List<ShoppingItem> shoppingList,
  }) async {
    final url = normalizeBaseUrl(baseUrl);
    try {
      final response = await _client
          .post(
            Uri.parse('$url/api/v1/restock/suggest'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'items': _serializeItems(items),
              'expiring_batches': _serializeBatches(expiringBatches),
              'usage_stats': usageStats,
              'shopping_list': _serializeShoppingList(shoppingList),
            }),
          )
          .timeout(const Duration(seconds: 25));

      if (response.statusCode != 200) {
        throw AiApiException(
          _extractErrorDetail(response.body, response.statusCode),
          statusCode: response.statusCode,
        );
      }
      final map = jsonDecode(response.body) as Map<String, dynamic>;
      final list = (map['suggestions'] as List<dynamic>?) ?? const [];
      return list
          .map((e) => RestockSuggestion.fromJson(e as Map<String, dynamic>))
          .toList();
    } on AiApiException {
      rethrow;
    } on TimeoutException {
      throw AiApiException('Restock suggestion request timed out at $url.');
    } on http.ClientException {
      throw AiApiException('Cannot reach AI backend at $url.');
    } catch (e) {
      throw AiApiException('Failed to fetch restock suggestions: $e');
    }
  }
}
