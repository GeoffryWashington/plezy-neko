import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:provider/provider.dart';

import '../../services/settings_service.dart';
import '../../utils/video_player_navigation.dart';
import '../../widgets/settings_builder.dart';
import '../providers/watch_together_provider.dart';
import '../screens/watch_together_screen.dart';
import 'watch_together_chat_panel.dart';

/// Route name of the Watch Together lobby, so the docked chat can step aside
/// while the lobby (which shows the chat itself) is on top.
const String kWatchTogetherRouteName = '/watch_together';

/// The lobby route: at most one per navigator, so every way in (sidebar,
/// chat notice, docked pane) lands on the same lobby.
class WatchTogetherRoute extends MaterialPageRoute<void> {
  WatchTogetherRoute({WidgetBuilder? builder})
    : super(
        settings: const RouteSettings(name: kWatchTogetherRouteName),
        builder: builder ?? (_) => const WatchTogetherScreen(),
      );

  static final _openRoutes = Expando<WatchTogetherRoute>();

  @override
  void install() {
    super.install();
    final owner = navigator;
    if (owner != null) _openRoutes[owner] = this;
  }

  @override
  void dispose() {
    final owner = navigator;
    if (owner != null && identical(_openRoutes[owner], this)) _openRoutes[owner] = null;
    super.dispose();
  }
}

/// Opens the lobby on [navigator], or returns to the one already open
/// (closing the pages opened from it) instead of stacking a second.
void openWatchTogetherLobby(NavigatorState navigator, {WidgetBuilder? builder}) {
  final open = WatchTogetherRoute._openRoutes[navigator];
  if (open != null && open.isActive) {
    if (!open.isCurrent) navigator.popUntil((route) => identical(route, open));
    return;
  }
  unawaited(navigator.push(WatchTogetherRoute(builder: builder)));
}

/// Hides the docked chat while the top PAGE route of the profile navigator
/// is the video player (which owns the whole window) or the lobby (which has
/// its own chat). Popup routes riding on top are skipped, as for the music
/// mini-player.
class WatchTogetherChatDockRouteObserver extends NavigatorObserver {
  final ValueNotifier<bool> suppress = ValueNotifier<bool>(false);

  final List<Route<dynamic>> _stack = [];

  static bool _isSuppressingRoute(Route<dynamic> route) {
    final name = route.settings.name;
    return name == kVideoPlayerRouteName || name == kWatchTogetherRouteName;
  }

  void _recompute() {
    if (suppress.value == _currentSuppression()) return;
    // The navigator can report a route while it is being built (its initial
    // route); the dock rebuilds on this value, so publish outside the frame.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.idle) {
      suppress.value = _currentSuppression();
      return;
    }
    SchedulerBinding.instance.addPostFrameCallback((_) => suppress.value = _currentSuppression());
  }

  bool _currentSuppression() {
    for (var i = _stack.length - 1; i >= 0; i--) {
      final route = _stack[i];
      if (route is PopupRoute) continue;
      return _isSuppressingRoute(route);
    }
    return false;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.add(route);
    _recompute();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _recompute();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _recompute();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute == null ? -1 : _stack.indexOf(oldRoute);
    if (index >= 0) {
      if (newRoute != null) {
        _stack[index] = newRoute;
      } else {
        _stack.removeAt(index);
      }
    } else if (newRoute != null) {
      _stack.add(newRoute);
    }
    _recompute();
  }
}

/// Docks the session chat on the trailing side of the app while browsing.
///
/// Sits above the profile navigator, so the pane stays put as library and
/// detail pages come and go. Shown only while in a session, with the "show
/// chat pane" setting on, on a window wide enough to spare the room, and not
/// while [suppress] is set. The app beside it is told the narrower size
/// through [MediaQuery], so pages lay out for the space they really have.
class WatchTogetherChatDock extends StatelessWidget {
  const WatchTogetherChatDock({super.key, required this.suppress, required this.navigatorKey, required this.child});

  final ValueListenable<bool> suppress;
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  /// Narrower than this, the pane would squeeze the library; the sidebar
  /// toggle opens the lobby instead.
  static const double minViewportWidth = 900;

  static bool fits(double viewportWidth) => viewportWidth >= minViewportWidth;

  static double paneWidthFor(double viewportWidth) => (viewportWidth * 0.28).clamp(300.0, 380.0).roundToDouble();

  static bool get isOpen => SettingsService.instance.read(SettingsService.watchTogetherChatPane);

  static void setOpen(bool open) {
    unawaited(SettingsService.instance.write(SettingsService.watchTogetherChatPane, open));
  }

  @override
  Widget build(BuildContext context) {
    final bool inSession;
    try {
      inSession = context.select<WatchTogetherProvider, bool>((p) => p.isInSession);
    } on ProviderNotFoundException {
      return child;
    }
    // The app boots settings before any profile session exists; a host that
    // never did (a widget test of the session shell) has no pane to show.
    if (SettingsService.instanceOrNull == null) return child;
    return LayoutBuilder(
      builder: (context, constraints) {
        return SettingValueBuilder<bool>(
          pref: SettingsService.watchTogetherChatPane,
          builder: (context, open, _) {
            return ValueListenableBuilder<bool>(
              valueListenable: suppress,
              builder: (context, suppressed, _) {
                final viewportWidth = constraints.maxWidth;
                final show = inSession && open && !suppressed && fits(viewportWidth);
                final paneWidth = show ? paneWidthFor(viewportWidth) : 0.0;
                final mediaQuery = MediaQuery.of(context);
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      // Always the first child of the same Row, so toggling
                      // the pane never moves the navigator in the tree.
                      child: MediaQuery(
                        data: mediaQuery.copyWith(
                          size: Size(
                            (mediaQuery.size.width - paneWidth).clamp(0.0, double.infinity).toDouble(),
                            mediaQuery.size.height,
                          ),
                        ),
                        child: child,
                      ),
                    ),
                    if (show)
                      SizedBox(
                        key: const ValueKey('watch_together_chat_dock'),
                        width: paneWidth,
                        child: _DockedChat(navigatorKey: navigatorKey),
                      ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}

class _DockedChat extends StatelessWidget {
  const _DockedChat({required this.navigatorKey});

  final GlobalKey<NavigatorState> navigatorKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.scaffoldBackgroundColor,
      child: SafeArea(
        left: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 8, 8, 8),
          child: WatchTogetherChatPanel(
            showRoom: true,
            navigator: () => navigatorKey.currentState,
            onOpenLobby: () {
              final navigator = navigatorKey.currentState;
              if (navigator != null) openWatchTogetherLobby(navigator);
            },
            onClose: () => WatchTogetherChatDock.setOpen(false),
          ),
        ),
      ),
    );
  }
}
