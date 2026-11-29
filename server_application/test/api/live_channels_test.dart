import 'dart:async';

import 'package:server_application/api/live_channels.dart';
import 'package:test/test.dart';

/// A live view that only collects what it receives.
class FakeViewer {
  final _controller = StreamController<String>();
  late final StreamSink<String> sink = _controller.sink;
  final List<String> received = [];

  FakeViewer() {
    _controller.stream.listen(received.add);
  }
}

void main() {
  group('LiveChannels (ADR-007)', () {
    test('L1 everyone on the channel of game g1 gets the goal', () async {
      final channels = LiveChannels();
      final lisa = FakeViewer();
      final tom = FakeViewer();
      channels.listen('g1', lisa.sink);
      channels.listen('g1', tom.sink);

      channels.publish('g1', 'Tor Max');
      await pumpEventQueue();

      expect(lisa.received, ['Tor Max']);
      expect(tom.received, ['Tor Max']);
    });

    test('L1 a goal in game g2 does not reach Lisa in game g1', () async {
      final channels = LiveChannels();
      final lisa = FakeViewer();
      channels.listen('g1', lisa.sink);

      channels.publish('g2', 'Tor Paul');
      await pumpEventQueue();

      expect(lisa.received, isEmpty);
    });

    test('L1 after Lisa leaves she gets nothing and is not counted',
        () async {
      final channels = LiveChannels();
      final lisa = FakeViewer();
      final tom = FakeViewer();
      channels.listen('g1', lisa.sink);
      channels.listen('g1', tom.sink);

      channels.stopListening('g1', lisa.sink);
      channels.publish('g1', 'Tor Max');
      await pumpEventQueue();

      expect(lisa.received, isEmpty);
      expect(tom.received, ['Tor Max']);
      expect(channels.listenerCount('g1'), 1);
    });

    test('a game without viewers has no listeners', () {
      final channels = LiveChannels();

      channels.publish('g1', 'Tor Max');

      expect(channels.listenerCount('g1'), 0);
    });
  });
}
