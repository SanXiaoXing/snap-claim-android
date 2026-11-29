import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// 悬浮控件的背景。无圆角参数时使用圆形，供 AI 按钮使用。
class FloatingControlSurface extends StatelessWidget {
  const FloatingControlSurface({
    super.key,
    this.borderRadius,
    required this.child,
  });

  final BorderRadius? borderRadius;
  final Widget child;

  static final _blur = ImageFilter.blur(sigmaX: 28, sigmaY: 28);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final radius = borderRadius;
    final surface = BackdropFilter.grouped(
      filter: _blur,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: dark
              ? const Color(0xFF2A2722).withValues(alpha: 0.78)
              : const Color(0xFFF8FAFC).withValues(alpha: 0.92),
          shape: radius == null ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: radius,
          border: Border.all(
            color: dark
                ? Colors.white.withValues(alpha: 0.10)
                : const Color(0xFFCBD5E1).withValues(alpha: 0.6),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.55 : 0.22),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: child,
      ),
    );
    return radius == null
        ? ClipOval(child: surface)
        : ClipRRect(borderRadius: radius, child: surface);
  }
}
