import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../focus/focusable_action_bar.dart';
import '../i18n/strings.g.dart';
import '../navigation/main_screen_scope.dart';
import '../navigation/settings_shortcut.dart';
import '../profiles/active_profile_provider.dart';
import '../profiles/profile.dart';
import '../profiles/profile_activation.dart';
import '../profiles/profile_avatar.dart';
import '../providers/companion_remote_provider.dart';
import '../screens/companion_remote/mobile_remote_screen.dart';
import '../screens/profile/profile_switch_screen.dart';
import '../screens/profile/profile_teardown.dart';
import '../services/neko_update_service.dart';
import '../utils/dialogs.dart';
import '../utils/platform_detector.dart';
import '../utils/snackbar_helper.dart';
import '../watch_together/watch_together.dart';
import '../widgets/app_icon.dart';
import '../widgets/app_menu.dart';
import '../widgets/companion_remote/remote_session_dialog.dart';
import '../widgets/neko_update_dialog.dart';

/// The toolbar actions every main tab shares: the update check (Windows),
/// Watch Together (where there is no sidebar to hold it), Companion Remote
/// and the profile menu.
///
/// A tab appends [buildGlobalToolbarActions] to its own [FocusableActionBar]
/// so the buttons join that bar's d-pad row. Each button listens to its own
/// provider, so a session or profile change repaints the button, not the tab.
mixin GlobalToolbarActions<T extends StatefulWidget> on State<T> {
  final _userMenuKey = GlobalKey<AppMenuButtonState<String>>();
  bool _switchingProfile = false;

  /// True while a profile switch started from the menu is in flight.
  bool get isSwitchingProfile => _switchingProfile;

  /// The app always provides these above [MainScreen]; a screen pumped on its
  /// own (widget tests, previews) may not, and then simply has no shared
  /// buttons instead of three error boxes.
  late final bool _toolbarProvidersAvailable = _probeToolbarProviders();

  bool _probeToolbarProviders() {
    try {
      Provider.of<WatchTogetherProvider>(context, listen: false);
      Provider.of<CompanionRemoteProvider>(context, listen: false);
      Provider.of<ActiveProfileProvider>(context, listen: false);
      return true;
    } on ProviderNotFoundException {
      return false;
    }
  }

  List<FocusableAction> buildGlobalToolbarActions({Color? iconColor}) {
    if (!_toolbarProvidersAvailable) return const [];
    return _globalToolbarActions(iconColor);
  }

  List<FocusableAction> _globalToolbarActions(Color? iconColor) => [
    // The fork's updater only ships a Windows installer.
    if (Platform.isWindows)
      FocusableAction(
        debugLabel: 'toolbar_update_check',
        onPressed: _checkForNekoUpdate,
        child: _UpdateCheckButton(iconColor: iconColor, onPressed: _checkForNekoUpdate),
      ),
    // The sidebar carries Watch Together wherever there is one; only the
    // sidebar-less (mobile) shell keeps the toolbar button.
    if (!PlatformDetector.shouldUseSideNavigation(context))
      FocusableAction(
        debugLabel: 'toolbar_watch_together',
        onPressed: _openWatchTogether,
        child: _WatchTogetherButton(iconColor: iconColor, onPressed: _openWatchTogether),
      ),
    FocusableAction(
      debugLabel: 'toolbar_companion_remote',
      onPressed: _openCompanionRemote,
      child: _CompanionRemoteButton(iconColor: iconColor, onPressed: _openCompanionRemote),
    ),
    FocusableAction(
      debugLabel: 'toolbar_user_menu',
      onPressed: _switchingProfile ? null : () => _userMenuKey.currentState?.showButtonMenu(focusFirstItem: true),
      child: _UserMenuButton(
        menuKey: _userMenuKey,
        enabled: !_switchingProfile,
        iconColor: iconColor,
        onSelected: (value) => unawaited(_handleUserMenuAction(value)),
      ),
    ),
  ];

  /// Opens the update dialog when a release is already known; otherwise asks
  /// GitHub now and says what came back.
  Future<void> _checkForNekoUpdate() async {
    final service = NekoUpdateService.instance;
    if (service.isChecking) return;
    if (service.available == null) {
      await service.checkForUpdates(force: true);
      if (!mounted) return;
    }
    final release = service.available;
    if (release != null) {
      unawaited(NekoUpdateDialog.show(context, release));
    } else if (service.lastCheckFailed) {
      showErrorSnackBar(context, t.update.checkFailed);
    } else {
      showAppSnackBar(context, t.update.latestVersion);
    }
  }

  void _openWatchTogether() {
    openWatchTogetherLobby(Navigator.of(context));
  }

  void _openCompanionRemote() {
    if (PlatformDetector.shouldActAsRemoteHost(context)) {
      RemoteSessionDialog.show(context);
    } else {
      unawaited(Navigator.push(context, MaterialPageRoute(builder: (_) => const MobileRemoteScreen())));
    }
  }

  Future<void> _handleUserMenuAction(String value) async {
    if (_switchingProfile) return;
    if (value == 'logout') {
      final confirm = await showConfirmDialog(
        context,
        title: t.common.logout,
        message: t.messages.logoutConfirm,
        confirmText: t.common.logout,
        isDestructive: true,
      );
      if (confirm && mounted) await logoutAllProfiles(context);
      return;
    }
    if (value == 'manage_profiles') {
      unawaited(
        Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const ProfileSwitchScreen())),
      );
      return;
    }
    if (value == 'settings') {
      final mainScope = MainScreenFocusScope.of(context, listen: false);
      if (mainScope?.openSettings != null) {
        mainScope!.openSettings!.call();
      } else {
        unawaited(Navigator.push(context, buildSettingsRoute()));
      }
      return;
    }
    if (value.startsWith('profile:')) {
      final id = value.substring('profile:'.length);
      final target = context.read<ActiveProfileProvider>().profiles.where((p) => p.id == id).firstOrNull;
      if (target == null) return;
      setState(() => _switchingProfile = true);
      try {
        await switchProfileFromUi(context, target);
      } finally {
        if (mounted) setState(() => _switchingProfile = false);
      }
    }
  }
}

class _UpdateCheckButton extends StatelessWidget {
  const _UpdateCheckButton({required this.iconColor, required this.onPressed});

  final Color? iconColor;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: NekoUpdateService.instance,
      builder: (context, _) {
        final service = NekoUpdateService.instance;
        final hasUpdate = service.available != null;
        if (service.isChecking) {
          return IconButton(
            icon: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: iconColor)),
            onPressed: null,
            tooltip: t.settings.checkForUpdates,
          );
        }
        return IconButton(
          icon: AppIcon(
            hasUpdate ? Symbols.system_update_alt_rounded : Symbols.update_rounded,
            fill: hasUpdate ? 1 : 0,
            color: hasUpdate ? colorScheme.primary : iconColor,
          ),
          onPressed: onPressed,
          tooltip: hasUpdate ? t.neko.updateAvailable : t.settings.checkForUpdates,
        );
      },
    );
  }
}

class _WatchTogetherButton extends StatelessWidget {
  const _WatchTogetherButton({required this.iconColor, required this.onPressed});

  final Color? iconColor;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final (isInSession, participantCount, unreadChat) = context.select<WatchTogetherProvider, (bool, int, int)>(
      (p) => (p.isInSession, p.participantCount, p.unreadChatCount),
    );
    return Stack(
      children: [
        IconButton(
          icon: AppIcon(
            Symbols.group_rounded,
            fill: isInSession ? 1 : 0,
            color: isInSession ? colorScheme.primary : iconColor,
          ),
          onPressed: onPressed,
          tooltip: t.watchTogether.title,
        ),
        if (isInSession && participantCount > 1)
          Positioned(
            top: 6,
            right: 6,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: colorScheme.primary,
                  borderRadius: const BorderRadius.all(Radius.circular(8)),
                ),
                child: Text(
                  '$participantCount',
                  style: TextStyle(color: colorScheme.onPrimary, fontSize: 10, fontWeight: .bold),
                ),
              ),
            ),
          ),
        // Unread chat: someone wrote or shared a title while this peer was
        // browsing away from the lobby.
        if (isInSession && unreadChat > 0)
          Positioned(
            bottom: 6,
            right: 6,
            child: IgnorePointer(
              child: Container(
                key: const ValueKey('watch_together_unread_chat'),
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: colorScheme.error,
                  shape: BoxShape.circle,
                  border: Border.fromBorderSide(BorderSide(color: colorScheme.surface, width: 1.5)),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _CompanionRemoteButton extends StatelessWidget {
  const _CompanionRemoteButton({required this.iconColor, required this.onPressed});

  final Color? iconColor;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isConnected = context.select<CompanionRemoteProvider, bool>((p) => p.isConnected);
    return Stack(
      children: [
        IconButton(
          icon: AppIcon(
            Symbols.phone_android_rounded,
            fill: isConnected ? 1 : 0,
            color: isConnected ? colorScheme.primary : iconColor,
          ),
          onPressed: onPressed,
          tooltip: t.companionRemote.title,
        ),
        if (isConnected)
          Positioned(
            top: 6,
            right: 6,
            child: IgnorePointer(
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: Colors.green,
                  shape: BoxShape.circle,
                  border: Border.fromBorderSide(BorderSide(color: iconColor ?? colorScheme.onSurface, width: 1)),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _UserMenuButton extends StatelessWidget {
  const _UserMenuButton({
    required this.menuKey,
    required this.enabled,
    required this.iconColor,
    required this.onSelected,
  });

  final GlobalKey<AppMenuButtonState<String>> menuKey;
  final bool enabled;
  final Color? iconColor;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final activeProvider = context.watch<ActiveProfileProvider>();
    final active = activeProvider.active;

    return AppMenuButton<String>(
      key: menuKey,
      enabled: enabled,
      icon: active != null
          ? ProfileAvatar(profile: active, size: 32, avatarUrl: activeProvider.avatarUrlFor(active.id))
          : AppIcon(Symbols.account_circle_rounded, fill: 1, size: 32, color: iconColor),
      tooltip: t.profiles.sectionTitle,
      adaptiveSheet: true,
      anchorAlignment: AppMenuAnchorAlignment.end,
      onSelected: onSelected,
      entriesBuilder: (context) => _entries(context, active, activeProvider),
    );
  }

  List<AppMenuEntry<String>> _entries(BuildContext context, Profile? active, ActiveProfileProvider activeProvider) {
    final theme = Theme.of(context);
    final switchable = activeProvider.profiles.where((p) => p.id != active?.id).toList();

    return [
      for (final p in switchable)
        AppMenuItem<String>(
          value: 'profile:${p.id}',
          leading: ProfileAvatar(profile: p, size: 24, avatarUrl: activeProvider.avatarUrlFor(p.id)),
          label: p.displayName,
          trailing: p.isPinProtected
              ? AppIcon(Symbols.lock_rounded, fill: 1, size: 14, color: theme.colorScheme.onSurfaceVariant)
              : null,
        ),
      if (switchable.isNotEmpty) const AppMenuDivider(),
      AppMenuItem<String>(value: 'manage_profiles', icon: Symbols.group_rounded, label: t.profiles.sectionTitle),
      AppMenuItem<String>(value: 'settings', icon: Symbols.settings_rounded, label: t.common.settings),
      AppMenuItem<String>(value: 'logout', icon: Symbols.logout_rounded, label: t.common.logout),
    ];
  }
}
