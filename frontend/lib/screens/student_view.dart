import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import '../providers/session_provider.dart';
import '../providers/websocket_provider.dart';
import '../widgets/slide_viewer.dart';
import '../widgets/mic_button.dart';

class StudentViewScreen extends ConsumerStatefulWidget {
  const StudentViewScreen({super.key});

  @override
  ConsumerState<StudentViewScreen> createState() => _StudentViewScreenState();
}

class _StudentViewScreenState extends ConsumerState<StudentViewScreen> {
  StreamSubscription<Map<String, dynamic>>? _wsSub;

  @override
  void initState() {
    super.initState();
    _connectWebSocket();
  }

  Future<void> _connectWebSocket() async {
    final ws = ref.read(websocketProvider('student'));
    await ws.connect();
    ref.read(sessionProvider.notifier).setConnected(true);

    _wsSub = ws.messageStream.listen((message) {
      final type = message['type'] as String?;
      switch (type) {
        case 'sync':
          ref.read(sessionProvider.notifier).syncState(
                index: message['index'] as int,
                total: message['total'] as int,
              );
          break;
        case 'slide_changed':
          ref.read(sessionProvider.notifier).syncState(
                index: message['index'] as int,
                total: message['total'] as int,
              );
          break;
        case 'session_reset':
          ref
              .read(sessionProvider.notifier)
              .resetSession(message['total'] as int);
          break;
      }
    });
  }

  @override
  void dispose() {
    _wsSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final theme = ShadTheme.of(context);

    return Scaffold(
      backgroundColor: theme.colorScheme.background,
      body: ShadToaster(
        child: Column(
          children: [
            // Top bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border(
                  bottom: BorderSide(color: theme.colorScheme.border),
                ),
              ),
              child: Row(
                children: [
                  Icon(Icons.school_outlined,
                      color: theme.colorScheme.primary, size: 28),
                  const SizedBox(width: 12),
                  Text(
                    'ClassPulse',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.foreground,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.green.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'Student',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Colors.green,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: session.isConnected ? Colors.green : Colors.red,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    session.isConnected ? 'Connected' : 'Disconnected',
                    style: theme.textTheme.muted,
                  ),
                ],
              ),
            ),

            // Slide viewer
            const Expanded(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: SlideViewer(),
              ),
            ),

            // Bottom status bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border(
                  top: BorderSide(color: theme.colorScheme.border),
                ),
              ),
              child: Row(
                children: [
                  Text(
                    session.totalSlides > 0
                        ? 'Slide ${session.currentSlideIndex + 1} of ${session.totalSlides}'
                        : 'Waiting for professor to start...',
                    style: theme.textTheme.muted,
                  ),
                  const Spacer(),
                  Text(
                    'Tap the mic to ask a question',
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.mutedForeground,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: const MicButton(),
    );
  }
}
