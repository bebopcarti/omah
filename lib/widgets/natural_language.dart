import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/item.dart';
import '../models/stock_transaction.dart';
import '../providers/inventory_provider.dart';
import '../services/stock_service.dart';
import '../theme/app_theme.dart';
import 'gradient_widgets.dart';

void showNaturalLanguageSheet(BuildContext context) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _NaturalLanguageSheet(),
  );
}

class _NaturalLanguageSheet extends StatefulWidget {
  const _NaturalLanguageSheet();

  @override
  State<_NaturalLanguageSheet> createState() => _NaturalLanguageSheetState();
}

class _NaturalLanguageSheetState extends State<_NaturalLanguageSheet> {
  final _controller = TextEditingController();
  bool _isParsing = false;
  bool _isSaving = false;
  List<_ParsedAction> _parsedResults = [];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _parseText(List<Item> inventoryItems) async {
    final input = _controller.text.trim();
    if (input.isEmpty) return;

    setState(() {
      _isParsing = true;
      _parsedResults = [];
    });

    await Future.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;

    // Pisahkan kalimat jika ada lebih dari satu aktivitas ("&", "and", "dan", ",")
    final clauses = input
        .toLowerCase()
        .split(RegExp(r'\s*(?:,|&|\band\b|\bdan\b)\s*'))
        .where((c) => c.trim().isNotEmpty);

    final List<_ParsedAction> matched = [];
    bool lastWasAddition = true; // default IN jika tidak ada kata kerja

    for (final clause in clauses) {
      final isOut = RegExp(
        r'(?:^|\s|-)(?:use|used|using|consume|consumed|finish|finished|pakai|terpakai|habis|kurang)(?:\s|$)',
      ).hasMatch(clause);
      final isIn = RegExp(
        r'(?:^|\s|\+)(?:buy|bought|restock|add|added|get|got|beli|tambah|masuk)(?:\s|$)',
      ).hasMatch(clause);

      final bool isAddition;
      if (isOut) {
        isAddition = false;
      } else if (isIn) {
        isAddition = true;
      } else {
        isAddition = lastWasAddition;
      }
      lastWasAddition = isAddition;

      for (final item in inventoryItems) {
        if (item.id == null) continue;
        final itemNameLower = item.name.toLowerCase();
        final firstWord = itemNameLower.split(' ').first;

        if (clause.contains(itemNameLower) ||
            (firstWord.length >= 3 && clause.contains(firstWord))) {
          final regex = RegExp(
            r'(\d+(?:[.,]\d+)?)\s*(?:ml|gr|g|kg|l|liter|pcs|pouch|pack|box|carton|item|butir|bungkus|loaf|tray)?\s*(?:of\s+)?' +
                RegExp.escape(firstWord),
          );
          final match = regex.firstMatch(clause);
          double parsedQty = 1.0;

          if (match != null) {
            final rawNum =
            double.tryParse(match.group(1)!.replaceAll(',', '.'));
            if (rawNum != null && rawNum > 0) {
              final fullMatch = match.group(0)!;
              if ((item.unit.toLowerCase() == 'liter' ||
                  item.unit.toLowerCase() == 'l' ||
                  item.unit.toLowerCase() == 'kg') &&
                  (fullMatch.contains('ml') || fullMatch.contains('gr'))) {
                parsedQty = rawNum / 1000;
              } else {
                parsedQty = rawNum;
              }
            }
          }

          // Jika OUT, batasi maksimal sejumlah stok tersedia
          if (!isAddition) {
            if (item.quantity <= 0) continue;
            parsedQty = parsedQty.clamp(0.01, item.quantity);
          }

          matched.add(
            _ParsedAction(
              item: item,
              type: isAddition
                  ? StockTransaction.typeIn
                  : StockTransaction.typeOut,
              qty: double.parse(parsedQty.toStringAsFixed(3)),
            ),
          );
          break;
        }
      }
    }

    setState(() {
      _isParsing = false;
      _parsedResults = matched;
    });

    if (matched.isEmpty && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No matching items found in Inventory. Mention an existing item name.',
          ),
        ),
      );
    }
  }

  Future<void> _saveToInventory(BuildContext context) async {
    if (_parsedResults.isEmpty) return;
    final provider = context.read<InventoryProvider>();
    final messenger = ScaffoldMessenger.of(context);

    setState(() => _isSaving = true);
    int successCount = 0;

    for (final act in _parsedResults) {
      final err = await provider.adjustStock(
        item: act.item,
        type: act.type,
        change: act.qty,
        note: 'Quick Log: ${_controller.text.trim()}',
      );
      if (err == null) successCount++;
    }

    if (!mounted) return;
    setState(() => _isSaving = false);
    Navigator.pop(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text('Updated stock for $successCount item(s)!'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final inventoryItems = context.watch<InventoryProvider>().items;

    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.text.withAlpha(40),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 18),
            const Row(
              children: [
                Icon(Icons.auto_awesome_rounded, color: AppColors.primary),
                SizedBox(width: 8),
                Text(
                  'AI Quick Stock Log',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Enter your stock activity (add or use):',
              style: TextStyle(
                fontSize: 13,
                color: AppColors.text.withAlpha(160),
              ),
            ),
            const SizedBox(height: 12),

            // input kalimat
            TextField(
              controller: _controller,
              maxLines: 2,
              onChanged: (_) {
                if (_parsedResults.isNotEmpty) {
                  setState(() => _parsedResults = []);
                }
              },
              decoration: InputDecoration(
                hintText:
                'Example: "Bought 2 cartons of milk & used 1 pack of coffee"',
                hintStyle: const TextStyle(fontSize: 13),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            if (inventoryItems.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  ActionChip(
                    label: Text(
                      '+ Buy 2 ${inventoryItems.first.unit} ${inventoryItems.first.name}',
                      style: const TextStyle(fontSize: 11),
                    ),
                    onPressed: () {
                      _controller.text =
                      'Buy 2 ${inventoryItems.first.unit} ${inventoryItems.first.name}';
                      _parseText(inventoryItems);
                    },
                  ),
                  if (inventoryItems.any((i) => i.quantity > 0))
                    Builder(
                      builder: (_) {
                        final available = inventoryItems
                            .firstWhere((i) => i.quantity > 0);
                        return ActionChip(
                          label: Text(
                            '- Use 1 ${available.unit} ${available.name}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          onPressed: () {
                            _controller.text =
                            'Use 1 ${available.unit} ${available.name}';
                            _parseText(inventoryItems);
                          },
                        );
                      },
                    ),
                ],
              ),
            ],
            const SizedBox(height: 14),

            if (_parsedResults.isEmpty)
              SizedBox(
                width: double.infinity,
                child: GradientButton(
                  label: _isParsing ? 'Processing...' : 'Detect Stock Changes',
                  icon: Icons.bolt_rounded,
                  onPressed:
                  _isParsing ? null : () => _parseText(inventoryItems),
                ),
              )
            else ...[
              const Text(
                'Confirm stock changes:',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
              const SizedBox(height: 8),
              ..._parsedResults.map((act) {
                final isAddition = act.type == StockTransaction.typeIn;
                final badgeColor =
                isAddition ? AppColors.available : AppColors.outOfStock;
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: AppTheme.cardDecoration(),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: badgeColor.withAlpha(30),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          isAddition ? '+ IN' : '- OUT',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: badgeColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          act.item.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Text(
                        '${isAddition ? '+' : '-'}${StockService.formatQuantity(act.qty)} ${act.item.unit}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: badgeColor,
                        ),
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: GradientButton(
                  label: _isSaving ? 'Saving...' : 'Save to Inventory',
                  icon: Icons.check_rounded,
                  onPressed:
                  _isSaving ? null : () => _saveToInventory(context),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ParsedAction {
  final Item item;
  final String type; // StockTransaction.typeIn atau StockTransaction.typeOut
  final double qty;

  _ParsedAction({
    required this.item,
    required this.type,
    required this.qty,
  });
}