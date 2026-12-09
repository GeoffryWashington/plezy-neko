import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../i18n/strings.g.dart';
import '../../media/ids.dart';
import '../../media/media_kind.dart';
import '../../providers/multi_server_provider.dart';
import '../../utils/app_logger.dart';
import '../../utils/media_navigation_helper.dart';
import '../../utils/snackbar_helper.dart';
import '../../utils/video_player_navigation.dart';
import '../../widgets/app_icon.dart';
import '../models/wheel.dart';
import '../providers/watch_together_provider.dart';
import 'shared_media_poster.dart';
import 'watch_together_wheel.dart';

/// Puts a wheel spin centre stage over [child] for everyone in the session:
/// the wheel turning on a dimmed screen, then the winning title with
/// confetti, and for the host a button that starts it for the room.
class WatchTogetherWheelOverlay extends StatelessWidget {
  const WatchTogetherWheelOverlay({super.key, required this.navigatorKey, required this.child});

  /// The navigator the winning title plays (or opens) on.
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final WheelSpin? spin;
    try {
      spin = context.select<WatchTogetherProvider?, WheelSpin?>((wt) => wt?.activeWheelSpin);
    } on ProviderNotFoundException {
      return child;
    }
    return Stack(
      children: [
        child,
        if (spin != null)
          Positioned.fill(
            child: WheelSpinStage(key: ValueKey('wheel_spin_${spin.id}'), spin: spin, navigatorKey: navigatorKey),
          ),
      ],
    );
  }
}

/// One spin, start to finish. See [WatchTogetherWheelOverlay].
class WheelSpinStage extends StatefulWidget {
  const WheelSpinStage({super.key, required this.spin, required this.navigatorKey});

  final WheelSpin spin;
  final GlobalKey<NavigatorState> navigatorKey;

  static const Duration spinDuration = Duration(milliseconds: 5200);
  static const Duration settleDuration = Duration(milliseconds: 700);

  @override
  State<WheelSpinStage> createState() => _WheelSpinStageState();
}

class _WheelSpinStageState extends State<WheelSpinStage> with TickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: WheelSpinStage.spinDuration);
  late final AnimationController _confetti = AnimationController(vsync: this, duration: const Duration(seconds: 6));
  late final Animation<double> _angle = Tween<double>(
    begin: 0,
    end: wheelRestAngle(count: widget.spin.entries.length, winnerIndex: widget.spin.winnerIndex, turns: 6),
  ).animate(CurvedAnimation(parent: _spin, curve: Curves.easeOutQuart));
  Timer? _settle;
  bool _revealed = false;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    unawaited(
      _spin.forward().whenComplete(() {
        if (!mounted) return;
        // Let the wheel rest on the winner for a beat before the reveal.
        _settle = Timer(WheelSpinStage.settleDuration, () {
          if (!mounted) return;
          setState(() => _revealed = true);
          unawaited(_confetti.repeat());
        });
      }),
    );
  }

  @override
  void dispose() {
    _settle?.cancel();
    _spin.dispose();
    _confetti.dispose();
    super.dispose();
  }

  void _dismiss() => context.read<WatchTogetherProvider>().dismissWheelSpin();

  Future<void> _play() async {
    if (_starting) return;
    final media = widget.spin.winner.media;
    final watchTogether = context.read<WatchTogetherProvider>();
    setState(() => _starting = true);
    try {
      final client = context.read<MultiServerProvider>().getClientForServer(ServerId(media.serverId));
      final item = await client?.fetchItem(media.ratingKey);
      if (!mounted) return;
      final navigatorContext = widget.navigatorKey.currentContext;
      if (item == null || navigatorContext == null) {
        showErrorSnackBar(context, t.watchTogether.sharedTitleUnavailable);
        setState(() => _starting = false);
        return;
      }
      watchTogether.dismissWheelSpin();
      if (!navigatorContext.mounted) return;
      switch (item.kind) {
        case MediaKind.movie || MediaKind.episode || MediaKind.clip:
          // The host's own launch is room playback: everyone follows.
          unawaited(navigateToVideoPlayer(navigatorContext, metadata: item));
        default:
          // A show or season has no single thing to play: open its page.
          unawaited(navigateToMediaItemDetails(navigatorContext, item));
      }
    } catch (error, stackTrace) {
      appLogger.e('WatchTogether: Failed to play the wheel winner', error: error, stackTrace: stackTrace);
      if (mounted) {
        showErrorSnackBar(context, t.watchTogether.sharedTitleUnavailable);
        setState(() => _starting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isHost = context.select<WatchTogetherProvider, bool>((wt) => wt.isHost);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 220),
      builder: (context, opacity, child) => Opacity(opacity: opacity, child: child),
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Swallow everything underneath; the scrim only closes once
            // there is a winner to have seen.
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _revealed ? _dismiss : null,
              child: const ColoredBox(key: ValueKey('watch_together_wheel_scrim'), color: Color(0x80000000)),
            ),
            if (_revealed)
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _confetti,
                    builder: (context, _) => CustomPaint(painter: ConfettiPainter(progress: _confetti.value)),
                  ),
                ),
              ),
            Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                switchInCurve: Curves.easeOutBack,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(scale: Tween(begin: 0.85, end: 1.0).animate(animation), child: child),
                ),
                child: _revealed
                    ? _WinnerCard(
                        key: const ValueKey('watch_together_wheel_winner'),
                        winner: widget.spin.winner,
                        isHost: isHost,
                        isStarting: _starting,
                        onPlay: _play,
                        onClose: _dismiss,
                      )
                    : _SpinningWheel(
                        key: const ValueKey('watch_together_wheel_spinning'),
                        entries: widget.spin.entries,
                        angle: _angle,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpinningWheel extends StatelessWidget {
  const _SpinningWheel({super.key, required this.entries, required this.angle});

  final List<WheelEntry> entries;
  final Animation<double> angle;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final dial = (math.min(size.width, size.height) * 0.62).clamp(180.0, 520.0);
    return Column(
      mainAxisSize: .min,
      children: [
        Text(
          t.watchTogether.wheel.spinning,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: Colors.white, fontWeight: .w700),
        ),
        const SizedBox(height: 20),
        AnimatedBuilder(
          animation: angle,
          builder: (context, _) => WheelDial(entries: entries, rotation: angle.value, size: dial),
        ),
      ],
    );
  }
}

class _WinnerCard extends StatelessWidget {
  const _WinnerCard({
    super.key,
    required this.winner,
    required this.isHost,
    required this.isStarting,
    required this.onPlay,
    required this.onClose,
  });

  final WheelEntry winner;
  final bool isHost;
  final bool isStarting;
  final VoidCallback onPlay;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final strings = t.watchTogether.wheel;
    final media = winner.media;
    final size = MediaQuery.sizeOf(context);
    // Poster sized to leave room for the heading and the buttons.
    final posterHeight = (size.height * 0.42).clamp(150.0, 360.0);
    final posterWidth = posterHeight * 2 / 3;
    const shadow = [Shadow(color: Color(0xCC000000), blurRadius: 12)];

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: math.min(560, size.width - 32)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          mainAxisSize: .min,
          children: [
            // A plate of its own, so the words read over any artwork behind.
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              decoration: const BoxDecoration(
                color: Color(0xB3000000),
                borderRadius: BorderRadius.all(Radius.circular(18)),
              ),
              child: Column(
                mainAxisSize: .min,
                children: [
                  Text(
                    strings.congratulations,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge?.copyWith(color: Colors.white, shadows: shadow),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    media.year == null ? media.title : '${media.title} (${media.year})',
                    key: const ValueKey('watch_together_wheel_winner_title'),
                    textAlign: TextAlign.center,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: .w800,
                      shadows: shadow,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    strings.winnerAddedBy(name: winner.addedByName),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(color: Colors.white70, shadows: shadow),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colorScheme.surface,
                borderRadius: const BorderRadius.all(Radius.circular(18)),
                boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 32, offset: Offset(0, 12))],
              ),
              child: SharedMediaPoster(media: media, width: posterWidth, height: posterHeight, radius: 10),
            ),
            const SizedBox(height: 20),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                if (isHost)
                  FilledButton.icon(
                    key: const ValueKey('watch_together_wheel_play'),
                    autofocus: true,
                    onPressed: isStarting ? null : onPlay,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 18),
                      textStyle: theme.textTheme.titleMedium,
                    ),
                    icon: isStarting
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : const AppIcon(Symbols.play_arrow_rounded, fill: 1),
                    label: Text(strings.playForEveryone),
                  ),
                OutlinedButton(
                  key: const ValueKey('watch_together_wheel_close'),
                  autofocus: !isHost,
                  onPressed: onClose,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white54),
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
                  ),
                  child: Text(t.common.close),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Paper confetti drifting down the whole stage. Every piece's path is fixed
/// by its index, so [progress] (0..1, looping) is the only moving part.
class ConfettiPainter extends CustomPainter {
  ConfettiPainter({required this.progress});

  final double progress;

  static const int _pieces = 190;
  static final List<_ConfettiPiece> _layout = () {
    final random = math.Random(7);
    return [
      for (var i = 0; i < _pieces; i++)
        _ConfettiPiece(
          x: random.nextDouble(),
          phase: random.nextDouble(),
          // Whole numbers of falls per loop, so the loop has no seam.
          falls: 1 + random.nextInt(2),
          sway: 0.01 + random.nextDouble() * 0.03,
          swayTurns: 1 + random.nextInt(3),
          spins: 2 + random.nextInt(5),
          size: 9 + random.nextDouble() * 10,
          color: kWheelColors[i % kWheelColors.length],
          round: i % 5 == 0,
        ),
    ];
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (final piece in _layout) {
      final fall = (progress * piece.falls + piece.phase) % 1.0;
      final turn = 2 * math.pi * progress;
      final x = (piece.x + math.sin(turn * piece.swayTurns + piece.phase * 6) * piece.sway) * size.width;
      final y = -20 + fall * (size.height + 40);
      paint.color = piece.color;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(turn * piece.spins + piece.phase * 6);
      if (piece.round) {
        canvas.drawCircle(Offset.zero, piece.size * 0.4, paint);
      } else {
        // A flat strip seen tumbling: its height breathes as it turns.
        final flip = math.cos(turn * piece.spins * 1.5 + piece.phase * 4).abs();
        canvas.drawRect(
          Rect.fromCenter(center: Offset.zero, width: piece.size, height: piece.size * (0.25 + 0.45 * flip)),
          paint,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(ConfettiPainter oldDelegate) => oldDelegate.progress != progress;
}

class _ConfettiPiece {
  const _ConfettiPiece({
    required this.x,
    required this.phase,
    required this.falls,
    required this.sway,
    required this.swayTurns,
    required this.spins,
    required this.size,
    required this.color,
    required this.round,
  });

  final double x;
  final double phase;
  final int falls;
  final double sway;
  final int swayTurns;
  final int spins;
  final double size;
  final Color color;
  final bool round;
}
