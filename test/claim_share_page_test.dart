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

void main() {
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
    const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
    String? sharedPath;
    messenger.setMockMethodCallHandler(
      pathChannel,
      (_) async => directory.path,
    );
    messenger.setMockMethodCallHandler(shareChannel, (call) async {
      expect(call.method, 'shareFiles');
      sharedPath = call.arguments['paths'].single as String;
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(pathChannel, null);
      messenger.setMockMethodCallHandler(shareChannel, null);
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: ClaimSharePage(claim: claim),
      ),
    );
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
    final shareButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '分享图片'),
    );
    final share = shareButton.onPressed! as Future<void> Function();
    await tester.runAsync(() async {
      await share();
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
        } finally {
          image.dispose();
        }
      } finally {
        codec.dispose();
      }
    });
  });
}
