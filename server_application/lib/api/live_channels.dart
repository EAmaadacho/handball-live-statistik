import 'dart:async';

/// One channel per game: every open live view listens on the channel of
/// its game, and the server publishes each change there (ADR-007).
///
/// Example: Lisa and Tom watch game "ydVsnTnc". Max scores, the ticker
/// sends the goal, and both get the new game at once, without asking.
class LiveChannels {
  final Map<String, Set<StreamSink<dynamic>>> _listeners = {};

  /// [listener] gets every message for game [gameId] from now on.
  void listen(String gameId, StreamSink<dynamic> listener) =>
      _listeners.putIfAbsent(gameId, () => {}).add(listener);

  /// [listener] closed its connection and gets nothing more.
  void stopListening(String gameId, StreamSink<dynamic> listener) {
    final listeners = _listeners[gameId];
    listeners?.remove(listener);
    if (listeners != null && listeners.isEmpty) _listeners.remove(gameId);
  }

  /// Sends [message] to everyone listening on game [gameId].
  void publish(String gameId, String message) {
    for (final listener in [...?_listeners[gameId]]) {
      listener.add(message);
    }
  }

  /// How many live views watch game [gameId], e.g. 2 for Lisa and Tom.
  int listenerCount(String gameId) => _listeners[gameId]?.length ?? 0;
}
