import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class ApiService {
  static const String baseUrl = 'http://localhost:8000';

  /// Upload a PDF file. Returns {"total_slides": N, "slide_urls": [...]}.
  static Future<Map<String, dynamic>> uploadPdf(
    Uint8List bytes,
    String filename,
  ) async {
    final uri = Uri.parse('$baseUrl/api/upload-pdf');
    final request = http.MultipartRequest('POST', uri)
      ..files.add(http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: filename,
      ));
    final streamed = await request.send();
    final body = await streamed.stream.bytesToString();
    return jsonDecode(body) as Map<String, dynamic>;
  }

  /// Send recorded audio for Deepgram transcription.
  static Future<String> sendAudio(Uint8List audioBytes, int slideIndex) async {
    final uri = Uri.parse('$baseUrl/api/transcribe');
    final request = http.MultipartRequest('POST', uri)
      ..files.add(http.MultipartFile.fromBytes(
        'audio',
        audioBytes,
        filename: 'question.wav',
      ))
      ..fields['slide_context'] = '$slideIndex';
    final streamed = await request.send();
    final body = await streamed.stream.bytesToString();
    final data = jsonDecode(body) as Map<String, dynamic>;
    return (data['transcript'] as String?) ?? '';
  }

  /// Build the URL for a slide image.
  static String getSlideUrl(int index) => '$baseUrl/api/slides/$index';

  /// Fetch current session state.
  static Future<Map<String, dynamic>> getSession() async {
    final response = await http.get(Uri.parse('$baseUrl/api/session'));
    return jsonDecode(response.body) as Map<String, dynamic>;
  }
}
