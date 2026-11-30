import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'family.dart';
import 'palette.dart';

class WelcomePage extends StatefulWidget {
  const WelcomePage({super.key, required this.family});

  final Family family;

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage>
    with SingleTickerProviderStateMixin {
  late final animation = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      animation.stop();
    } else if (!animation.isAnimating) {
      animation.repeat();
    }
  }

  @override
  void dispose() {
    animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      IgnorePointer(child: CustomPaint(painter: _Balloons(animation))),
      Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedBuilder(
                  animation: animation,
                  child: const Image(
                    image: AssetImage('assets/splash-family.webp'),
                    width: 290,
                    height: 250,
                    excludeFromSemantics: true,
                  ),
                  builder: (context, child) {
                    final wave = math.sin(animation.value * 4 * math.pi);
                    return Transform.translate(
                      offset: Offset(0, wave * 10),
                      child: Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.identity()
                          ..setEntry(3, 2, .001)
                          ..rotateY(.13 * wave)
                          ..rotateZ(.02 * wave),
                        child: child,
                      ),
                    );
                  },
                ),
                const Text(
                  'Welcome nwana wa Lizzy',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w900,
                    color: ink,
                    shadows: [Shadow(color: Colors.white, blurRadius: 14)],
                  ),
                ),
                if (widget.family.welcomeNotice case final notice?)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(notice, textAlign: TextAlign.center),
                  ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: widget.family.finishWelcome,
                  icon: const Icon(Icons.arrow_forward_rounded),
                  label: const Text('Open the family gallery'),
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

class _Balloons extends CustomPainter {
  _Balloons(this.animation) : super(repaint: animation);

  final Animation<double> animation;

  static const colors = [
    Color(0xff269de9),
    Color(0xffe36b92),
    Color(0xff34c0d4),
    Color(0xffffb966),
    Color(0xff72b9f4),
    Color(0xffee926d),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < 20; i++) {
      final progress = (animation.value * (1 + i % 3) + i * .169) % 1;
      final x =
          size.width * (.03 + (i * .618 % 1) * .94) +
          math.sin(progress * 2 * math.pi + i) * 15;
      final y = size.height + 64 - (size.height + 128) * progress;
      final radius = 15.0 + i % 5 * 4;
      final body = Rect.fromCenter(
        center: Offset(x, y),
        width: radius * 2,
        height: radius * 2.48,
      );
      final color = colors[i % colors.length];
      canvas.drawPath(
        Path()
          ..moveTo(x, body.bottom)
          ..quadraticBezierTo(
            x - 12,
            body.bottom + 20,
            x + 4,
            body.bottom + 39,
          ),
        Paint()
          ..color = color.withValues(alpha: .46)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3,
      );
      canvas.drawOval(
        body,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-.4, -.46),
            radius: .85,
            colors: [
              Color.lerp(color, Colors.white, .82)!,
              color,
              Color.lerp(color, ink, .26)!,
            ],
            stops: const [0, .52, 1],
          ).createShader(body),
      );
      canvas.drawPath(
        Path()
          ..moveTo(x, body.bottom - 3)
          ..lineTo(x - 5, body.bottom + 5)
          ..lineTo(x + 5, body.bottom + 5)
          ..close(),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _Balloons oldDelegate) =>
      oldDelegate.animation != animation;
}
