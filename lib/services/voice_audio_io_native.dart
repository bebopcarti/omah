import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<String> createTempAudioPath(String extension) async {
  final dir = await getTemporaryDirectory();
  final cleanExt = extension.startsWith('.') ? extension.substring(1) : extension;
  final fileName =
      'omahsaya_voice_${DateTime.now().millisecondsSinceEpoch}.$cleanExt';
  return p.join(dir.path, fileName);
}

Future<Uint8List> readRecordedAudioBytes(String path) async {
  final file = File(path);
  if (!await file.exists()) {
    throw const FileSystemException('Recorded audio file was not found.');
  }
  return file.readAsBytes();
}

Future<void> deleteTempAudioFile(String? path) async {
  if (path == null || path.trim().isEmpty) return;
  try {
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
  } catch (_) {
    // Ignore cleanup errors on temp files.
  }
}
