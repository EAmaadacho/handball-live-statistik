import 'dart:convert';

import 'package:async/async.dart';
import 'package:test/test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../domain/builders.dart';
import 'ticker_harness.dart';

/// The messages of the live view, each one a game as JSON.
Stream<Map<String, dynamic>> messagesOf(WebSocketChannel socket) => socket.stream
    .map((message) => jsonDecode(message as String) as Map<String, dynamic>);

void main() {
  late TickerHarness harness;

  setUp(() => harness = TickerHarness());
  tearDown(() => harness.delete());

  group('L1 the live view listens on the channel of its game (ADR-007)', () {
    test('L1 Lisa gets the whole game as soon as she opens the live view',
        () async {
      final live = StreamQueue(messagesOf(await harness.openLiveView()));

      final game = await live.next;

      expect(game['id'], 'g1');
      expect(game['homeTeamId'], 't1');
      expect(game['score'], {'home': 0, 'away': 0});
    });

    test('L1 after the goal of Max the new game comes without asking',
        () async {
      await harness.kickOff();
      final live = StreamQueue(messagesOf(await harness.openLiveView()));
      await live.next;
      harness.now = at(5);

      await harness.send('POST', '/games/g1/events',
          body: {'type': 'goal', 'side': 'home', 'playerId': 'p-max'});
      final game = await live.next;

      expect(game['score'], {'home': 1, 'away': 0});
      expect(game['events'], hasLength(1));
    });

    test('L1 Lisa and Tom both get the goal', () async {
      await harness.kickOff();
      final lisa = StreamQueue(messagesOf(await harness.openLiveView()));
      final tom = StreamQueue(messagesOf(await harness.openLiveView()));
      await lisa.next;
      await tom.next;

      await harness.send('POST', '/games/g1/events',
          body: {'type': 'goal', 'side': 'home', 'playerId': 'p-max'});

      expect((await lisa.next)['score'], {'home': 1, 'away': 0});
      expect((await tom.next)['score'], {'home': 1, 'away': 0});
    });

    test('L1 a refused action sends nothing, the next goal comes', () async {
      final live = StreamQueue(messagesOf(await harness.openLiveView()));
      await live.next;

      // Before kick-off there are no goals (409).
      final (status, _) = await harness.send('POST', '/games/g1/events',
          body: {'type': 'goal', 'side': 'home', 'playerId': 'p-max'});
      await harness.kickOff();

      expect(status, 409);
      // Only the three changes of the kick-off arrive: two lineups, start.
      expect((await live.take(3)).last['clock']['running'], isTrue);
    });

    test('L1 after Lisa closes the live view the ticker still works',
        () async {
      await harness.kickOff();
      final socket = await harness.openLiveView();
      await socket.sink.close();

      final (status, _) = await harness.send('POST', '/games/g1/events',
          body: {'type': 'goal', 'side': 'home', 'playerId': 'p-max'});
      await pumpEventQueue();
      final (secondStatus, _) = await harness.send('POST', '/games/g1/events',
          body: {'type': 'goal', 'side': 'home', 'playerId': 'p-max'});

      expect(status, 201);
      expect(secondStatus, 201);
      expect(harness.games.live.listenerCount('g1'), 0);
    });

    test('an unknown game has no live view (404)', () async {
      expect(harness.openLiveView(gameId: 'xx'), throwsA(anything));
    });

    test('the viewer link without a version gives the whole game', () async {
      final (status, json) = await harness.view();

      expect(status, 200);
      expect(json['version'], 1);
    });

    test('L1 the version stays after a server restart', () async {
      await harness.kickOff();
      final (_, before) = await harness.view();

      harness.restartServer();
      final (_, after) = await harness.view();

      expect(after['version'], before['version']);
    });
  });

  group('L2 statistics come with the game', () {
    test('L2 Max scores 1 of 2 shots, Kai saves 1 and lets in 1', () async {
      await harness.kickOff();
      for (final type in ['goal', 'save']) {
        await harness.send('POST', '/games/g1/events',
            body: {'type': type, 'side': 'home', 'playerId': 'p-max'});
      }

      final (_, json) = await harness.view();

      final max = (json['homeStatistics'] as List)
          .singleWhere((row) => row['playerId'] == 'p-max');
      expect(max['goals'], 1);
      expect(max['shots'], 2);
      expect(max['shootingPercentage'], 50);
      final kai = (json['awayStatistics'] as List)
          .singleWhere((row) => row['playerId'] == 'p-kai');
      expect(kai['saves'], 1);
      expect(kai['goalsAgainst'], 1);
      expect(kai['savePercentage'], 50);
    });

    test('L2 without a shot there is no shooting percentage', () async {
      final (_, json) = await harness.view();

      final max = (json['homeStatistics'] as List)
          .singleWhere((row) => row['playerId'] == 'p-max');
      expect(max['shots'], 0);
      expect(max['shootingPercentage'], isNull);
    });
  });

  group('U5.2 the viewer link works after the final whistle', () {
    test('U5_2 after the end and a restart the final score is still shown',
        () async {
      await harness.kickOff();
      harness.now = at(5);
      await harness.send('POST', '/games/g1/events',
          body: {'type': 'goal', 'side': 'home', 'playerId': 'p-max'});
      harness.now = at(30);
      await harness.send('POST', '/games/g1/clock/half-time');
      harness.now = at(45);
      await harness.send('POST', '/games/g1/clock/start');
      harness.now = at(75);
      final (status, _) = await harness.send('POST', '/games/g1/clock/end');

      harness.restartServer();
      final (_, json) = await harness.view();

      expect(status, 200);
      expect(json['status'], 'finished');
      expect(json['score'], {'home': 1, 'away': 0});
      expect(json['events'], hasLength(1));
    });
  });

  group('ticker link is checked when it is opened', () {
    test('the right ticker code gives 204', () async {
      final (status, _) = await harness.send('GET', '/games/g1/ticker-access');

      expect(status, 204);
    });

    test('a wrong ticker code gives 403', () async {
      final (status, json) =
          await harness.send('GET', '/games/g1/ticker-access', code: 'wrong');

      expect(status, 403);
      expect(json['message'], 'Dieser Link ist ungültig.');
    });

    test('an unknown game gives 404', () async {
      final (status, _) = await harness.send('GET', '/games/xx/ticker-access');

      expect(status, 404);
    });
  });
}
