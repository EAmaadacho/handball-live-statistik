import 'dart:convert';
import 'dart:io';

import 'package:async/async.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_application/data/api_game_source.dart';
import 'package:flutter_application/data/game_source.dart';
import 'package:flutter_application/data/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openapi/api.dart' as api;
import 'package:stream_channel/stream_channel.dart';

const _id = 'ydVsnTnc';
const _code = 'x9Fw3cNs7Ke2Hy5D';

Map<String, dynamic> _player(String id, int number, String first,
        {bool keeper = false}) =>
    {
      'id': id,
      'number': number,
      'firstName': first,
      'lastName': 'X',
      'position': keeper ? 'goalkeeper' : 'fieldPlayer',
    };

Map<String, dynamic> _team(String name, String short, List players) => {
      'name': {'club': name, 'ageGroup': 'men', 'teamNumber': 1},
      'displayName': name,
      'shortCode': short,
      'players': players,
    };

/// TV Mettmann against HSG Hilden in the second half, 38:47, 15:13.
///
/// Max scored against Lukas (a1), Nico (a8) has 2 minutes, Leon is in the
/// squad but not on the match report.
Map<String, dynamic> _game() => {
      'id': _id,
      'version': 7,
      'homeTeamId': 'tvm12345',
      'date': '2026-11-29T15:00:00.000Z',
      'halfLengthMinutes': 30,
      'status': 'running',
      'home': _team('TV Mettmann', 'TVM', [
        _player('nora1', 1, 'Nora', keeper: true),
        for (final (id, n, name) in [
          ('paul11', 11, 'Paul'),
          ('max7', 7, 'Max'),
          ('lisa4', 4, 'Lisa'),
          ('finn5', 5, 'Finn'),
          ('jonas6', 6, 'Jonas'),
          ('ben8', 8, 'Ben'),
          ('tom9', 9, 'Tom'),
        ])
          _player(id, n, name),
      ]),
      'away': _team('HSG Hilden', 'HSG', [
        _player('a1', 1, 'Lukas', keeper: true),
        for (var n = 2; n <= 8; n++) _player('a$n', n, 'G$n'),
      ]),
      'clock': {
        'phase': 'secondHalf',
        'running': true,
        'gameTimeSeconds': 2327
      },
      'homeLineup': {
        'goalkeeperId': 'nora1',
        'fieldPlayerIds': [
          'paul11',
          'max7',
          'lisa4',
          'finn5',
          'jonas6',
          'ben8'
        ],
      },
      'awayLineup': {
        'goalkeeperId': 'a1',
        // Nico (a8) sits out 2 minutes: Hilden plays with five.
        'fieldPlayerIds': ['a2', 'a3', 'a4', 'a5', 'a6'],
      },
      'score': {'home': 15, 'away': 13},
      'halfTimeScore': {'home': 8, 'away': 7},
      'events': [
        {
          'number': 2,
          'type': 'twoMinutes',
          'side': 'away',
          'playerId': 'a8',
          'leavingPlayerId': 'a8',
          'gameTimeSeconds': 2240,
          'half': 2,
        },
        {
          'number': 3,
          'type': 'goal',
          'side': 'home',
          'playerId': 'max7',
          'goalkeeperId': 'a1',
          'gameTimeSeconds': 2292,
          'half': 2,
        },
        {
          'number': 1,
          'type': 'timeout',
          'side': 'away',
          'gameTimeSeconds': 2000,
          'half': 2,
        },
      ],
      'runningPenalties': [
        {'side': 'away', 'playerId': 'a8', 'remainingSeconds': 82},
      ],
      'homeStatistics': [_stat('max7', goals: 1, shots: 1)],
      'awayStatistics': [
        _stat('a1', against: 1),
        _stat('a8', twoMinutes: 1),
      ],
    };

Map<String, dynamic> _stat(String id,
        {int goals = 0, int shots = 0, int twoMinutes = 0, int against = 0}) =>
    {
      'playerId': id,
      'goals': goals,
      'shots': shots,
      'sevenMeterGoals': 0,
      'sevenMeters': 0,
      'technicalFaults': 0,
      'yellowCards': 0,
      'twoMinutes': twoMinutes,
      'redCards': 0,
      'saves': 0,
      'goalsAgainst': against,
    };

/// Plays the server: answers like api.yaml says and notes every request.
class _FakeServer {
  Map<String, dynamic> game = _game();
  final requests = <http.Request>[];

  /// The club logo of TV Mettmann, null = none uploaded (T6).
  List<int>? logo;

  /// The answer for the next change, e.g. 409 with a rule's text.
  http.Response? nextAnswer;

  http.Response _json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status,
          headers: {'content-type': 'application/json; charset=utf-8'});

  Future<http.Response> handle(http.Request request) async {
    requests.add(request);
    final path = request.url.path;
    if (path == '/teams/tvm12345/logo') {
      return logo == null
          ? _json({'message': 'Kein Logo vorhanden.'}, 404)
          : http.Response.bytes(logo!, 200,
              headers: {'content-type': 'image/png'});
    }
    if (path == '/teams/tvm12345') {
      return _json({
        'id': 'tvm12345',
        'hasLogo': logo != null,
        'name': game['home']['name'],
        'displayName': 'TV Mettmann',
        'shortCode': 'TVM',
        'players': [
          ...game['home']['players'],
          _player('leon18', 18, 'Leon'),
        ],
      });
    }
    if (path == '/games/$_id/ticker-access') {
      return http.Response(
          '', request.headers['X-Ticker-Code'] == _code ? 204 : 403);
    }
    if (request.method == 'GET' && path == '/games/$_id') return _json(game);
    if (nextAnswer case final answer?) {
      nextAnswer = null;
      return answer;
    }
    return _json(game);
  }
}

void main() {
  late _FakeServer server;
  late DateTime time;
  late ApiGameSource source;

  setUp(() {
    server = _FakeServer();
    time = DateTime(2026, 11, 29, 16, 20);
    final client = api.ApiClient(basePath: 'http://server')
      ..client = MockClient(server.handle);
    source = ApiGameSource(client, now: () => time);
  });

  test('L1 the answer of the server becomes score, history and statistics',
      () async {
    final s = (await source.loadState(_id))!;
    expect(s.game.home.name, 'TV Mettmann');
    expect((s.goals[Side.home], s.goals[Side.away]), (15, 13));
    expect((s.clockSeconds, s.half, s.halftimeScore), (2327, 2, '8:7'));
    expect(s.events.map((e) => e.number), [3, 2, 1]);
    expect(s.events.first.who, '7 Max X');
    expect(s.statsOf('max7').goals, 1);
    expect(s.statsOf('a1').goalsAgainst, 1);
    expect(s.timeouts[Side.away], 1);
    expect(s.penalties.single.label, '8');
    expect(s.bench[Side.home], ['tom9']);
    expect(s.bench[Side.away], ['a7']);
    expect(s.goalkeeperOf(Side.home), 'nora1');
  });

  group('L1 the live channel of the game (ADR-007)', () {
    late StreamChannelController<dynamic> socket;
    late List<Uri> connectedTo;

    setUp(() {
      socket = StreamChannelController();
      connectedTo = [];
      final client = api.ApiClient(basePath: 'http://server:8080')
        ..client = MockClient(server.handle);
      source = ApiGameSource(client, now: () => time, connect: (uri) {
        connectedTo.add(uri);
        return socket.local;
      });
    });

    test('L1 the app connects to ws://…/games/{id}/live', () {
      source.watchState(_id).listen((_) {});

      expect(connectedTo.single.toString(), 'ws://server:8080/games/$_id/live');
    });

    test('L1 each message of the server becomes the new state', () async {
      final states = StreamQueue(source.watchState(_id));

      socket.foreign.sink.add(jsonEncode(_game()));
      final first = await states.next;
      socket.foreign.sink.add(jsonEncode(_game()
        ..['version'] = 8
        ..['score'] = {'home': 16, 'away': 13}));
      final afterGoal = await states.next;

      expect(first.goals[Side.home], 15);
      expect(afterGoal.goals[Side.home], 16);
      await states.cancel();
    });

    test('L1 the stream ends when the connection breaks (L1.1)', () async {
      final states = StreamQueue(source.watchState(_id));

      socket.foreign.sink.add(jsonEncode(_game()));
      await states.next;
      await socket.foreign.sink.close();

      expect(await states.hasNext, isFalse);
    });

    test('ADR-003 between two messages the clock counts on every second',
        () {
      fakeAsync((async) {
        final states = <GameState>[];
        source.watchState(_id).listen(states.add);
        socket.foreign.sink.add(jsonEncode(_game()));
        async.flushMicrotasks();

        time = time.add(const Duration(seconds: 1));
        async.elapse(const Duration(seconds: 1));

        expect(states.map((s) => s.clockSeconds), [2327, 2328]);
      });
    });

    test('E5_4 after 2 minutes Nico is back on the bench of Hilden', () {
      fakeAsync((async) {
        final states = <GameState>[];
        source.watchState(_id).listen(states.add);
        socket.foreign.sink.add(jsonEncode(_game()));
        async.flushMicrotasks();

        time = time.add(const Duration(seconds: 82));
        async.elapse(const Duration(seconds: 1));

        expect(states.first.penalties.single.secondsLeft, 82);
        expect(states.last.bench[Side.away], contains('a8'));
      });
    });
  });

  test('E1 a goal goes to the server with the ticker code', () async {
    await source.loadState(_id);
    server.game = _game()
      ..['version'] = 8
      ..['events'] = [
        ..._game()['events'],
        {
          'number': 4,
          'type': 'goal',
          'side': 'home',
          'playerId': 'lisa4',
          'goalkeeperId': 'a1',
          'gameTimeSeconds': 2330,
          'half': 2,
        },
      ];
    final event = await source.record(_id, _code, EventKind.goal, Side.home,
        playerId: 'lisa4');
    final sent = server.requests.last;
    expect(sent.url.path, '/games/$_id/events');
    expect(sent.headers['X-Ticker-Code'], _code);
    expect(jsonDecode(sent.body), {
      'type': 'goal',
      'side': 'home',
      'playerId': 'lisa4',
      'leavingPlayerId': null
    });
    expect(
        (event.number, event.who, event.clockSeconds), (4, '4 Lisa X', 2330));
  });

  test('R1 the server says no (409): its text is shown', () async {
    await source.loadState(_id);
    server.nextAnswer = http.Response(
        jsonEncode({'message': 'Nur 2 Auszeiten pro Halbzeit.'}), 409);
    expect(
        () => source.record(_id, _code, EventKind.timeout, Side.away),
        throwsA(isA<RejectedAction>().having(
            (e) => e.message, 'message', 'Nur 2 Auszeiten pro Halbzeit.')));
  });

  test('E1_6 no answer at all is no rejection: "Nicht gesendet"', () async {
    await source.loadState(_id);
    final offline = ApiGameSource(
        api.ApiClient(basePath: 'http://server')
          ..client = MockClient(
              (_) => throw const SocketException('Keine Verbindung')),
        now: () => time);
    expect(() => offline.record(_id, _code, EventKind.timeout, Side.away),
        throwsA(isNot(isA<RejectedAction>())));
  });

  test('ADR-005 the ticker link is checked when it is opened', () async {
    expect(await source.isTickerCode(_id, _code), isTrue);
    expect(await source.isTickerCode(_id, 'falsch'), isFalse);
  });

  test('E5_2 Tom comes in for Max and takes his place RL', () async {
    await source.loadState(_id);
    server.game = _game()
      ..['version'] = 8
      ..['homeLineup'] = {
        'goalkeeperId': 'nora1',
        'fieldPlayerIds': [
          'paul11',
          'tom9',
          'lisa4',
          'finn5',
          'jonas6',
          'ben8'
        ],
      };
    await source.substitute(_id, _code, Side.home, 2, 'tom9');
    expect(jsonDecode(server.requests.last.body),
        {'side': 'home', 'outId': 'max7', 'inId': 'tom9', 'intoGoal': null});
    final s = (await source.loadState(_id))!;
    expect(s.field[Side.home]![2], 'tom9');
    expect(s.bench[Side.home], ['max7']);
  });

  test('E5_4 Nico comes back on his old gap, not at the end', () async {
    await source.loadState(_id);
    // Before: Hilden with five, the gap is RA (place 6).
    expect((await source.loadState(_id))!.field[Side.away]![6], isNull);
    time = time.add(const Duration(seconds: 82));
    await source.loadState(_id);
    server.game = _game()
      ..['version'] = 8
      ..['runningPenalties'] = []
      ..['awayLineup'] = {
        'goalkeeperId': 'a1',
        'fieldPlayerIds': ['a2', 'a3', 'a4', 'a5', 'a6', 'a8'],
      };
    await source.substitute(_id, _code, Side.away, 6, 'a8');
    expect(server.requests.last.url.path, '/games/$_id/come-on');
    expect((await source.loadState(_id))!.field[Side.away]![6], 'a8');
  });

  test('S1_4 Leon from the squad can be registered late', () async {
    final s = (await source.loadState(_id))!;
    expect(s.game.home.player('leon18').number, 18);
    expect(s.reportOf(Side.home), isNot(contains('leon18')));
  });

  test('T6 the logo of TV Mettmann is loaded once and shown', () async {
    server.logo = [0x89, 0x50, 0x4E, 0x47, 1, 2, 3];
    final s = (await source.loadState(_id))!;
    expect(s.game.home.logo, server.logo);
    expect(s.game.away.logo, isNull);
    server.game = _game()..['version'] = 8;
    await source.loadState(_id);
    expect(
        server.requests.where((r) => r.url.path.endsWith('/logo')).length, 1);
  });

  test('T6_2 without a logo the short name stays in the circle', () async {
    final s = (await source.loadState(_id))!;
    expect(s.game.home.logo, isNull);
    expect(server.requests.any((r) => r.url.path.endsWith('/logo')), isFalse);
  });
}
