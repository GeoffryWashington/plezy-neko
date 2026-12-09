import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/watch_together/models/chat_message.dart';
import 'package:plezy/watch_together/models/watch_session.dart';
import 'package:plezy/watch_together/models/wheel.dart';
import 'package:plezy/watch_together/providers/watch_together_provider.dart';
import 'package:plezy/watch_together/services/wheel_lucky_source.dart';
import 'package:plezy/watch_together/widgets/watch_together_chat_panel.dart';
import 'package:plezy/watch_together/widgets/watch_together_wheel.dart';
import 'package:plezy/watch_together/widgets/watch_together_wheel_overlay.dart';
import 'package:provider/provider.dart';

const _alien = SharedMedia(ratingKey: 'rk-a', serverId: 'server-1', title: 'Alien', year: 1979);
const _brazil = SharedMedia(ratingKey: 'rk-b', serverId: 'server-1', title: 'Brazil');

const _header = ValueKey('watch_together_wheel_header');
const _dial = ValueKey('watch_together_wheel_dial');
const _add = ValueKey('watch_together_add_to_wheel');
const _settings = ValueKey('watch_together_wheel_settings');
const _play = ValueKey('watch_together_wheel_play');
const _close = ValueKey('watch_together_wheel_close');
const _winnerTitle = ValueKey('watch_together_wheel_winner_title');

void main() {
  setUpAll(() => LocaleSettings.setLocaleSync(AppLocale.en));

  Future<_FakeWheelSession> pump(
    WidgetTester tester, {
    bool host = false,
    Size size = const Size(1280, 800),
    bool overlay = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = _FakeWheelSession(host: host);
    addTearDown(session.dispose);
    final navigator = GlobalKey<NavigatorState>();
    const panel = Scaffold(body: WatchTogetherChatPanel());
    await tester.pumpWidget(
      TranslationProvider(
        child: ChangeNotifierProvider<WatchTogetherProvider>.value(
          value: session,
          child: MaterialApp(
            theme: monoTheme(dark: true),
            navigatorKey: overlay ? null : navigator,
            home: overlay
                ? WatchTogetherWheelOverlay(
                    navigatorKey: navigator,
                    child: Navigator(
                      key: navigator,
                      onGenerateRoute: (settings) => MaterialPageRoute<void>(builder: (_) => panel),
                    ),
                  )
                : panel,
          ),
        ),
      ),
    );
    await tester.pump();
    return session;
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('"The Wheel" sits above the chat, closed until clicked', (tester) async {
    await pump(tester);

    final header = tester.getRect(find.byKey(_header));
    final input = tester.getRect(find.byType(TextField));
    expect(find.text(t.watchTogether.wheel.title), findsOneWidget);
    expect(header.bottom, lessThan(input.top));
    expect(find.byKey(_dial), findsNothing);

    await tester.tap(find.byKey(_header));
    await settle(tester);

    expect(find.byKey(_dial), findsOneWidget);
    expect(find.text(t.watchTogether.wheel.empty), findsOneWidget);
    expect(find.byKey(_settings), findsOneWidget);
    // The chat keeps its input and some room for lines under the open wheel.
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.getRect(find.byKey(_dial)).bottom, lessThan(tester.getRect(find.byType(TextField)).top));

    await tester.tap(find.byKey(_header));
    await settle(tester);
    expect(find.byKey(_dial), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the settings button sits in the bottom right of the opened wheel', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(_header));
    await settle(tester);

    final section = tester.getRect(find.byType(WatchTogetherWheelSection));
    final gear = tester.getRect(find.byKey(_settings));
    expect(section.right - gear.right, lessThan(12));
    expect(section.bottom - gear.bottom, lessThan(12));
  });

  testWidgets('a shared title has an add button on its left that puts it on the wheel', (tester) async {
    final session = await pump(tester);
    session.receive(_alien);
    await settle(tester);

    final button = tester.getRect(find.byKey(_add));
    final card = tester.getRect(find.text('Alien (1979)'));
    expect(button.right, lessThan(card.left));
    expect(find.byTooltip(t.watchTogether.wheel.add), findsOneWidget);

    await tester.tap(find.byKey(_add));
    await settle(tester);

    expect(session.wheelEntries.single.media.title, 'Alien');
    expect(find.text(t.watchTogether.wheel.count(count: 1)), findsOneWidget);
    expect(find.text(t.watchTogether.wheel.added(title: 'Alien')), findsOneWidget);
    expect(find.byTooltip(t.watchTogether.wheel.onWheel), findsOneWidget);

    // Clicking it again takes one's own entry back off.
    await tester.tap(find.byKey(_add));
    await settle(tester);
    expect(session.wheelEntries, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with ballot stuffing each click is another vote, counted on the button', (tester) async {
    final session = await pump(tester, host: true);
    session.updateWheelSettings(const WheelSettings(ballotStuffing: true, maxPerMember: 2));
    session.receive(_alien);
    await settle(tester);

    await tester.tap(find.byKey(_add));
    await settle(tester);
    expect(find.text('×1'), findsOneWidget);
    await tester.tap(find.byKey(_add));
    await settle(tester);
    expect(find.text('×2'), findsOneWidget);
    expect(session.wheelEntries, hasLength(2));
    expect(find.byTooltip(t.watchTogether.wheel.addAnother(count: 2)), findsOneWidget);

    // Out of picks: says so, adds nothing, removes nothing.
    await tester.tap(find.byKey(_add));
    await settle(tester);
    expect(session.wheelEntries, hasLength(2));
    expect(find.text(t.watchTogether.wheel.limitReached(count: 2)), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a wheel row has a vote button whenever the rules allow another vote', (tester) async {
    const rowVote = ValueKey('watch_together_wheel_row_vote');
    final session = await pump(tester, host: true);
    session.entries.addAll(const [
      WheelEntry(media: _alien, addedByPeerId: 'host', addedByName: 'Host'),
      WheelEntry(media: _brazil, addedByPeerId: 'local', addedByName: 'Local viewer'),
    ]);
    await tester.tap(find.byKey(_header));
    await settle(tester);
    // Neither democracy nor ballot stuffing: nothing can be voted up.
    expect(find.byKey(rowVote), findsNothing);

    // Democracy: someone else's title only.
    session.updateWheelSettings(const WheelSettings(democracy: true));
    await settle(tester);
    expect(find.byKey(rowVote), findsOneWidget);

    // Ballot stuffing too: one's own title as well.
    session.updateWheelSettings(const WheelSettings(democracy: true, ballotStuffing: true));
    await settle(tester);
    expect(find.byKey(rowVote), findsNWidgets(2));
    await tester.tap(find.byKey(rowVote).last);
    await settle(tester);
    expect(session.wheelEntries.where((e) => e.media.title == 'Brazil'), hasLength(2));
    // The second vote widens Brazil's slice: still two titles, one row each.
    expect(find.text(t.watchTogether.wheel.count(count: 2)), findsOneWidget);
    expect(find.textContaining('Brazil  ×2', findRichText: true), findsOneWidget);
    expect(find.textContaining('Added by Local viewer ×2', findRichText: true), findsOneWidget);
    // One click on its remove button takes one vote back.
    await tester.tap(find.byTooltip(t.watchTogether.wheel.remove).last);
    await settle(tester);
    expect(session.wheelEntries.where((e) => e.media.title == 'Brazil'), hasLength(1));

    // Centred, with or without a list under it.
    final section = tester.getRect(find.byType(WatchTogetherWheelSection));
    expect(tester.getRect(find.byKey(_dial)).center.dx, closeTo(section.center.dx, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the empty wheel is centred in a wide chat', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(_header));
    await settle(tester);

    final section = tester.getRect(find.byType(WatchTogetherWheelSection));
    expect(tester.getRect(find.byKey(_dial)).center.dx, closeTo(section.center.dx, 1));
  });

  group("I'm feeling lucky", () {
    const lucky = ValueKey('watch_together_wheel_lucky');
    const pick = ValueKey('watch_together_lucky_pick');
    tearDown(() => WatchTogetherWheelSection.debugLuckySource = null);

    Future<_FakeWheelSession> open(WidgetTester tester, _FakeLucky source) async {
      WatchTogetherWheelSection.debugLuckySource = source;
      final session = await pump(tester);
      await tester.tap(find.byKey(_header));
      await settle(tester);
      return session;
    }

    testWidgets('the button sits under the wheel and offers the library\'s genres', (tester) async {
      await open(tester, _FakeLucky());

      expect(tester.getRect(find.byKey(lucky)).top, greaterThan(tester.getRect(find.byKey(_dial)).bottom));
      await tester.tap(find.byKey(lucky));
      await settle(tester);

      expect(find.text(t.watchTogether.wheel.luckyAnyGenre), findsOneWidget);
      expect(find.text('Comedy'), findsOneWidget);
      expect(find.text('Horror'), findsOneWidget);
      // No genre chosen is the starting point.
      expect(tester.widget<FilterChip>(find.byKey(const ValueKey('watch_together_lucky_any'))).selected, isTrue);
    });

    testWidgets('picking with no filter adds a random movie and closes', (tester) async {
      final source = _FakeLucky();
      final session = await open(tester, source);
      await tester.tap(find.byKey(lucky));
      await settle(tester);

      await tester.tap(find.byKey(pick));
      await settle(tester);

      expect(source.asked.single, isEmpty);
      expect(session.wheelEntries.single.media.title, 'Brazil');
      // Its card is posted to the chat, already marked as this peer's pick.
      expect(session.shared.single.title, 'Brazil');
      expect(find.text('Brazil'), findsWidgets);
      expect(find.byTooltip(t.watchTogether.wheel.onWheel), findsOneWidget);
      expect(find.byKey(pick), findsNothing);
      expect(find.text(t.watchTogether.wheel.added(title: 'Brazil')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('chosen genres are what the pick is asked for', (tester) async {
      final source = _FakeLucky();
      await open(tester, source);
      await tester.tap(find.byKey(lucky));
      await settle(tester);

      await tester.tap(find.text('Horror'));
      await settle(tester);
      await tester.tap(find.text('Comedy'));
      await settle(tester);
      await tester.tap(find.text('Comedy'));
      await settle(tester);
      await tester.tap(find.byKey(pick));
      await settle(tester);

      expect(source.asked.single, {'Horror'});
    });

    testWidgets('no match keeps the screen open and says so', (tester) async {
      final session = await open(tester, _FakeLucky(result: null));
      await tester.tap(find.byKey(lucky));
      await settle(tester);

      await tester.tap(find.byKey(pick));
      await settle(tester);

      expect(find.text(t.watchTogether.wheel.luckyNone), findsOneWidget);
      expect(find.byKey(pick), findsOneWidget);
      expect(session.wheelEntries, isEmpty);
    });

    testWidgets('a movie already on the wheel is never the pick', (tester) async {
      final source = _FakeLucky();
      final session = await open(tester, source);
      session.entries.add(const WheelEntry(media: _brazil, addedByPeerId: 'host', addedByName: 'Host'));
      session.poke();
      await settle(tester);
      await tester.ensureVisible(find.byKey(lucky));
      await tester.tap(find.byKey(lucky));
      await settle(tester);

      await tester.tap(find.byKey(pick));
      await settle(tester);

      expect(source.refused, ['Brazil']);
      expect(session.wheelEntries, hasLength(1));
      expect(find.text(t.watchTogether.wheel.luckyNone), findsOneWidget);
    });

    testWidgets('with every pick spent it says so instead of opening', (tester) async {
      final session = await open(tester, _FakeLucky());
      for (final key in ['x', 'y', 'z']) {
        session.entries.add(
          WheelEntry(
            media: SharedMedia(ratingKey: key, serverId: 'server-1', title: key),
            addedByPeerId: 'local',
            addedByName: 'Local viewer',
          ),
        );
      }
      session.poke();
      await settle(tester);
      await tester.ensureVisible(find.byKey(lucky));
      await tester.tap(find.byKey(lucky));
      await settle(tester);

      expect(find.byKey(pick), findsNothing);
      expect(find.text(t.watchTogether.wheel.limitReached(count: 3)), findsOneWidget);
    });

    testWidgets('with no movie library the pick is unavailable', (tester) async {
      await open(tester, _FakeLucky(libraries: false));
      await tester.tap(find.byKey(lucky));
      await settle(tester);

      expect(find.text(t.watchTogether.wheel.luckyNoLibrary), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(pick)).onPressed, isNull);
    });
  });

  testWidgets('a refused add says why and adds nothing', (tester) async {
    final session = await pump(tester);
    session.entries.add(const WheelEntry(media: _alien, addedByPeerId: 'host', addedByName: 'Host'));
    session.receive(_alien);
    await settle(tester);

    await tester.tap(find.byKey(_add));
    await settle(tester);

    expect(session.wheelEntries, hasLength(1));
    expect(find.text(t.watchTogether.wheel.alreadyOnWheel), findsOneWidget);
  });

  testWidgets('the opened wheel lists who added what, and clicking the wheel spins it', (tester) async {
    final session = await pump(tester);
    session.entries.addAll(const [
      WheelEntry(media: _alien, addedByPeerId: 'host', addedByName: 'Host'),
      WheelEntry(media: _brazil, addedByPeerId: 'local', addedByName: 'Local viewer'),
    ]);
    await tester.tap(find.byKey(_header));
    await settle(tester);

    expect(find.textContaining('Added by Host', findRichText: true), findsOneWidget);
    expect(find.textContaining('Added by Local viewer', findRichText: true), findsOneWidget);
    // A guest can take back only their own entry.
    expect(find.byTooltip(t.watchTogether.wheel.remove), findsOneWidget);

    await tester.tap(find.byKey(_dial));
    await settle(tester);
    expect(session.spins, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('clicking an empty wheel explains instead of spinning', (tester) async {
    final session = await pump(tester);
    await tester.tap(find.byKey(_header));
    await settle(tester);

    await tester.tap(find.byKey(_dial));
    await settle(tester);

    expect(session.spins, 0);
    expect(find.text(t.watchTogether.wheel.spinEmpty), findsOneWidget);
  });

  testWidgets('the host changes democracy mode and the per-person limit', (tester) async {
    final session = await pump(tester, host: true);
    await tester.tap(find.byKey(_header));
    await settle(tester);
    await tester.tap(find.byKey(_settings));
    await settle(tester);

    expect(find.text(t.watchTogether.wheel.democracy), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text(t.watchTogether.wheel.hostOnly), findsNothing);

    await tester.tap(find.byType(Switch).first);
    await settle(tester);
    await tester.tap(find.byType(Switch).last);
    await settle(tester);
    await tester.tap(find.byTooltip('+'));
    await settle(tester);
    await tester.tap(find.byTooltip('+'));
    await settle(tester);
    await tester.tap(find.byTooltip('−'));
    await settle(tester);

    expect(session.wheelSettings, const WheelSettings(democracy: true, ballotStuffing: true, maxPerMember: 4));
    expect(find.text('4'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a guest can read the settings but not change them', (tester) async {
    final session = await pump(tester);
    await tester.tap(find.byKey(_header));
    await settle(tester);
    await tester.tap(find.byKey(_settings));
    await settle(tester);

    expect(find.text(t.watchTogether.wheel.hostOnly), findsOneWidget);
    expect(tester.widgetList<Switch>(find.byType(Switch)).every((s) => s.onChanged == null), isTrue);
    // The limit is shown, without the buttons that change it.
    expect(find.text('3'), findsOneWidget);
    expect(find.byTooltip('+'), findsNothing);
    expect(find.byTooltip('−'), findsNothing);
    expect(session.wheelSettings, const WheelSettings());
  });

  group('the spin on stage', () {
    const spin = WheelSpin(
      id: 1,
      entries: [
        WheelEntry(media: _alien, addedByPeerId: 'host', addedByName: 'Host'),
        WheelEntry(media: _brazil, addedByPeerId: 'local', addedByName: 'Local viewer'),
      ],
      winnerIndex: 0,
    );

    Future<void> runSpin(WidgetTester tester) async {
      // Notifications are batched: one frame to hear of the spin, one to start it.
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(WheelSpinStage.spinDuration + const Duration(milliseconds: 50));
      await tester.pump(WheelSpinStage.settleDuration + const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('the wheel turns in the middle of a half-black screen, then the winner is announced', (tester) async {
      final session = await pump(tester, overlay: true);
      session.show(spin);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final scrim = tester.widget<ColoredBox>(find.byKey(const ValueKey('watch_together_wheel_scrim')));
      expect(scrim.color, const Color(0x80000000));
      expect(tester.getSize(find.byKey(const ValueKey('watch_together_wheel_scrim'))), const Size(1280, 800));
      expect(find.text(t.watchTogether.wheel.spinning), findsOneWidget);
      final dial = tester.getRect(find.byType(WheelDial).last);
      expect(dial.center.dx, closeTo(640, 1));
      expect(find.byKey(_winnerTitle), findsNothing);
      // Mid-spin the screen cannot be clicked away.
      await tester.tapAt(const Offset(20, 20));
      await tester.pump();
      expect(session.activeWheelSpin, isNotNull);

      await runSpin(tester);

      expect(find.text(t.watchTogether.wheel.congratulations), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(_winnerTitle)).data, 'Alien (1979)');
      expect(find.text(t.watchTogether.wheel.winnerAddedBy(name: 'Host')), findsOneWidget);
      expect(tester.getRect(find.byKey(_winnerTitle)).center.dx, closeTo(640, 1));
      expect(find.byType(CustomPaint), findsWidgets);
      // A guest gets no Play button.
      expect(find.byKey(_play), findsNothing);

      await tester.tap(find.byKey(_close));
      await tester.pump();
      await tester.pump();
      expect(session.activeWheelSpin, isNull);
      expect(find.byKey(_winnerTitle), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the host gets a Play button under the winning card', (tester) async {
      final session = await pump(tester, host: true, overlay: true);
      session.show(spin);
      await runSpin(tester);

      final play = tester.getRect(find.byKey(_play));
      expect(play.top, greaterThan(tester.getRect(find.byKey(_winnerTitle)).bottom));
      expect(find.text(t.watchTogether.wheel.playForEveryone), findsOneWidget);
      session.dismissWheelSpin();
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('it fits a small window', (tester) async {
      final session = await pump(tester, host: true, overlay: true, size: const Size(520, 420));
      session.show(spin);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      await runSpin(tester);
      expect(tester.takeException(), isNull);
      session.dismissWheelSpin();
      await tester.pump();
      await tester.pump();
    });
  });
}

class _FakeLucky implements WheelLuckySource {
  _FakeLucky({this.result = _brazil, this.libraries = true});

  final SharedMedia? result;
  final bool libraries;
  final List<Set<String>> asked = [];
  final List<String> refused = [];

  @override
  bool get hasLibraries => libraries;

  @override
  Future<List<String>> genres() async => libraries ? ['Comedy', 'Horror'] : [];

  @override
  Future<SharedMedia?> pick(Set<String> genres, {required bool Function(SharedMedia media) accept}) async {
    asked.add({...genres});
    final media = result;
    if (media == null) return null;
    if (accept(media)) return media;
    refused.add(media.title);
    return null;
  }
}

class _FakeWheelSession extends WatchTogetherProvider {
  _FakeWheelSession({required this.host});

  final bool host;
  final List<ChatMessage> _messages = [];
  final List<WheelEntry> entries = [];
  WheelSettings _settings = const WheelSettings();
  WheelSpin? _spin;
  int spins = 0;

  void receive(SharedMedia media) {
    _messages.add(ChatMessage(senderName: 'Host', isMine: false, sentAt: DateTime(2026, 12, 8, 20), media: media));
    notifyListeners();
  }

  void poke() => notifyListeners();

  final List<SharedMedia> shared = [];

  @override
  bool shareMediaToChat({
    required String ratingKey,
    required String serverId,
    required String title,
    int? year,
    String? thumbPath,
  }) {
    final media = SharedMedia(ratingKey: ratingKey, serverId: serverId, title: title, year: year, thumbPath: thumbPath);
    shared.add(media);
    _messages.add(
      ChatMessage(senderName: 'Local viewer', isMine: true, sentAt: DateTime(2026, 12, 8, 20), media: media),
    );
    notifyListeners();
    return true;
  }

  void show(WheelSpin spin) {
    _spin = spin;
    notifyListeners();
  }

  @override
  WatchSession? get session => WatchSession(
    sessionId: 'WHEEL',
    role: host ? SessionRole.host : SessionRole.guest,
    controlMode: ControlMode.anyone,
    state: SessionState.connected,
  );

  @override
  bool get isInSession => true;

  @override
  bool get isHost => host;

  @override
  String? get myPeerId => 'local';

  @override
  List<Participant> get participants => const [
    Participant(peerId: 'host', displayName: 'Host', isHost: true),
    Participant(peerId: 'local', displayName: 'Local viewer', isHost: false),
  ];

  @override
  List<ChatMessage> get chatMessages => List.unmodifiable(_messages);

  @override
  int get unreadChatCount => 0;

  @override
  List<WheelEntry> get wheelEntries => List.unmodifiable(entries);

  @override
  WheelSettings get wheelSettings => _settings;

  @override
  WheelSpin? get activeWheelSpin => _spin;

  @override
  WheelAddResult canAddToWheel(SharedMedia media) =>
      WheelRules.canAdd(entries: entries, settings: _settings, peerId: 'local', media: media);

  @override
  WheelAddResult addToWheel(SharedMedia media) {
    final result = canAddToWheel(media);
    if (result == WheelAddResult.ok) {
      entries.add(WheelEntry(media: media, addedByPeerId: 'local', addedByName: 'Local viewer'));
      notifyListeners();
    }
    return result;
  }

  @override
  void removeFromWheel(WheelEntry entry) {
    final index = entries.indexWhere((e) => e.mediaKey == entry.mediaKey && e.addedByPeerId == entry.addedByPeerId);
    if (index >= 0) entries.removeAt(index);
    notifyListeners();
  }

  @override
  bool spinWheel() {
    if (entries.isEmpty) return false;
    spins++;
    return true;
  }

  @override
  void updateWheelSettings(WheelSettings settings) {
    if (!host) return;
    _settings = settings;
    notifyListeners();
  }

  @override
  void dismissWheelSpin() {
    _spin = null;
    notifyListeners();
  }
}
