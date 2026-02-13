import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A single student question within a cluster.
class MemberQuestion {
  final String transcript;
  final DateTime timestamp;

  const MemberQuestion({
    required this.transcript,
    required this.timestamp,
  });
}

/// A group of similar student questions, identified by [clusterId].
/// When multiple students ask the same thing, they share a cluster.
class QuestionCluster {
  final String clusterId;
  final String representativeTranscript;
  final int slideIndex;
  final int count;
  final List<MemberQuestion> memberQuestions;
  final DateTime timestamp;

  const QuestionCluster({
    required this.clusterId,
    required this.representativeTranscript,
    required this.slideIndex,
    required this.count,
    required this.memberQuestions,
    required this.timestamp,
  });
}

class QuestionsNotifier extends StateNotifier<List<QuestionCluster>> {
  QuestionsNotifier() : super([]);

  /// Insert a new cluster or update an existing one (by clusterId).
  /// Updated clusters move to the top of the list.
  void upsertCluster(QuestionCluster cluster) {
    final index = state.indexWhere((c) => c.clusterId == cluster.clusterId);
    if (index >= 0) {
      // Replace existing cluster and move to top
      final updated = [...state];
      updated.removeAt(index);
      state = [cluster, ...updated];
    } else {
      // New cluster — prepend
      state = [cluster, ...state];
    }
  }

  void clear() {
    state = [];
  }
}

final questionsProvider =
    StateNotifierProvider<QuestionsNotifier, List<QuestionCluster>>((ref) {
  return QuestionsNotifier();
});

/// Tracks the number of connected students (professor-side only).
final studentCountProvider = StateProvider<int>((ref) => 0);

/// Live interim transcript from a student who is currently speaking.
/// Shown on the professor's screen as a "Student is asking..." indicator.
/// Cleared when the final question_cluster_update arrives.
class InterimTranscript {
  final String text;
  final int slideIndex;

  const InterimTranscript({this.text = '', this.slideIndex = 0});
  bool get isEmpty => text.isEmpty;
}

final interimTranscriptProvider =
    StateProvider<InterimTranscript>((ref) => const InterimTranscript());
