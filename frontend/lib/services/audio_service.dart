import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:record/record.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class AudioService {
  final AudioRecorder _recorder = AudioRecorder();
  StreamSubscription<Uint8List>? _audioSubscription;
  WebSocketChannel? _transcribeChannel;
  bool _isRecording = false;

  // Must match Deepgram streaming options on the backend
  static const int sampleRate = 16000;
  static const int numChannels = 1;

  bool get isRecording => _isRecording;

  /// Stream of transcript messages from the backend.
  /// Emits maps like:
  ///   {"type": "transcript_interim", "text": "partial..."}
  ///   {"type": "transcript_final", "text": "Complete."}
  ///   {"type": "transcript_done"}
  ///   {"type": "error", "message": "..."}
  final _transcriptController =
      StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get transcriptStream =>
      _transcriptController.stream;

  Future<bool> hasPermission() async {
    return await _recorder.hasPermission();
  }

  /// Start streaming audio to the backend's /ws/transcribe endpoint.
  /// Audio chunks are sent as binary WebSocket frames (raw PCM16).
  Future<void> startRecording(int slideIndex) async {
    if (_isRecording) return;
    if (!await hasPermission()) return;

    // 1. Open a WebSocket to the backend transcription proxy
    _transcribeChannel = WebSocketChannel.connect(
      Uri.parse('ws://localhost:8000/ws/transcribe'),
    );
    await _transcribeChannel!.ready;

    // Listen for transcript responses from the backend
    _transcribeChannel!.stream.listen(
      (data) {
        try {
          final msg = jsonDecode(data as String) as Map<String, dynamic>;
          _transcriptController.add(msg);
        } catch (_) {}
      },
      onError: (e) {
        _transcriptController
            .add({'type': 'error', 'message': e.toString()});
      },
      onDone: () {
        // Connection closed — send a done signal if we haven't already
        _transcriptController.add({'type': 'transcript_done'});
      },
    );

    // 2. Send start control message with slide context
    _transcribeChannel!.sink.add(jsonEncode({
      'type': 'start',
      'slide_index': slideIndex,
    }));

    // 3. Start mic recording and stream raw PCM chunks to the WebSocket
    final stream = await _recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: sampleRate,
        numChannels: numChannels,
      ),
    );

    _audioSubscription = stream.listen((chunk) {
      // Send raw PCM bytes as binary WebSocket frame
      _transcribeChannel?.sink.add(chunk);
    });

    _isRecording = true;
  }

  /// Stop recording and signal the backend to finalize transcription.
  Future<void> stopRecording() async {
    if (!_isRecording) return;

    // Stop the mic
    await _recorder.stop();
    await _audioSubscription?.cancel();
    _audioSubscription = null;
    _isRecording = false;

    // Tell the backend we're done sending audio
    try {
      _transcribeChannel?.sink.add(jsonEncode({'type': 'stop'}));
    } catch (_) {}

    // Give the backend a moment to send final transcripts before closing
    await Future.delayed(const Duration(seconds: 2));

    _transcribeChannel?.sink.close();
    _transcribeChannel = null;
  }

  void dispose() {
    _audioSubscription?.cancel();
    _transcribeChannel?.sink.close();
    _recorder.dispose();
    _transcriptController.close();
  }
}
