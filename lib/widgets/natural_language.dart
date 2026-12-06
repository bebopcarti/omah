import 'package:flutter/material.dart';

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
  List<_ParsedAction> _parsedResults = [];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _simulateParse() async {
    if (_controller.text.trim().isEmpty) return;
    setState(() => _isParsing = true);
    await Future.delayed(const Duration(milliseconds: 900));

    // DUMMY HASIL PARSING AI PAKE SUARA
    if (mounted) {
      setState(() {
        _isParsing = false;
        _parsedResults = [
          _ParsedAction(
            type: 'IN',
            name: 'Telur Ayam',
            qty: 1,
            unit: 'tray',
          ),
          _ParsedAction(
            type: 'OUT',
            name: 'Beras Pandan Wangi',
            qty: 1.5,
            unit: 'kg',
          ),
        ];
      });
    }
  }

  @override
  Widget build(BuildContext context) {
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
              'Enter your stock activity:',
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
              decoration: InputDecoration(
                hintText:
                'Example: "Just bought a tray of eggs, and also got 1.5kg of rice"',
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

            // contoh cepat
            Wrap(
              spacing: 8,
              children: [
                ActionChip(
                  label: const Text(
                    '+ buy 2 cartons of milk & 1 loaf of bread',
                    style: TextStyle(fontSize: 11),
                  ),
                  onPressed: () {
                    _controller.text = 'Buy 2 cartons of milk & 1 loaf of bread';
                    _simulateParse();
                  },
                ),
                ActionChip(
                  label: const Text(
                    '- Use 500ml of cooking oil',
                    style: TextStyle(fontSize: 11),
                  ),
                  onPressed: () {
                    _controller.text = 'Use 500ml of cooking oil';
                    _simulateParse();
                  },
                ),
              ],
            ),
            const SizedBox(height: 14),

            if (_parsedResults.isEmpty)
              SizedBox(
                width: double.infinity,
                child: GradientButton(
                  label: _isParsing ? 'Processing...' : 'Processing...',
                  icon: Icons.bolt_rounded,
                  onPressed: _isParsing ? null : _simulateParse,
                ),
              )
            else ...[
              const Text(
                'Confirmation stock changes:',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
              const SizedBox(height: 8),
              ..._parsedResults.map((act) {
                final isAddition = act.type == 'IN';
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
                          act.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Text(
                        '${act.qty} ${act.unit}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: GradientButton(
                  label: 'Save to Inventory',
                  icon: Icons.check_rounded,
                  onPressed: () {
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Stock log successfully updated!'),
                      ),
                    );
                  },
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
  final String type; // 'IN' atau 'OUT'
  final String name;
  final double qty;
  final String unit;

  _ParsedAction({
    required this.type,
    required this.name,
    required this.qty,
    required this.unit,
  });
}