import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../providers/multi_server_provider.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import '../models/chat_message.dart';
import '../models/wheel.dart';
import '../providers/watch_together_provider.dart';
import '../services/wheel_lucky_source.dart';

/// Slot colours, cycled round the wheel. Chosen to stay distinct beside one
/// another and to carry white text.
const List<Color> kWheelColors = [
  Color(0xFFD6336C),
  Color(0xFF7048E8),
  Color(0xFF1C7ED6),
  Color(0xFF0CA678),
  Color(0xFFE8590C),
  Color(0xFFAE3EC9),
  Color(0xFF1098AD),
  Color(0xFFF08C00),
];

/// The colour of slot [index] on a wheel of [count] slots. The last slot of
/// a wheel that would otherwise end on the first slot's colour takes another,
/// so no two neighbours match.
Color wheelColorAt(int index, int count) {
  if (count > 1 && index == count - 1 && index % kWheelColors.length == 0) {
    return kWheelColors[kWheelColors.length ~/ 2];
  }
  return kWheelColors[index % kWheelColors.length];
}

/// The rotation (radians, clockwise, after [turns] full turns) that brings the vote [winnerIndex] of [entries] under the
/// pointer, on a wheel where each title's slice is as wide as its votes.
double wheelRestAngleFor(List<WheelEntry> entries, int winnerIndex, {int turns = 0}) =>
    2 * math.pi * (turns + 1 - WheelRules.restFraction(entries, winnerIndex));

/// The wheel itself: one slice per title, as wide as its share of the votes,
/// titles along the spokes, a pointer at the top. [rotation] turns the disc clockwise under the pointer.
class WheelDial extends StatelessWidget {
  const WheelDial({super.key, required this.entries, this.rotation = 0, this.size = 200});

  final List<WheelEntry> entries;
  final double rotation;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final slices = WheelRules.slices(entries);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _WheelPainter(
          titles: [for (final slice in slices) slice.media.title],
          weights: [for (final slice in slices) slice.weight],
          rotation: rotation,
          emptyColor: colorScheme.surfaceContainerHighest,
          rimColor: colorScheme.outlineVariant,
          hubColor: colorScheme.surface,
          pointerColor: colorScheme.onSurface,
          textStyle: TextStyle(
            color: Colors.white,
            fontSize: (size / 18).clamp(9.0, 16.0),
            fontWeight: FontWeight.w700,
            fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
          ),
        ),
      ),
    );
  }
}

class _WheelPainter extends CustomPainter {
  _WheelPainter({
    required this.titles,
    required this.weights,
    required this.rotation,
    required this.emptyColor,
    required this.rimColor,
    required this.hubColor,
    required this.pointerColor,
    required this.textStyle,
  });

  final List<String> titles;

  /// Votes per title: each slice's share of the circle.
  final List<int> weights;
  final double rotation;
  final Color emptyColor;
  final Color rimColor;
  final Color hubColor;
  final Color pointerColor;
  final TextStyle textStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final pointerHeight = size.shortestSide * 0.07;
    final radius = size.shortestSide / 2 - pointerHeight * 0.55;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final count = titles.length;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(rotation);
    canvas.translate(-center.dx, -center.dy);
    if (count == 0) {
      canvas.drawCircle(center, radius, Paint()..color = emptyColor);
    } else {
      final total = weights.fold<int>(0, (sum, weight) => sum + weight);
      var start = -math.pi / 2;
      for (var i = 0; i < count; i++) {
        final sweep = 2 * math.pi * weights[i] / total;
        final sliceStart = start;
        start += sweep;
        final paint = Paint()..color = wheelColorAt(i, count);
        if (count == 1) {
          canvas.drawCircle(center, radius, paint);
          _paintOnlyTitle(canvas, center, radius, titles[i]);
          continue;
        } else {
          canvas.drawArc(rect, sliceStart, sweep, true, paint);
          canvas.drawLine(
            center,
            center + Offset(math.cos(sliceStart), math.sin(sliceStart)) * radius,
            Paint()
              ..color = Colors.white.withValues(alpha: 0.55)
              ..strokeWidth = 1.5,
          );
        }
        _paintTitle(canvas, center, radius, sliceStart + sweep / 2, sweep, titles[i]);
      }
    }
    canvas.restore();

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = rimColor,
    );
    canvas.drawCircle(center, radius * 0.12, Paint()..color = hubColor);
    canvas.drawCircle(
      center,
      radius * 0.12,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = rimColor,
    );

    // The pointer: a wedge at the top, tip into the wheel.
    final tip = Offset(center.dx, center.dy - radius + pointerHeight * 0.9);
    final pointer = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(tip.dx - pointerHeight * 0.6, tip.dy - pointerHeight * 1.4)
      ..lineTo(tip.dx + pointerHeight * 0.6, tip.dy - pointerHeight * 1.4)
      ..close();
    canvas.drawPath(pointer, Paint()..color = pointerColor);
    canvas.drawPath(
      pointer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = hubColor,
    );
  }

  /// A wheel of one has no spokes to write along: its title sits across the
  /// top half.
  void _paintOnlyTitle(Canvas canvas, Offset center, double radius, String title) {
    final painter = TextPainter(
      text: TextSpan(text: title, style: textStyle),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      maxLines: 2,
      ellipsis: '…',
    )..layout(maxWidth: radius * 1.3);
    painter.paint(canvas, center + Offset(-painter.width / 2, -radius * 0.5 - painter.height / 2));
  }

  void _paintTitle(Canvas canvas, Offset center, double radius, double angle, double sweep, String title) {
    final inner = radius * 0.2;
    final outer = radius * 0.94;
    final painter = TextPainter(
      text: TextSpan(text: title, style: textStyle),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: outer - inner);
    // A crowded wheel has no room for a line of text in a slot.
    final roomAtMiddle = sweep >= math.pi ? double.infinity : 2 * math.sin(sweep / 2) * (inner + outer) / 2;
    if (painter.height > roomAtMiddle) return;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);
    if (math.cos(angle + rotation) < 0) {
      // On the left of the wheel as it stands, text along the spoke would be
      // upside down: turn it round so it reads from the rim inward.
      canvas.rotate(math.pi);
      painter.paint(canvas, Offset(-outer, -painter.height / 2));
    } else {
      // Text runs outward along the spoke, ending near the rim.
      painter.paint(canvas, Offset(outer - painter.width, -painter.height / 2));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WheelPainter oldDelegate) =>
      oldDelegate.rotation != rotation ||
      oldDelegate.titles.length != titles.length ||
      !_sameTitles(oldDelegate) ||
      oldDelegate.emptyColor != emptyColor ||
      oldDelegate.rimColor != rimColor ||
      oldDelegate.textStyle != textStyle;

  bool _sameTitles(_WheelPainter other) {
    for (var i = 0; i < titles.length; i++) {
      if (titles[i] != other.titles[i] || weights[i] != other.weights[i]) return false;
    }
    return true;
  }
}

/// A short notice about the wheel. It replaces the one showing rather than
/// queueing behind it: several quick clicks should end on the latest word.
void showWheelNotice(BuildContext context, String message) {
  ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
  showAppSnackBar(context, message);
}

/// What to tell someone whose title did not go on the wheel.
String wheelAddRefusal(WheelAddResult result, WheelSettings settings) => switch (result) {
  WheelAddResult.ok => '',
  WheelAddResult.alreadyOnWheel => t.watchTogether.wheel.alreadyOnWheel,
  WheelAddResult.alreadyAddedByYou => t.watchTogether.wheel.alreadyAddedByYou,
  WheelAddResult.limitReached => t.watchTogether.wheel.limitReached(count: settings.maxPerMember),
  WheelAddResult.wheelFull => t.watchTogether.wheel.wheelFull,
};

/// "The Wheel": a bar above the chat that opens onto the session's roulette
/// wheel. Click the wheel to spin it for everyone; the gear in the corner
/// holds the host's rules.
class WatchTogetherWheelSection extends StatefulWidget {
  const WatchTogetherWheelSection({super.key, required this.maxBodyHeight});

  /// The most height the opened wheel may take from the chat below it.
  final double maxBodyHeight;

  /// Stands in for the library behind "I'm feeling lucky" in tests.
  @visibleForTesting
  static WheelLuckySource? debugLuckySource;

  @override
  State<WatchTogetherWheelSection> createState() => _WatchTogetherWheelSectionState();
}

class _WatchTogetherWheelSectionState extends State<WatchTogetherWheelSection> {
  bool _open = false;

  void _spin(WatchTogetherProvider watchTogether) {
    if (!watchTogether.spinWheel() && watchTogether.wheelEntries.isEmpty) {
      showWheelNotice(context, t.watchTogether.wheel.spinEmpty);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final watchTogether = context.watch<WatchTogetherProvider>();
    final entries = watchTogether.wheelEntries;
    final strings = t.watchTogether.wheel;

    return Material(
      color: colorScheme.surfaceContainerHigh,
      borderRadius: const BorderRadius.all(Radius.circular(12)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        children: [
          InkWell(
            key: const ValueKey('watch_together_wheel_header'),
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  AppIcon(Symbols.casino_rounded, fill: 1, size: 20, color: colorScheme.primary),
                  const SizedBox(width: 10),
                  Text(strings.title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: .w700)),
                  const SizedBox(width: 8),
                  if (entries.isNotEmpty)
                    Flexible(
                      child: Text(
                        strings.count(count: WheelRules.slices(entries).length),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                    ),
                  const Spacer(),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: AppIcon(Symbols.expand_more_rounded, color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          if (_open)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: math.max(120, widget.maxBodyHeight)),
              child: _WheelBody(watchTogether: watchTogether, entries: entries, onSpin: () => _spin(watchTogether)),
            ),
        ],
      ),
    );
  }
}

class _WheelBody extends StatelessWidget {
  const _WheelBody({required this.watchTogether, required this.entries, required this.onSpin});

  final WatchTogetherProvider watchTogether;
  final List<WheelEntry> entries;
  final VoidCallback onSpin;

  /// Offer a random movie from the library, unless this peer has no pick
  /// left to spend on it.
  Future<void> _feelLucky(BuildContext context) async {
    final settings = watchTogether.wheelSettings;
    final myPeerId = watchTogether.myPeerId;
    final mine = entries.where((entry) => entry.addedByPeerId == myPeerId).length;
    if (mine >= settings.maxPerMember) {
      showWheelNotice(context, wheelAddRefusal(WheelAddResult.limitReached, settings));
      return;
    }
    if (entries.length >= WheelRules.maxEntries) {
      showWheelNotice(context, wheelAddRefusal(WheelAddResult.wheelFull, settings));
      return;
    }
    var source = WatchTogetherWheelSection.debugLuckySource;
    if (source == null) {
      try {
        source = LibraryWheelLuckySource.forServers(context.read<MultiServerProvider>());
      } on ProviderNotFoundException {
        showWheelNotice(context, t.watchTogether.wheel.luckyNoLibrary);
        return;
      }
    }
    final added = await showDialog<SharedMedia>(
      context: context,
      builder: (context) => _LuckyDialog(source: source!, watchTogether: watchTogether),
    );
    if (added != null && context.mounted) {
      showWheelNotice(context, t.watchTogether.wheel.added(title: added.title));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final strings = t.watchTogether.wheel;
    final myPeerId = watchTogether.myPeerId;
    final slices = WheelRules.slices(entries);

    return Stack(
      children: [
        SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(
            children: [
              // Full width, so the wheel is centred even with nothing listed.
              const SizedBox(width: double.infinity),
              Tooltip(
                message: strings.spin,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    key: const ValueKey('watch_together_wheel_dial'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onSpin,
                    child: WheelDial(entries: entries, size: 190),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                entries.isEmpty ? strings.empty : strings.tapToSpin,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const ValueKey('watch_together_wheel_lucky'),
                onPressed: () => _feelLucky(context),
                style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                icon: const AppIcon(Symbols.auto_awesome_rounded, size: 18),
                label: Text(strings.lucky),
              ),
              if (entries.isNotEmpty) ...[
                const SizedBox(height: 10),
                // Leave the corner clear for the settings button.
                Padding(
                  padding: const EdgeInsets.only(bottom: 28),
                  child: Column(
                    children: [
                      for (final (i, slice) in slices.indexed)
                        _WheelSliceRow(
                          slice: slice,
                          color: wheelColorAt(i, slices.length),
                          // One click takes one vote back: this peer's
                          // latest, or for the host with none, the latest.
                          onRemove: switch (slice.votes.lastWhere(
                            (vote) => vote.addedByPeerId == myPeerId,
                            orElse: () => slice.votes.last,
                          )) {
                            final vote when watchTogether.isHost || vote.addedByPeerId == myPeerId =>
                              () => watchTogether.removeFromWheel(vote),
                            _ => null,
                          },
                          // Another vote for a title already on the wheel:
                          // someone else's under democracy, one's own under
                          // ballot stuffing.
                          onVote: watchTogether.canAddToWheel(slice.media) == WheelAddResult.ok
                              ? () => watchTogether.addToWheel(slice.media)
                              : null,
                        ),
                    ],
                  ),
                ),
              ] else
                const SizedBox(height: 28),
            ],
          ),
        ),
        Positioned(
          right: 4,
          bottom: 4,
          child: IconButton(
            key: const ValueKey('watch_together_wheel_settings'),
            visualDensity: VisualDensity.compact,
            onPressed: () => showWheelSettingsDialog(context, watchTogether),
            icon: const AppIcon(Symbols.settings_rounded, size: 20),
            tooltip: strings.settings,
          ),
        ),
      ],
    );
  }
}

/// One title on the wheel: its colour, its votes and who cast them.
class _WheelSliceRow extends StatelessWidget {
  const _WheelSliceRow({required this.slice, required this.color, required this.onRemove, this.onVote});

  /// Adds this peer's vote for the row's title; null when the rules or the
  /// peer's remaining picks do not allow one.
  final VoidCallback? onVote;

  final WheelSlice slice;
  final Color color;

  /// Takes one vote back; null when none of them is this peer's to take.
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: slice.media.title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (slice.weight > 1)
                    TextSpan(
                      text: '  ×${slice.weight}',
                      style: TextStyle(fontWeight: FontWeight.w700, color: colorScheme.primary),
                    ),
                  TextSpan(
                    text: '  ${t.watchTogether.wheel.addedBy(name: slice.voters)}',
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
          ),
          if (onVote != null)
            SizedBox(
              width: 28,
              height: 28,
              child: IconButton(
                key: const ValueKey('watch_together_wheel_row_vote'),
                padding: EdgeInsets.zero,
                onPressed: onVote,
                icon: AppIcon(Symbols.add_rounded, size: 16, color: colorScheme.onSurfaceVariant),
                tooltip: t.watchTogether.wheel.voteToo,
              ),
            ),
          if (onRemove != null)
            SizedBox(
              width: 28,
              height: 28,
              child: IconButton(
                padding: EdgeInsets.zero,
                onPressed: onRemove,
                icon: AppIcon(Symbols.close_rounded, size: 16, color: colorScheme.onSurfaceVariant),
                tooltip: t.watchTogether.wheel.remove,
              ),
            )
          else
            const SizedBox(width: 28, height: 28),
        ],
      ),
    );
  }
}

/// The wheel's rules. The host edits them; everyone else can read them.
Future<void> showWheelSettingsDialog(BuildContext context, WatchTogetherProvider watchTogether) {
  return showDialog<void>(
    context: context,
    builder: (context) =>
        ChangeNotifierProvider<WatchTogetherProvider>.value(value: watchTogether, child: const _WheelSettingsDialog()),
  );
}

class _WheelSettingsDialog extends StatelessWidget {
  const _WheelSettingsDialog();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final watchTogether = context.watch<WatchTogetherProvider>();
    final settings = watchTogether.wheelSettings;
    final isHost = watchTogether.isHost;
    final strings = t.watchTogether.wheel;

    return AlertDialog(
      title: Text(strings.settings),
      contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: .min,
          children: [
            SwitchListTile(
              key: const ValueKey('watch_together_wheel_democracy'),
              title: Text(strings.democracy),
              subtitle: Text(strings.democracyHint),
              value: settings.democracy,
              onChanged: isHost
                  ? (value) => watchTogether.updateWheelSettings(settings.copyWith(democracy: value))
                  : null,
            ),
            SwitchListTile(
              key: const ValueKey('watch_together_wheel_ballot_stuffing'),
              title: Text(strings.ballotStuffing),
              subtitle: Text(strings.ballotStuffingHint),
              value: settings.ballotStuffing,
              onChanged: isHost
                  ? (value) => watchTogether.updateWheelSettings(settings.copyWith(ballotStuffing: value))
                  : null,
            ),
            ListTile(
              title: Text(strings.perMember),
              subtitle: Text(strings.perMemberHint),
              trailing: Row(
                mainAxisSize: .min,
                children: [
                  if (isHost)
                    IconButton(
                      onPressed: isHost && settings.maxPerMember > WheelSettings.minPerMember
                          ? () => watchTogether.updateWheelSettings(
                              settings.copyWith(maxPerMember: settings.maxPerMember - 1),
                            )
                          : null,
                      icon: const AppIcon(Symbols.remove_rounded),
                      tooltip: '−',
                    ),
                  SizedBox(
                    width: 28,
                    child: Text(
                      '${settings.maxPerMember}',
                      key: const ValueKey('watch_together_wheel_per_member'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  if (isHost)
                    IconButton(
                      onPressed: isHost && settings.maxPerMember < WheelSettings.maxPerMemberLimit
                          ? () => watchTogether.updateWheelSettings(
                              settings.copyWith(maxPerMember: settings.maxPerMember + 1),
                            )
                          : null,
                      icon: const AppIcon(Symbols.add_rounded),
                      tooltip: '+',
                    ),
                ],
              ),
            ),
            if (!isHost)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Row(
                  children: [
                    AppIcon(Symbols.lock_rounded, size: 16, color: colorScheme.onSurfaceVariant),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strings.hostOnly,
                        style: theme.textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(t.common.close))],
    );
  }
}

/// "I'm feeling lucky": choose genres (or none), then a random movie from the
/// library goes on the wheel. Pops with the movie that was added.
class _LuckyDialog extends StatefulWidget {
  const _LuckyDialog({required this.source, required this.watchTogether});

  final WheelLuckySource source;
  final WatchTogetherProvider watchTogether;

  @override
  State<_LuckyDialog> createState() => _LuckyDialogState();
}

class _LuckyDialogState extends State<_LuckyDialog> {
  List<String>? _genres;
  final Set<String> _selected = {};
  bool _picking = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    unawaited(_loadGenres());
  }

  Future<void> _loadGenres() async {
    List<String> genres;
    try {
      genres = await widget.source.genres();
    } catch (_) {
      genres = const [];
    }
    if (!mounted) return;
    setState(() {
      _genres = genres;
      if (!widget.source.hasLibraries) _message = t.watchTogether.wheel.luckyNoLibrary;
    });
  }

  Future<void> _pick() async {
    if (_picking) return;
    setState(() {
      _picking = true;
      _message = null;
    });
    final watchTogether = widget.watchTogether;
    SharedMedia? media;
    try {
      media = await widget.source.pick(
        _selected,
        accept: (media) => watchTogether.canAddToWheel(media) == WheelAddResult.ok,
      );
    } catch (_) {
      media = null;
    }
    if (!mounted) return;
    if (media == null) {
      setState(() {
        _picking = false;
        _message = t.watchTogether.wheel.luckyNone;
      });
      return;
    }
    final result = watchTogether.addToWheel(media);
    if (result != WheelAddResult.ok) {
      setState(() {
        _picking = false;
        _message = wheelAddRefusal(result, watchTogether.wheelSettings);
      });
      return;
    }
    // Its card goes in the chat too, so everyone can open it or vote for it.
    watchTogether.shareMediaToChat(
      ratingKey: media.ratingKey,
      serverId: media.serverId,
      title: media.title,
      year: media.year,
      thumbPath: media.thumbPath,
    );
    Navigator.of(context).pop(media);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final strings = t.watchTogether.wheel;
    final genres = _genres;
    final canPick = genres != null && widget.source.hasLibraries && !_picking;

    return AlertDialog(
      title: Text(strings.lucky),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .start,
          children: [
            Text(strings.luckyHint, style: theme.textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant)),
            const SizedBox(height: 16),
            if (genres == null)
              Row(
                children: [
                  const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 12),
                  Text(strings.luckyGenresLoading, style: theme.textTheme.bodyMedium),
                ],
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilterChip(
                        key: const ValueKey('watch_together_lucky_any'),
                        label: Text(strings.luckyAnyGenre),
                        selected: _selected.isEmpty,
                        onSelected: _picking ? null : (_) => setState(_selected.clear),
                      ),
                      for (final genre in genres)
                        FilterChip(
                          label: Text(genre),
                          selected: _selected.contains(genre),
                          onSelected: _picking
                              ? null
                              : (on) => setState(() => on ? _selected.add(genre) : _selected.remove(genre)),
                        ),
                    ],
                  ),
                ),
              ),
            if (_message != null) ...[
              const SizedBox(height: 12),
              Text(_message!, style: theme.textTheme.bodyMedium?.copyWith(color: colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(t.common.cancel)),
        FilledButton.icon(
          key: const ValueKey('watch_together_lucky_pick'),
          onPressed: canPick ? _pick : null,
          icon: _picking
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const AppIcon(Symbols.auto_awesome_rounded, fill: 1, size: 18),
          label: Text(strings.luckyPick),
        ),
      ],
    );
  }
}
