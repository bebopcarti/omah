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
import 'item_card.dart';

void showLogUsageSheet(BuildContext context) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _LogUsageSheet(),
  );
}

class _LogUsageSheet extends StatefulWidget {
  const _LogUsageSheet();

  @override
  State<_LogUsageSheet> createState() => _LogUsageSheetState();
}

class _LogUsageSheetState extends State<_LogUsageSheet> {
  // 0 = pilih barang cepat, 1 = AI Quick Text
  int _selectedMode = 0;
  bool _isSaving = false;

  // state untuk mode 0 (pilih barang cepat)
  final Map<int, double> _usageAmounts = {};

  // state untuk mode 1 (AI Quick Text)
  final _textController = TextEditingController();
  bool _isParsing = false;
  String? _statusNotice;
  List<ParsedUsageItem> _aiParsedItems = [];

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  /// Offline client fallback (from 315117f) when Docker AI backend is unreachable.
  List<ParsedUsageItem> _localFallbackUsageParse(
    String input,
    List<Item> availableItems,
  ) {
    final lowerInput = input.toLowerCase();
    final matched = <ParsedUsageItem>[];

    for (final item in availableItems) {
      if (item.id == null || item.quantity <= 0) continue;
      final itemNameLower = item.name.toLowerCase();
      final firstWord = itemNameLower.split(' ').first;

      if (lowerInput.contains(itemNameLower) ||
          (firstWord.length >= 3 && lowerInput.contains(firstWord))) {
        final regex = RegExp(
          r'(\d+(?:[.,]\d+)?)\s*(?:ml|gr|g|kg|l|liter|pcs|pouch|pack|box|carton|item|butir|bungkus)?\s*(?:of\s+)?' +
              RegExp.escape(firstWord),
        );
        final match = regex.firstMatch(lowerInput);
        var parsedQty = 1.0;

        if (match != null) {
          final rawNum = double.tryParse(match.group(1)!.replaceAll(',', '.'));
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

        final cappedQty = parsedQty.clamp(0.01, item.quantity);
        matched.add(
          ParsedUsageItem(
            itemId: item.id,
            name: item.name,
            usedQuantity: double.parse(cappedQty.toStringAsFixed(3)),
            unit: item.unit,
          ),
        );
      }
    }
    return matched;
  }

  Future<void> _parseUsageText(List<Item> availableItems) async {
    final input = _textController.text.trim();
    if (input.isEmpty) return;

    setState(() {
      _isParsing = true;
      _statusNotice = null;
      _aiParsedItems = [];
    });

    try {
      final provider = context.read<InventoryProvider>();
      final items = await provider.parseUsageNaturalLanguage(
        input,
        availableItems: availableItems,
      );
      if (!mounted) return;
      setState(() {
        _isParsing = false;
        _aiParsedItems = items;
        if (items.isEmpty) {
          _statusNotice =
              'No matching items found in your Inventory. Try mentioning the item name.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      final fallback = _localFallbackUsageParse(input, availableItems);
      setState(() {
        _isParsing = false;
        _aiParsedItems = fallback;
        _statusNotice = fallback.isNotEmpty
            ? 'AI backend offline — matched locally from inventory.'
            : e.toString();
      });
    }
  }

  Future<void> _submitManualUsage(
    List<Item> availableItems,
  ) async {
    final provider = context.read<InventoryProvider>();
    final messenger = ScaffoldMessenger.of(context);

    final selected = <ParsedUsageItem>[];
    for (final entry in _usageAmounts.entries) {
      if (entry.value <= 0) continue;
      final item = availableItems.where((i) => i.id == entry.key).firstOrNull;
      if (item == null) continue;
      selected.add(
        ParsedUsageItem(
          itemId: item.id,
          name: item.name,
          usedQuantity: entry.value,
          unit: item.unit,
        ),
      );
    }
    if (selected.isEmpty) return;

    setState(() => _isSaving = true);
    final res = await provider.applyUsageItems(
      selected,
      source: StockTransaction.sourceManual,
      note: 'Daily usage log',
    );

    if (!mounted) return;
    setState(() => _isSaving = false);
    Navigator.pop(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text('Recorded usage for ${res.applied} item(s)!'),
      ),
    );
  }

  Future<void> _submitAiUsage() async {
    final selected = _aiParsedItems.where((u) => u.selected).toList();
    if (selected.isEmpty) return;

    final provider = context.read<InventoryProvider>();
    final messenger = ScaffoldMessenger.of(context);

    setState(() => _isSaving = true);
    final res = await provider.applyUsageItems(
      selected,
      source: StockTransaction.sourceAi,
      note: 'AI Quick Text: ${_textController.text.trim()}',
    );

    if (!mounted) return;
    setState(() => _isSaving = false);
    Navigator.pop(context);
    final msg = res.warnings.isEmpty
        ? 'Recorded usage for ${res.applied} item(s)!'
        : 'Recorded ${res.applied} item(s). Note: ${res.warnings.join('; ')}';
    messenger.showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<InventoryProvider>();
    final availableItems = provider.items
        .where((item) => item.id != null && item.quantity > 0)
        .toList();

    final totalSelectedManual =
        _usageAmounts.values.where((v) => v > 0).length;
    final selectedAiCount = _aiParsedItems.where((u) => u.selected).length;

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

            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.lowStock.withAlpha(30),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.remove_circle_outline_rounded,
                    color: AppColors.lowStock,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Daily Usage Log',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Enter the materials used or consumed',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.black.withAlpha(12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _ModeTabButton(
                      label: 'Choose Item',
                      icon: Icons.checklist_rounded,
                      selected: _selectedMode == 0,
                      onTap: () => setState(() => _selectedMode = 0),
                    ),
                  ),
                  Expanded(
                    child: _ModeTabButton(
                      label: 'AI Quick Text',
                      icon: Icons.auto_awesome_rounded,
                      selected: _selectedMode == 1,
                      onTap: () => setState(() => _selectedMode = 1),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // MODE 0: PILIH ITEM CEPAT
            if (_selectedMode == 0) ...[
              if (availableItems.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: AppTheme.cardDecoration(),
                  child: const Text(
                    'No available stock in Inventory to log usage.',
                    style: TextStyle(fontSize: 13, color: Colors.black54),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: availableItems.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final item = availableItems[index];
                      final id = item.id!;
                      final used = _usageAmounts[id] ?? 0.0;

                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: AppTheme.cardDecoration(),
                        child: Row(
                          children: [
                            CategoryAvatar(category: item.category, size: 38),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                    ),
                                  ),
                                  Text(
                                    'Available: ${StockService.formatQuantity(item.quantity)} ${item.unit}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppColors.text.withAlpha(150),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                InkWell(
                                  onTap: used > 0
                                      ? () => setState(() {
                                            final next = used - 1;
                                            _usageAmounts[id] =
                                                next < 0 ? 0 : next;
                                          })
                                      : null,
                                  child: Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: used > 0
                                          ? AppColors.outOfStock.withAlpha(25)
                                          : Colors.black.withAlpha(10),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Icon(
                                      Icons.remove_rounded,
                                      size: 16,
                                      color: used > 0
                                          ? AppColors.outOfStock
                                          : Colors.black38,
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: 44,
                                  child: Text(
                                    used > 0
                                        ? '-${StockService.formatQuantity(used)}'
                                        : '0',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                      color: used > 0
                                          ? AppColors.outOfStock
                                          : AppColors.text.withAlpha(140),
                                    ),
                                  ),
                                ),
                                InkWell(
                                  onTap: used < item.quantity
                                      ? () => setState(() {
                                            final step =
                                                (item.quantity - used) < 1
                                                    ? (item.quantity - used)
                                                    : 1.0;
                                            _usageAmounts[id] = double.parse(
                                              (used + step).toStringAsFixed(3),
                                            );
                                          })
                                      : null,
                                  child: Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: AppColors.primary.withAlpha(25),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Icon(
                                      Icons.add_rounded,
                                      size: 16,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: GradientButton(
                  label: _isSaving
                      ? 'Saving...'
                      : (totalSelectedManual > 0
                          ? 'Record Usage ($totalSelectedManual item)'
                          : 'Select the amount used'),
                  icon: Icons.check_rounded,
                  onPressed: (totalSelectedManual == 0 || _isSaving)
                      ? null
                      : () => _submitManualUsage(availableItems),
                ),
              ),
            ]

            // MODE 1: AI QUICK TEXT
            else ...[
              TextField(
                controller: _textController,
                maxLines: 2,
                onChanged: (_) {
                  if (_aiParsedItems.isNotEmpty || _statusNotice != null) {
                    setState(() {
                      _aiParsedItems = [];
                      _statusNotice = null;
                    });
                  }
                },
                decoration: InputDecoration(
                  hintText:
                      'Example: "Finished cooking using 3 eggs and 200ml of oil"',
                  hintStyle: const TextStyle(fontSize: 13),
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              if (availableItems.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final sample in availableItems.take(2))
                      ActionChip(
                        label: Text(
                          'Used 1 ${sample.unit} ${sample.name}',
                          style: const TextStyle(fontSize: 11),
                        ),
                        onPressed: _isParsing
                            ? null
                            : () {
                                _textController.text =
                                    'Used 1 ${sample.unit} ${sample.name}';
                                _parseUsageText(availableItems);
                              },
                      ),
                  ],
                ),
              ],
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

              if (_aiParsedItems.isEmpty)
                SizedBox(
                  width: double.infinity,
                  child: GradientButton(
                    label: _isParsing ? 'Analyzing...' : 'Usage Detection',
                    icon: Icons.auto_awesome_rounded,
                    onPressed: _isParsing
                        ? null
                        : () => _parseUsageText(availableItems),
                  ),
                )
              else ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Stock to be reduced:',
                      style:
                          TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    TextButton(
                      onPressed: _isSaving
                          ? null
                          : () => setState(() => _aiParsedItems = []),
                      child: const Text('Edit'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _aiParsedItems.length,
                    itemBuilder: (context, index) {
                      final u = _aiParsedItems[index];
                      final matched = provider.findMatchingItem(
                        itemId: u.itemId,
                        name: u.name,
                      );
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
                              value: u.selected,
                              onChanged: (v) =>
                                  setState(() => u.selected = v ?? false),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.outOfStock.withAlpha(25),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                '- USE',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.outOfStock,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                matched?.name ?? u.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              '-${StockService.formatQuantity(u.usedQuantity)} ${matched?.unit ?? u.unit}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: AppColors.outOfStock,
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: GradientButton(
                    label: _isSaving
                        ? 'Saving...'
                        : 'Confirm ($selectedAiCount)',
                    icon: Icons.check_rounded,
                    onPressed: selectedAiCount == 0 || _isSaving
                        ? null
                        : _submitAiUsage,
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _ModeTabButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _ModeTabButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: Colors.black.withAlpha(15),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color:
                  selected ? AppColors.primary : AppColors.text.withAlpha(150),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: selected
                    ? AppColors.primary
                    : AppColors.text.withAlpha(150),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
