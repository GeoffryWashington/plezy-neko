import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../utils/snackbar_helper.dart';
import '../../widgets/app_icon.dart';
import '../models/wheel.dart';
import '../providers/watch_together_provider.dart';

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

/// The rotation (radians, clockwise) that brings the middle of slot
/// [winnerIndex] under the pointer at the top, after [turns] full turns.
double wheelRestAngle({required int count, required int winnerIndex, int turns = 0}) {
  final sweep = 2 * math.pi / count;
  return 2 * math.pi * turns + (2 * math.pi - (winnerIndex + 0.5) * sweep);
}

/// The wheel itself: one slot per entry, titles along the spokes, a pointer
/// at the top. [rotation] turns the disc clockwise under the pointer.
class WheelDial extends StatelessWidget {
  const WheelDial({super.key, required this.entries, this.rotation = 0, this.size = 200});

  final List<WheelEntry> entries;
  final double rotation;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _WheelPainter(
          titles: [for (final entry in entries) entry.media.title],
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
    required this.rotation,
    required this.emptyColor,
    required this.rimColor,
    required this.hubColor,
    required this.pointerColor,
    required this.textStyle,
  });

  final List<String> titles;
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
      final sweep = 2 * math.pi / count;
      for (var i = 0; i < count; i++) {
        final start = -math.pi / 2 + i * sweep;
        final paint = Paint()..color = wheelColorAt(i, count);
        if (count == 1) {
          canvas.drawCircle(center, radius, paint);
          _paintOnlyTitle(canvas, center, radius, titles[i]);
          continue;
        } else {
          canvas.drawArc(rect, start, sweep, true, paint);
          canvas.drawLine(
            center,
            center + Offset(math.cos(start), math.sin(start)) * radius,
            Paint()
              ..color = Colors.white.withValues(alpha: 0.55)
              ..strokeWidth = 1.5,
          );
        }
        _paintTitle(canvas, center, radius, start + sweep / 2, sweep, titles[i]);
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
      !_sameTitles(oldDelegate.titles) ||
      oldDelegate.emptyColor != emptyColor ||
      oldDelegate.rimColor != rimColor ||
      oldDelegate.textStyle != textStyle;

  bool _sameTitles(List<String> other) {
    for (var i = 0; i < titles.length; i++) {
      if (titles[i] != other[i]) return false;
    }
    return true;
  }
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

  @override
  State<WatchTogetherWheelSection> createState() => _WatchTogetherWheelSectionState();
}

class _WatchTogetherWheelSectionState extends State<WatchTogetherWheelSection> {
  bool _open = false;

  void _spin(WatchTogetherProvider watchTogether) {
    if (!watchTogether.spinWheel() && watchTogether.wheelEntries.isEmpty) {
      showAppSnackBar(context, t.watchTogether.wheel.spinEmpty);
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
                        strings.count(count: entries.length),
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final strings = t.watchTogether.wheel;
    final myPeerId = watchTogether.myPeerId;

    return Stack(
      children: [
        SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(
            children: [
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
              if (entries.isNotEmpty) ...[
                const SizedBox(height: 10),
                // Leave the corner clear for the settings button.
                Padding(
                  padding: const EdgeInsets.only(bottom: 28),
                  child: Column(
                    children: [
                      for (var i = 0; i < entries.length; i++)
                        _WheelEntryRow(
                          entry: entries[i],
                          color: wheelColorAt(i, entries.length),
                          canRemove: watchTogether.isHost || entries[i].addedByPeerId == myPeerId,
                          onRemove: () => watchTogether.removeFromWheel(entries[i]),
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

class _WheelEntryRow extends StatelessWidget {
  const _WheelEntryRow({required this.entry, required this.color, required this.canRemove, required this.onRemove});

  final WheelEntry entry;
  final Color color;
  final bool canRemove;
  final VoidCallback onRemove;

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
                    text: entry.media.title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  TextSpan(
                    text: '  ${t.watchTogether.wheel.addedBy(name: entry.addedByName)}',
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
          ),
          if (canRemove)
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
