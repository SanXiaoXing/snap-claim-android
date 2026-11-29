import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:snap_claim_android/app/theme.dart';
import 'package:snap_claim_android/features/invoice/models/reimbursement_policy.dart';
import 'package:snap_claim_android/features/settings/widgets/settings_option_picker.dart';

const _picker = ValueKey('settings-picker');
Finder get _anchor => find
    .ancestor(
      of: find.byIcon(Icons.expand_more),
      matching: find.byType(SizedBox),
    )
    .first;
const _surface = ValueKey('settings-option-menu');

Future<void> _pumpPicker(
  WidgetTester tester, {
  required Alignment alignment,
  bool reduceMotion = false,
  ValueChanged<SettlementGroup>? onChanged,
  SettlementGroup value = SettlementGroup.balance,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildLightTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: child!,
      ),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Align(
            alignment: alignment,
            child: SizedBox(
              width: 300,
              child: SettingsOptionPicker<SettlementGroup>(
                key: _picker,
                icon: Icons.train,
                title: '火车',
                options: SettlementGroup.values,
                value: value,
                labelFor: (group) => group.label,
                onChanged: onChanged ?? (_) {},
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('下拉菜单从按钮原位展开，超过终点后轻微回弹', (tester) async {
    await _pumpPicker(tester, alignment: Alignment.centerRight);
    final trigger = find.byKey(_picker);
    final menu = find.byKey(_surface);
    final anchor = tester.getRect(_anchor);

    await tester.tap(trigger);
    await tester.pump();
    expect(tester.getRect(menu), anchor);
    await tester.pump(const Duration(milliseconds: 70));
    final expanding = tester.getRect(menu);
    expect(expanding.right, anchor.right);
    expect(expanding.top, anchor.top);
    expect(expanding.height, greaterThan(anchor.height));

    await tester.pump(const Duration(milliseconds: 105));
    final rebound = tester.getRect(menu);
    await tester.pumpAndSettle();
    final opened = tester.getRect(menu);
    expect(opened.height, greaterThan(expanding.height));
    expect(rebound.height - opened.height, inExclusiveRange(0, 5));

    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(menu, findsNothing);
  });

  testWidgets('展开途中点外侧，从当前大小收回', (tester) async {
    await _pumpPicker(tester, alignment: Alignment.centerRight);
    await tester.tap(find.byKey(_picker));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 75));

    final menu = find.byKey(_surface);
    final during = tester.getRect(menu);
    await tester.tapAt(const Offset(20, 20));
    await tester.pump();
    expect(tester.getRect(menu), during);
    await tester.pumpAndSettle();
    expect(menu, findsNothing);
  });

  testWidgets('底部空间不足时向上打开，减少动态时直接显示选项', (tester) async {
    SettlementGroup? picked;
    await _pumpPicker(
      tester,
      alignment: Alignment.bottomRight,
      reduceMotion: true,
      onChanged: (value) => picked = value,
    );
    final trigger = find.byKey(_picker);
    final anchor = tester.getRect(_anchor);
    await tester.tap(trigger);
    await tester.pump();

    final menu = find.byKey(_surface);
    final opened = tester.getRect(menu);
    expect(opened.bottom, anchor.bottom);
    expect(opened.top, lessThan(anchor.top));
    await tester.tap(find.descendant(of: menu, matching: find.text('预借')));
    await tester.pumpAndSettle();
    expect(picked, SettlementGroup.advance);
    expect(menu, findsNothing);
  });
  testWidgets('费用选项的行位置固定，灰色底随当前选项移动', (tester) async {
    final menu = find.byKey(_surface);
    Finder option(String label) =>
        find.descendant(of: menu, matching: find.text(label));
    Color? highlight(String label) => tester
        .widget<Material>(
          find
              .ancestor(of: option(label), matching: find.byType(Material))
              .first,
        )
        .color;

    await _pumpPicker(
      tester,
      alignment: Alignment.centerRight,
      reduceMotion: true,
      value: SettlementGroup.excluded,
    );
    await tester.tap(find.byKey(_picker));
    await tester.pumpAndSettle();
    final positions = SettlementGroup.values
        .map((group) => tester.getTopLeft(option(group.label)).dy)
        .toList();
    expect(positions, orderedEquals([...positions]..sort()));
    expect(highlight('仅记账'), AppColorScheme.light.fg.withValues(alpha: 0.12));
    expect(highlight('退补'), Colors.transparent);

    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    await _pumpPicker(
      tester,
      alignment: Alignment.centerRight,
      reduceMotion: true,
      value: SettlementGroup.advance,
    );
    await tester.tap(find.byKey(_picker));
    await tester.pumpAndSettle();
    expect(
      SettlementGroup.values.map(
        (group) => tester.getTopLeft(option(group.label)).dy,
      ),
      orderedEquals(positions),
    );
    expect(highlight('预借'), AppColorScheme.light.fg.withValues(alpha: 0.12));
    expect(highlight('仅记账'), Colors.transparent);
  });
}
