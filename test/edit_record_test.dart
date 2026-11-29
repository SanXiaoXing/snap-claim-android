import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snap_claim_android/app/theme.dart';
import 'package:snap_claim_android/features/invoice/models/claim.dart';
import 'package:snap_claim_android/features/invoice/models/record.dart';
import 'package:snap_claim_android/features/invoice/pages/editor_page.dart';

void main() {
  testWidgets('右下角加号直达录入，取消图片识别后保留手动输入', (tester) async {
    final date = DateTime(2026, 11, 29);
    final claim = Claim(
      id: 'quick-add',
      name: '测试报销单',
      startDate: date,
      endDate: date,
      records: const [],
      savedAt: date,
    );
    Claim? saved;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: EditorPage(claim: claim, onSave: (value) => saved = value),
      ),
    );

    expect(find.text('添加明细'), findsNothing);
    final trigger = find.byTooltip('添加明细');
    final fab = find.byType(FloatingActionButton);
    expect(tester.getSize(fab), const Size.square(floatingButtonDiameter));
    expect(
      tester.getBottomRight(find.byType(Scaffold)) - tester.getBottomRight(fab),
      const Offset(20, 24),
    );
    expect(
      find.descendant(of: trigger, matching: find.byIcon(Icons.add)),
      findsOneWidget,
    );
    await tester.tap(trigger);
    await tester.pumpAndSettle();

    final add = find.widgetWithText(TextButton, '添加');
    final amount = find.widgetWithText(TextField, '金额');
    expect(tester.widget<TextButton>(add).onPressed, isNull);
    expect(tester.widget<TextField>(amount).focusNode!.hasFocus, isFalse);
    expect(find.text('扫二维码'), findsOneWidget);
    await tester.tap(find.text('地铁费'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(amount).focusNode!.hasFocus, isTrue);
    await tester.enterText(amount, '6.50');
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.getBottomRight(add).dy, lessThan(320));
    expect(tester.takeException(), isNull);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();

    await tester.tap(find.text('图片识别'));
    await tester.pumpAndSettle();
    expect(find.text('从相册选择'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(amount).controller!.text, '6.50');
    expect(tester.widget<TextButton>(add).onPressed, isNotNull);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('明细记录（1）'), findsOneWidget);

    await tester.tap(trigger);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, '其他'));
    await tester.pumpAndSettle();
    await tester.enterText(amount, '25');
    await tester.pump();
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('其他金额'), findsOneWidget);

    await tester.tap(trigger);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '超标金额'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '超标金额'), '20');
    await tester.tap(add);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TextButton, '保存'));
    await tester.pumpAndSettle();
    final records = saved!.records;
    expect(records.map((record) => record.category), [
      RecordCategory.subway,
      RecordCategory.other,
    ]);
    expect(records.map((record) => record.amount), [6.5, 25]);
    expect(
      saved!.summaryRows.firstWhere((row) => row.label == '其他金额').amount,
      25,
    );
    expect(saved!.excessAmount, 20);
  });

  testWidgets('修改已有明细后保存，保留 ID 并更新所有字段', (tester) async {
    final original = Record(
      id: 'existing',
      category: RecordCategory.train,
      title: '旧标题',
      subtitle: '旧备注',
      amount: 100,
    );
    final claim = Claim(
      id: 'claim',
      name: '测试报销单',
      startDate: DateTime(2026, 7, 1),
      endDate: DateTime(2026, 7, 2),
      records: [original],
      savedAt: DateTime(2026, 7, 2),
    );
    Claim? saved;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: EditorPage(claim: claim, onSave: (value) => saved = value),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('旧标题'));
    await tester.pumpAndSettle();
    expect(find.text('编辑明细'), findsOneWidget);
    await tester.tap(find.text('用车').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('往返交通').last);
    await tester.enterText(find.byType(TextField).at(1), '新标题');
    await tester.enterText(find.byType(TextField).at(2), '新备注');
    await tester.enterText(find.byType(TextField).at(3), '250.5');
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();

    expect(find.text('新标题'), findsOneWidget);
    expect(find.text('往返交通 · 新备注'), findsOneWidget);
    expect(saved, isNull);
    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();
    expect(find.text('保存修改？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '保存'));
    await tester.pumpAndSettle();
    final updated = saved!.records.single;
    expect(updated.id, 'existing');
    expect(updated.category, RecordCategory.car);
    expect(updated.carTripType, CarTripType.roundTrip);
    expect(updated.title, '新标题');
    expect(updated.subtitle, '新备注');
    expect(updated.amount, 250.5);
    expect(saved!.recordsTotal, 250.5);
  });
}
