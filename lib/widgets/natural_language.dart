import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/ai_models.dart';
import '../providers/inventory_provider.dart';
import '../services/stock_service.dart';
import '../theme/app_theme.dart';
import 'backend_settings_sheet.dart';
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
  String? _errorMessage;
  List<ParsedStockAction> _parsedResults = [];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _analyzeWithAi() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;

    setState(() {
      _isParsing = true;
      _errorMessage = null;
      _parsedResults = [];
    });

    try {
      final provider = context.read<InventoryProvider>();
      final actions = await provider.parseStockNaturalLanguage(text);
      if (!mounted) return;
      setState(() {
        _isParsing = false;
        _parsedResults = actions;
        if (actions.isEmpty) {
          _errorMessage =
              'No stock actions detected. Try mentioning item names and quantities.';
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

  Future<void> _saveActions() async {
    final selected = _parsedResults.where((a) => a.selected).toList();
    if (selected.isEmpty) return;

    setState(() => _isSaving = true);
    try {
      final provider = context.read<InventoryProvider>();
      final res = await provider.applyAiStockActions(
        selected,
        rawText: _controller.text.trim(),
      );
      if (!mounted) return;
      Navigator.pop(context);
      final msg = res.warnings.isEmpty
          ? '${res.applied} stock action(s) saved to inventory!'
          : 'Saved ${res.applied} action(s). Note: ${res.warnings.join('; ')}';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = 'Failed to save stock actions: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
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
              'Enter your stock activity in Indonesian or English:',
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
                if (_parsedResults.isNotEmpty || _errorMessage != null) {
                  setState(() {
                    _parsedResults = [];
                    _errorMessage = null;
                  });
                }
              },
              decoration: InputDecoration(
                hintText:
                    'Example: "Bought 1 tray of eggs, and used 500ml of cooking oil"',
                hintStyle: const TextStyle(fontSize: 13),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 10),

            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ActionChip(
                  label: const Text(
                    '+ buy 2 cartons of milk & 1 loaf of bread',
                    style: TextStyle(fontSize: 11),
                  ),
                  onPressed: _isParsing
                      ? null
                      : () {
                          _controller.text =
                              'Buy 2 cartons of milk & 1 loaf of bread';
                          _analyzeWithAi();
                        },
                ),
                ActionChip(
                  label: const Text(
                    '- Use 500ml of cooking oil',
                    style: TextStyle(fontSize: 11),
                  ),
                  onPressed: _isParsing
                      ? null
                      : () {
                          _controller.text = 'Use 500ml of cooking oil';
                          _analyzeWithAi();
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

            if (_parsedResults.isEmpty)
              SizedBox(
                width: double.infinity,
                child: GradientButton(
                  label:
                      _isParsing ? 'Analyzing with Gemini...' : 'Analyze Activity',
                  icon: Icons.bolt_rounded,
                  onPressed: _isParsing ? null : _analyzeWithAi,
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
                    final isAddition = act.type == 'IN';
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
                                  act.matchedItemId != null
                                      ? 'Matched in inventory'
                                      : (isAddition
                                          ? 'New • ${act.category}'
                                          : 'Not found in inventory'),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: (!isAddition &&
                                            act.matchedItemId == null)
                                        ? AppColors.outOfStock
                                        : AppColors.text.withAlpha(150),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '${StockService.formatQuantity(act.quantity)} ${act.unit}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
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
                  onPressed:
                      selectedCount == 0 || _isSaving ? null : _saveActions,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
