import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omahsaya/models/item.dart';
import 'package:omahsaya/services/ai_api_service.dart';

void main() {
  group('AiApiService URL normalization', () {
    test('prepends http:// and trims trailing slashes', () {
      expect(
        AiApiService.normalizeBaseUrl(' 192.168.1.5:2323/// '),
        'http://192.168.1.5:2323',
      );
      expect(
        AiApiService.normalizeBaseUrl('https://api.omahsaya.local/'),
        'https://api.omahsaya.local',
      );
    });
  });

  group('AiApiService endpoints', () {
    final sampleInventory = [
      Item(
        id: 1,
        name: 'Telur Ayam',
        categoryId: 5,
        category: 'Food & Beverages',
        quantity: 10,
        unit: 'butir',
        minimumStock: 4,
      ),
      Item(
        id: 2,
        name: 'Minyak Goreng',
        categoryId: 1,
        category: 'Kitchen',
        quantity: 2,
        unit: 'L',
        minimumStock: 0.5,
      ),
    ];
    const sampleCategories = [
      ItemCategory(id: 1, name: 'Kitchen'),
      ItemCategory(id: 5, name: 'Food & Beverages'),
    ];

    test('checkHealth parses OK response', () async {
      final client = MockClient((req) async {
        expect(req.url.path, '/health');
        return http.Response(
          jsonEncode({
            'status': 'ok',
            'ocr_ready': true,
            'gemini_configured': true,
            'gemini_model': 'gemini-2.5-flash',
          }),
          200,
        );
      });

      final service = AiApiService(client: client);
      final health = await service.checkHealth('http://10.0.2.2:2323');
      expect(health.ok, isTrue);
      expect(health.ocrReady, isTrue);
      expect(health.geminiConfigured, isTrue);
      expect(health.geminiModel, 'gemini-2.5-flash');
    });

    test('scanReceipt uploads multipart image and parses response', () async {
      final tmpFile = File('${Directory.systemTemp.path}/test_receipt.jpg');
      await tmpFile.writeAsBytes([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);

      final client = MockClient((req) async {
        expect(req.method, 'POST');
        expect(req.url.path, '/api/v1/receipt/scan');
        return http.Response(
          jsonEncode({
            'purchase_date': '2026-12-21',
            'raw_text': 'TELUR AYAM 1 28000',
            'ai_enriched': true,
            'items': [
              {
                'detected_name': 'TELUR AYAM',
                'normalized_name': 'Telur Ayam',
                'matched_item_id': 1,
                'quantity': 1,
                'unit': 'tray',
                'category': 'Food & Beverages',
                'price': 28000,
                'estimated_expiry_days': 14,
                'estimated_expiry_date': '2027-01-04',
              },
            ],
          }),
          200,
        );
      });

      final service = AiApiService(client: client);
      final res = await service.scanReceipt(
        baseUrl: 'http://10.0.2.2:2323',
        imagePath: tmpFile.path,
        inventory: sampleInventory,
        categories: sampleCategories,
      );

      await tmpFile.delete();
      expect(res.aiEnriched, isTrue);
      expect(res.purchaseDate, DateTime(2026, 12, 21));
      expect(res.items.length, 1);
      expect(res.items.first.matchedItemId, 1);
      expect(res.items.first.expiryDate, DateTime(2027, 1, 4));
    });

    test('parseStockNaturalLanguage sends context and parses IN/OUT', () async {
      final client = MockClient((req) async {
        expect(req.url.path, '/api/v1/stock/parse-nl');
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(body['text'], 'Use 500ml cooking oil');
        expect((body['inventory_items'] as List).length, 2);
        return http.Response(
          jsonEncode({
            'ai_powered': true,
            'actions': [
              {
                'type': 'OUT',
                'name': 'Minyak Goreng',
                'matched_item_id': 2,
                'quantity': 0.5,
                'unit': 'L',
                'category': 'Kitchen',
                'estimated_expiry_date': null,
                'note': 'Use 500ml cooking oil',
              },
            ],
          }),
          200,
        );
      });

      final service = AiApiService(client: client);
      final actions = await service.parseStockNaturalLanguage(
        baseUrl: 'http://10.0.2.2:2323',
        text: 'Use 500ml cooking oil',
        inventory: sampleInventory,
        categories: sampleCategories,
      );

      expect(actions.length, 1);
      expect(actions.first.type, 'OUT');
      expect(actions.first.matchedItemId, 2);
      expect(actions.first.quantity, 0.5);
    });

    test('parseUsageNaturalLanguage parses OUT usage items', () async {
      final client = MockClient((req) async {
        expect(req.url.path, '/api/v1/usage/parse-nl');
        return http.Response(
          jsonEncode({
            'ai_powered': true,
            'items': [
              {
                'name': 'Telur Ayam',
                'matched_item_id': 1,
                'used_quantity': 3,
                'unit': 'butir',
              },
            ],
          }),
          200,
        );
      });

      final service = AiApiService(client: client);
      final items = await service.parseUsageNaturalLanguage(
        baseUrl: 'http://10.0.2.2:2323',
        text: 'Used 3 eggs',
        inventory: sampleInventory,
      );

      expect(items.length, 1);
      expect(items.first.matchedItemId, 1);
      expect(items.first.usedQuantity, 3);
    });

    test('fetchRestockSuggestions parses prioritized suggestions', () async {
      final client = MockClient((req) async {
        expect(req.url.path, '/api/v1/restock/suggest');
        return http.Response(
          jsonEncode({
            'ai_powered': true,
            'suggestions': [
              {
                'item_id': 1,
                'name': 'Telur Ayam',
                'reason': 'Predicted to run out in 2 days',
                'suggested_quantity': 1,
                'unit': 'tray',
                'priority': 'high',
              },
            ],
          }),
          200,
        );
      });

      final service = AiApiService(client: client);
      final suggestions = await service.fetchRestockSuggestions(
        baseUrl: 'http://10.0.2.2:2323',
        inventoryWithUsage: const [
          {'id': 1, 'name': 'Telur Ayam', 'quantity': 2, 'minimum_stock': 4},
        ],
        existingShoppingNames: const [],
      );

      expect(suggestions.length, 1);
      expect(suggestions.first.itemId, 1);
      expect(suggestions.first.priority, 'high');
    });
  });
}
