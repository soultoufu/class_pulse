import 'dart:async';
import 'dart:developer' as dev;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import '../providers/session_provider.dart';
import '../services/audio_service.dart';

/// Tracks whether the mic is currently recording.
final recordingStateProvider = StateProvider<bool>((ref) => false);

/// Tracks whether audio is being sent/transcribed.
final sendingStateProvider = StateProvider<bool>((ref) => false);

/// Live transcript text shown to the student while recording.
final liveTranscriptProvider = StateProvider<String>((ref) => '');

class MicButton extends ConsumerStatefulWidget {
  const MicButton({super.key});

  @override
  ConsumerState<MicButton> createState() => _MicButtonState();
}

class _MicButtonState extends ConsumerState<MicButton> {
  final AudioService _audio = AudioService();
  StreamSubscription<Map<String, dynamic>>? _transcriptSub;

  @override
  void initState() {
    super.initState();
    // Listen to transcript stream from the AudioService
    _transcriptSub = _audio.transcriptStream.listen(_onTranscript);
  }

  @override
  void dispose() {
    _transcriptSub?.cancel();
    _audio.dispose();
    super.dispose();
  }

  void _onTranscript(Map<String, dynamic> msg) {
    final type = msg['type'] as String?;
    switch (type) {
      case 'transcript_interim':
        ref.read(liveTranscriptProvider.notifier).state =
            msg['text'] as String? ?? '';
        break;
      case 'transcript_final':
        ref.read(liveTranscriptProvider.notifier).state =
            msg['text'] as String? ?? '';
        break;
      case 'transcript_done':
        dev.log('[MicButton] Transcription done');
        ref.read(sendingStateProvider.notifier).state = false;
        final transcript = ref.read(liveTranscriptProvider);
        if (transcript.isNotEmpty && mounted) {
          ShadToaster.of(context).show(
            const ShadToast(
              title: Text('Question sent!'),
              description:
                  Text('Your question has been sent to the professor.'),
            ),
          );
        }
        // Clear after a delay so user can see the final text briefly
        Future.delayed(const Duration(seconds: 3), () {
          if (mounted) {
            ref.read(liveTranscriptProvider.notifier).state = '';
          }
        });
        break;
      case 'error':
        dev.log('[MicButton] Transcript error: ${msg['message']}');
        ref.read(sendingStateProvider.notifier).state = false;
        if (mounted) {
          ShadToaster.of(context).show(
            ShadToast.destructive(
              title: const Text('Transcription error'),
              description: Text(msg['message'] as String? ?? 'Unknown error'),
            ),
          );
        }
        break;
    }
  }

  Future<void> _toggle() async {
    final isRecording = ref.read(recordingStateProvider);
    final isSending = ref.read(sendingStateProvider);
    if (isSending) return;

    if (!isRecording) {
      // Start recording
      try {
        final slideIndex = ref.read(sessionProvider).currentSlideIndex;
        ref.read(liveTranscriptProvider.notifier).state = '';
        await _audio.startRecording(slideIndex);
        ref.read(recordingStateProvider.notifier).state = true;
        dev.log('[MicButton] Recording started (slide $slideIndex)');
      } catch (e, st) {
        dev.log('[MicButton] Failed to start recording: $e', stackTrace: st);
        if (mounted) {
          ShadToaster.of(context).show(
            ShadToast.destructive(
              title: const Text('Mic error'),
              description: Text(
                  'Could not start recording. Check microphone permissions.\n$e'),
            ),
          );
        }
      }
    } else {
      // Stop recording — backend will finalize and send transcript_done
      ref.read(recordingStateProvider.notifier).state = false;
      ref.read(sendingStateProvider.notifier).state = true;
      dev.log('[MicButton] Stopping recording...');

      try {
        await _audio.stopRecording();
      } catch (e, st) {
        dev.log('[MicButton] Error stopping: $e', stackTrace: st);
        ref.read(sendingStateProvider.notifier).state = false;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isRecording = ref.watch(recordingStateProvider);
    final isSending = ref.watch(sendingStateProvider);
    final liveTranscript = ref.watch(liveTranscriptProvider);
    final theme = ShadTheme.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        // Live transcript bubble — shows as words appear
        if (liveTranscript.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 280),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: theme.colorScheme.border),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Text(
                liveTranscript,
                style: TextStyle(
                  fontSize: 13,
                  color: theme.colorScheme.foreground,
                ),
              ),
            ),
          ),

        // Recording indicator
        if (isRecording)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.red.shade200),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Colors.red,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    'Recording... Tap to send',
                    style: TextStyle(fontSize: 12, color: Colors.red),
                  ),
                ],
              ),
            ),
          ),

        // Mic FAB
        SizedBox(
          width: 56,
          height: 56,
          child: FloatingActionButton(
            onPressed: isSending ? null : _toggle,
            backgroundColor:
                isRecording ? Colors.red : theme.colorScheme.primary,
            child: isSending
                ? const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Icon(
                    isRecording ? Icons.stop : Icons.mic,
                    color: Colors.white,
                  ),
          ),
        ),
      ],
    );
  }
}
