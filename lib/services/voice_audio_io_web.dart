import 'dart:typed_data';

import 'package:http/http.dart' as http;

Future<String> createTempAudioPath(String extension) async => '';

Future<Uint8List> readRecordedAudioBytes(String path) async {
  return http.readBytes(Uri.parse(path));
}

Future<void> deleteTempAudioFile(String? path) async {}
