import 'package:flutter/material.dart';

import 'motion.dart';

/// Fades, lifts and settles its child into place. Use `index` to stagger a
/// list: each item arrives a beat after the one above it.
///
/// `play` lets a page trigger its entrance when it becomes visible (onboarding
/// pages, tabs) instead of when it is first built.
class Reveal extends StatefulWidget {
  const Reveal({
    super.key,
    required this.child,
    this.index = 0,
    this.delay = Duration.zero,
    this.step = const Duration(milliseconds: 70),
    this.offset = const Offset(0, 18),
    this.play = true,
    this.scale = 0.98,
    this.duration = Motion.slow,
  });

  final Widget child;
  final int index;
  final Duration delay;
  final Duration step;
  final Offset offset;
  final bool play;
  final double scale;
  final Duration duration;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  late final Animation<double> _t = CurvedAnimation(
    parent: _c,
    curve: Motion.enter,
  );
  bool _scheduled = false;
  bool _skip = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _skip = Motion.reduced(context);
    if (_skip) {
      _c.value = 1;
    } else if (widget.play) {
      _start();
    }
  }

  @override
  void didUpdateWidget(covariant Reveal old) {
    super.didUpdateWidget(old);
    if (widget.play && !old.play) _start();
    if (!widget.play && old.play) {
      _scheduled = false;
      _c.value = 0;
    }
  }

  Future<void> _start() async {
    if (_scheduled || _skip) return;
    _scheduled = true;
    final wait = widget.delay + widget.step * widget.index.clamp(0, 12);
    if (wait > Duration.zero) await Future<void>.delayed(wait);
    if (!mounted || !_scheduled) return;
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _t,
      child: widget.child,
      builder: (_, child) {
        final v = _t.value;
        return Opacity(
          opacity: v.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset.lerp(widget.offset, Offset.zero, v)!,
            child: Transform.scale(
              scale: widget.scale + (1 - widget.scale) * v,
              child: child,
            ),
          ),
        );
      },
    );
  }
}
