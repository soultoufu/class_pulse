import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/websocket_service.dart';

/// Provides a WebSocketService keyed by role ("professor" or "student").
final websocketProvider =
    Provider.family<WebSocketService, String>((ref, role) {
  final service = WebSocketService(
    uri: 'ws://localhost:8000/ws/$role',
  );
  ref.onDispose(() => service.dispose());
  return service;
});
