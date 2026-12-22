import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';

import '../models/ai_models.dart';
import '../models/stock_transaction.dart';
import '../providers/inventory_provider.dart';
import '../services/stock_service.dart';
import '../services/voice_audio_io.dart';
import '../theme/app_theme.dart';
import 'camera_and_backend.dart';
import 'gradient_widgets.dart';

/// Determines which backend voice endpoint and inventory operation to run.
enum VoiceLogMode {
  /// Add (`IN`) and/or deduct (`OUT`) items via `/api/v1/voice/parse-stock`.
  stock,

  /// Deduct consumed items (`OUT` only) via `/api/v1/voice/parse-usage`.
  usage,
}

/// Captured audio payload returned when stopping a recording.
class VoiceRecordingResult {
  final Uint8List bytes;
  final String fileName;
  final Duration duration;

  const VoiceRecordingResult({
    required this.bytes,
    required this.fileName,
    required this.duration,
  });
}

/// Encapsulates cross-platform audio recording lifecycle with `package:record`.
class VoiceRecorderHelper {
  static const Duration maxDuration = Duration(seconds: 60);

  final AudioRecorder _recorder = AudioRecorder();
  String? _currentPath;
  String _currentExtension = 'wav';
  DateTime? _startedAt;

  Stream<Amplitude> onAmplitudeChanged([
    Duration interval = const Duration(milliseconds: 90),
  ]) =>
      _recorder.onAmplitudeChanged(interval);

  Future<bool> hasPermission({bool request = true}) =>
      _recorder.hasPermission(request: request);

  Future<bool> isRecording() => _recorder.isRecording();

  /// Starts recording using the best supported encoder for the current platform.
  /// Returns `false` if microphone permission was denied.
  Future<bool> start() async {
    final granted = await _recorder.hasPermission();
    if (!granted) return false;

    final AudioEncoder encoder;
    final String ext;
    if (!kIsWeb && await _recorder.isEncoderSupported(AudioEncoder.aacLc)) {
      encoder = AudioEncoder.aacLc;
      ext = 'm4a';
    } else {
      encoder = AudioEncoder.wav;
      ext = 'wav';
    }

    _currentExtension = ext;
    final path = await createTempAudioPath(ext);
    _currentPath = path.isEmpty ? null : path;

    final config = RecordConfig(
      encoder: encoder,
      bitRate: encoder == AudioEncoder.aacLc ? 64000 : 128000,
      sampleRate: 16000,
      numChannels: 1,
      autoGain: true,
      echoCancel: true,
      noiseSuppress: true,
    );

    await _recorder.start(config, path: path);
    _startedAt = DateTime.now();
    return true;
  }

  /// Stops recording, reads the recorded bytes, and cleans up any temp file.
  Future<VoiceRecordingResult?> stopAndRead() async {
    final startedAt = _startedAt;
    _startedAt = null;
    final outputPath = await _recorder.stop();
    final effectivePath = (outputPath != null && outputPath.isNotEmpty)
        ? outputPath
        : _currentPath;
    _currentPath = null;

    if (effectivePath == null || effectivePath.isEmpty) {
      return null;
    }

    try {
      final bytes = await readRecordedAudioBytes(effectivePath);
      final elapsed = startedAt != null
          ? DateTime.now().difference(startedAt)
          : Duration.zero;
      final fileName =
          'voice_${DateTime.now().millisecondsSinceEpoch}.$_currentExtension';
      return VoiceRecordingResult(
        bytes: bytes,
        fileName: fileName,
        duration: elapsed,
      );
    } finally {
      await deleteTempAudioFile(effectivePath);
    }
  }

  /// Cancels an active recording and removes any temporary file.
  Future<void> cancel() async {
    _startedAt = null;
    final pathToClean = _currentPath;
    _currentPath = null;
    try {
      if (await _recorder.isRecording()) {
        await _recorder.cancel();
      }
    } catch (_) {
      // Ignore platform errors during cancel.
    } finally {
      await deleteTempAudioFile(pathToClean);
    }
  }

  Future<void> dispose() async {
    await cancel();
    await _recorder.dispose();
  }
}

/// Opens the OmahSaya AI Voice Logging bottom sheet.
void showVoiceLogSheet(
  BuildContext context, {
  VoiceLogMode initialMode = VoiceLogMode.stock,
  bool autoStart = false,
}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _VoiceLogSheet(
      initialMode: initialMode,
      autoStart: autoStart,
    ),
  );
}

enum _VoiceStep { idle, recording, processing, confirm, error }

class _VoiceLogSheet extends StatefulWidget {
  final VoiceLogMode initialMode;
  final bool autoStart;

  const _VoiceLogSheet({
    required this.initialMode,
    this.autoStart = false,
  });

  @override
  State<_VoiceLogSheet> createState() => _VoiceLogSheetState();
}

class _VoiceLogSheetState extends State<_VoiceLogSheet>
    with SingleTickerProviderStateMixin {
  final VoiceRecorderHelper _recorder = VoiceRecorderHelper();
  late final AnimationController _pulseController;
  final TextEditingController _transcriptEditController =
      TextEditingController();

  late VoiceLogMode _mode;
  _VoiceStep _step = _VoiceStep.idle;

  Timer? _durationTimer;
  StreamSubscription<Amplitude>? _ampSub;
  Duration _elapsed = Duration.zero;
  final List<double> _waveLevels = List<double>.filled(14, 0.18);

  String _transcript = '';
  bool _isEditingTranscript = false;
  bool _isReparsingText = false;
  bool _isSaving = false;
  bool _aiPowered = true;
  String? _statusNotice;
  String? _errorMessage;

  List<ParsedStockAction> _stockActions = [];
  List<ParsedUsageItem> _usageItems = [];

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    if (widget.autoStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _startRecording();
      });
    }
  }

  @override
  void dispose() {
    _stopTimersAndStreams();
    _pulseController.dispose();
    _transcriptEditController.dispose();
    unawaited(_recorder.dispose());
    super.dispose();
  }

  void _stopTimersAndStreams() {
    _durationTimer?.cancel();
    _durationTimer = null;
    _ampSub?.cancel();
    _ampSub = null;
    if (_pulseController.isAnimating) {
      _pulseController.stop();
      _pulseController.reset();
    }
  }

  void _switchMode(VoiceLogMode next) {
    if (_mode == next ||
        _step == _VoiceStep.recording ||
        _step == _VoiceStep.processing ||
        _isSaving) {
      return;
    }
    setState(() {
      _mode = next;
      _step = _VoiceStep.idle;
      _transcript = '';
      _isEditingTranscript = false;
      _statusNotice = null;
      _errorMessage = null;
      _stockActions = [];
      _usageItems = [];
    });
  }

  Future<void> _startRecording() async {
    if (_mode == VoiceLogMode.usage) {
      final hasStock =
          context.read<InventoryProvider>().items.any((i) => i.quantity > 0);
      if (!hasStock) {
        setState(() {
          _errorMessage =
              'No available stock in Inventory to log usage. Switch to Stock Activity to add items.';
          _step = _VoiceStep.error;
        });
        return;
      }
    }

    setState(() {
      _errorMessage = null;
      _statusNotice = null;
      _isEditingTranscript = false;
    });

    try {
      final started = await _recorder.start();
      if (!mounted) return;
      if (!started) {
        setState(() {
          _errorMessage =
              'Microphone permission was denied. Please enable microphone access in your device settings and try again.';
          _step = _VoiceStep.error;
        });
        return;
      }

      _elapsed = Duration.zero;
      for (var i = 0; i < _waveLevels.length; i++) {
        _waveLevels[i] = 0.18;
      }
      _pulseController.repeat(reverse: true);

      _durationTimer?.cancel();
      _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _elapsed += const Duration(seconds: 1));
        if (_elapsed >= VoiceRecorderHelper.maxDuration) {
          _stopAndAnalyze();
        }
      });

      _ampSub?.cancel();
      _ampSub = _recorder.onAmplitudeChanged().listen((amp) {
        if (!mounted || _step != _VoiceStep.recording) return;
        // Convert dBFS (-50..0) to normalized height [0.15..1.0].
        final db = amp.current.isFinite ? amp.current : -50.0;
        final normalized = ((db + 50.0) / 50.0).clamp(0.15, 1.0);
        setState(() {
          _waveLevels.removeAt(0);
          _waveLevels.add(normalized);
        });
      });

      setState(() => _step = _VoiceStep.recording);
    } catch (e) {
      _stopTimersAndStreams();
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Unable to start microphone recording: $e';
        _step = _VoiceStep.error;
      });
    }
  }

  Future<void> _cancelRecording() async {
    _stopTimersAndStreams();
    await _recorder.cancel();
    if (!mounted) return;
    setState(() {
      _elapsed = Duration.zero;
      _step = _VoiceStep.idle;
    });
  }

  Future<void> _stopAndAnalyze() async {
    if (_step != _VoiceStep.recording) return;
    _stopTimersAndStreams();

    setState(() {
      _step = _VoiceStep.processing;
      _errorMessage = null;
      _statusNotice = null;
    });

    try {
      final result = await _recorder.stopAndRead();
      if (!mounted) return;

      if (result == null || result.bytes.length < 256) {
        setState(() {
          _errorMessage =
              'Recording was too short or empty. Tap the mic and speak clearly for at least 1 second.';
          _step = _VoiceStep.error;
        });
        return;
      }

      final provider = context.read<InventoryProvider>();
      if (_mode == VoiceLogMode.stock) {
        final parsed = await provider.parseStockVoice(
          result.bytes,
          fileName: result.fileName,
        );
        if (!mounted) return;
        setState(() {
          _transcript = parsed.transcript;
          _transcriptEditController.text = parsed.transcript;
          _stockActions = parsed.actions;
          _usageItems = [];
          _aiPowered = parsed.aiPowered;
          if (!parsed.aiPowered) {
            _statusNotice =
                'Gemini API key is not configured on the backend server. Configure GEMINI_API_KEY for voice transcription.';
          } else if (parsed.actions.isEmpty) {
            _statusNotice = parsed.transcript.isEmpty
                ? 'Could not hear any speech clearly. Try speaking closer to the microphone.'
                : 'No stock changes detected from your speech. You can edit the transcript or record again.';
          }
          _step = _VoiceStep.confirm;
        });
      } else {
        final parsed = await provider.parseUsageVoice(
          result.bytes,
          fileName: result.fileName,
        );
        if (!mounted) return;
        setState(() {
          _transcript = parsed.transcript;
          _transcriptEditController.text = parsed.transcript;
          _usageItems = parsed.items;
          _stockActions = [];
          _aiPowered = parsed.aiPowered;
          if (!parsed.aiPowered) {
            _statusNotice =
                'Gemini API key is not configured on the backend server. Configure GEMINI_API_KEY for voice transcription.';
          } else if (parsed.items.isEmpty) {
            _statusNotice = parsed.transcript.isEmpty
                ? 'Could not hear any speech clearly. Try speaking closer to the microphone.'
                : 'No matching available items found in Inventory. Edit the transcript or try again.';
          }
          _step = _VoiceStep.confirm;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
        _step = _VoiceStep.error;
      });
    }
  }

  Future<void> _reparseEditedTranscript() async {
    final text = _transcriptEditController.text.trim();
    if (text.isEmpty) return;

    setState(() {
      _isReparsingText = true;
      _statusNotice = null;
    });

    try {
      final provider = context.read<InventoryProvider>();
      if (_mode == VoiceLogMode.stock) {
        final actions = await provider.parseStockNaturalLanguage(text);
        if (!mounted) return;
        setState(() {
          _transcript = text;
          _stockActions = actions;
          _isEditingTranscript = false;
          _isReparsingText = false;
          if (actions.isEmpty) {
            _statusNotice =
                'No stock changes detected. Try mentioning item names and quantities.';
          }
        });
      } else {
        final items = await provider.parseUsageNaturalLanguage(text);
        if (!mounted) return;
        setState(() {
          _transcript = text;
          _usageItems = items;
          _isEditingTranscript = false;
          _isReparsingText = false;
          if (items.isEmpty) {
            _statusNotice =
                'No matching available items found in your Inventory.';
          }
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isReparsingText = false;
        _statusNotice = e.toString();
      });
    }
  }

  Future<void> _pickExpiryDate(ParsedStockAction action) async {
    final now = DateTime.now();
    final initial = action.expiryDate != null && action.expiryDate!.isAfter(now)
        ? action.expiryDate!
        : now.add(const Duration(days: 7));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365 * 5)),
    );
    if (picked != null && mounted) {
      setState(() => action.expiryDate = picked);
    }
  }

  Future<void> _confirmAndSave() async {
    final provider = context.read<InventoryProvider>();
    final messenger = ScaffoldMessenger.of(context);

    if (_mode == VoiceLogMode.stock) {
      final selected = _stockActions.where((a) => a.selected).toList();
      if (selected.isEmpty) return;

      setState(() => _isSaving = true);
      try {
        final res = await provider.applyAiStockActions(
          selected,
          rawText: _transcript.isNotEmpty
              ? 'Voice Log: $_transcript'
              : 'Voice Stock Log',
        );
        if (!mounted) return;
        Navigator.pop(context);
        final msg = res.warnings.isEmpty
            ? 'Updated stock for ${res.applied} item(s) via voice!'
            : 'Updated ${res.applied} item(s). Note: ${res.warnings.join('; ')}';
        messenger.showSnackBar(SnackBar(content: Text(msg)));
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _isSaving = false;
          _statusNotice = 'Failed to save stock changes: $e';
        });
      }
    } else {
      final selected = _usageItems.where((u) => u.selected).toList();
      if (selected.isEmpty) return;

      setState(() => _isSaving = true);
      try {
        final res = await provider.applyUsageItems(
          selected,
          source: StockTransaction.sourceAi,
          note: _transcript.isNotEmpty
              ? 'Voice Usage: $_transcript'
              : 'Voice Usage Log',
        );
        if (!mounted) return;
        Navigator.pop(context);
        final msg = res.warnings.isEmpty
            ? 'Recorded usage for ${res.applied} item(s) via voice!'
            : 'Recorded ${res.applied} item(s). Note: ${res.warnings.join('; ')}';
        messenger.showSnackBar(SnackBar(content: Text(msg)));
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _isSaving = false;
          _statusNotice = 'Failed to record usage: $e';
        });
      }
    }
  }

  String _formatDuration(Duration d) {
    final mins = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<InventoryProvider>();
    final selectedCount = _mode == VoiceLogMode.stock
        ? _stockActions.where((a) => a.selected).length
        : _usageItems.where((u) => u.selected).length;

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

              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withAlpha(25),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.mic_rounded,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'AI Voice Log',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          _mode == VoiceLogMode.stock
                              ? 'Speak in Indonesian or English to add/use stock'
                              : 'Speak to log items used or consumed today',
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
              const SizedBox(height: 16),

              // Mode switcher (Stock Activity vs Daily Usage)
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.black.withAlpha(12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _VoiceModeTab(
                        label: 'Stock Activity',
                        icon: Icons.swap_vert_rounded,
                        selected: _mode == VoiceLogMode.stock,
                        onTap: () => _switchMode(VoiceLogMode.stock),
                      ),
                    ),
                    Expanded(
                      child: _VoiceModeTab(
                        label: 'Daily Usage',
                        icon: Icons.remove_circle_outline_rounded,
                        selected: _mode == VoiceLogMode.usage,
                        onTap: () => _switchMode(VoiceLogMode.usage),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              if (_step == _VoiceStep.idle) _buildIdleView(),
              if (_step == _VoiceStep.recording) _buildRecordingView(),
              if (_step == _VoiceStep.processing) _buildProcessingView(),
              if (_step == _VoiceStep.error) _buildErrorView(),
              if (_step == _VoiceStep.confirm)
                _buildConfirmView(provider, selectedCount),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildIdleView() {
    final examples = _mode == VoiceLogMode.stock
        ? const [
            '"Beli 2 karton susu dan 1 tray telur"',
            '"Bought 1 kg rice & used 200ml cooking oil"',
          ]
        : const [
            '"Habis masak pakai 3 butir telur dan 200ml minyak"',
            '"Used 2 eggs and 1 pack of coffee"',
          ];

    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.primary.withAlpha(14),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.primary.withAlpha(45)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Try saying:',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: AppColors.primary.withAlpha(210),
                ),
              ),
              const SizedBox(height: 6),
              for (final ex in examples)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.format_quote_rounded,
                        size: 14,
                        color: AppColors.secondary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          ex,
                          style: TextStyle(
                            fontSize: 12,
                            fontStyle: FontStyle.italic,
                            color: AppColors.text.withAlpha(190),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 26),
        Center(
          child: GestureDetector(
            onTap: _startRecording,
            child: Container(
              width: 92,
              height: 92,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    AppColors.plumDeep,
                    AppColors.primary,
                    AppColors.plumSoft,
                  ],
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withAlpha(90),
                    blurRadius: 22,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: const Icon(
                Icons.mic_rounded,
                color: Colors.white,
                size: 42,
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'Tap the microphone to start speaking',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
        const SizedBox(height: 4),
        Text(
          'Supports Indonesian, English, or mixed speech',
          style: TextStyle(
            fontSize: 12,
            color: AppColors.text.withAlpha(150),
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _buildRecordingView() {
    return Column(
      children: [
        const SizedBox(height: 6),
        // Live waveform visualizer
        Container(
          height: 76,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: AppTheme.cardDecoration(),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              for (var i = 0; i < _waveLevels.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 90),
                  width: 5,
                  height: math.max(8, _waveLevels[i] * 46),
                  decoration: BoxDecoration(
                    color: i.isEven ? AppColors.primary : AppColors.outOfStock,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Pulsing active mic indicator + timer
        AnimatedBuilder(
          animation: _pulseController,
          builder: (context, child) {
            final scale = 1.0 + (_pulseController.value * 0.18);
            return Stack(
              alignment: Alignment.center,
              children: [
                Transform.scale(
                  scale: scale,
                  child: Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.outOfStock.withAlpha(40),
                    ),
                  ),
                ),
                child!,
              ],
            );
          },
          child: GestureDetector(
            onTap: _stopAndAnalyze,
            child: Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.outOfStock,
                boxShadow: [
                  BoxShadow(
                    color: AppColors.outOfStock.withAlpha(90),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: const Icon(
                Icons.stop_rounded,
                color: Colors.white,
                size: 36,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(
                color: AppColors.outOfStock,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'Listening  •  ${_formatDuration(_elapsed)}',
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Tap the red button when finished speaking',
          style: TextStyle(
            fontSize: 12,
            color: AppColors.text.withAlpha(150),
          ),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _cancelRecording,
                icon: const Icon(Icons.close_rounded, size: 18),
                label: const Text('Cancel'),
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
                label: 'Done & Analyze',
                icon: Icons.auto_awesome_rounded,
                onPressed: _stopAndAnalyze,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildProcessingView() {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 38),
      child: Center(
        child: Column(
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text(
              'Transcribing & Analyzing Voice...',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
            ),
            SizedBox(height: 4),
            Text(
              'Matching spoken items with your inventory',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorView() {
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.outOfStock.withAlpha(24),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.outOfStock.withAlpha(90)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                color: AppColors.outOfStock,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _errorMessage ?? 'Voice logging failed.',
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.outOfStock,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  showBackendSettingsSheet(context);
                },
                icon: const Icon(Icons.dns_rounded, size: 18),
                label: const Text('Server'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: GradientButton(
                label: 'Try Again',
                icon: Icons.mic_rounded,
                onPressed: () => setState(() {
                  _errorMessage = null;
                  _step = _VoiceStep.idle;
                }),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildConfirmView(InventoryProvider provider, int selectedCount) {
    final hasResults = _mode == VoiceLogMode.stock
        ? _stockActions.isNotEmpty
        : _usageItems.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Transcript card
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: AppTheme.cardDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.graphic_eq_rounded,
                        size: 16,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Transcript',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary.withAlpha(220),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        onPressed: _isSaving || _isReparsingText
                            ? null
                            : () => setState(() {
                                  _isEditingTranscript = !_isEditingTranscript;
                                  _transcriptEditController.text = _transcript;
                                }),
                        icon: Icon(
                          _isEditingTranscript
                              ? Icons.close_rounded
                              : Icons.edit_rounded,
                          size: 14,
                        ),
                        label: Text(
                          _isEditingTranscript ? 'Cancel' : 'Edit',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        onPressed: _isSaving ? null : _startRecording,
                        icon: const Icon(Icons.mic_rounded, size: 14),
                        label: const Text(
                          'Re-record',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (_isEditingTranscript) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _transcriptEditController,
                  maxLines: 2,
                  decoration: InputDecoration(
                    hintText: 'Edit what you said...',
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    onPressed:
                        _isReparsingText ? null : _reparseEditedTranscript,
                    icon: _isReparsingText
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.auto_awesome_rounded, size: 16),
                    label: Text(
                      _isReparsingText ? 'Re-analyzing...' : 'Re-analyze',
                    ),
                  ),
                ),
              ] else ...[
                const SizedBox(height: 4),
                Text(
                  _transcript.isNotEmpty
                      ? '"$_transcript"'
                      : '(No speech transcribed)',
                  style: TextStyle(
                    fontSize: 13,
                    fontStyle: FontStyle.italic,
                    color: _transcript.isNotEmpty
                        ? AppColors.text
                        : AppColors.text.withAlpha(130),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (_statusNotice != null) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: AppColors.lowStock.withAlpha(24),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.lowStock.withAlpha(80)),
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
                if (!_aiPowered)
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

        if (!hasResults) ...[
          SizedBox(
            width: double.infinity,
            child: GradientButton(
              label: 'Record Again',
              icon: Icons.mic_rounded,
              onPressed: _startRecording,
            ),
          ),
        ] else ...[
          Text(
            _mode == VoiceLogMode.stock
                ? 'Confirm detected stock changes ($selectedCount selected):'
                : 'Confirm stock to deduct ($selectedCount selected):',
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: _mode == VoiceLogMode.stock
                ? _buildStockActionsList(provider)
                : _buildUsageItemsList(provider),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: GradientButton(
              label: _isSaving
                  ? 'Saving...'
                  : (_mode == VoiceLogMode.stock
                      ? 'Save to Inventory ($selectedCount)'
                      : 'Record Usage ($selectedCount)'),
              icon: Icons.check_rounded,
              onPressed:
                  selectedCount == 0 || _isSaving ? null : _confirmAndSave,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildStockActionsList(InventoryProvider provider) {
    return ListView.separated(
      shrinkWrap: true,
      itemCount: _stockActions.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final act = _stockActions[index];
        final isAddition = act.type == StockTransaction.typeIn;
        final badgeColor =
            isAddition ? AppColors.available : AppColors.outOfStock;
        final matched = provider.findMatchingItem(
          itemId: act.itemId,
          name: act.name,
        );

        return Opacity(
          opacity: act.selected ? 1.0 : 0.5,
          child: Container(
            padding: const EdgeInsets.fromLTRB(4, 8, 12, 10),
            decoration: AppTheme.cardDecoration(),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Checkbox(
                  value: act.selected,
                  onChanged: (v) => setState(() => act.selected = v ?? false),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: badgeColor.withAlpha(28),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Text(
                              isAddition ? '+ IN' : '- OUT',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: badgeColor,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              matched?.name ?? act.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        matched != null
                            ? 'Matched • ${StockService.formatQuantity(matched.quantity)} ${matched.unit} in stock'
                            : (isAddition
                                ? 'New item • ${act.category}'
                                : 'Not found in inventory'),
                        style: TextStyle(
                          fontSize: 11,
                          color: (!isAddition && matched == null)
                              ? AppColors.outOfStock
                              : AppColors.text.withAlpha(150),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _QuantityStepper(
                            quantity: act.quantity,
                            unit: matched?.unit ?? act.unit,
                            accentColor: badgeColor,
                            prefix: isAddition ? '+' : '-',
                            onDecrement: () {
                              if (act.quantity > 1) {
                                setState(() => act.quantity = double.parse(
                                    (act.quantity - 1).toStringAsFixed(3)));
                              } else if (act.quantity > 0.25) {
                                setState(() => act.quantity = double.parse(
                                    (act.quantity - 0.25).toStringAsFixed(3)));
                              }
                            },
                            onIncrement: () {
                              final next = act.quantity + 1;
                              final maxOut = matched?.quantity;
                              final capped = (!isAddition && maxOut != null)
                                  ? next.clamp(0.01, maxOut)
                                  : next;
                              setState(() => act.quantity =
                                  double.parse(capped.toStringAsFixed(3)));
                            },
                          ),
                          if (isAddition)
                            InkWell(
                              onTap: () => _pickExpiryDate(act),
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.lowStock.withAlpha(26),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.event_rounded,
                                      size: 13,
                                      color: AppColors.lowStock,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      act.expiryDate != null
                                          ? 'Exp ${act.expiryDate!.day}/${act.expiryDate!.month}/${act.expiryDate!.year.toString().substring(2)}'
                                          : 'Set Exp',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.lowStock,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildUsageItemsList(InventoryProvider provider) {
    return ListView.separated(
      shrinkWrap: true,
      itemCount: _usageItems.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final usage = _usageItems[index];
        final matched = provider.findMatchingItem(
          itemId: usage.itemId,
          name: usage.name,
        );
        final maxQty = matched?.quantity ?? usage.usedQuantity;

        return Opacity(
          opacity: usage.selected ? 1.0 : 0.5,
          child: Container(
            padding: const EdgeInsets.fromLTRB(4, 8, 12, 10),
            decoration: AppTheme.cardDecoration(),
            child: Row(
              children: [
                Checkbox(
                  value: usage.selected,
                  onChanged: (v) =>
                      setState(() => usage.selected = v ?? false),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.outOfStock.withAlpha(26),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: const Text(
                              '- USE',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: AppColors.outOfStock,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              matched?.name ?? usage.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (matched != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          'Available: ${StockService.formatQuantity(matched.quantity)} ${matched.unit}',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.text.withAlpha(150),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                _QuantityStepper(
                  quantity: usage.usedQuantity,
                  unit: matched?.unit ?? usage.unit,
                  accentColor: AppColors.outOfStock,
                  prefix: '-',
                  onDecrement: () {
                    if (usage.usedQuantity > 1) {
                      setState(() => usage.usedQuantity = double.parse(
                          (usage.usedQuantity - 1).toStringAsFixed(3)));
                    } else if (usage.usedQuantity > 0.25) {
                      setState(() => usage.usedQuantity = double.parse(
                          (usage.usedQuantity - 0.25).toStringAsFixed(3)));
                    }
                  },
                  onIncrement: () {
                    if (usage.usedQuantity < maxQty) {
                      final next = (usage.usedQuantity + 1).clamp(0.01, maxQty);
                      setState(() => usage.usedQuantity =
                          double.parse(next.toStringAsFixed(3)));
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _QuantityStepper extends StatelessWidget {
  final double quantity;
  final String unit;
  final Color accentColor;
  final String prefix;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;

  const _QuantityStepper({
    required this.quantity,
    required this.unit,
    required this.accentColor,
    required this.prefix,
    required this.onDecrement,
    required this.onIncrement,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: onDecrement,
            borderRadius: BorderRadius.circular(10),
            child: const Padding(
              padding: EdgeInsets.all(6),
              child: Icon(Icons.remove_rounded, size: 15),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              '$prefix${StockService.formatQuantity(quantity)} $unit',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12,
                color: accentColor,
              ),
            ),
          ),
          InkWell(
            onTap: onIncrement,
            borderRadius: BorderRadius.circular(10),
            child: const Padding(
              padding: EdgeInsets.all(6),
              child: Icon(Icons.add_rounded, size: 15),
            ),
          ),
        ],
      ),
    );
  }
}

class _VoiceModeTab extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _VoiceModeTab({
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
