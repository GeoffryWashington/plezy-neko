import 'package:flutter/material.dart';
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
import '../../widgets/optimized_media_image.dart';
import '../models/chat_message.dart';
import '../providers/watch_together_provider.dart';

/// The session's chat room: what people typed and the titles they shared.
/// Needs a bounded height; the message list takes whatever the header and the
/// input row leave.
class WatchTogetherChatPanel extends StatefulWidget {
  const WatchTogetherChatPanel({super.key});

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
      await Navigator.of(context).push(mediaDetailRoute(metadata: item));
    } catch (error, stackTrace) {
      appLogger.e('WatchTogether: Failed to open shared title', error: error, stackTrace: stackTrace);
      if (mounted) showErrorSnackBar(context, t.watchTogether.sharedTitleUnavailable);
    } finally {
      if (mounted) setState(() => _openingKey = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final watchTogether = context.watch<WatchTogetherProvider>();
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
                AppIcon(Symbols.chat_rounded, color: theme.colorScheme.primary),
                const SizedBox(width: 12),
                Text(t.watchTogether.chat, style: theme.textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: messages.isEmpty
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
                        return _ChatLine(
                          message: message,
                          isOpening: media != null && _openingKey == '${media.serverId}:${media.ratingKey}',
                          onOpenMedia: media == null ? null : () => _openSharedMedia(media),
                        );
                      },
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
}

class _ChatLine extends StatelessWidget {
  const _ChatLine({required this.message, required this.isOpening, required this.onOpenMedia});

  final ChatMessage message;
  final bool isOpening;
  final VoidCallback? onOpenMedia;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final media = message.media;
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
            Material(
              color: colorScheme.secondaryContainer,
              borderRadius: const BorderRadius.all(Radius.circular(12)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onOpenMedia,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    children: [
                      _SharedPoster(media: media),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: .start,
                          children: [
                            Text(
                              media.year == null ? media.title : '${media.title} (${media.year})',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(color: colorScheme.onSecondaryContainer),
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
                          child: CircularProgressIndicator(strokeWidth: 2, color: colorScheme.onSecondaryContainer),
                        )
                      else
                        AppIcon(Symbols.chevron_right_rounded, color: colorScheme.onSecondaryContainer),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The shared title's poster, loaded through this peer's own connection to
/// the title's server; an icon when there is no poster or no such server.
class _SharedPoster extends StatelessWidget {
  const _SharedPoster({required this.media});

  final SharedMedia media;

  static const _width = 44.0;
  static const _height = 66.0;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final icon = SizedBox(
      width: _width,
      height: _height,
      child: Center(child: AppIcon(Symbols.movie_rounded, fill: 1, color: colorScheme.onSecondaryContainer)),
    );
    final thumbPath = media.thumbPath;
    if (thumbPath == null) return icon;
    final MultiServerProvider multiServer;
    try {
      multiServer = context.read<MultiServerProvider>();
    } on ProviderNotFoundException {
      return icon;
    }
    final client = multiServer.getClientForServer(ServerId(media.serverId));
    if (client == null) return icon;
    return ClipRRect(
      borderRadius: const BorderRadius.all(Radius.circular(6)),
      child: OptimizedMediaImage.poster(
        client: client,
        imagePath: thumbPath,
        width: _width,
        height: _height,
        errorWidget: (_, _, _) => icon,
      ),
    );
  }
}
