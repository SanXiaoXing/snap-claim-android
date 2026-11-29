import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import 'ai_mascot.dart';
import 'draggable_tab_strip.dart';
import 'floating_control_surface.dart';

class FloatingTabBar extends StatelessWidget {
  const FloatingTabBar({
    super.key,
    required this.index,
    required this.onChanged,
    required this.onAiTap,
  });

  final int index;
  final ValueChanged<int> onChanged;
  final VoidCallback onAiTap;

  static const _tabs = [
    (label: '首页', outline: Icons.home_outlined, filled: Icons.home_rounded),
    (
      label: '历史',
      outline: Icons.archive_outlined,
      filled: Icons.archive_rounded,
    ),
    (label: '我的', outline: Icons.person_outline, filled: Icons.person_rounded),
  ];
  static const _height = 64.0;
  static final _labels = [for (final tab in _tabs) tab.label];

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = context.colors;
    final shape = BorderRadius.circular(_height / 2);
    final tabs = DraggableTabStrip(
      index: index,
      labels: _labels,
      onChanged: onChanged,
      indicatorHeight: 54,
      indicatorInset: 4,
      itemBuilder: (context, index, hovered, foreground, accent) {
        final tab = _tabs[index];
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              hovered ? tab.filled : tab.outline,
              size: 22,
              color: hovered ? accent : foreground,
            ),
            const SizedBox(height: 2),
            Text(
              tab.label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.1,
                color: foreground,
              ),
            ),
          ],
        );
      },
    );
    return BackdropGroup(
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: _height,
                  child: dark
                      ? FloatingControlSurface(borderRadius: shape, child: tabs)
                      : DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.bgSecondary,
                            borderRadius: shape,
                            border: Border.all(color: colors.border),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.08),
                                blurRadius: 20,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: ClipRRect(borderRadius: shape, child: tabs),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              AiBallButton(onTap: onAiTap),
            ],
          ),
        ),
      ),
    );
  }
}
