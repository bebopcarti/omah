import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/ai_models.dart';
import '../models/item.dart';
import '../models/stock_transaction.dart';
import '../providers/inventory_provider.dart';
import '../services/stock_service.dart';
import '../theme/app_theme.dart';
import 'camera_and_backend.dart';
import 'gradient_widgets.dart';
import './item_voice.dart';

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
  String? _statusNotice;
  List<ParsedStockAction> _parsedResults = [];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Offline client fallback (from 315117f) when Docker AI backend is unreachable.
  List<ParsedStockAction> _localFallbackParse(
    String input,
    List<Item> inventoryItems,
  ) {
    final clauses = input
        .toLowerCase()
        .split(RegExp(r'\s*(?:,|&|\band\b|\bdan\b)\s*'))
        .where((c) => c.trim().isNotEmpty);

    final matched = <ParsedStockAction>[];
    var lastWasAddition = true;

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
          final qtyBefore = RegExp(
            r'(\d+(?:[.,]\d+)?)\s*(?:ml|gr|g|kg|l|liter|pcs|pouch|pack|box|carton|item|butir|bungkus|loaf|tray|kantong|ikat)?\s*(?:of\s+)?' +
                RegExp.escape(firstWord),
          ).firstMatch(clause);
          final qtyAfter = RegExp(
            RegExp.escape(itemNameLower) +
                r'\s+(\d+(?:[.,]\d+)?)\s*(?:ml|gr|g|kg|l|liter|pcs|pouch|pack|box|carton|item|butir|bungkus|loaf|tray|kantong|ikat)?',
          ).firstMatch(clause);
          final match = qtyBefore ?? qtyAfter;
          var parsedQty = 1.0;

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

          if (!isAddition) {
            if (item.quantity <= 0) continue;
            parsedQty = parsedQty.clamp(0.01, item.quantity);
          }

          matched.add(
            ParsedStockAction(
              type: isAddition
                  ? StockTransaction.typeIn
                  : StockTransaction.typeOut,
              itemId: item.id,
              name: item.name,
              categoryId: item.categoryId,
              category: item.category,
              quantity: double.parse(parsedQty.toStringAsFixed(3)),
              unit: item.unit,
              note: 'Quick Log: $input',
            ),
          );
          break;
        }
      }
    }
    return matched;
  }

  Future<void> _parseText(List<Item> inventoryItems) async {
    final input = _controller.text.trim();
    if (input.isEmpty) return;

    setState(() {
      _isParsing = true;
      _statusNotice = null;
      _parsedResults = [];
    });

    try {
      final provider = context.read<InventoryProvider>();
      final actions = await provider.parseStockNaturalLanguage(input);
      if (!mounted) return;
      setState(() {
        _isParsing = false;
        _parsedResults = actions;
        if (actions.isEmpty) {
          _statusNotice =
              'No stock changes detected. Try mentioning item names and quantities.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      final fallback = _localFallbackParse(input, inventoryItems);
      setState(() {
        _isParsing = false;
        _parsedResults = fallback;
        _statusNotice = fallback.isNotEmpty
            ? 'AI backend offline — matched locally from inventory.'
            : e.toString();
      });
    }
  }

  Future<void> _saveToInventory() async {
    final selected = _parsedResults.where((a) => a.selected).toList();
    if (selected.isEmpty) return;

    final provider = context.read<InventoryProvider>();
    final messenger = ScaffoldMessenger.of(context);

    setState(() => _isSaving = true);
    try {
      final res = await provider.applyAiStockActions(
        selected,
        rawText: 'Quick Log: ${_controller.text.trim()}',
      );
      if (!mounted) return;
      setState(() => _isSaving = false);
      Navigator.pop(context);
      final msg = res.warnings.isEmpty
          ? 'Updated stock for ${res.applied} item(s)!'
          : 'Updated ${res.applied} item(s). Note: ${res.warnings.join('; ')}';
      messenger.showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _statusNotice = 'Failed to save stock changes: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final inventoryItems = context.watch<InventoryProvider>().items;
    final selectedCount = _parsedResults.where((a) => a.selected).length;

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

            TextField(
              controller: _controller,
              maxLines: 2,
              onChanged: (_) {
                if (_parsedResults.isNotEmpty || _statusNotice != null) {
                  setState(() {
                    _parsedResults = [];
                    _statusNotice = null;
                  });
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
             Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withAlpha(20),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColors.primary.withAlpha(70),
                    ),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      final rootContext = Navigator.of(context).context;
                      Navigator.pop(context);
                      showVoiceLogSheet(rootContext,
                        autoStart: true);
                    },
                    child: const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.mic_none_rounded,
                            color: AppColors.primary,
                            size: 20,
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Add item with voice',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                    color: AppColors.primary,
                                  ),
                                ),
                                Text(
                                  'Snap receipt straight from your voice',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppColors.text,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: AppColors.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: inventoryItems.isNotEmpty
                  ? [
                      ActionChip(
                        label: Text(
                          '+ Buy 2 ${inventoryItems.first.unit} ${inventoryItems.first.name}',
                          style: const TextStyle(fontSize: 11),
                        ),
                        onPressed: _isParsing
                            ? null
                            : () {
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
                              onPressed: _isParsing
                                  ? null
                                  : () {
                                      _controller.text =
                                          'Use 1 ${available.unit} ${available.name}';
                                      _parseText(inventoryItems);
                                    },
                            );
                          },
                        ),
                    ]
                  : [
                      ActionChip(
                        label: const Text(
                          '+ Buy 2 cartons of milk & 1 tray of eggs',
                          style: TextStyle(fontSize: 11),
                        ),
                        onPressed: _isParsing
                            ? null
                            : () {
                                _controller.text =
                                    'Buy 2 cartons of milk & 1 tray of eggs';
                                _parseText(inventoryItems);
                              },
                      ),
                    ],
            ),
            const SizedBox(height: 14),

            if (_statusNotice != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: AppColors.lowStock.withAlpha(24),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppColors.lowStock.withAlpha(80),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _statusNotice!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.text,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        Navigator.pop(context);
                        showBackendSettingsSheet(context);
                      },
                      child: const Text('Server'),
                    ),
                  ],
                ),
              ),
            ],

            if (_parsedResults.isEmpty)
              SizedBox(
                width: double.infinity,
                child: GradientButton(
                  label:
                      _isParsing ? 'Processing...' : 'Detect Stock Changes',
                  icon: Icons.bolt_rounded,
                  onPressed:
                      _isParsing ? null : () => _parseText(inventoryItems),
                ),
              )
            else ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Confirm stock changes:',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                  TextButton(
                    onPressed: _isSaving
                        ? null
                        : () => setState(() => _parsedResults = []),
                    child: const Text('Edit'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 240),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _parsedResults.length,
                  itemBuilder: (context, index) {
                    final act = _parsedResults[index];
                    final isAddition = act.type == StockTransaction.typeIn;
                    final badgeColor =
                        isAddition ? AppColors.available : AppColors.outOfStock;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                      decoration: AppTheme.cardDecoration(),
                      child: Row(
                        children: [
                          Checkbox(
                            value: act.selected,
                            onChanged: (v) =>
                                setState(() => act.selected = v ?? false),
                          ),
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
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  act.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  act.itemId != null
                                      ? 'Matched in inventory'
                                      : (isAddition
                                          ? 'New • ${act.category}'
                                          : 'Not found in inventory'),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: (!isAddition && act.itemId == null)
                                        ? AppColors.outOfStock
                                        : AppColors.text.withAlpha(150),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '${isAddition ? '+' : '-'}${StockService.formatQuantity(act.quantity)} ${act.unit}',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: badgeColor,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: GradientButton(
                  label: _isSaving
                      ? 'Saving...'
                      : 'Save to Inventory ($selectedCount)',
                  icon: Icons.check_rounded,
                  onPressed: selectedCount == 0 || _isSaving
                      ? null
                      : _saveToInventory,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
