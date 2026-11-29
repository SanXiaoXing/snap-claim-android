import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:snap_claim_android/app/theme.dart';
import 'package:snap_claim_android/features/invoice/models/reimbursement_policy.dart';
import 'package:snap_claim_android/features/settings/pages/reimbursement_settings_page.dart';

void main() {
  testWidgets('小屏大字模式可查看费用选项，校验失败后定位到补贴金额', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 620));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var saveCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(2), disableAnimations: true),
          child: child!,
        ),
        home: ReimbursementSettingsPage(
          policy: ReimbursementPolicy.standard,
          onSave: (_) async {
            saveCount++;
          },
        ),
      ),
    );

    expect(find.text('报销规则').hitTestable(), findsOneWidget);
    expect(find.text('元 / 天').hitTestable(), findsOneWidget);
    final rate = find.byType(TextFormField);
    await tester.enterText(rate, '-1');
    tester.widget<EditableText>(find.byType(EditableText)).focusNode.unfocus();
    await tester.pumpAndSettle();

    final lastExpense = find.byKey(const ValueKey(ClaimExpense.other));
    await tester.ensureVisible(lastExpense);
    await tester.pumpAndSettle();
    expect(rate.hitTestable(), findsNothing);

    await tester.tap(lastExpense);
    await tester.pumpAndSettle();
    final menu = find.byKey(const ValueKey('settings-option-menu'));
    for (final group in SettlementGroup.values) {
      final option = find.descendant(
        of: menu,
        matching: find.text(group.label),
      );
      expect(option.hitTestable(), findsOneWidget);
    }
    final excluded = find.descendant(of: menu, matching: find.text('仅记账'));
    await tester.tap(excluded);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: lastExpense, matching: find.text('仅记账')),
      findsOneWidget,
    );

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(saveCount, 0);
    expect(rate.hitTestable(), findsOneWidget);
    expect(
      find.text('请输入 0 至 999999.99 元，最多两位小数').hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
