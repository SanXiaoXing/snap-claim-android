import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../../app/theme.dart';

/// 跟手切换标签的轨道内容。外框和每项内容由使用方提供。
class DraggableTabStrip extends StatefulWidget {
  const DraggableTabStrip({
    super.key,
    required this.index,
    required this.labels,
    required this.onChanged,
    required this.indicatorHeight,
    required this.indicatorInset,
    required this.itemBuilder,
  });

  final int index;
  final List<String> labels;
  final ValueChanged<int> onChanged;
  final double indicatorHeight;
  final double indicatorInset;
  final Widget Function(
    BuildContext context,
    int index,
    bool hovered,
    Color foreground,
    Color accent,
  )
  itemBuilder;

  @override
  State<DraggableTabStrip> createState() => _DraggableTabStripState();
}

class _DraggableTabStripState extends State<DraggableTabStrip>
    with TickerProviderStateMixin {
  static const _dragSlop = 4.0;
  static const _edgeTravel = 0.10;
  static const _edgeResistance = 0.25;
  static const _spring = SpringDescription(
    mass: 1,
    stiffness: 440,
    damping: 34,
  );
  static const _tolerance = Tolerance(distance: 0.001, velocity: 0.015);

  // 位置以每个标签的宽度为单位，布局尺寸变化时仍对齐同一标签。
  late final AnimationController _position;
  late final AnimationController _lift;
  late final Listenable _motion;
  int? _settlingTab;
  bool _reduceMotion = false;
  int? _pointer;
  bool _dragging = false;
  Offset _down = Offset.zero;
  double _dragOrigin = 0;
  double _dragVelocity = 0;
  VelocityTracker? _velocityTracker;
  Duration _lastMove = Duration.zero;

  @override
  void initState() {
    super.initState();
    _position = AnimationController.unbounded(
      vsync: this,
      value: widget.index.toDouble(),
    );
    _lift = AnimationController.unbounded(vsync: this);
    _motion = Listenable.merge([_position, _lift]);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) {
      _position.value = widget.index.toDouble();
      _lift.value = 0;
    }
  }

  @override
  void didUpdateWidget(DraggableTabStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index &&
        _pointer == null &&
        _settlingTab != widget.index) {
      _settlePosition(widget.index, _position.velocity);
    }
  }

  @override
  void dispose() {
    _position.dispose();
    _lift.dispose();
    super.dispose();
  }

  void _springTo(
    AnimationController controller,
    double target,
    double velocity,
  ) {
    if (_reduceMotion ||
        ((controller.value - target).abs() < _tolerance.distance &&
            velocity.abs() < _tolerance.velocity)) {
      controller.value = target;
      return;
    }
    controller.animateWith(
      SpringSimulation(
        _spring,
        controller.value,
        target,
        velocity,
        tolerance: _tolerance,
        snapToEnd: true,
      ),
    );
  }

  int get _lastTab => widget.labels.length - 1;

  int _tabAt(double position) => position.round().clamp(0, _lastTab);

  double _resistAtEnds(double position) {
    final edge = position.clamp(0.0, _lastTab.toDouble());
    final excess = position - edge;
    return edge + excess * _edgeTravel / (excess.abs() + _edgeResistance);
  }

  void _onDown(PointerDownEvent event, double slot) {
    if (_pointer != null || event.buttons != kPrimaryButton) return;
    _pointer = event.pointer;
    _down = event.localPosition;
    _dragging = false;
    _dragVelocity = 0;
    _lastMove = event.timeStamp;
    _velocityTracker = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.localPosition);
    final touched = _down.dx / slot - 0.5;
    final current = _position.value;
    final onIndicator = (touched - current).abs() <= 0.5;
    _dragOrigin = onIndicator ? current : _tabAt(touched).toDouble();
    _position.stop();
    if (onIndicator && !_reduceMotion) _springTo(_lift, 1, _lift.velocity);
  }

  void _onMove(PointerMoveEvent event, double slot) {
    if (event.pointer != _pointer) return;
    final displacement = event.localPosition - _down;
    _velocityTracker!.addPosition(event.timeStamp, event.localPosition);
    if (event.localDelta.dx != 0) _lastMove = event.timeStamp;
    if (!_dragging) {
      final dx = displacement.dx.abs();
      final dy = displacement.dy.abs();
      if (dy > kTouchSlop && dy > dx * 1.5) {
        _finish(widget.index);
        return;
      }
      if (dx < _dragSlop || dx < dy) return;
      _dragging = true;
      if (!_reduceMotion) _springTo(_lift, 1, _lift.velocity);
    }

    _dragVelocity = _releaseVelocity(event.timeStamp, slot);
    _followFinger(_dragOrigin + displacement.dx / slot);
  }

  void _followFinger(double position) {
    _position.value = _reduceMotion
        ? _tabAt(position).toDouble()
        : _resistAtEnds(position);
  }

  double _releaseVelocity(Duration timeStamp, double slot) {
    if (timeStamp - _lastMove > const Duration(milliseconds: 60)) return 0;
    return (_velocityTracker!.getVelocity().pixelsPerSecond.dx / slot).clamp(
      -8.0,
      8.0,
    );
  }

  void _onUp(PointerUpEvent event, double slot, double trackHeight) {
    if (event.pointer != _pointer) return;
    if (_dragging) {
      final position = _dragOrigin + (event.localPosition.dx - _down.dx) / slot;
      _followFinger(position);
      final velocity = _releaseVelocity(event.timeStamp, slot);
      // 只在落点靠近分界时让短促的甩动影响选页。
      final projection = (velocity * 0.045).clamp(-0.16, 0.16);
      final edge = position.clamp(0.0, _lastTab.toDouble());
      final excess = (position - edge).abs();
      // 松手时继续沿用边缘阻力，避免胶囊突然加速冲出底栏。
      final edgeScale = _edgeResistance / (excess + _edgeResistance);
      final springVelocity = excess == 0
          ? velocity
          : velocity * (_edgeTravel / _edgeResistance) * edgeScale * edgeScale;
      _finish(_tabAt(position + projection), velocity: springVelocity);
      return;
    }

    final touched = event.localPosition;
    final inside =
        (Offset.zero & Size(slot * widget.labels.length, trackHeight)).contains(
          touched,
        );
    _finish(inside ? _tabAt(touched.dx / slot - 0.5) : widget.index);
  }

  void _settlePosition(int target, double velocity) {
    _settlingTab = target;
    _springTo(_position, target.toDouble(), velocity);
  }

  void _finish(int target, {double velocity = 0}) {
    _pointer = null;
    _dragging = false;
    _dragVelocity = 0;
    _velocityTracker = null;
    _settlePosition(target, velocity);
    _springTo(_lift, 0, _lift.velocity);
    if (target != widget.index) widget.onChanged(target);
  }

  @override
  Widget build(BuildContext context) {
    assert(widget.labels.isNotEmpty);
    assert(widget.index >= 0 && widget.index < widget.labels.length);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = context.colors;
    final hover = dark ? const Color(0xFF3D3E43) : const Color(0xFFE5E8EF);
    final highlighted = dark
        ? Color.lerp(colors.accent, colors.fg, 0.16)!
        : colors.accent;

    return LayoutBuilder(
      builder: (context, constraints) {
        final slot = constraints.maxWidth / widget.labels.length;
        final height = constraints.maxHeight;
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) => _onDown(event, slot),
          onPointerMove: (event) => _onMove(event, slot),
          onPointerUp: (event) => _onUp(event, slot, height),
          onPointerCancel: (event) {
            if (_pointer == event.pointer) _finish(widget.index);
          },
          child: AnimatedBuilder(
            animation: _motion,
            builder: (context, _) {
              final lift = _lift.value.clamp(0.0, 1.0);
              final speed = _dragging ? _dragVelocity : _position.velocity;
              final stretch = (speed.abs() / 8).clamp(0.0, 1.0) * lift;
              final rect = Rect.fromCenter(
                center: Offset((_position.value + 0.5) * slot, height / 2),
                width:
                    (slot - widget.indicatorInset * 2 + 4 * lift + 10 * stretch)
                        .clamp(0.0, double.infinity),
                height: widget.indicatorHeight + 5 * lift - 4 * stretch,
              );
              final hoveredTab = _tabAt(_position.value);
              return Stack(
                fit: StackFit.expand,
                children: [
                  Positioned.fromRect(
                    rect: rect,
                    child: DecoratedBox(
                      key: const ValueKey('tab-indicator'),
                      decoration: BoxDecoration(
                        color: hover,
                        borderRadius: BorderRadius.circular(rect.height / 2),
                      ),
                    ),
                  ),
                  Row(
                    textDirection: TextDirection.ltr,
                    children: [
                      for (var i = 0; i < widget.labels.length; i++)
                        Expanded(
                          child: _buildTab(
                            i,
                            lift: lift,
                            hovered: i == hoveredTab,
                            muted: colors.fgMuted,
                            highlighted: highlighted,
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildTab(
    int index, {
    required double lift,
    required bool hovered,
    required Color muted,
    required Color highlighted,
  }) {
    final proximity = (1 - (_position.value - index).abs()).clamp(0.0, 1.0);
    final emphasis = Curves.easeInOut.transform(proximity);
    final foreground = Color.lerp(muted, highlighted, emphasis)!;
    return Semantics(
      key: ValueKey(index),
      button: true,
      selected: index == widget.index,
      label: widget.labels[index],
      excludeSemantics: true,
      onTap: () => _finish(index),
      child: Center(
        child: Transform.scale(
          scale: 1 + 0.045 * lift * emphasis,
          child: widget.itemBuilder(
            context,
            index,
            hovered,
            foreground,
            highlighted,
          ),
        ),
      ),
    );
  }
}
