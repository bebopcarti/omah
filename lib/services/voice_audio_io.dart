import 'dart:typed_data';

import 'voice_audio_io_native.dart'
    if (dart.library.js_interop) 'voice_audio_io_web.dart' as impl;

/// Creates a temporary file path for native recording, or returns an empty
/// string on Web (where `record_web` records to an in-memory blob URL).
Future<String> createTempAudioPath(String extension) =>
    impl.createTempAudioPath(extension);

/// Reads recorded audio bytes from a native file path or Web blob URL.
Future<Uint8List> readRecordedAudioBytes(String path) =>
    impl.readRecordedAudioBytes(path);

/// Cleans up a temporary recorded audio file on native platforms.
Future<void> deleteTempAudioFile(String? path) =>
    impl.deleteTempAudioFile(path);
