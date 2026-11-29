import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:snap_claim_android/app/theme.dart';
import 'package:snap_claim_android/features/invoice/models/claim.dart';
import 'package:snap_claim_android/features/invoice/models/record.dart';
import 'package:snap_claim_android/features/invoice/pages/claim_share_page.dart';
import 'package:snap_claim_android/features/invoice/widgets/record_row.dart';
import 'package:snap_claim_android/features/invoice/widgets/share_card.dart';

const _shareChannel = MethodChannel('dev.fluttercommunity.plus/share');

void main() {
  testWidgets('文本分享发送完整报销单和全部明细', (tester) async {
    final claim = Claim(
      id: 'text-claim',
      name: '出差报销',
      startDate: DateTime(2025, 12, 31),
      endDate: DateTime(2026, 1, 2),
      savedAt: DateTime(2026, 1, 3),
      archived: true,
      allowance: 100,
      excessAmount: 5,
      records: [
        for (var i = 1; i <= 9; i++)
          Record(
            id: 'train-$i',
            category: RecordCategory.train,
            title: '火车票 $i',
            subtitle: '',
            amount: 10,
          ),
        const Record(
          id: 'car-10',
          category: RecordCategory.car,
          carTripType: CarTripType.roundTrip,
          title: '网约车',
          subtitle: '酒店 → 车站',
          amount: 25.5,
        ),
      ],
    );
    final messenger = tester.binding.defaultBinaryMessenger;
    MethodCall? shared;
    messenger.setMockMethodCallHandler(_shareChannel, (call) async {
      shared = call;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_shareChannel, null));

    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: ClaimSharePage(claim: claim),
      ),
    );
    await tester.tap(find.text('文本分享'));
    await tester.pumpAndSettle();

    expect(shared?.method, 'share');
    expect(shared?.arguments['subject'], 'SnapClaim 报销单');
    expect(
      shared?.arguments['text'],
      [
        '【出差报销】',
        '报销状态：已报销',
        '报销日期：2025-12-31 至 2026-01-02',
        '明细数：10 条',
        '',
        '报销总额（小写）：¥220.50',
        '报销总额（大写）：贰佰贰拾元伍角',
        '',
        '分项明细',
        '火车：¥90.00',
        '往返交通：¥25.50',
        '差补：¥100.00',
        '超标金额：¥5.00',
        '预借金额：¥25.50',
        '退补金额：¥185.00',
        '',
        '明细记录',
        for (var i = 1; i <= 9; i++) '$i. [火车] 火车票 $i · ¥10.00',
        '10. [往返交通] 网约车 · ¥25.50 · 酒店 → 车站',
        '',
        '保存日期：2026-01-03',
        '—— 由 SnapClaim 生成',
        'SnapClaim 官网：https://snapclaim.sanxiaoxing.cn',
      ].join('\n'),
    );
  });

  testWidgets('分享长图包含预览屏幕外的最后一条明细', (tester) async {
    const recordCount = 90;
    final date = DateTime(2026, 11, 29);
    final claim = Claim(
      id: 'long-claim',
      name: '测试报销单',
      startDate: date,
      endDate: date,
      savedAt: date,
      records: [
        for (var i = 0; i < recordCount; i++)
          Record(
            id: 'record-$i',
            category: RecordCategory.train,
            title: '明细 ${i + 1}',
            subtitle: '测试记录',
            amount: 20,
          ),
      ],
    );
    final directory = Directory.systemTemp.createTempSync('snapclaim_test_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final messenger = tester.binding.defaultBinaryMessenger;
    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
    String? sharedPath;
    messenger.setMockMethodCallHandler(
      pathChannel,
      (_) async => directory.path,
    );
    messenger.setMockMethodCallHandler(_shareChannel, (call) async {
      expect(call.method, 'shareFiles');
      sharedPath = call.arguments['paths'].single as String;
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(pathChannel, null);
      messenger.setMockMethodCallHandler(_shareChannel, null);
    });

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLightTheme(),
          home: ClaimSharePage(claim: claim),
        ),
      );
      await precacheImage(
        ShareCard.downloadQr,
        tester.element(find.byType(ShareCard)),
      );
    });
    await tester.pumpAndSettle();

    final rows = find.byType(RecordRow);
    expect(rows, findsNWidgets(recordCount));
    expect(find.textContaining(RegExp(r'…等 \d+ 条')), findsNothing);
    expect(
      tester.getTopLeft(rows.last).dy,
      greaterThan(tester.getBottomLeft(find.byType(SingleChildScrollView)).dy),
    );

    final card = tester.getRect(find.byType(ShareCard));
    final firstRow = tester.getRect(rows.first);
    final lastRow = tester.getRect(rows.last);
    final qr = tester.getRect(find.bySemanticsLabel('SnapClaim 下载二维码'));
    final logo = find.byWidgetPredicate(
      (widget) =>
          widget is Image &&
          widget.image == const AssetImage('assets/icon/logo.webp'),
    );
    expect(qr.size, tester.getSize(logo));
    final shareButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '分享图片'),
    );
    final share = shareButton.onPressed! as Future<void> Function();
    await tester.runAsync(() async {
      final export = share();
      await tester.pump();
      await tester.pump();
      await export;
      expect(sharedPath, isNotNull);
      final codec = await ui.instantiateImageCodec(
        File(sharedPath!).readAsBytesSync(),
      );
      try {
        final image = (await codec.getNextFrame()).image;
        try {
          expect(image.height, 8192);
          final bytes = (await image.toByteData())!;
          final scale = image.height / card.height;
          int pixelAt(Offset position) {
            final x = ((position.dx - card.left) * scale).floor();
            final y = ((position.dy - card.top) * scale).floor();
            return bytes.getUint32((y * image.width + x) * 4);
          }

          // 对比首尾明细图标的底色，确认屏幕外的行也被实际绘制。
          final firstIcon = firstRow.centerLeft + const Offset(5, 0);
          final lastIcon = lastRow.centerLeft + const Offset(5, 0);
          expect(pixelAt(lastIcon), pixelAt(firstIcon));
          expect(
            pixelAt(lastIcon),
            isNot(pixelAt(lastIcon - const Offset(8, 0))),
          );

          // 检查导出的二维码在留白内确实画出了定位块。
          expect(pixelAt(qr.topLeft - const Offset(3, 3)), 0xFFFFFFFF);
          expect(pixelAt(qr.topLeft + const Offset(5, 5)), 0x000000FF);
        } finally {
          image.dispose();
        }
      } finally {
        codec.dispose();
      }
    });
  });
}
