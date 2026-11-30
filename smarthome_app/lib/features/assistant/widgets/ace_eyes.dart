import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Ace's two eyes, for the round assistant button in the tab bar. They blink
/// every few seconds; nothing moves in between (no frames are drawn), and
/// they stay open when the system asks for less motion.
class AceEyes extends StatefulWidget {
  const AceEyes({super.key, this.height = 13, this.color = Colors.white});

  final double height;
  final Color color;

  @override
  State<AceEyes> createState() => _AceEyesState();
}

class _AceEyesState extends State<AceEyes> with SingleTickerProviderStateMixin {
  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );
  final math.Random _random = math.Random();
  Timer? _next;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  void _schedule() {
    _next = Timer(Duration(milliseconds: 3500 + _random.nextInt(3500)), () {
      if (!mounted) return;
      if (!MediaQuery.disableAnimationsOf(context)) unawaited(_blink.forward(from: 0));
      _schedule();
    });
  }

  @override
  void dispose() {
    _next?.cancel();
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = widget.height * 0.42;
    return ExcludeSemantics(
      child: SizedBox(
        height: widget.height,
        child: AnimatedBuilder(
          animation: _blink,
          builder: (context, _) {
            final open = 1 - 0.88 * math.sin(math.pi * _blink.value);
            final eye = DecoratedBox(
              decoration: BoxDecoration(
                color: widget.color,
                borderRadius: BorderRadius.circular(width),
                boxShadow: [BoxShadow(color: widget.color.withValues(alpha: 0.5), blurRadius: 4)],
              ),
              child: SizedBox(width: width, height: widget.height * open),
            );
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [eye, SizedBox(width: widget.height * 0.7), eye],
            );
          },
        ),
      ),
    );
  }
}
