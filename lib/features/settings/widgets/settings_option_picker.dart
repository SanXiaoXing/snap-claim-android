import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import 'mine_row.dart';

class SettingsOptionPicker<T extends Enum> extends StatefulWidget {
  const SettingsOptionPicker({
    super.key,
    required this.icon,
    required this.title,
    required this.options,
    required this.value,
    required this.labelFor,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final List<T> options;
  final T value;
  final String Function(T) labelFor;
  final ValueChanged<T>? onChanged;

  @override
  State<SettingsOptionPicker<T>> createState() =>
      _SettingsOptionPickerState<T>();
}

class _SettingsOptionPickerState<T extends Enum>
    extends State<SettingsOptionPicker<T>> {
  final _anchorKey = GlobalKey();

  Future<void> _open() async {
    final navigator = Navigator.of(context);
    final trigger = _anchorKey.currentContext!.findRenderObject()! as RenderBox;
    final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
    final anchor = MatrixUtils.transformRect(
      trigger.getTransformTo(overlay),
      Offset.zero & trigger.size,
    );
    final selected = await navigator.push(
      _SettingsOptionRoute<T>(
        anchor: anchor,
        value: widget.value,
        options: widget.options,
        labelFor: widget.labelFor,
        fieldLabel: widget.title,
        dismissLabel: MaterialLocalizations.of(
          context,
        ).modalBarrierDismissLabel,
        reduceMotion: MediaQuery.disableAnimationsOf(context),
      ),
    );
    if (mounted && selected != null && selected != widget.value) {
      widget.onChanged?.call(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      expanded: false,
      child: MineRow(
        icon: widget.icon,
        title: widget.title,
        onTap: widget.onChanged == null ? null : _open,
        trailing: SizedBox(
          key: _anchorKey,
          width: (MediaQuery.textScalerOf(context).scale(14) * 4 + 50).clamp(
            108,
            150,
          ),
          child: Material(
            color: c.bgSecondary,
            shape: _surfaceShape(c, 12),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: _TriggerLabel(label: widget.labelFor(widget.value)),
            ),
          ),
        ),
      ),
    );
  }
}

RoundedRectangleBorder _surfaceShape(AppColorScheme colors, double radius) =>
    RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: colors.border),
    );

class _TriggerLabel extends StatelessWidget {
  const _TriggerLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: c.fg,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.expand_more, size: 18, color: c.fgMuted),
        ],
      ),
    );
  }
}

class _SettingsOptionRoute<T extends Enum> extends PopupRoute<T> {
  _SettingsOptionRoute({
    required this.anchor,
    required T value,
    required this.options,
    required this.labelFor,
    required this.fieldLabel,
    required this.dismissLabel,
    required this.reduceMotion,
  }) : _selection = ValueNotifier(value);

  final Rect anchor;
  final List<T> options;
  final String Function(T) labelFor;
  final String fieldLabel;
  final String dismissLabel;
  final bool reduceMotion;
  final ValueNotifier<T> _selection;
  late final CurvedAnimation _expansion;

  @override
  bool get barrierDismissible => true;

  @override
  Color? get barrierColor => null;

  @override
  String get barrierLabel => dismissLabel;

  @override
  Duration get transitionDuration =>
      reduceMotion ? Duration.zero : const Duration(milliseconds: 250);

  @override
  Duration get reverseTransitionDuration =>
      reduceMotion ? Duration.zero : const Duration(milliseconds: 160);

  @override
  Animation<double> createAnimation() {
    final animation = super.createAnimation();
    _expansion = CurvedAnimation(
      parent: animation,
      curve: const _MenuExpansionCurve(),
      reverseCurve: Curves.easeInCubic,
    );
    return animation;
  }

  @override
  void dispose() {
    _expansion.dispose();
    _selection.dispose();
    super.dispose();
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final c = context.colors;
    final padding = MediaQuery.viewPaddingOf(context);
    final insets = MediaQuery.viewInsetsOf(context);
    final optionHeight = math.max(
      46.0,
      MediaQuery.textScalerOf(context).scale(14) * 1.4 + 16,
    );
    const menuPadding = EdgeInsets.all(4);
    final optionsHeight = optionHeight * options.length + menuPadding.vertical;
    final optionList = ValueListenableBuilder<T>(
      valueListenable: _selection,
      builder: (context, selected, _) => Column(
        children: [
          for (final option in options)
            Semantics(
              selected: option == selected,
              child: Material(
                color: option == selected
                    ? c.fg.withValues(alpha: 0.12)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  autofocus: option == selected,
                  onTap: () {
                    _selection.value = option;
                    Navigator.of(context).pop(option);
                  },
                  child: Container(
                    height: optionHeight,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      labelFor(option),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: c.fg),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        const margin = 8.0;
        final left = math.max(padding.left, insets.left) + margin;
        final right =
            constraints.maxWidth -
            math.max(padding.right, insets.right) -
            margin;
        final top = math.max(padding.top, insets.top) + margin;
        final bottom =
            constraints.maxHeight -
            math.max(padding.bottom, insets.bottom) -
            margin;
        if (right <= left || bottom <= top) return const SizedBox.shrink();

        final width = math.min(anchor.width, right - left);
        final height = math.min(anchor.height, bottom - top);
        final edge = anchor.right.clamp(left + width, right);
        final origin = anchor.top.clamp(top, bottom - height);
        final spaceBelow = bottom - origin - height;
        final spaceAbove = origin - top;
        final wantedGrowth = math.max(0.0, optionsHeight - height);
        final opensUp =
            spaceBelow < wantedGrowth * 1.05 && spaceAbove > spaceBelow;
        final space = opensUp ? spaceAbove : spaceBelow;
        final growthHeight = math.min(wantedGrowth, space / 1.05);
        final growthWidth = math.min(32.0, (edge - left - width) / 1.05);

        return AnimatedBuilder(
          animation: animation,
          child: optionList,
          builder: (context, child) {
            final expansion = _expansion.value;
            final progress = expansion.clamp(0.0, 1.0);
            final extra = growthHeight * expansion;
            final showOptions = const Interval(
              0.15,
              0.72,
              curve: Curves.easeOut,
            ).transform(animation.value);
            final panelWidth = width + growthWidth * expansion;
            return Stack(
              children: [
                Positioned(
                  left: edge - panelWidth,
                  top: origin - (opensUp ? extra : 0),
                  width: panelWidth,
                  height: height + extra,
                  child: Material(
                    key: const ValueKey('settings-option-menu'),
                    color: Color.lerp(c.bgSecondary, c.card, progress),
                    elevation: 6 * progress,
                    shadowColor: Colors.black38,
                    surfaceTintColor: Colors.transparent,
                    shape: _surfaceShape(c, lerpDouble(12, 16, progress)!),
                    clipBehavior: Clip.antiAlias,
                    child: Semantics(
                      label: fieldLabel,
                      container: true,
                      explicitChildNodes: true,
                      expanded: true,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Opacity(
                            opacity: showOptions,
                            child: IgnorePointer(
                              ignoring: showOptions == 0,
                              child: SingleChildScrollView(
                                padding: menuPadding,
                                primary: false,
                                reverse: opensUp,
                                child: child,
                              ),
                            ),
                          ),
                          if (showOptions < 1)
                            Align(
                              alignment: opensUp
                                  ? Alignment.bottomRight
                                  : Alignment.topRight,
                              child: IgnorePointer(
                                child: ExcludeSemantics(
                                  child: Opacity(
                                    opacity: 1 - showOptions,
                                    child: SizedBox(
                                      width: width,
                                      height: height,
                                      child: ValueListenableBuilder<T>(
                                        valueListenable: _selection,
                                        builder: (context, selected, _) =>
                                            _TriggerLabel(
                                              label: labelFor(selected),
                                            ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _MenuExpansionCurve extends Curve {
  const _MenuExpansionCurve();

  @override
  double transformInternal(double t) {
    // A fraction of the back curve gives the free edge a few pixels of rebound.
    return lerpDouble(
      Curves.easeOutCubic.transform(t),
      Curves.easeOutBack.transform(t),
      0.45,
    )!;
  }
}
