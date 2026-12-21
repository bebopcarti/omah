import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/ai_models.dart';
import '../providers/inventory_provider.dart';
import '../theme/app_theme.dart';
import 'gradient_widgets.dart';

void showBackendSettingsSheet(BuildContext context) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _BackendSettingsSheet(),
  );
}

class _BackendSettingsSheet extends StatefulWidget {
  const _BackendSettingsSheet();

  @override
  State<_BackendSettingsSheet> createState() => _BackendSettingsSheetState();
}

class _BackendSettingsSheetState extends State<_BackendSettingsSheet> {
  late final TextEditingController _urlController;
  bool _isTesting = false;
  BackendHealthStatus? _status;

  @override
  void initState() {
    super.initState();
    final provider = context.read<InventoryProvider>();
    _urlController = TextEditingController(text: provider.backendUrl);
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    setState(() {
      _isTesting = true;
      _status = null;
    });
    final provider = context.read<InventoryProvider>();
    final result = await provider.testBackendConnection(_urlController.text);
    if (!mounted) return;
    setState(() {
      _isTesting = false;
      _status = result;
    });
  }

  Future<void> _save() async {
    final provider = context.read<InventoryProvider>();
    await provider.setBackendUrl(_urlController.text);
    if (!mounted) return;
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('AI Backend URL saved: ${provider.backendUrl}'),
      ),
    );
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
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.dns_rounded,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'AI Backend Server',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Dockerized FastAPI + RapidOCR + Gemini',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.text.withAlpha(160),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _urlController,
              keyboardType: TextInputType.url,
              decoration: AppTheme.inputDecoration('Backend Base URL').copyWith(
                hintText: 'http://10.0.2.2:2323',
                prefixIcon: const Icon(Icons.link_rounded),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ActionChip(
                  label: const Text(
                    'Emulator (10.0.2.2:2323)',
                    style: TextStyle(fontSize: 11),
                  ),
                  onPressed: () {
                    _urlController.text = 'http://10.0.2.2:2323';
                    setState(() => _status = null);
                  },
                ),
                ActionChip(
                  label: const Text(
                    'Localhost (127.0.0.1:2323)',
                    style: TextStyle(fontSize: 11),
                  ),
                  onPressed: () {
                    _urlController.text = 'http://127.0.0.1:2323';
                    setState(() => _status = null);
                  },
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (_status != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: (_status!.ok
                          ? AppColors.available
                          : AppColors.outOfStock)
                      .withAlpha(24),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: (_status!.ok
                            ? AppColors.available
                            : AppColors.outOfStock)
                        .withAlpha(90),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _status!.ok
                              ? Icons.check_circle_rounded
                              : Icons.error_outline_rounded,
                          size: 18,
                          color: _status!.ok
                              ? AppColors.available
                              : AppColors.outOfStock,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _status!.ok
                                ? 'Connected to OmahSaya AI Backend'
                                : (_status!.errorMessage ?? 'Connection failed'),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _status!.ok
                                  ? AppColors.available
                                  : AppColors.outOfStock,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_status!.ok) ...[
                      const SizedBox(height: 6),
                      Text(
                        'RapidOCR: ${_status!.ocrReady ? "Ready" : "Unavailable"}  •  '
                        'Gemini: ${_status!.geminiConfigured ? _status!.geminiModel : "Not configured (fallback mode)"}',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.text.withAlpha(180),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isTesting ? null : _testConnection,
                    icon: _isTesting
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.wifi_tethering_rounded, size: 18),
                    label: Text(_isTesting ? 'Testing...' : 'Test'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: GradientButton(
                    label: 'Save Server URL',
                    icon: Icons.check_rounded,
                    onPressed: _save,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
