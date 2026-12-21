import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/ai_models.dart';
import '../providers/inventory_provider.dart';
import '../theme/app_theme.dart';
import 'gradient_widgets.dart';

typedef CapturedPhoto = ({Uint8List bytes, String fileName});

String formatCameraLabel(CameraDescription camera, int index) {
  final lens = switch (camera.lensDirection) {
    CameraLensDirection.back => 'Back',
    CameraLensDirection.front => 'Front',
    CameraLensDirection.external => 'External',
  };
  final rawName = camera.name.trim();
  if (rawName.isEmpty || RegExp(r'^\d+$').hasMatch(rawName)) {
    return '$lens Camera #${index + 1}';
  }
  return '$rawName ($lens)';
}

/// Full-screen live camera capture for receipt OCR (works on Android & Chrome Web).
class TakePictureScreen extends StatefulWidget {
  const TakePictureScreen({
    super.key,
    required this.camera,
    this.allCameras = const [],
  });

  final CameraDescription camera;
  final List<CameraDescription> allCameras;

  @override
  State<TakePictureScreen> createState() => _TakePictureScreenState();
}

class _TakePictureScreenState extends State<TakePictureScreen> {
  CameraController? _controller;
  Future<void>? _initializeControllerFuture;
  late CameraDescription _activeCamera;
  bool _isCapturing = false;
  bool _flashOn = false;
  String? _initError;

  @override
  void initState() {
    super.initState();
    _activeCamera = widget.camera;
    _startCamera(_activeCamera);
  }

  void _startCamera(CameraDescription cam) {
    final prev = _controller;
    _controller = null;
    _flashOn = false;
    _initError = null;

    final controller = CameraController(
      cam,
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );
    _controller = controller;
    _initializeControllerFuture = () async {
      await prev?.dispose();
      try {
        await controller.initialize();
      } catch (e) {
        if (mounted) {
          setState(() => _initError = 'Failed to open camera: $e');
        }
        rethrow;
      }
    }();
    if (mounted) setState(() {});
  }

  Future<void> _switchCamera() async {
    if (widget.allCameras.length < 2) return;
    final idx =
        widget.allCameras.indexWhere((c) => c.name == _activeCamera.name);
    final next = widget.allCameras[(idx + 1) % widget.allCameras.length];
    _activeCamera = next;
    _startCamera(next);
  }

  Future<void> _toggleFlash() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || kIsWeb) return;
    try {
      final next = !_flashOn;
      await controller
          .setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _flashOn = next);
    } catch (_) {
      // Some cameras/emulators don't support flash
    }
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null || _isCapturing) return;
    setState(() => _isCapturing = true);
    try {
      await _initializeControllerFuture;
      final XFile photo = await controller.takePicture();
      final bytes = await photo.readAsBytes();
      if (!mounted) return;
      final safeName = photo.name.trim().isNotEmpty
          ? photo.name.trim()
          : 'receipt_${DateTime.now().millisecondsSinceEpoch}.jpg';
      Navigator.pop<CapturedPhoto>(context, (bytes: bytes, fileName: safeName));
    } catch (e) {
      if (!mounted) return;
      setState(() => _isCapturing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to capture photo: $e')),
      );
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text(
          'Capture Receipt',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        actions: [
          if (!kIsWeb)
            IconButton(
              tooltip: _flashOn ? 'Turn flash off' : 'Turn flash on',
              icon: Icon(
                _flashOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
              ),
              onPressed: _toggleFlash,
            ),
          if (widget.allCameras.length > 1)
            IconButton(
              tooltip: 'Switch camera',
              icon: const Icon(Icons.cameraswitch_rounded),
              onPressed: _switchCamera,
            ),
        ],
      ),
      body: FutureBuilder<void>(
        future: _initializeControllerFuture,
        builder: (context, snapshot) {
          if (_initError != null || snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.videocam_off_rounded,
                      color: Colors.white70,
                      size: 48,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _initError ?? 'Camera unavailable: ${snapshot.error}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Back'),
                    ),
                  ],
                ),
              ),
            );
          }

          final controller = _controller;
          if (snapshot.connectionState != ConnectionState.done ||
              controller == null ||
              !controller.value.isInitialized) {
            return const Center(
              child: CircularProgressIndicator(color: Colors.white),
            );
          }

          return Stack(
            fit: StackFit.expand,
            children: [
              Center(child: CameraPreview(controller)),
              // Subtle receipt framing guide
              IgnorePointer(
                child: Center(
                  child: Container(
                    margin: const EdgeInsets.symmetric(
                      horizontal: 28,
                      vertical: 52,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: Colors.white.withAlpha(180),
                        width: 2,
                      ),
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 20,
                right: 20,
                top: 14,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withAlpha(150),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      'Align receipt text clearly inside the frame',
                      style: TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 28,
                child: Center(
                  child: GestureDetector(
                    onTap: _isCapturing ? null : _capture,
                    child: Container(
                      width: 74,
                      height: 74,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 4),
                        color: _isCapturing
                            ? Colors.white38
                            : Colors.white.withAlpha(220),
                      ),
                      child: _isCapturing
                          ? const Padding(
                              padding: EdgeInsets.all(20),
                              child: CircularProgressIndicator(
                                strokeWidth: 3,
                                color: AppColors.primary,
                              ),
                            )
                          : const Icon(
                              Icons.camera_alt_rounded,
                              size: 32,
                              color: AppColors.primary,
                            ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Bottom sheet to configure both AI Backend URL and preferred Camera device.
void showBackendSettingsSheet(BuildContext context) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _CameraAndBackendSheet(),
  );
}

class _CameraAndBackendSheet extends StatefulWidget {
  const _CameraAndBackendSheet();

  @override
  State<_CameraAndBackendSheet> createState() => _CameraAndBackendSheetState();
}

class _CameraAndBackendSheetState extends State<_CameraAndBackendSheet> {
  late final TextEditingController _urlController;
  String? _selectedCameraName;
  bool _isTesting = false;
  BackendHealthStatus? _status;

  @override
  void initState() {
    super.initState();
    final provider = context.read<InventoryProvider>();
    _urlController = TextEditingController(text: provider.backendUrl);
    _selectedCameraName = provider.selectedCameraName;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadCameras();
    });
  }

  Future<void> _loadCameras() async {
    final provider = context.read<InventoryProvider>();
    await provider.refreshCameras();
    if (!mounted) return;
    setState(() {
      _selectedCameraName = provider.selectedCamera?.name;
    });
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
    if (_selectedCameraName != null && _selectedCameraName!.isNotEmpty) {
      await provider.setSelectedCamera(_selectedCameraName!);
    }
    if (!mounted) return;
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Saved server (${provider.backendUrl}) & camera settings'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<InventoryProvider>();
    final cameras = provider.cameras;
    final dropdownValue =
        cameras.any((c) => c.name == _selectedCameraName)
            ? _selectedCameraName
            : (cameras.isNotEmpty ? cameras.first.name : null);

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
        child: SingleChildScrollView(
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
                      Icons.settings_rounded,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Camera & AI Server',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Configure receipt camera & FastAPI OCR backend',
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

              // ---------------- CAMERA CONFIG ----------------
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Camera Device',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  TextButton.icon(
                    onPressed: provider.isLoadingCameras ? null : _loadCameras,
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Detect', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              if (provider.isLoadingCameras)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 10),
                      Text(
                        'Detecting available cameras...',
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                )
              else if (cameras.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: AppTheme.cardDecoration(),
                  child: Text(
                    provider.cameraError ??
                        'No camera detected yet. Allow camera access and tap Detect.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.text.withAlpha(170),
                    ),
                  ),
                )
              else
                DropdownButtonFormField<String>(
                  key: ValueKey(dropdownValue),
                  initialValue: dropdownValue,
                  isExpanded: true,
                  decoration: AppTheme.inputDecoration('Active Camera').copyWith(
                    prefixIcon: const Icon(Icons.videocam_rounded),
                  ),
                  items: [
                    for (var i = 0; i < cameras.length; i++)
                      DropdownMenuItem(
                        value: cameras[i].name,
                        child: Text(
                          formatCameraLabel(cameras[i], i),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _selectedCameraName = v),
                ),

              const SizedBox(height: 18),

              // ---------------- BACKEND URL CONFIG ----------------
              const Text(
                'AI Backend Server URL',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _urlController,
                keyboardType: TextInputType.url,
                decoration:
                    AppTheme.inputDecoration('Backend Base URL').copyWith(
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
                                  : (_status!.errorMessage ??
                                      'Connection failed'),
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
                      label: 'Save Settings',
                      icon: Icons.check_rounded,
                      onPressed: _save,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
