import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../../app/theme.dart';
import 'draggable_tab_strip.dart';

/// 历史记录的分段标签，支持点按和跟手横滑。
class SlidingSegmentedTabs extends StatelessWidget {
  const SlidingSegmentedTabs({
    super.key,
    required this.index,
    required this.unreimbursedCount,
    required this.reimbursedCount,
    required this.onChanged,
  });

  final int index;
  final int unreimbursedCount;
  final int reimbursedCount;
  final ValueChanged<int> onChanged;

  static const _trackHeight = 38.0;
  static const _borderWidth = 1.0;
  static const _pillInset = 3.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tabs = [
      (label: '未报销', count: unreimbursedCount),
      (label: '已报销', count: reimbursedCount),
    ];
    return Container(
      height: _trackHeight,
      decoration: BoxDecoration(
        color: c.bgSecondary,
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: c.border, width: _borderWidth),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(19 - _borderWidth),
        child: DraggableTabStrip(
          index: index,
          labels: [for (final tab in tabs) '${tab.label}，${tab.count} 条'],
          onChanged: (i) {
            HapticFeedback.selectionClick();
            onChanged(i);
          },
          indicatorHeight: _trackHeight - 2 * (_borderWidth + _pillInset),
          indicatorInset: _pillInset,
          itemBuilder: (context, index, _, foreground, _) {
            final tab = tabs[index];
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tab.label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  '${tab.count}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
