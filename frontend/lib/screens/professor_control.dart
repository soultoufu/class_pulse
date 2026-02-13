import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import '../providers/session_provider.dart';
import '../providers/websocket_provider.dart';
import '../providers/questions_provider.dart';
import '../services/api_service.dart';
import '../widgets/slide_viewer.dart';
import '../widgets/question_card.dart';

class ProfessorControlScreen extends ConsumerStatefulWidget {
  const ProfessorControlScreen({super.key});

  @override
  ConsumerState<ProfessorControlScreen> createState() =>
      _ProfessorControlScreenState();
}

class _ProfessorControlScreenState
    extends ConsumerState<ProfessorControlScreen> {
  StreamSubscription<Map<String, dynamic>>? _wsSub;
  bool _isUploading = false;

  @override
  void initState() {
    super.initState();
    _connectWebSocket();
  }

  Future<void> _connectWebSocket() async {
    final ws = ref.read(websocketProvider('professor'));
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
        case 'transcript_interim':
          ref.read(interimTranscriptProvider.notifier).state =
              InterimTranscript(
            text: message['text'] as String? ?? '',
            slideIndex: message['slide_index'] as int? ?? 0,
          );
          break;
        case 'question_cluster_update':
          // Clear the interim indicator — final transcript arrived
          ref.read(interimTranscriptProvider.notifier).state =
              const InterimTranscript();

          final members = (message['member_questions'] as List<dynamic>)
              .map((m) => MemberQuestion(
                    transcript: m['transcript'] as String,
                    timestamp: DateTime.tryParse(
                            m['timestamp'] as String? ?? '') ??
                        DateTime.now(),
                  ))
              .toList();

          ref.read(questionsProvider.notifier).upsertCluster(
                QuestionCluster(
                  clusterId: message['cluster_id'] as String,
                  representativeTranscript:
                      message['representative_transcript'] as String,
                  slideIndex: message['slide_index'] as int,
                  count: message['count'] as int,
                  memberQuestions: members,
                  timestamp: DateTime.tryParse(
                          message['timestamp'] as String? ?? '') ??
                      DateTime.now(),
                ),
              );
          break;
        case 'student_count':
          ref.read(studentCountProvider.notifier).state =
              message['count'] as int;
          break;
      }
    });
  }

  @override
  void dispose() {
    _wsSub?.cancel();
    super.dispose();
  }

  Future<void> _uploadPdf() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;

    final file = result.files.first;
    final Uint8List? bytes = file.bytes;
    if (bytes == null) return;

    setState(() => _isUploading = true);
    try {
      await ApiService.uploadPdf(bytes, file.name);
    } catch (e) {
      if (mounted) {
        ShadToaster.of(context).show(
          ShadToast.destructive(
            title: const Text('Upload failed'),
            description: Text('$e'),
          ),
        );
      }
    }
    if (mounted) setState(() => _isUploading = false);
  }

  void _nextSlide() {
    ref.read(websocketProvider('professor')).send({'type': 'next_slide'});
  }

  void _prevSlide() {
    ref.read(websocketProvider('professor')).send({'type': 'prev_slide'});
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final questions = ref.watch(questionsProvider);
    final studentCount = ref.watch(studentCountProvider);
    final interim = ref.watch(interimTranscriptProvider);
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
                      color: theme.colorScheme.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      'Professor',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Icon(Icons.people_outline,
                      size: 18, color: theme.colorScheme.mutedForeground),
                  const SizedBox(width: 4),
                  Text(
                    '$studentCount student${studentCount == 1 ? '' : 's'}',
                    style: theme.textTheme.muted,
                  ),
                  const SizedBox(width: 16),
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

            // Main content
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Left: Slide viewer + controls
                  Expanded(
                    flex: 3,
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          const Expanded(child: SlideViewer()),
                          const SizedBox(height: 16),

                          // Navigation controls
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              ShadButton.outline(
                                onPressed: session.currentSlideIndex > 0
                                    ? _prevSlide
                                    : null,
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.chevron_left, size: 18),
                                    SizedBox(width: 4),
                                    Text('Previous'),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 16),
                              ShadButton(
                                onPressed: session.currentSlideIndex <
                                        session.totalSlides - 1
                                    ? _nextSlide
                                    : null,
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text('Next'),
                                    SizedBox(width: 4),
                                    Icon(Icons.chevron_right, size: 18),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),

                          // Upload button
                          ShadButton.secondary(
                            onPressed: _isUploading ? null : _uploadPdf,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_isUploading)
                                  const Padding(
                                    padding: EdgeInsets.only(right: 8),
                                    child: SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    ),
                                  )
                                else
                                  const Padding(
                                    padding: EdgeInsets.only(right: 8),
                                    child: Icon(Icons.upload_file, size: 18),
                                  ),
                                Text(_isUploading
                                    ? 'Uploading...'
                                    : 'Upload PDF'),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Divider
                  VerticalDivider(
                    width: 1,
                    color: theme.colorScheme.border,
                  ),

                  // Right: Question feed
                  Expanded(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
                          child: Row(
                            children: [
                              Text(
                                'Student Questions',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: theme.colorScheme.foreground,
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (questions.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.primary,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    '${questions.fold<int>(0, (sum, c) => sum + c.count)}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        // Live interim transcript indicator
                        if (!interim.isEmpty)
                          Padding(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 24),
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              margin: const EdgeInsets.only(bottom: 12),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary
                                    .withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: theme.colorScheme.primary
                                      .withValues(alpha: 0.2),
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: theme.colorScheme.primary,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Student is asking…',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: theme.colorScheme.primary,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          interim.text,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontStyle: FontStyle.italic,
                                            color:
                                                theme.colorScheme.foreground,
                                          ),
                                        ),
                                        if (interim.slideIndex > 0)
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(top: 4),
                                            child: Text(
                                              'Slide ${interim.slideIndex + 1}',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: theme.colorScheme
                                                    .mutedForeground,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                        Expanded(
                          child: questions.isEmpty
                              ? Center(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.question_answer_outlined,
                                        size: 48,
                                        color:
                                            theme.colorScheme.mutedForeground,
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        'No questions yet',
                                        style: theme.textTheme.muted,
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Student voice questions will\nappear here in real-time',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color:
                                              theme.colorScheme.mutedForeground,
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : ListView.separated(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 24),
                                  itemCount: questions.length,
                                  separatorBuilder: (_, __) =>
                                      const SizedBox(height: 12),
                                  itemBuilder: (context, index) {
                                    return QuestionCard(
                                        cluster: questions[index]);
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
