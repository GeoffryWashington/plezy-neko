import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_text_field.dart';
import '../../i18n/strings.g.dart';
import '../../media/ids.dart';
import '../../providers/multi_server_provider.dart';
import '../../screens/media_detail_screen.dart';
import '../../utils/app_logger.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import '../models/chat_message.dart';
import '../models/watch_session.dart';
import '../models/wheel.dart';
import '../providers/watch_together_provider.dart';
import 'shared_media_poster.dart';
import 'watch_together_wheel.dart';

/// The session's chat room: what people typed and the titles they shared.
/// Needs a bounded height; the message list takes whatever the header and the
/// input row leave.
///
/// With [showRoom] the header also names the room and lists who is in it, for
/// the pane docked beside the library, where the lobby is not on screen.
class WatchTogetherChatPanel extends StatefulWidget {
  const WatchTogetherChatPanel({super.key, this.showRoom = false, this.navigator, this.onOpenLobby, this.onClose});

  /// Show the session code and the participants above the messages.
  final bool showRoom;

  /// The navigator a shared title opens on, when the panel sits outside it.
  /// Defaults to the enclosing navigator.
  final NavigatorState? Function()? navigator;

  /// Adds an "open the lobby" button to the header.
  final VoidCallback? onOpenLobby;

  /// Adds a "hide" button to the header.
  final VoidCallback? onClose;

  @override
  State<WatchTogetherChatPanel> createState() => _WatchTogetherChatPanelState();
}

class _WatchTogetherChatPanelState extends State<WatchTogetherChatPanel> {
  final _textController = TextEditingController();
  final _inputFocusNode = FocusNode(debugLabel: 'WatchTogetherChatInput');
  final _scrollController = ScrollController();
  int _shownCount = 0;
  String? _openingKey;
  WatchTogetherProvider? _watchTogether;

  @override
  void initState() {
    super.initState();
    _watchTogether = context.read<WatchTogetherProvider>()..chatViewerAttached();
  }

  @override
  void dispose() {
    _watchTogether?.chatViewerDetached();
    _textController.dispose();
    _inputFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _send() {
    final watchTogether = context.read<WatchTogetherProvider>();
    if (!watchTogether.sendChatMessage(_textController.text)) return;
    _textController.clear();
    _inputFocusNode.requestFocus();
  }

  /// The panel is on screen, so whatever arrived has been seen; keep the
  /// newest line in view.
  void _afterMessagesChanged(WatchTogetherProvider watchTogether, int count) {
    final grew = count != _shownCount;
    _shownCount = count;
    if (!grew && watchTogether.unreadChatCount == 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      watchTogether.markChatRead();
      if (grew && _scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  Future<void> _openSharedMedia(SharedMedia media) async {
    final key = '${media.serverId}:${media.ratingKey}';
    if (_openingKey != null) return;
    setState(() => _openingKey = key);
    try {
      final client = context.read<MultiServerProvider>().getClientForServer(ServerId(media.serverId));
      final item = await client?.fetchItem(media.ratingKey);
      if (!mounted) return;
      if (item == null) {
        showErrorSnackBar(context, t.watchTogether.sharedTitleUnavailable);
        return;
      }
      final navigator = widget.navigator?.call() ?? Navigator.of(context);
      await navigator.push(mediaDetailRoute(metadata: item));
    } catch (error, stackTrace) {
      appLogger.e('WatchTogether: Failed to open shared title', error: error, stackTrace: stackTrace);
      if (mounted) showErrorSnackBar(context, t.watchTogether.sharedTitleUnavailable);
    } finally {
      if (mounted) setState(() => _openingKey = null);
    }
  }

  /// Put a shared title on the wheel, or take one's own back off.
  void _toggleWheel(SharedMedia media, {required bool mine}) {
    final watchTogether = context.read<WatchTogetherProvider>();
    if (mine) {
      final myPeerId = watchTogether.myPeerId;
      final key = '${media.serverId}:${media.ratingKey}';
      final entry = watchTogether.wheelEntries
          .where((entry) => entry.mediaKey == key && entry.addedByPeerId == myPeerId)
          .firstOrNull;
      if (entry != null) watchTogether.removeFromWheel(entry);
      return;
    }
    final result = watchTogether.addToWheel(media);
    if (result == WheelAddResult.ok) {
      showWheelNotice(context, t.watchTogether.wheel.added(title: media.title));
    } else {
      showWheelNotice(context, wheelAddRefusal(result, watchTogether.wheelSettings));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final watchTogether = context.watch<WatchTogetherProvider>();
    final myPeerId = watchTogether.myPeerId;
    // How many of this peer's picks each title holds.
    final myWheelVotes = <String, int>{};
    for (final entry in watchTogether.wheelEntries) {
      if (entry.addedByPeerId == myPeerId) myWheelVotes[entry.mediaKey] = (myWheelVotes[entry.mediaKey] ?? 0) + 1;
    }
    final stuffing = watchTogether.wheelSettings.ballotStuffing;
    final messages = watchTogether.chatMessages;
    _afterMessagesChanged(watchTogether, messages.length);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            Row(
              children: [
                AppIcon(
                  widget.showRoom ? Symbols.group_rounded : Symbols.chat_rounded,
                  fill: widget.showRoom ? 1 : 0,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.showRoom ? t.watchTogether.title : t.watchTogether.chat,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (widget.onOpenLobby != null)
                  IconButton(
                    onPressed: widget.onOpenLobby,
                    visualDensity: VisualDensity.compact,
                    icon: const AppIcon(Symbols.open_in_full_rounded, size: 20),
                    tooltip: t.watchTogether.openLobby,
                  ),
                if (widget.onClose != null)
                  IconButton(
                    onPressed: widget.onClose,
                    visualDensity: VisualDensity.compact,
                    icon: const AppIcon(Symbols.close_rounded, size: 20),
                    tooltip: t.watchTogether.hideChatPane,
                  ),
              ],
            ),
            if (widget.showRoom) ...[
              const SizedBox(height: 8),
              _RoomSummary(sessionId: watchTogether.sessionId, participants: watchTogether.participants),
              const Divider(height: 24),
            ] else
              const SizedBox(height: 12),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) => Column(
                  crossAxisAlignment: .stretch,
                  children: [
                    // Opened, the wheel may take most of the room but always
                    // leaves a few chat lines showing.
                    WatchTogetherWheelSection(maxBodyHeight: constraints.maxHeight - 44 - 96),
                    const SizedBox(height: 8),
                    Expanded(child: _buildMessages(theme, messages, myWheelVotes, stuffing)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FocusableTextField(
                    controller: _textController,
                    focusNode: _inputFocusNode,
                    decoration: InputDecoration(hintText: t.watchTogether.chatHint, isDense: true),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  onPressed: _send,
                  icon: const AppIcon(Symbols.send_rounded, fill: 1),
                  tooltip: t.watchTogether.chatSend,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessages(ThemeData theme, List<ChatMessage> messages, Map<String, int> myWheelVotes, bool stuffing) {
    return messages.isEmpty
        ? Center(
            child: Text(
              t.watchTogether.chatEmpty,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          )
        : ListView.builder(
            controller: _scrollController,
            itemCount: messages.length,
            itemBuilder: (context, index) {
              final message = messages[index];
              final media = message.media;
              final mediaKey = media == null ? null : '${media.serverId}:${media.ratingKey}';
              final votes = myWheelVotes[mediaKey] ?? 0;
              return _ChatLine(
                message: message,
                isOpening: media != null && _openingKey == mediaKey,
                onOpenMedia: media == null ? null : () => _openSharedMedia(media),
                wheelVotes: votes,
                ballotStuffing: stuffing,
                // With ballot stuffing every click is another vote; without
                // it a second click takes one's entry back off.
                onToggleWheel: media == null ? null : () => _toggleWheel(media, mine: votes > 0 && !stuffing),
              );
            },
          );
  }
}

/// Which room this is and who is in it: the session code (tap to copy) and a
/// chip per participant, the host marked.
class _RoomSummary extends StatelessWidget {
  const _RoomSummary({required this.sessionId, required this.participants});

  final String? sessionId;
  final List<Participant> participants;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final code = sessionId;
    return Column(
      crossAxisAlignment: .start,
      children: [
        if (code != null)
          Tooltip(
            message: t.watchTogether.copySessionCode,
            child: InkWell(
              borderRadius: const BorderRadius.all(Radius.circular(8)),
              onTap: () {
                unawaited(Clipboard.setData(ClipboardData(text: code)));
                showAppSnackBar(context, t.watchTogether.sessionCodeCopied);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Row(
                  mainAxisSize: .min,
                  children: [
                    Text(
                      t.watchTogether.sessionCode,
                      style: theme.textTheme.labelMedium?.copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      code,
                      key: const ValueKey('watch_together_dock_code'),
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: .w700, letterSpacing: 2),
                    ),
                    const SizedBox(width: 6),
                    AppIcon(Symbols.content_copy_rounded, size: 14, color: colorScheme.onSurfaceVariant),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            '${t.watchTogether.participants} (${participants.length})',
            style: theme.textTheme.labelMedium?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ),
        const SizedBox(height: 6),
        // A big room scrolls here instead of pushing the messages away.
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 84),
          child: SingleChildScrollView(
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final participant in participants) _ParticipantChip(participant: participant)],
            ),
          ),
        ),
      ],
    );
  }
}

class _ParticipantChip extends StatelessWidget {
  const _ParticipantChip({required this.participant});

  final Participant participant;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isHost = participant.isHost;
    final foreground = isHost ? colorScheme.onPrimaryContainer : colorScheme.onSurface;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: isHost ? colorScheme.primaryContainer : colorScheme.surfaceContainerHighest,
        borderRadius: const BorderRadius.all(Radius.circular(999)),
      ),
      child: Row(
        mainAxisSize: .min,
        children: [
          AppIcon(isHost ? Symbols.star_rounded : Symbols.person_rounded, fill: 1, size: 14, color: foreground),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              participant.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(color: foreground),
            ),
          ),
          if (isHost) ...[
            const SizedBox(width: 6),
            Text(
              t.watchTogether.hostBadge,
              style: theme.textTheme.labelSmall?.copyWith(color: foreground, fontWeight: .w700),
            ),
          ],
        ],
      ),
    );
  }
}

class _ChatLine extends StatelessWidget {
  const _ChatLine({
    required this.message,
    required this.isOpening,
    required this.onOpenMedia,
    this.wheelVotes = 0,
    this.ballotStuffing = false,
    this.onToggleWheel,
  });

  final ChatMessage message;
  final bool isOpening;
  final VoidCallback? onOpenMedia;

  /// How many of this peer's picks the shared title holds on the wheel.
  final int wheelVotes;

  /// Whether another click adds another vote for the same title.
  final bool ballotStuffing;
  final VoidCallback? onToggleWheel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final media = message.media;
    final onWheel = wheelVotes > 0;
    final time = TimeOfDay.fromDateTime(message.sentAt).format(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  message.isMine ? t.watchTogether.chatYou : message.senderName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: message.isMine ? colorScheme.primary : colorScheme.onSurface,
                    fontWeight: .w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(time, style: theme.textTheme.labelSmall?.copyWith(color: colorScheme.onSurfaceVariant)),
            ],
          ),
          if (message.text.isNotEmpty) ...[
            const SizedBox(height: 2),
            SelectableText(message.text, style: theme.textTheme.bodyMedium),
          ],
          if (media != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                SizedBox(
                  width: 36,
                  height: 36,
                  child: IconButton(
                    key: const ValueKey('watch_together_add_to_wheel'),
                    padding: EdgeInsets.zero,
                    onPressed: onToggleWheel,
                    isSelected: onWheel,
                    style: IconButton.styleFrom(
                      backgroundColor: onWheel ? colorScheme.primary : colorScheme.surfaceContainerHighest,
                      foregroundColor: onWheel ? colorScheme.onPrimary : colorScheme.onSurfaceVariant,
                    ),
                    icon: onWheel && ballotStuffing
                        ? Text(
                            '×$wheelVotes',
                            key: const ValueKey('watch_together_wheel_votes'),
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: colorScheme.onPrimary,
                              fontWeight: .w700,
                            ),
                          )
                        : AppIcon(onWheel ? Symbols.check_rounded : Symbols.add_rounded, size: 20),
                    tooltip: !onWheel
                        ? t.watchTogether.wheel.add
                        : ballotStuffing
                        ? t.watchTogether.wheel.addAnother(count: wheelVotes)
                        : t.watchTogether.wheel.onWheel,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Material(
                    color: colorScheme.secondaryContainer,
                    borderRadius: const BorderRadius.all(Radius.circular(12)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onOpenMedia,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        child: Row(
                          children: [
                            SharedMediaPoster(media: media),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: .start,
                                children: [
                                  Text(
                                    media.year == null ? media.title : '${media.title} (${media.year})',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      color: colorScheme.onSecondaryContainer,
                                    ),
                                  ),
                                  Text(
                                    t.watchTogether.openSharedTitle,
                                    style: theme.textTheme.bodySmall?.copyWith(color: colorScheme.onSecondaryContainer),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (isOpening)
                              SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: colorScheme.onSecondaryContainer,
                                ),
                              )
                            else
                              AppIcon(Symbols.chevron_right_rounded, color: colorScheme.onSecondaryContainer),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
