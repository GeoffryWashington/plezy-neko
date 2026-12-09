import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../media/ids.dart';
import '../../providers/multi_server_provider.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/optimized_media_image.dart';
import '../models/chat_message.dart';

/// A shared title's poster, loaded through this peer's own connection to the
/// title's server; an icon when there is no poster or no such server.
class SharedMediaPoster extends StatelessWidget {
  const SharedMediaPoster({super.key, required this.media, this.width = 44, this.height = 66, this.radius = 6});

  final SharedMedia media;
  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final icon = SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest.withValues(alpha: width > 60 ? 1 : 0),
          borderRadius: BorderRadius.all(Radius.circular(radius)),
        ),
        child: Center(
          child: AppIcon(
            Symbols.movie_rounded,
            fill: 1,
            size: width > 60 ? width * 0.4 : 24,
            color: colorScheme.onSecondaryContainer,
          ),
        ),
      ),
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
      borderRadius: BorderRadius.all(Radius.circular(radius)),
      child: OptimizedMediaImage.poster(
        client: client,
        imagePath: thumbPath,
        width: width,
        height: height,
        errorWidget: (_, _, _) => icon,
      ),
    );
  }
}
