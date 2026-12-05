import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/focus/focusable_action_bar.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/mixins/global_toolbar_actions.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/profiles/profile.dart';
import 'package:plezy/providers/companion_remote_provider.dart';
import 'package:plezy/services/neko_update_service.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/watch_together/models/watch_session.dart';
import 'package:plezy/watch_together/providers/watch_together_provider.dart';
import 'package:plezy/watch_together/screens/watch_together_screen.dart';
import 'package:plezy/widgets/neko_update_dialog.dart';
import 'package:provider/provider.dart';

void main() {
  setUpAll(() => LocaleSettings.setLocaleSync(AppLocale.en));

  // Tests default to a mobile target platform, i.e. the sidebar-less shell;
  // pass a desktop [platform] for the shell that has the sidebar.
  Future<void> pumpHost(WidgetTester tester, {WatchTogetherProvider? watchTogether, TargetPlatform? platform}) async {
    final companionRemote = CompanionRemoteProvider();
    final activeProfile = _FakeActiveProfileProvider();
    addTearDown(companionRemote.dispose);
    addTearDown(activeProfile.dispose);
    if (watchTogether != null) addTearDown(watchTogether.dispose);

    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<WatchTogetherProvider>.value(
              value: watchTogether ?? _FakeWatchTogetherProvider(role: null),
            ),
            ChangeNotifierProvider<CompanionRemoteProvider>.value(value: companionRemote),
            ChangeNotifierProvider<ActiveProfileProvider>.value(value: activeProfile),
          ],
          child: MaterialApp(
            theme: monoTheme(dark: true).copyWith(platform: platform),
            home: const _ToolbarHost(),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('with a sidebar to hold it, Watch Together is not in the toolbar', (tester) async {
    await pumpHost(
      tester,
      watchTogether: _FakeWatchTogetherProvider(role: SessionRole.guest),
      platform: TargetPlatform.windows,
    );

    expect(find.byTooltip(t.watchTogether.title), findsNothing);
    expect(find.byTooltip(t.companionRemote.title), findsOneWidget);
    expect(find.byTooltip(t.profiles.sectionTitle), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without a sidebar the toolbar shows Watch Together, Companion Remote and the profile menu', (
    tester,
  ) async {
    await pumpHost(tester);

    expect(find.byTooltip(t.watchTogether.title), findsOneWidget);
    expect(find.byTooltip(t.companionRemote.title), findsOneWidget);
    expect(find.byTooltip(t.profiles.sectionTitle), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the toolbar has a check-for-updates button on Windows', (tester) async {
    await pumpHost(tester);

    expect(find.byTooltip(t.settings.checkForUpdates), findsOneWidget);
    expect(find.byTooltip(t.neko.updateAvailable), findsNothing);
  }, skip: !Platform.isWindows);

  testWidgets('a known release turns the button into "Update available" and opens the update dialog', (tester) async {
    NekoUpdateService.instance.debugSetAvailable(
      const NekoRelease(
        tag: 'v99.0.0-neko.1',
        version: '99.0.0-neko.1',
        notes: 'Shiny new things',
        htmlUrl: 'https://example.invalid/release',
      ),
    );
    addTearDown(() => NekoUpdateService.instance.debugSetAvailable(null));
    await pumpHost(tester);

    expect(find.byTooltip(t.settings.checkForUpdates), findsNothing);
    await tester.tap(find.byTooltip(t.neko.updateAvailable));
    await tester.pumpAndSettle();

    expect(find.byType(NekoUpdateDialog), findsOneWidget);
    expect(find.text('Shiny new things'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, skip: !Platform.isWindows);

  testWidgets('the Watch Together button opens the Watch Together screen', (tester) async {
    await pumpHost(tester, watchTogether: _FakeWatchTogetherProvider(role: SessionRole.guest));

    await tester.tap(find.byTooltip(t.watchTogether.title));
    await tester.pumpAndSettle();

    expect(find.byType(WatchTogetherScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Watch Together button shows the participant count while in a session', (tester) async {
    await pumpHost(tester, watchTogether: _FakeWatchTogetherProvider(role: SessionRole.guest));

    expect(find.descendant(of: find.byType(FocusableActionBar), matching: find.text('2')), findsOneWidget);
  });

  testWidgets('the profile menu opens with profiles, settings and sign out', (tester) async {
    await pumpHost(tester);

    await tester.tap(find.byTooltip(t.profiles.sectionTitle));
    await tester.pumpAndSettle();

    expect(find.text(t.common.settings), findsOneWidget);
    expect(find.text(t.common.logout), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without the app-level providers the shared buttons are simply absent', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: _ToolbarHost()));

    expect(find.byTooltip(t.watchTogether.title), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a guest can leave the Watch Together lobby to keep browsing, and stays in the session', (tester) async {
    final watchTogether = _FakeWatchTogetherProvider(role: SessionRole.guest);
    await pumpHost(tester, watchTogether: watchTogether);

    await tester.tap(find.byTooltip(t.watchTogether.title));
    await tester.pumpAndSettle();
    expect(find.byType(WatchTogetherScreen), findsOneWidget);

    // System back / Esc — refused for guests before this change.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(WatchTogetherScreen), findsNothing);
    expect(find.byType(_ToolbarHost), findsOneWidget);
    expect(watchTogether.isInSession, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the lobby shows a back button to a guest', (tester) async {
    await pumpHost(tester, watchTogether: _FakeWatchTogetherProvider(role: SessionRole.guest));

    await tester.tap(find.byTooltip(t.watchTogether.title));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    expect(find.byType(WatchTogetherScreen), findsNothing);
  });
}

class _ToolbarHost extends StatefulWidget {
  const _ToolbarHost();

  @override
  State<_ToolbarHost> createState() => _ToolbarHostState();
}

class _ToolbarHostState extends State<_ToolbarHost> with GlobalToolbarActions {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Some tab'),
        actions: [FocusableActionBar(actions: buildGlobalToolbarActions())],
      ),
    );
  }
}

/// In a two-person session as [role], or in no session when [role] is null.
class _FakeWatchTogetherProvider extends WatchTogetherProvider {
  _FakeWatchTogetherProvider({required this.role});

  final SessionRole? role;

  @override
  WatchSession? get session => role == null
      ? null
      : WatchSession(sessionId: 'L6RNU', role: role!, controlMode: ControlMode.anyone, state: SessionState.connected);

  @override
  bool get isInSession => role != null;

  @override
  bool get isHost => role == SessionRole.host;

  @override
  bool get hasCurrentPlayback => false;

  @override
  List<Participant> get participants => role == null
      ? const []
      : const [
          Participant(peerId: 'host', displayName: 'Host', isHost: true),
          Participant(peerId: 'local', displayName: 'Local viewer', isHost: false),
        ];

  @override
  int get participantCount => participants.length;

  @override
  bool canTransferHostTo(Participant participant) => false;
}

class _FakeActiveProfileProvider extends ChangeNotifier implements ActiveProfileProvider {
  @override
  Profile? get active => null;

  @override
  List<Profile> get profiles => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
