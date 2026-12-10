import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/item.dart';
import '../models/stock_transaction.dart';
import '../providers/inventory_provider.dart';
import '../services/stock_service.dart';
import '../theme/app_theme.dart';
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
  List<_UsagePreviewItem> _aiParsedItems = [];

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  /// Mencocokkan teks pengguna dengan item yang tersedia di database
  Future<void> _parseUsageText(List<Item> availableItems) async {
    final input = _textController.text.trim();
    if (input.isEmpty) return;

    setState(() {
      _isParsing = true;
      _aiParsedItems = [];
    });

    await Future.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;

    final lowerInput = input.toLowerCase();
    final List<_UsagePreviewItem> matched = [];

    for (final item in availableItems) {
      if (item.id == null || item.quantity <= 0) continue;
      final itemNameLower = item.name.toLowerCase();
      final firstWord = itemNameLower.split(' ').first;

      if (lowerInput.contains(itemNameLower) ||
          (firstWord.length >= 3 && lowerInput.contains(firstWord))) {
        // Cari angka tepat sebelum nama barang (misal: "3 telur" atau "200ml minyak")
        final regex = RegExp(
          r'(\d+(?:[.,]\d+)?)\s*(?:ml|gr|g|kg|l|liter|pcs|pouch|pack|box|carton|item|butir|bungkus)?\s*(?:of\s+)?' +
              RegExp.escape(firstWord),
        );
        final match = regex.firstMatch(lowerInput);
        double parsedQty = 1.0;

        if (match != null) {
          final rawNum = double.tryParse(match.group(1)!.replaceAll(',', '.'));
          if (rawNum != null && rawNum > 0) {
            // Konversi sederhana ml/gr ke liter/kg jika unit item di database liter/kg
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
          _UsagePreviewItem(
            item: item,
            usedQty: double.parse(cappedQty.toStringAsFixed(3)),
          ),
        );
      }
    }

    setState(() {
      _isParsing = false;
      _aiParsedItems = matched;
    });

    if (matched.isEmpty && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No matching items found in your Inventory. Try mentioning the item name.',
          ),
        ),
      );
    }
  }

  /// Simpan pemakaian Mode 0 ke SQLite via InventoryProvider
  Future<void> _submitManualUsage(
      BuildContext context,
      List<Item> availableItems,
      ) async {
    final provider = context.read<InventoryProvider>();
    final messenger = ScaffoldMessenger.of(context);

    final selectedEntries =
    _usageAmounts.entries.where((e) => e.value > 0).toList();
    if (selectedEntries.isEmpty) return;

    setState(() => _isSaving = true);
    int recordedCount = 0;

    for (final entry in selectedEntries) {
      final item = availableItems.where((i) => i.id == entry.key).firstOrNull;
      if (item == null) continue;

      final err = await provider.adjustStock(
        item: item,
        type: StockTransaction.typeOut,
        change: entry.value,
        note: 'Daily usage log',
      );
      if (err == null) recordedCount++;
    }

    if (!mounted) return;
    setState(() => _isSaving = false);
    Navigator.pop(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text('Recorded usage for $recordedCount item(s)!'),
      ),
    );
  }

  /// Simpan pemakaian Mode 1 (AI Quick Text) ke SQLite via InventoryProvider
  Future<void> _submitAiUsage(BuildContext context) async {
    if (_aiParsedItems.isEmpty) return;
    final provider = context.read<InventoryProvider>();
    final messenger = ScaffoldMessenger.of(context);

    setState(() => _isSaving = true);
    int recordedCount = 0;

    for (final parsed in _aiParsedItems) {
      final err = await provider.adjustStock(
        item: parsed.item,
        type: 'out',
        change: parsed.usedQty,
        note: 'AI Quick Text: ${_textController.text.trim()}',
      );
      if (err == null) recordedCount++;
    }

    if (!mounted) return;
    setState(() => _isSaving = false);
    Navigator.pop(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text('Recorded usage for $recordedCount item(s)!'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final allItems = context.watch<InventoryProvider>().items;
    final availableItems =
    allItems.where((item) => item.id != null && item.quantity > 0).toList();

    final totalSelectedManual =
        _usageAmounts.values.where((v) => v > 0).length;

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

            // header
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

            // segmented switcher (pilih manual vs AI quick text)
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
                            // stepper pemakaian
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
                      : () => _submitManualUsage(context, availableItems),
                ),
              ),
            ]

            // MODE 1: AI QUICK TEXT
            else ...[
              TextField(
                controller: _textController,
                maxLines: 2,
                onChanged: (_) {
                  if (_aiParsedItems.isNotEmpty) {
                    setState(() => _aiParsedItems = []);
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
                  children: [
                    for (final sample in availableItems.take(2))
                      ActionChip(
                        label: Text(
                          'Used 1 ${sample.unit} ${sample.name}',
                          style: const TextStyle(fontSize: 11),
                        ),
                        onPressed: () {
                          _textController.text =
                          'Used 1 ${sample.unit} ${sample.name}';
                          _parseUsageText(availableItems);
                        },
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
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
                const Text(
                  'Stock to be reduced:',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
                const SizedBox(height: 8),
                ..._aiParsedItems.map(
                      (u) => Container(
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
                            u.item.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Text(
                          '-${StockService.formatQuantity(u.usedQty)} ${u.item.unit}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.outOfStock,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: GradientButton(
                    label: _isSaving ? 'Saving...' : 'Confirm',
                    icon: Icons.check_rounded,
                    onPressed:
                    _isSaving ? null : () => _submitAiUsage(context),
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
              color: selected ? AppColors.primary : AppColors.text.withAlpha(150),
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

class _UsagePreviewItem {
  final Item item;
  final double usedQty;

  _UsagePreviewItem({
    required this.item,
    required this.usedQty,
  });
}