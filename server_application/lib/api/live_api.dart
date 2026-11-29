import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'game_access.dart';
import 'responses.dart';

/// The WebSocket for the live view (L1, ADR-007). It is not in api.yaml,
/// because OpenAPI cannot describe a WebSocket.
///
/// Lisa opens the viewer link, the browser connects to
/// ws://…/games/ydVsnTnc/live and listens. She gets the game right away
/// and then again after every change of the ticker, e.g. Max's goal.
/// Each message is the same JSON as GET /games/{gameId} (schema Game).
class LiveApi {
  final GameAccess _games;

  LiveApi(this._games);

  Router get router => Router()..get('/games/<gameId>/live', _live);

  /// GET /games/{gameId}/live: 404 if there is no such game, otherwise
  /// the browser switches the connection to a WebSocket.
  Future<Response> _live(Request request, String gameId) =>
      withErrorAnswers(() async {
        _games.find(gameId);
        return webSocketHandler((WebSocketChannel socket, String? _) {
          final viewer = socket.sink;
          _games.live.listen(gameId, viewer);
          viewer.add(_games.message(_games.find(gameId)));
          // The browser sends nothing; the stream ends when Lisa leaves.
          socket.stream.listen((_) {},
              onDone: () => _games.live.stopListening(gameId, viewer));
        })(request);
      });
}
