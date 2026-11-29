import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/game_source.dart';
import '../data/models.dart';
import '../layout.dart';
import '../widgets/court_with_benches.dart';
import '../widgets/event_feed.dart';
import '../widgets/live_notices.dart';
import '../widgets/player_table.dart';
import '../widgets/scoreboard.dart';
import '../widgets/section_heading.dart';
import '../widgets/tab_strip.dart';
import '../widgets/team_comparison.dart';
import '../widgets/team_switch.dart';

/// How long the pages wait before they listen again after the connection
/// broke (L1.1).
const reconnectDelay = Duration(seconds: 2);

enum LiveTab {
  history('Verlauf'),
  field('Feld'),
  game('Spiel'),
  players('Spieler');

  const LiveTab(this.label);
  final String label;
}

/// Live page for spectators (L1–L7, U4, U5): read only. It listens on the
/// live channel of the game and shows each new state (ADR-007).
///
/// Phone: scoreboard on top, tabs below. Phone sideways: scoreboard left,
/// tabs right. Web: event history left, the other tabs right.
class LivePage extends StatefulWidget {
  const LivePage({super.key, required this.gameId});

  final String gameId;

  @override
  State<LivePage> createState() => _LivePageState();
}

class _LivePageState extends State<LivePage> {
  GameState? _state;
  bool _offline = false;
  LiveTab _tab = LiveTab.history;
  Side _tableSide = Side.home;
  StreamSubscription<GameState>? _live;
  Timer? _reconnect;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void dispose() {
    _live?.cancel();
    _reconnect?.cancel();
    super.dispose();
  }

  void _listen() {
    _live = context.read<GameSource>().watchState(widget.gameId).listen(
        (state) => setState(() {
              _state = state;
              _offline = false;
            }),
        onError: (_) => setState(() => _offline = true),
        onDone: _listenAgainLater);
  }

  /// Keeps the last state when the connection breaks, shows a notice and
  /// listens again after [reconnectDelay] (L1.1).
  void _listenAgainLater() {
    if (!mounted) return;
    setState(() => _offline = true);
    _reconnect = Timer(reconnectDelay, _listen);
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return Scaffold(
      body: SafeArea(
        child: state == null
            ? Center(
                child: Text(_offline
                    ? 'Verbindung unterbrochen. Neuer Versuch läuft …'
                    : 'Lädt …'))
            : LayoutBuilder(
                builder: (context, box) => switch (screenKindFor(box.biggest)) {
                  ScreenKind.phone => _phone(state),
                  ScreenKind.phoneLandscape => _landscape(state),
                  ScreenKind.web => _web(state),
                },
              ),
      ),
    );
  }

  Widget _top(GameState state, {bool large = false}) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Scoreboard(state: state, large: large),
          if (_offline) OfflineNotice(state: state),
          ShortHandedLines(state: state)
        ],
      );

  Widget _phone(GameState state) => ListView(
        children: [
          _top(state),
          TabStrip(
              tabs: _tabsOf(LiveTab.values), selected: _tab, onSelect: _select),
          _content(state, _tab)
        ],
      );

  Widget _landscape(GameState state) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
              width: 330, child: SingleChildScrollView(child: _top(state))),
          const VerticalDivider(width: 1),
          Expanded(
            child: ListView(
              children: [
                TabStrip(
                    tabs: _tabsOf(LiveTab.values),
                    selected: _tab,
                    onSelect: _select),
                _content(state, _tab)
              ],
            ),
          ),
        ],
      );

  /// The history is always visible on the left, so it is not a tab here.
  Widget _web(GameState state) {
    final tabs = LiveTab.values.where((t) => t != LiveTab.history).toList();
    final tab = _tab == LiveTab.history ? LiveTab.players : _tab;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _top(state, large: true),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 2,
                child: ListView(children: [
                  const SectionHeading('Verlauf'),
                  EventFeed(events: state.events)
                ]),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                flex: 3,
                child: ListView(
                  children: [
                    TabStrip(
                        tabs: _tabsOf(tabs), selected: tab, onSelect: _select),
                    _content(state, tab)
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static List<(LiveTab, String)> _tabsOf(List<LiveTab> tabs) =>
      [for (final t in tabs) (t, t.label)];

  void _select(LiveTab tab) => setState(() => _tab = tab);

  Widget _content(GameState state, LiveTab tab) => switch (tab) {
        LiveTab.history => EventFeed(events: state.events),
        LiveTab.field => Padding(
            padding: const EdgeInsets.all(12),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: CourtWithBenches(state: state),
              ),
            ),
          ),
        LiveTab.game => TeamComparison(state: state),
        LiveTab.players => Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TeamSwitch(
                    state: state,
                    selected: _tableSide,
                    onSelect: (s) => setState(() => _tableSide = s)),
                const SizedBox(height: 8),
                PlayerTable(state: state, side: _tableSide),
              ],
            ),
          ),
      };
}
