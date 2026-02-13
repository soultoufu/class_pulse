import 'package:flutter_riverpod/flutter_riverpod.dart';

class SessionState {
  final int currentSlideIndex;
  final int totalSlides;
  final bool isConnected;

  const SessionState({
    this.currentSlideIndex = 0,
    this.totalSlides = 0,
    this.isConnected = false,
  });

  SessionState copyWith({
    int? currentSlideIndex,
    int? totalSlides,
    bool? isConnected,
  }) {
    return SessionState(
      currentSlideIndex: currentSlideIndex ?? this.currentSlideIndex,
      totalSlides: totalSlides ?? this.totalSlides,
      isConnected: isConnected ?? this.isConnected,
    );
  }
}

class SessionNotifier extends StateNotifier<SessionState> {
  SessionNotifier() : super(const SessionState());

  void setSlideIndex(int index) {
    state = state.copyWith(currentSlideIndex: index);
  }

  void setTotalSlides(int total) {
    state = state.copyWith(totalSlides: total);
  }

  void setConnected(bool connected) {
    state = state.copyWith(isConnected: connected);
  }

  void syncState({required int index, required int total}) {
    state = state.copyWith(currentSlideIndex: index, totalSlides: total);
  }

  void resetSession(int total) {
    state = state.copyWith(currentSlideIndex: 0, totalSlides: total);
  }
}

final sessionProvider =
    StateNotifierProvider<SessionNotifier, SessionState>((ref) {
  return SessionNotifier();
});
