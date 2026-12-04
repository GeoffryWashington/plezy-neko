import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/watch_together/models/chat_message.dart';
import 'package:plezy/watch_together/models/watch_session.dart';
import 'package:plezy/watch_together/providers/watch_together_provider.dart';
import 'package:plezy/watch_together/screens/watch_together_screen.dart';
import 'package:plezy/watch_together/widgets/watch_together_chat_panel.dart';
import 'package:provider/provider.dart';

void main() {
  setUpAll(() => LocaleSettings.setLocaleSync(AppLocale.en));

  Future<_FakeChatProvider> pump(WidgetTester tester, Widget child, {Size size = const Size(1280, 800)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final provider = _FakeChatProvider();
    addTearDown(provider.dispose);
    await tester.pumpWidget(
      TranslationProvider(
        child: ChangeNotifierProvider<WatchTogetherProvider>.value(
          value: provider,
          child: MaterialApp(theme: monoTheme(dark: true), home: child),
        ),
      ),
    );
    await tester.pump();
    return provider;
  }

  testWidgets('an empty chat invites people to talk or share', (tester) async {
    await pump(tester, const Scaffold(body: WatchTogetherChatPanel()));

    expect(find.text(t.watchTogether.chat), findsOneWidget);
    expect(find.text(t.watchTogether.chatEmpty), findsOneWidget);
  });

  testWidgets('typing and pressing send posts the line and clears the field', (tester) async {
    final provider = await pump(tester, const Scaffold(body: WatchTogetherChatPanel()));

    await tester.enterText(find.byType(TextField), 'movie night?');
    await tester.tap(find.byTooltip(t.watchTogether.chatSend));
    await tester.pump();
    await tester.pump();

    expect(provider.sent, ['movie night?']);
    expect(find.text('movie night?'), findsOneWidget);
    expect(find.text(t.watchTogether.chatYou), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a shared title shows as a card with its year, and showing it marks the chat read', (tester) async {
    final provider = await pump(tester, const Scaffold(body: WatchTogetherChatPanel()));

    provider.receive(
      ChatMessage(
        senderName: 'Friend',
        isMine: false,
        sentAt: DateTime(2026, 12, 3, 20, 15),
        media: const SharedMedia(ratingKey: 'rk-1', serverId: 'server-1', title: 'The 6th Day', year: 2000),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Friend'), findsOneWidget);
    expect(find.text('The 6th Day (2000)'), findsOneWidget);
    expect(find.text(t.watchTogether.openSharedTitle), findsOneWidget);
    expect(provider.unreadChatCount, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('on a wide window the lobby and the chat each take half the width', (tester) async {
    await pump(tester, const WatchTogetherScreen());

    final chat = tester.getRect(find.byType(WatchTogetherChatPanel));
    final code = tester.getRect(find.text('L6RNU'));
    expect(chat.left, greaterThan(640));
    expect(chat.width, closeTo((1280 - 48) / 2, 1));
    expect(code.right, lessThan(640));
    expect(tester.takeException(), isNull);
  });

  testWidgets('on a narrow window the chat sits below the lobby', (tester) async {
    await pump(tester, const WatchTogetherScreen(), size: const Size(500, 900));

    await tester.scrollUntilVisible(
      find.byType(WatchTogetherChatPanel),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byType(WatchTogetherChatPanel), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _FakeChatProvider extends WatchTogetherProvider {
  final List<ChatMessage> _messages = [];
  final List<String> sent = [];
  int _unread = 0;

  void receive(ChatMessage message) {
    _messages.add(message);
    _unread++;
    notifyListeners();
  }

  @override
  WatchSession? get session => const WatchSession(
    sessionId: 'L6RNU',
    role: SessionRole.guest,
    controlMode: ControlMode.anyone,
    state: SessionState.connected,
  );

  @override
  bool get isInSession => true;

  @override
  bool get isHost => false;

  @override
  bool get hasCurrentPlayback => false;

  @override
  List<Participant> get participants => const [
    Participant(peerId: 'host', displayName: 'Host', isHost: true),
    Participant(peerId: 'local', displayName: 'Local viewer', isHost: false),
  ];

  @override
  int get participantCount => 2;

  @override
  bool canTransferHostTo(Participant participant) => false;

  @override
  List<ChatMessage> get chatMessages => List.unmodifiable(_messages);

  @override
  int get unreadChatCount => _unread;

  @override
  void markChatRead() {
    if (_unread == 0) return;
    _unread = 0;
    notifyListeners();
  }

  @override
  bool sendChatMessage(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    sent.add(trimmed);
    _messages.add(
      ChatMessage(senderName: 'Local viewer', isMine: true, sentAt: DateTime(2026, 12, 3, 20, 16), text: trimmed),
    );
    notifyListeners();
    return true;
  }
}
