// MainShell 入口 tab 控制（issue #7）：initialTab + selectTab 切到「我的」。
// 首页 CTA 有循环呼吸动画，不能 pumpAndSettle。
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderBackdropFilter;
import 'package:flutter_test/flutter_test.dart';

import 'package:snap_claim_android/app/theme.dart';
import 'package:snap_claim_android/features/invoice/models/claim.dart';
import 'package:snap_claim_android/features/invoice/models/reimbursement_policy.dart';
import 'package:snap_claim_android/features/invoice/pages/main_shell.dart';
import 'package:snap_claim_android/features/invoice/widgets/ai_mascot.dart';
import 'package:snap_claim_android/features/invoice/widgets/create_cta.dart';
import 'package:snap_claim_android/features/invoice/widgets/floating_control_surface.dart';
import 'package:snap_claim_android/features/invoice/widgets/floating_tab_bar.dart';

Claim _claim() => Claim(
  id: 'c1',
  name: '测试报销单',
  startDate: DateTime(2026, 7, 1),
  endDate: DateTime(2026, 7, 3),
  records: const [],
  savedAt: DateTime(2026, 7, 3),
);

Widget _shell({
  Key? key,
  GlobalKey<MainShellState>? shellKey,
  int initialTab = 0,
  bool reduceMotion = false,
  ThemeData? theme,
  ThemeMode themeMode = ThemeMode.system,
  ValueChanged<ThemeMode>? onChangeThemeMode,
  ReimbursementPolicy policy = ReimbursementPolicy.standard,
  Future<void> Function(ReimbursementPolicy)? onSavePolicy,
  ValueChanged<Claim>? onSaveClaim,
}) {
  return MaterialApp(
    theme: theme,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: child!,
    ),
    // 用 key 强制重建 State，避免二次 pumpWidget 复用旧 _index。
    home: MainShell(
      key: shellKey ?? key,
      claims: [_claim()],
      policy: policy,
      onSavePolicy: onSavePolicy ?? (_) async {},
      onSaveClaim: onSaveClaim ?? (_) {},
      onArchiveClaim: (_) {},
      onRestoreClaim: (_) {},
      onDeleteClaim: (_) {},
      themeMode: themeMode,
      onChangeThemeMode: onChangeThemeMode ?? (_) {},
      onDataRestored: () async {},
      initialTab: initialTab,
    ),
  );
}

Finder _inBottomTabs(Finder matching) =>
    find.descendant(of: find.byType(FloatingTabBar), matching: matching);

Finder _tab(int index) => _inBottomTabs(find.byKey(ValueKey(index)));

Finder get _indicator =>
    _inBottomTabs(find.byKey(const ValueKey('tab-indicator')));

double _bottomPillCenter(WidgetTester tester) =>
    tester.getCenter(_indicator).dx;

Future<void> _pumpFrames(WidgetTester tester, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('我的保存自定义报销规则后，首页新单采用新规则', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final key = GlobalKey<MainShellState>();
    var policy = ReimbursementPolicy.standard;
    Claim? savedClaim;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => _shell(
          shellKey: key,
          initialTab: 2,
          reduceMotion: true,
          theme: buildLightTheme(),
          policy: policy,
          onSavePolicy: (value) async => setState(() => policy = value),
          onSaveClaim: (value) => savedClaim = value,
        ),
      ),
    );
    await _pumpFrames(tester);

    final settings = find.text('报销规则');
    await tester.ensureVisible(settings);
    await tester.tap(settings);
    await _pumpFrames(tester);

    final rate = find.byType(TextFormField);
    await tester.enterText(rate, '-1');
    await tester.tap(find.text('保存'));
    await _pumpFrames(tester);
    expect(find.text('请输入 0 至 999999.99 元，最多两位小数'), findsOneWidget);

    await tester.enterText(rate, '75.25');
    await tester.tap(find.byKey(const ValueKey(ClaimExpense.train)));
    await _pumpFrames(tester);
    final menu = find.byKey(const ValueKey('settings-option-menu'));
    await tester.tap(find.descendant(of: menu, matching: find.text('其他')));
    await _pumpFrames(tester);
    await tester.tap(find.text('保存'));
    await _pumpFrames(tester);
    expect(policy.dailyAllowanceCents, 7525);
    expect(policy.groupFor(ClaimExpense.train), SettlementGroup.other);

    key.currentState!.selectTab(0);
    await _pumpFrames(tester);
    await tester.tap(find.byType(CreateCta));
    await _pumpFrames(tester);
    expect(find.text('¥75.25'), findsWidgets);
    await tester.tap(find.text('保存'));
    await _pumpFrames(tester);
    expect(savedClaim?.allowance, 75.25);
    expect(
      savedClaim?.policy.groupFor(ClaimExpense.train),
      SettlementGroup.other,
    );
  });

  testWidgets('外观模式使用固定顺序的原位菜单并更新当前值', (tester) async {
    var current = ThemeMode.dark;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => _shell(
          initialTab: 2,
          reduceMotion: true,
          theme: current == ThemeMode.dark
              ? buildDarkTheme()
              : buildLightTheme(),
          themeMode: current,
          onChangeThemeMode: (mode) => setState(() => current = mode),
        ),
      ),
    );
    await _pumpFrames(tester);
    final rowTitle = find.text('外观模式');
    await tester.ensureVisible(rowTitle);
    await tester.tap(rowTitle);
    await _pumpFrames(tester);

    final menu = find.byKey(const ValueKey('settings-option-menu'));
    Finder option(String label) =>
        find.descendant(of: menu, matching: find.text(label));
    final systemY = tester.getTopLeft(option('跟随系统')).dy;
    final lightY = tester.getTopLeft(option('浅色')).dy;
    final darkY = tester.getTopLeft(option('深色')).dy;
    expect(systemY, lessThan(lightY));
    expect(lightY, lessThan(darkY));
    final selected = find.ancestor(
      of: option('深色'),
      matching: find.byType(Material),
    );
    expect(
      tester.widget<Material>(selected.first).color,
      AppColorScheme.dark.fg.withValues(alpha: 0.12),
    );

    await tester.tap(option('浅色'));
    await _pumpFrames(tester);
    expect(current, ThemeMode.light);
    expect(menu, findsNothing);
    expect(find.text('浅色'), findsOneWidget);
  });

  testWidgets('initialTab=2 启动时胶囊停在「我的」', (tester) async {
    await tester.pumpWidget(_shell(key: const ValueKey('tab0'), initialTab: 0));
    await _pumpFrames(tester);
    final homeLeft = _bottomPillCenter(tester);

    await tester.pumpWidget(_shell(key: const ValueKey('tab2'), initialTab: 2));
    await _pumpFrames(tester);
    expect(_bottomPillCenter(tester), greaterThan(homeLeft));
  });

  testWidgets('selectTab(2) 把胶囊从首页移到「我的」', (tester) async {
    final key = GlobalKey<MainShellState>();
    await tester.pumpWidget(_shell(shellKey: key, initialTab: 0));
    await _pumpFrames(tester);
    final homeLeft = _bottomPillCenter(tester);

    key.currentState!.selectTab(2);
    await _pumpFrames(tester);
    final mineLeft = _bottomPillCenter(tester);
    expect(mineLeft, greaterThan(homeLeft));

    key.currentState!.selectTab(0);
    await _pumpFrames(tester);
    // 回到首页后，胶囊回到初始位置。
    expect(_bottomPillCenter(tester), lessThan(mineLeft));
  });

  testWidgets('selectTab 越界忽略，胶囊不动', (tester) async {
    final key = GlobalKey<MainShellState>();
    await tester.pumpWidget(_shell(shellKey: key, initialTab: 0));
    await _pumpFrames(tester);
    final homeLeft = _bottomPillCenter(tester);

    key.currentState!.selectTab(-1);
    key.currentState!.selectTab(99);
    await _pumpFrames(tester);
    expect(_bottomPillCenter(tester), homeLeft);
  });

  testWidgets('底部导航拖拽时胶囊跟手，松手后切到相邻页', (tester) async {
    await tester.pumpWidget(_shell(initialTab: 1));
    await _pumpFrames(tester);
    final rest = _bottomPillCenter(tester);

    final gesture = await tester.startGesture(tester.getCenter(_tab(1)));
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(55, 0));
    await tester.pump();
    final midway = _bottomPillCenter(tester);
    expect(midway, greaterThan(rest + 30));

    await gesture.moveBy(const Offset(100, 0));
    await tester.pump();
    expect(_bottomPillCenter(tester), greaterThan(midway + 70));
    await gesture.up();
    await _pumpFrames(tester);
    expect(_bottomPillCenter(tester), greaterThan(rest + 100));
    expect(tester.widget<Semantics>(_tab(2)).properties.selected, isTrue);
  });

  testWidgets('底部导航从第一次移动起跟手，并能一次跨两格', (tester) async {
    await tester.pumpWidget(_shell());
    final rest = _bottomPillCenter(tester);
    final home = tester.getCenter(_tab(0));
    final mine = tester.getCenter(_tab(2));
    final gesture = await tester.startGesture(home);

    await gesture.moveBy(const Offset(0, -6));
    await gesture.moveBy(const Offset(28, 0));
    await tester.pump();
    expect(_bottomPillCenter(tester), closeTo(rest + 28, 0.5));

    await gesture.moveTo(mine, timeStamp: const Duration(milliseconds: 450));
    await tester.pump();
    await gesture.up(timeStamp: const Duration(milliseconds: 550));
    await _pumpFrames(tester);
    expect(_bottomPillCenter(tester), closeTo(rest + mine.dx - home.dx, 0.5));
  });

  testWidgets('底部导航小幅慢拖后回弹，不切换页面', (tester) async {
    await tester.pumpWidget(_shell(initialTab: 1));
    await _pumpFrames(tester);
    final rest = _bottomPillCenter(tester);

    await tester.timedDragFrom(
      tester.getCenter(_tab(1)),
      const Offset(45, 0),
      const Duration(milliseconds: 600),
    );
    await _pumpFrames(tester);
    expect(_bottomPillCenter(tester), closeTo(rest, 0.5));
  });

  testWidgets('靠近分界的快速甩动会吸附到下一项，停住再松手会回弹', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_shell());
    final home = tester.getCenter(_tab(0));
    final slot = tester.getCenter(_tab(1)).dx - home.dx;

    Future<void> drag(Duration start, Duration releaseDelay) async {
      final gesture = await tester.createGesture();
      await gesture.down(home, timeStamp: start);
      for (var i = 1; i <= 3; i++) {
        await gesture.moveTo(
          home + Offset(slot * 0.14 * i, 0),
          timeStamp: start + Duration(milliseconds: 8 * i),
        );
      }
      await gesture.up(
        timeStamp: start + const Duration(milliseconds: 24) + releaseDelay,
      );
      await _pumpFrames(tester, 12);
    }

    await drag(Duration.zero, const Duration(milliseconds: 130));
    expect(tester.getCenter(_indicator), home);
    await drag(const Duration(seconds: 1), const Duration(milliseconds: 8));
    expect(tester.getCenter(_indicator), tester.getCenter(_tab(1)));
  });

  testWidgets('手机宽度下可抓住正在回弹的胶囊反向拖动，取消后回到当前页', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_shell(initialTab: 1));
    final rest = tester.getCenter(_indicator);
    final restSize = tester.getSize(_indicator);
    final first = await tester.startGesture(rest + const Offset(10, 0));
    await first.moveBy(const Offset(25, 0));
    await _pumpFrames(tester, 3);
    expect(_bottomPillCenter(tester), closeTo(rest.dx + 25, 0.5));
    expect(tester.getSize(_indicator).height, greaterThan(restSize.height));
    await first.up(timeStamp: const Duration(milliseconds: 150));

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    final moving = tester.getCenter(_indicator);
    expect(moving.dx, inExclusiveRange(rest.dx, rest.dx + 25));

    final second = await tester.startGesture(moving);
    await tester.pump();
    expect(_bottomPillCenter(tester), closeTo(moving.dx, 0.5));
    await second.moveBy(const Offset(-50, 0));
    await tester.pump();
    expect(_bottomPillCenter(tester), closeTo(moving.dx - 50, 0.5));
    expect(tester.widget<Semantics>(_tab(1)).properties.selected, isTrue);
    await second.cancel();
    await _pumpFrames(tester, 12);
    expect(tester.getCenter(_indicator), rest);
    expect(tester.widget<Semantics>(_tab(1)).properties.selected, isTrue);
  });

  testWidgets('灰色高亮块在拖动时放大，菜单内容随之渐亮', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_shell());

    Color labelColor(int index) => tester
        .widget<Text>(
          find.descendant(of: _tab(index), matching: find.byType(Text)),
        )
        .style!
        .color!;
    double labelScale(int index) => tester
        .widget<Transform>(
          find.descendant(of: _tab(index), matching: find.byType(Transform)),
        )
        .transform
        .storage[0];

    Icon tabIcon(int index) => tester.widget<Icon>(
      find.descendant(of: _tab(index), matching: find.byType(Icon)),
    );

    final home = tester.getCenter(_tab(0));
    final history = tester.getCenter(_tab(1));
    final slot = history.dx - home.dx;
    final highlighted = labelColor(0);
    final muted = labelColor(1);
    final restWidth = tester.getSize(_indicator).width;
    expect(highlighted, isNot(muted));
    expect(tabIcon(0).icon, Icons.home_rounded);
    expect(tabIcon(1).icon, Icons.archive_outlined);
    expect(labelScale(0), 1);

    final gesture = await tester.startGesture(home);
    await gesture.moveTo(home + Offset(slot / 2, 0));
    await _pumpFrames(tester, 3);
    final between = Color.lerp(muted, highlighted, 0.5);
    expect(labelColor(0), isSameColorAs(between!));
    expect(labelColor(1), isSameColorAs(between));
    expect(tester.getSize(_indicator).width, greaterThan(restWidth));
    expect(labelScale(0), greaterThan(1));
    expect(labelScale(1), greaterThan(1));
    expect(labelColor(2), muted);
    expect(labelScale(2), 1);
    expect(tester.widget<Semantics>(_tab(0)).properties.selected, isTrue);

    await gesture.moveTo(
      home + Offset(slot * 0.65, 0),
      timeStamp: const Duration(milliseconds: 280),
    );
    await tester.pump();
    expect(tabIcon(0).icon, Icons.home_outlined);
    expect(tabIcon(1).icon, Icons.archive_rounded);
    expect(tabIcon(1).color, highlighted);
    expect(tester.widget<Semantics>(_tab(0)).properties.selected, isTrue);

    await gesture.moveTo(history, timeStamp: const Duration(milliseconds: 350));
    await tester.pump();
    expect(labelColor(0), isSameColorAs(muted));
    expect(labelColor(1), isSameColorAs(highlighted));
    expect(labelScale(1), greaterThan(labelScale(0)));

    await gesture.up(timeStamp: const Duration(milliseconds: 450));
    await _pumpFrames(tester, 12);
    expect(tester.widget<Semantics>(_tab(1)).properties.selected, isTrue);
    expect(labelColor(1), highlighted);
    expect(tabIcon(1).icon, Icons.archive_rounded);
    expect(labelScale(1), 1);
    expect(tester.getSize(_indicator).width, closeTo(restWidth, 0.01));
  });

  for (final (name, theme, hover) in [
    ('浅色', buildLightTheme(), const Color(0xFFE5E8EF)),
    ('深色', buildDarkTheme(), const Color(0xFF3D3E43)),
  ]) {
    testWidgets('$name底栏使用纯灰底，选中文字使用主题色', (tester) async {
      await tester.pumpWidget(_shell(theme: theme));
      final decoration =
          tester.widget<DecoratedBox>(_indicator).decoration as BoxDecoration;
      final label = tester.widget<Text>(
        find.descendant(of: _tab(0), matching: find.byType(Text)),
      );
      final color = label.style!.color!;
      final colors = theme.extension<AppColorScheme>()!;
      final icon = tester.widget<Icon>(
        find.descendant(of: _tab(0), matching: find.byType(Icon)),
      );

      expect(decoration.color, hover);
      expect(decoration.gradient, isNull);
      expect(decoration.boxShadow, isNull);
      expect(icon.color, color);
      if (theme.brightness == Brightness.light) {
        expect(color, colors.accent);
      } else {
        final contrast =
            (color.computeLuminance() + 0.05) /
            (hover.computeLuminance() + 0.05);
        final accentHue = HSLColor.fromColor(colors.accent).hue;
        expect(HSLColor.fromColor(color).hue, closeTo(accentHue, 3));
        expect(contrast, greaterThanOrEqualTo(4.5));
      }
    });
  }

  testWidgets('深色底栏和 AI 按钮共用暖色背景和模糊组', (tester) async {
    await tester.pumpWidget(_shell(theme: buildDarkTheme()));
    final surfaces = find.byType(FloatingControlSurface);
    expect(surfaces, findsNWidgets(2));

    Finder filter(Finder surface) =>
        find.descendant(of: surface, matching: find.byType(BackdropFilter));
    final tabsFilter = filter(surfaces.first);
    final aiFilter = filter(surfaces.last);
    final tabs = tester.widget<BackdropFilter>(tabsFilter);
    final ai = tester.widget<BackdropFilter>(aiFilter);
    final tabsBackground =
        (tabs.child! as DecoratedBox).decoration as BoxDecoration;
    final aiBackground =
        (ai.child! as DecoratedBox).decoration as BoxDecoration;

    expect(tabsBackground.color, aiBackground.color);
    expect(
      tabsBackground.color,
      const Color(0xFF2A2722).withValues(alpha: 0.78),
    );
    expect(tabs.filter, ai.filter);
    final backdropKey = tester
        .renderObject<RenderBackdropFilter>(tabsFilter)
        .backdropKey;
    expect(backdropKey, isNotNull);
    expect(
      tester.renderObject<RenderBackdropFilter>(aiFilter).backdropKey,
      same(backdropKey),
    );

    await tester.pumpWidget(_shell(theme: buildLightTheme()));
    await _pumpFrames(tester, 12);
    expect(surfaces, findsOneWidget);
  });

  testWidgets('减少动态时点按和拖动仍可准确切换', (tester) async {
    await tester.pumpWidget(_shell(reduceMotion: true));
    final home = tester.getCenter(_tab(0));
    final history = tester.getCenter(_tab(1));
    final mine = tester.getCenter(_tab(2));
    await tester.tapAt(mine);
    await tester.pump();
    expect(tester.getCenter(_indicator), mine);

    final gesture = await tester.startGesture(mine);
    await gesture.moveTo(home, timeStamp: const Duration(milliseconds: 350));
    await tester.pump();
    expect(tester.getCenter(_indicator), home);
    await gesture.up(timeStamp: const Duration(milliseconds: 450));
    await tester.pump();
    expect(tester.widget<Semantics>(_tab(0)).properties.selected, isTrue);
    await tester.tapAt(history);
    await tester.pump();
    expect(tester.getCenter(_indicator), history);
  });

  testWidgets('AI 球按触点转向并眨眼，取消触碰后恢复待机', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: AiBallButton())),
      ),
    );
    final ball = find.byType(AiBallButton);
    final left = await tester.startGesture(
      tester.getCenter(ball) + const Offset(-14, 0),
    );
    var minEyeScale = 1.0;
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      final transforms = tester
          .widgetList<Transform>(
            find.descendant(
              of: find.byType(AIMascot),
              matching: find.byType(Transform),
            ),
          )
          .toList();
      final eyeScale = transforms.last.transform.storage[5];
      if (eyeScale < minEyeScale) minEyeScale = eyeScale;
    }
    expect(tester.widget<AIMascot>(find.byType(AIMascot)).awake, isTrue);
    expect(tester.widget<AIMascot>(find.byType(AIMascot)).lookLeft, isTrue);
    expect(minEyeScale, lessThan(0.4), reason: '触碰时应眨一次眼');

    await left.cancel();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<AIMascot>(find.byType(AIMascot)).awake, isFalse);

    final right = await tester.startGesture(
      tester.getCenter(ball) + const Offset(14, 0),
    );
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.widget<AIMascot>(find.byType(AIMascot)).lookLeft, isFalse);
    await right.cancel();
  });
}
