// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'palette.dart';

ButtonStyle glassButtonStyle({bool filled = false, bool icon = false}) =>
    ButtonStyle(
      backgroundColor: filled
          ? const WidgetStatePropertyAll(Colors.transparent)
          : null,
      foregroundColor: filled
          ? WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.disabled) ? muted : paper,
            )
          : null,
      elevation: filled ? const WidgetStatePropertyAll(0) : null,
      backgroundBuilder: (context, states, child) {
        final disabled = states.contains(WidgetState.disabled);
        final pressed = states.contains(WidgetState.pressed);
        final colors = switch ((disabled, filled, icon)) {
          (true, _, _) => const [Color(0x95f1ecf6), Color(0xa9ded5e8)],
          (_, true, _) =>
            pressed
                ? const [Color(0xff6341a1), Color(0xff43276f)]
                : const [Color(0xff7653b1), Color(0xff54348c)],
          (_, _, true) => const [Color(0x80ffffff), Color(0x12c7a9e5)],
          _ => const [Color(0xd4ffffff), Color(0x35d0b5ef)],
        };
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors,
            ),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: const Color(0x70ffffff)),
          ),
          child: child,
        );
      },
    );

class UnreadPulse extends StatelessWidget {
  const UnreadPulse({super.key, required this.count, required this.child});
  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (count == 0) return child;
    return Semantics(
      value: '$count unread',
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          child,
          Positioned(
            top: -3,
            right: -3,
            child: IgnorePointer(
              child: MediaQuery.disableAnimationsOf(context)
                  ? const _UnreadDot()
                  : const _AnimatedUnreadDot(),
            ),
          ),
        ],
      ),
    );
  }
}

class _UnreadDot extends StatelessWidget {
  const _UnreadDot();

  @override
  Widget build(BuildContext context) => Container(
    width: 12,
    height: 12,
    decoration: BoxDecoration(
      color: const Color(0xffdf2849),
      shape: BoxShape.circle,
      border: Border.all(color: paper, width: 1.5),
    ),
  );
}

class _AnimatedUnreadDot extends StatefulWidget {
  const _AnimatedUnreadDot();

  @override
  State<_AnimatedUnreadDot> createState() => _AnimatedUnreadDotState();
}

class _AnimatedUnreadDotState extends State<_AnimatedUnreadDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..repeat();

  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: pulse,
      child: const _UnreadDot(),
      builder: (_, child) => Stack(
        alignment: Alignment.center,
        children: [
          Transform.scale(
            scale: 0.9 + pulse.value * 1.15,
            child: SizedBox.square(
              dimension: 10,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(
                    0xffdf2849,
                  ).withValues(alpha: 0.48 * (1 - pulse.value)),
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
          child!,
        ],
      ),
    ),
  );
}
