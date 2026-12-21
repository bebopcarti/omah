import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/ai_models.dart';
import '../models/item.dart';
import '../models/stock_transaction.dart';
import '../providers/inventory_provider.dart';
import '../services/stock_service.dart';
import '../theme/app_theme.dart';
import 'backend_settings_sheet.dart';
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
  // 0 = choose items manually, 1 = AI Quick Text
  int _selectedMode = 0;

  // Mode 0 state
  final Map<int, double> _usageAmounts = {};

  // Mode 1 state
  final _textController = TextEditingController();
  bool _isParsing = false;
  bool _isSaving = false;
  String? _errorMessage;
  List<ParsedUsageItem> _aiParsedItems = [];

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  Future<void> _analyzeUsageWithAi() async {
    final text = _textController.text.trim();
    if (text.isEmpty) return;

    setState(() {
      _isParsing = true;
      _errorMessage = null;
      _aiParsedItems = [];
    });

    try {
      final provider = context.read<InventoryProvider>();
      final items = await provider.parseUsageNaturalLanguage(text);
      if (!mounted) return;
      setState(() {
        _isParsing = false;
        _aiParsedItems = items;
        if (items.isEmpty) {
          _errorMessage =
              'No consumed items detected. Try specifying item names and amounts.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isParsing = false;
        _errorMessage = e.toString();
      });
    }
  }

  Future<void> _saveManualUsage(List<Item> inventoryItems) async {
    final selected = <ParsedUsageItem>[];
    for (final entry in _usageAmounts.entries) {
      if (entry.value <= 0) continue;
      final item = inventoryItems.cast<Item?>().firstWhere(
            (i) => i?.id == entry.key,
            orElse: () => null,
          );
      if (item == null) continue;
      selected.add(
        ParsedUsageItem(
          name: item.name,
          matchedItemId: item.id,
          usedQuantity: entry.value,
          unit: item.unit,
        ),
      );
    }
    if (selected.isEmpty) return;

    setState(() => _isSaving = true);
    try {
      final provider = context.read<InventoryProvider>();
      final res = await provider.applyUsageItems(
        selected,
        source: StockTransaction.sourceManual,
        note: 'Daily Usage Log',
      );
      if (!mounted) return;
      Navigator.pop(context);
      final msg = res.warnings.isEmpty
          ? 'Usage of ${res.applied} item(s) recorded!'
          : 'Recorded ${res.applied} item(s). Note: ${res.warnings.join('; ')}';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to record usage: $e')),
      );
    }
  }

  Future<void> _saveAiUsage() async {
    final selected = _aiParsedItems.where((u) => u.selected).toList();
    if (selected.isEmpty) return;

    setState(() => _isSaving = true);
    try {
      final provider = context.read<InventoryProvider>();
      final res = await provider.applyUsageItems(
        selected,
        source: StockTransaction.sourceAi,
        note: _textController.text.trim(),
      );
      if (!mounted) return;
      Navigator.pop(context);
      final msg = res.warnings.isEmpty
          ? 'AI usage log saved (${res.applied} item(s))!'
          : 'Saved ${res.applied} item(s). Note: ${res.warnings.join('; ')}';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = 'Failed to save usage: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<InventoryProvider>();
    final items = provider.items.where((i) => i.quantity > 0).toList();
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
                        'Record materials used or consumed (FEFO)',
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

            // MODE 0: MANUAL ITEM PICKER
            if (_selectedMode == 0) ...[
              if (items.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: AppTheme.cardDecoration(),
                  child: const Text(
                    'No available items in inventory yet. Add stock first.',
                    style: TextStyle(fontSize: 13),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final item = items[index];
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
                                            _usageAmounts[id] = (used - 1)
                                                .clamp(0, item.quantity);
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
                                            _usageAmounts[id] = (used + 1)
                                                .clamp(0, item.quantity);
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
                          ? 'Record usage ($totalSelectedManual item)'
                          : 'Select items used'),
                  icon: Icons.check_rounded,
                  onPressed: totalSelectedManual == 0 || _isSaving
                      ? null
                      : () => _saveManualUsage(items),
                ),
              ),
            ]

            // MODE 1: AI QUICK TEXT
            else ...[
              TextField(
                controller: _textController,
                maxLines: 2,
                onChanged: (_) {
                  if (_aiParsedItems.isNotEmpty || _errorMessage != null) {
                    setState(() {
                      _aiParsedItems = [];
                      _errorMessage = null;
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
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ActionChip(
                    label: const Text(
                      'Use 3 eggs and 200ml of oil',
                      style: TextStyle(fontSize: 11),
                    ),
                    onPressed: _isParsing
                        ? null
                        : () {
                            _textController.text =
                                'Finished cooking using 3 eggs and 200ml of oil';
                            _analyzeUsageWithAi();
                          },
                  ),
                  ActionChip(
                    label: const Text(
                      '1 pouch of dish soap used up',
                      style: TextStyle(fontSize: 11),
                    ),
                    onPressed: _isParsing
                        ? null
                        : () {
                            _textController.text =
                                '1 pouch of dish soap used up';
                            _analyzeUsageWithAi();
                          },
                  ),
                ],
              ),
              const SizedBox(height: 14),

              if (_errorMessage != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AppColors.outOfStock.withAlpha(24),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.outOfStock.withAlpha(80),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.outOfStock,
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
                    label: _isParsing ? 'Analyzing...' : 'Detect Usage with AI',
                    icon: Icons.auto_awesome_rounded,
                    onPressed: _isParsing ? null : _analyzeUsageWithAi,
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
                        matchedItemId: u.matchedItemId,
                        name: u.name,
                      );
                      final notFound = matched == null;
                      final exceedsStock =
                          matched != null && u.usedQuantity > matched.quantity;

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
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    matched?.name ?? u.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    notFound
                                        ? 'Not found in inventory'
                                        : exceedsStock
                                            ? 'Only ${StockService.formatQuantity(matched.quantity)} ${matched.unit} available'
                                            : 'Available: ${StockService.formatQuantity(matched.quantity)} ${matched.unit}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: (notFound || exceedsStock)
                                          ? AppColors.outOfStock
                                          : AppColors.text.withAlpha(150),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              '-${StockService.formatQuantity(u.usedQuantity)} ${u.unit}',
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
                    onPressed:
                        selectedAiCount == 0 || _isSaving ? null : _saveAiUsage,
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
