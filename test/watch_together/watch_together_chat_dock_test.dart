import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/utils/video_player_navigation.dart';
import 'package:plezy/watch_together/models/chat_message.dart';
import 'package:plezy/watch_together/models/watch_session.dart';
import 'package:plezy/watch_together/providers/watch_together_provider.dart';
import 'package:plezy/watch_together/widgets/watch_together_chat_dock.dart';
import 'package:plezy/watch_together/widgets/watch_together_chat_panel.dart';
import 'package:provider/provider.dart';

import '../test_helpers/prefs.dart';

const _dock = ValueKey('watch_together_chat_dock');

void main() {
  setUp(() {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  /// The app shell as the dock sees it: a nested navigator whose page reports
  /// the width it was told it has.
  Future<({_FakeSession session, GlobalKey<NavigatorState> navigator, WatchTogetherChatDockRouteObserver observer})>
  pumpDock(
    WidgetTester tester, {
    bool inSession = true,
    bool paneOpen = true,
    Size size = const Size(1280, 800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final settings = await SettingsService.getInstance();
    await settings.write(SettingsService.watchTogetherChatPane, paneOpen);
    final session = _FakeSession(inSession: inSession);
    addTearDown(session.dispose);
    final navigator = GlobalKey<NavigatorState>();
    final observer = WatchTogetherChatDockRouteObserver();
    addTearDown(observer.suppress.dispose);

    await tester.pumpWidget(
      TranslationProvider(
        child: ChangeNotifierProvider<WatchTogetherProvider>.value(
          value: session,
          child: MaterialApp(
            theme: monoTheme(dark: true),
            home: WatchTogetherChatDock(
              suppress: observer.suppress,
              navigatorKey: navigator,
              child: Navigator(
                key: navigator,
                observers: [observer],
                onGenerateRoute: (settings) => MaterialPageRoute<void>(
                  settings: settings,
                  builder: (context) => Scaffold(
                    body: Text('library ${MediaQuery.sizeOf(context).width.round()}', key: const ValueKey('library')),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return (session: session, navigator: navigator, observer: observer);
  }

  testWidgets('in a session with the pane on, the chat docks on the right and the app gets the rest', (tester) async {
    await pumpDock(tester);

    final pane = tester.getRect(find.byKey(_dock));
    final paneWidth = WatchTogetherChatDock.paneWidthFor(1280);
    expect(pane.right, 1280);
    expect(pane.width, paneWidth);
    expect(find.text('library ${(1280 - paneWidth).round()}'), findsOneWidget);
    expect(tester.getRect(find.byKey(const ValueKey('library'))).right, lessThanOrEqualTo(pane.left));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the top of the pane names the room and lists everyone in it', (tester) async {
    await pumpDock(tester);

    expect(find.text(t.watchTogether.title), findsOneWidget);
    expect(find.text('L6RNU'), findsOneWidget);
    expect(find.text('${t.watchTogether.participants} (2)'), findsOneWidget);
    expect(find.text('Host'), findsOneWidget);
    expect(find.text(t.watchTogether.hostBadge), findsOneWidget);
    expect(find.text('Local viewer'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no pane outside a session, with the setting off, or on a narrow window', (tester) async {
    await pumpDock(tester, inSession: false);
    expect(find.byKey(_dock), findsNothing);
    expect(find.text('library 1280'), findsOneWidget);

    await pumpDock(tester, paneOpen: false);
    expect(find.byKey(_dock), findsNothing);

    await pumpDock(tester, size: const Size(800, 800));
    expect(find.byKey(_dock), findsNothing);
    expect(find.text('library 800'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the pane close button hides it and remembers that', (tester) async {
    await pumpDock(tester);

    await tester.tap(find.byTooltip(t.watchTogether.hideChatPane));
    await tester.pumpAndSettle();

    expect(find.byKey(_dock), findsNothing);
    expect(find.text('library 1280'), findsOneWidget);
    expect(SettingsService.instance.read(SettingsService.watchTogetherChatPane), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the pane follows the session: it appears on joining and goes on leaving', (tester) async {
    final harness = await pumpDock(tester, inSession: false);
    expect(find.byKey(_dock), findsNothing);

    harness.session.setInSession(true);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_dock), findsOneWidget);

    harness.session.setInSession(false);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_dock), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the pane steps aside for the video player and the lobby, and returns after', (tester) async {
    final harness = await pumpDock(tester);
    final navigator = harness.navigator.currentState!;

    for (final name in [kVideoPlayerRouteName, kWatchTogetherRouteName]) {
      navigator.push(
        MaterialPageRoute<void>(
          settings: RouteSettings(name: name),
          builder: (_) => const Scaffold(body: Text('full window')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(_dock), findsNothing, reason: name);
      expect(tester.getSize(find.text('full window').hitTestable()).width, greaterThan(0));
      expect(harness.session.viewers, 0, reason: 'a hidden pane must not swallow chat notices');

      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.byKey(_dock), findsOneWidget, reason: name);
      expect(harness.session.viewers, 1);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('the pane stays beside a detail page, and a dialog over the player does not bring it back', (
    tester,
  ) async {
    final harness = await pumpDock(tester);
    final navigator = harness.navigator.currentState!;

    navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('detail page'))));
    await tester.pumpAndSettle();
    expect(find.byKey(_dock), findsOneWidget);
    expect(find.text('detail page'), findsOneWidget);

    navigator.push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: kVideoPlayerRouteName),
        builder: (_) => const Scaffold(body: Text('player')),
      ),
    );
    await tester.pumpAndSettle();
    navigator.push(
      DialogRoute<void>(
        context: navigator.context,
        builder: (_) => const AlertDialog(title: Text('?')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(_dock), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a shared title opens on the app navigator, beside the pane', (tester) async {
    final harness = await pumpDock(tester);
    expect(find.byType(WatchTogetherChatPanel), findsOneWidget);
    final panel = tester.widget<WatchTogetherChatPanel>(find.byType(WatchTogetherChatPanel));

    expect(panel.navigator!(), same(harness.navigator.currentState));
    expect(panel.showRoom, isTrue);
  });

  testWidgets('"open the lobby" from the pane reuses a lobby that is already open', (tester) async {
    final harness = await pumpDock(tester);
    final navigator = harness.navigator.currentState!;
    Widget lobby(BuildContext _) => const Scaffold(body: Text('lobby'));

    openWatchTogetherLobby(navigator, builder: lobby);
    await tester.pumpAndSettle();
    navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('detail page'))));
    await tester.pumpAndSettle();
    expect(find.text('detail page'), findsOneWidget);

    openWatchTogetherLobby(navigator, builder: lobby);
    await tester.pumpAndSettle();
    expect(find.text('lobby'), findsOneWidget);
    expect(find.text('detail page'), findsNothing);

    // Already on top: nothing to do, and Back still leaves it in one step.
    openWatchTogetherLobby(navigator, builder: lobby);
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('lobby'), findsNothing);
    expect(find.byKey(const ValueKey('library')), findsOneWidget);

    // A closed lobby is forgotten, so it opens again.
    openWatchTogetherLobby(navigator, builder: lobby);
    await tester.pumpAndSettle();
    expect(find.text('lobby'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _FakeSession extends WatchTogetherProvider {
  _FakeSession({required bool inSession}) : _inSession = inSession; // ignore: prefer_initializing_formals

  bool _inSession;
  int viewers = 0;

  void setInSession(bool value) {
    _inSession = value;
    notifyListeners();
  }

  @override
  void chatViewerAttached() => viewers++;

  @override
  void chatViewerDetached() => viewers--;

  @override
  WatchSession? get session => _inSession
      ? const WatchSession(
          sessionId: 'L6RNU',
          role: SessionRole.guest,
          controlMode: ControlMode.anyone,
          state: SessionState.connected,
        )
      : null;

  @override
  String? get sessionId => session?.sessionId;

  @override
  bool get isInSession => _inSession;

  @override
  bool get isHost => false;

  @override
  List<Participant> get participants => _inSession
      ? const [
          Participant(peerId: 'host', displayName: 'Host', isHost: true),
          Participant(peerId: 'local', displayName: 'Local viewer', isHost: false),
        ]
      : const [];

  @override
  int get participantCount => participants.length;

  @override
  List<ChatMessage> get chatMessages => const [];

  @override
  int get unreadChatCount => 0;

  @override
  void markChatRead() {}
}
