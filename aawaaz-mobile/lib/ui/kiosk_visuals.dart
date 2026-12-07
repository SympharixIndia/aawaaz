import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// An expanding, fading ring around an oval preview — the "I'm looking for you"
/// idle pulse on the scanning screen.
class ScanPulse extends StatefulWidget {
  final double width;
  final double height;
  final Color color;
  final Widget child;

  const ScanPulse({
    super.key,
    required this.width,
    required this.height,
    required this.color,
    required this.child,
  });

  @override
  State<ScanPulse> createState() => _ScanPulseState();
}

class _ScanPulseState extends State<ScanPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const spread = 44.0;
    return SizedBox(
      width: widget.width + spread,
      height: widget.height + spread,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: _c,
            builder: (_, __) {
              final t = Curves.easeOut.transform(_c.value);
              final w = widget.width + spread * t;
              final h = widget.height + spread * t;
              return Opacity(
                opacity: (1 - t) * 0.45,
                child: Container(
                  width: w,
                  height: h,
                  decoration: BoxDecoration(
                    borderRadius:
                        BorderRadius.all(Radius.elliptical(w / 2, h / 2)),
                    border: Border.all(color: widget.color, width: 3),
                  ),
                ),
              );
            },
          ),
          widget.child,
        ],
      ),
    );
  }
}

/// An equalizer-style voice wave. Bars shimmer gently on their own and grow
/// with [level] (0..1), so they rise when the worker speaks and settle when
/// they stop.
class VoiceWave extends StatefulWidget {
  final ValueListenable<double> level;
  final Color color;

  /// Optional vertical gradient for the bars (falls back to [color] if null).
  final Gradient? gradient;
  final int bars;

  const VoiceWave({
    super.key,
    required this.level,
    required this.color,
    this.gradient,
    this.bars = 5,
  });

  @override
  State<VoiceWave> createState() => _VoiceWaveState();
}

class _VoiceWaveState extends State<VoiceWave>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_c, widget.level]),
      builder: (_, __) {
        final lvl = widget.level.value.clamp(0.0, 1.0);
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: List.generate(widget.bars, (i) {
            final phase = _c.value * 2 * math.pi + i * 0.8;
            final idle = 0.30 + 0.18 * (0.5 + 0.5 * math.sin(phase));
            final h = (idle + lvl * 0.9).clamp(0.12, 1.0);
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: Container(
                width: 12,
                height: 24 + h * 88,
                decoration: BoxDecoration(
                  color: widget.gradient == null ? widget.color : null,
                  gradient: widget.gradient,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            );
          }),
        );
      },
    );
  }
}

/// A gentle scale + fade entrance, used when a state's content first appears
/// (greeting, confirmation, result). Give it a key per state to re-trigger.
class PopIn extends StatefulWidget {
  final Widget child;
  const PopIn({super.key, required this.child});

  @override
  State<PopIn> createState() => _PopInState();
}

class _PopInState extends State<PopIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(parent: _c, curve: Curves.easeOut);
    return FadeTransition(
      opacity: curve,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.85, end: 1.0).animate(curve),
        child: widget.child,
      ),
    );
  }
}
