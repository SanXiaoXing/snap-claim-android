import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../settings/pages/mine_page.dart';
import '../models/claim.dart';
import '../models/reimbursement_policy.dart';
import '../widgets/ai_sheet.dart';
import '../widgets/floating_tab_bar.dart';
import 'history_page.dart';
import 'home_page.dart';

class MainShell extends StatefulWidget {
  final List<Claim> claims;
  final ReimbursementPolicy policy;
  final Future<void> Function(ReimbursementPolicy) onSavePolicy;
  final ValueChanged<Claim> onSaveClaim;
  final ValueChanged<Claim> onArchiveClaim;
  final ValueChanged<Claim> onRestoreClaim;
  final ValueChanged<Claim> onDeleteClaim;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onChangeThemeMode;

  /// 备份导入替换数据库后，重新从数据库加载报销单。
  final Future<void> Function() onDataRestored;

  /// 初始 tab（0 首页 / 1 历史 / 2 我的）；冷启动入口可在外壳挂载前指定。
  final int initialTab;

  const MainShell({
    super.key,
    required this.claims,
    required this.policy,
    required this.onSavePolicy,
    required this.onSaveClaim,
    required this.onArchiveClaim,
    required this.onRestoreClaim,
    required this.onDeleteClaim,
    required this.themeMode,
    required this.onChangeThemeMode,
    required this.onDataRestored,
    this.initialTab = 0,
  });

  @override
  State<MainShell> createState() => MainShellState();
}

class MainShellState extends State<MainShell> {
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.initialTab.clamp(0, 2);
  }

  /// 外部（入口 action 分发）切换 tab；越界值忽略。
  void selectTab(int index) {
    if (index < 0 || index > 2) return;
    if (_index == index) return;
    setState(() => _index = index);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      backgroundColor: c.bg,
      // 页面延伸到悬浮底栏下方。
      extendBody: true,
      body: Stack(
        fit: StackFit.expand,
        children: [
          _buildPage(
            0,
            HomePage(
              claims: widget.claims,
              policy: widget.policy,
              onSaveClaim: widget.onSaveClaim,
              onSeeAll: () => setState(() => _index = 1),
            ),
          ),
          _buildPage(
            1,
            HistoryPage(
              claims: widget.claims,
              onSaveClaim: widget.onSaveClaim,
              onArchiveClaim: widget.onArchiveClaim,
              onRestoreClaim: widget.onRestoreClaim,
              onDeleteClaim: widget.onDeleteClaim,
            ),
          ),
          _buildPage(
            2,
            MinePage(
              claims: widget.claims,
              policy: widget.policy,
              onSavePolicy: widget.onSavePolicy,
              themeMode: widget.themeMode,
              onChangeThemeMode: widget.onChangeThemeMode,
              onDataRestored: widget.onDataRestored,
            ),
          ),
        ],
      ),
      bottomNavigationBar: FloatingTabBar(
        index: _index,
        onChanged: (i) => setState(() => _index = i),
        onAiTap: () => _showAiSheet(context),
      ),
    );
  }

  /// 带切换动画的页面：当前页淡入原位，其余页淡出并朝切换方向微移。
  Widget _buildPage(int i, Widget page) {
    final selected = i == _index;
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final offset = selected
        ? Offset.zero
        : Offset(_index < i ? 0.06 : -0.06, 0);
    return IgnorePointer(
      ignoring: !selected,
      child: AnimatedOpacity(
        opacity: selected ? 1 : 0,
        // 减少动态：仅保留瞬时切换，不做位移动画。
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        child: AnimatedSlide(
          offset: reduceMotion ? Offset.zero : offset,
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          child: page,
        ),
      ),
    );
  }

  /// AI 小球入口：打开「情况说明」生成弹层（配置在「我的 → AI 设置」）。
  void _showAiSheet(BuildContext context) {
    showAiSituationSheet(context);
  }
}
