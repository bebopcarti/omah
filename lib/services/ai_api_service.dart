import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../models/ai_models.dart';
import '../models/item.dart';

class AiApiException implements Exception {
  final String message;
  final int? statusCode;

  const AiApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// HTTP client communicating with the Dockerized OmahSaya AI & OCR backend.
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

  List<Map<String, dynamic>> _serializeInventory(List<Item> inventory) =>
      inventory
          .where((i) => i.id != null)
          .map(
            (i) => {
              'id': i.id,
              'name': i.name,
              'category': i.category,
              'unit': i.unit,
              'quantity': i.quantity,
              'minimum_stock': i.minimumStock,
              if (i.nearestExpiryDate != null)
                'nearest_expiry_date':
                    i.nearestExpiryDate!.toIso8601String().split('T').first,
            },
          )
          .toList();

  MediaType _mediaTypeForPath(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return MediaType('image', 'png');
    if (lower.endsWith('.webp')) return MediaType('image', 'webp');
    return MediaType('image', 'jpeg');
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
    } on SocketException {
      return BackendHealthStatus.error(
        'Cannot reach AI backend at $url. Check Docker container or Server URL.',
      );
    } catch (e) {
      return BackendHealthStatus.error('Connection failed: $e');
    }
  }

  Future<ScannedReceiptResult> scanReceipt({
    required String baseUrl,
    required String imagePath,
    required List<Item> inventory,
    required List<ItemCategory> categories,
  }) async {
    final url = normalizeBaseUrl(baseUrl);
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$url/api/v1/receipt/scan'),
      );
      request.files.add(
        await http.MultipartFile.fromPath(
          'file',
          imagePath,
          contentType: _mediaTypeForPath(imagePath),
        ),
      );
      request.fields['inventory_json'] =
          jsonEncode(_serializeInventory(inventory));
      request.fields['categories_json'] =
          jsonEncode(categories.map((c) => c.name).toList());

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
    } on SocketException {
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
    required List<Item> inventory,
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
              'inventory_items': _serializeInventory(inventory),
              'categories': categories.map((c) => c.name).toList(),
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
    } on SocketException {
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
    required List<Item> inventory,
  }) async {
    final url = normalizeBaseUrl(baseUrl);
    try {
      final response = await _client
          .post(
            Uri.parse('$url/api/v1/usage/parse-nl'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'text': text.trim(),
              'inventory_items': _serializeInventory(inventory),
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
    } on SocketException {
      throw AiApiException(
        'Cannot reach AI backend at $url. Check Docker container or Server URL.',
      );
    } catch (e) {
      throw AiApiException('Failed to parse usage text: $e');
    }
  }

  Future<List<RestockSuggestion>> fetchRestockSuggestions({
    required String baseUrl,
    required List<Map<String, dynamic>> inventoryWithUsage,
    required List<String> existingShoppingNames,
  }) async {
    final url = normalizeBaseUrl(baseUrl);
    try {
      final response = await _client
          .post(
            Uri.parse('$url/api/v1/restock/suggest'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'inventory_items': inventoryWithUsage,
              'existing_shopping_names': existingShoppingNames,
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
    } on SocketException {
      throw AiApiException('Cannot reach AI backend at $url.');
    } catch (e) {
      throw AiApiException('Failed to fetch restock suggestions: $e');
    }
  }
}
