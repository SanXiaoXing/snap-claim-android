// 报销单分享卡片：将报销单渲染为一张适配图片分享的卡片。
// 关键点：固定宽度（360px），自包含配色，不依赖屏幕宽度；
// 被 [RepaintBoundary] 包裹后，可直接 toImage() 转为 PNG 分享。
import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/utils/format.dart';
import '../models/claim.dart';
import 'record_row.dart';
import 'summary_pill.dart';

/// 报销单分享卡。
///
/// 卡片按内容自然撑高，展示全部明细。
class ShareCard extends StatelessWidget {
  static const downloadQr = AssetImage('assets/icon/download-qr.png');
  static const _brandIconSize = 36.0;

  final Claim claim;

  const ShareCard({
    super.key,
    required this.claim,
  });

  @override
  Widget build(BuildContext context) {
    const c = AppColorScheme.light;
    final w = 360.0;
    return Material(
      type: MaterialType.transparency,
      child: Container(
        width: w,
        decoration: BoxDecoration(
          color: c.bg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: c.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(c),
            const SizedBox(height: 16),
            _titleSection(c),
            const SizedBox(height: 18),
            _totalSection(c),
            const SizedBox(height: 18),
            _summaryGrid(c),
            if (claim.records.isNotEmpty) ...[
              const SizedBox(height: 18),
              _recordsSection(c),
            ],
            const SizedBox(height: 16),
            _footer(c),
          ],
        ),
      ),
    );
  }

  // 顶部品牌条：渐变背景 + 应用名 + 报销单类型标签。
  Widget _header(AppColorScheme c) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            c.accent,
            Color.lerp(c.accent, c.accentLight, 0.5)!,
          ],
        ),
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(20),
          topRight: Radius.circular(20),
        ),
      ),
      child: Row(
        children: [
          // Logo：品牌图标（透明底，靠白底圆角容器衬托）。
          Container(
            width: _brandIconSize,
            height: _brandIconSize,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.95),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Image.asset(
              'assets/icon/logo.webp',
              width: _brandIconSize,
              height: _brandIconSize,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'SnapClaim · 报销单',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Colors.white.withValues(alpha: 0.95),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  claim.archived ? '已报销' : '待报销',
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.white.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 报销单标题 + 日期范围。
  Widget _titleSection(AppColorScheme c) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            claim.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: c.fg,
              letterSpacing: -0.02,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(Icons.calendar_today_outlined, size: 12, color: c.fgSoft),
              const SizedBox(width: 4),
              Text(
                '${fmtMd(claim.startDate)} → ${fmtMd(claim.endDate)}',
                style: TextStyle(fontSize: 12, color: c.fgMuted),
              ),
              const Spacer(),
              Icon(Icons.receipt_long_outlined, size: 12, color: c.fgSoft),
              const SizedBox(width: 4),
              Text(
                '${claim.records.length} 条明细',
                style: TextStyle(fontSize: 12, color: c.fgMuted),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // 报销总额（最大字号）+ 人民币大写。
  Widget _totalSection(AppColorScheme c) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        decoration: BoxDecoration(
          color: c.accentBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.accent.withValues(alpha: 0.18)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '报销总额',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: c.accent,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              fmtMoneyShort(claim.total),
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w800,
                color: c.accent,
                letterSpacing: -0.03,
                height: 1,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              toChineseCurrency(claim.total),
              style: TextStyle(fontSize: 14, color: c.fgMuted),
            ),
          ],
        ),
      ),
    );
  }

  // 分类汇总：两列网格，列出来自 Claim.summaryRows 的全部行。
  Widget _summaryGrid(AppColorScheme c) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '分项明细',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: c.fg,
              ),
            ),
            const SizedBox(height: 10),
            for (final row in claim.summaryRows) ...[
              SummaryPill(
                label: row.label,
                amount: row.amount,
                icon: row.icon,
                color: row.color,
                c: c,
              ),
              if (row != claim.summaryRows.last) const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }

  // 明细列表按报销单中的顺序完整展示。
  Widget _recordsSection(AppColorScheme c) {
    final records = claim.records;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '明细记录',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: c.fg,
              ),
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < records.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              RecordRow(record: records[i], compact: true),
            ],
          ],
        ),
      ),
    );
  }

  // 底部署名、保存日期和下载二维码。
  Widget _footer(AppColorScheme c) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '扫码下载 SnapClaim',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: c.fg,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '由 SnapClaim 生成 · ${fmtSaved(claim.savedAt)}',
                  style: TextStyle(fontSize: 11, color: c.fgMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          // 页脚的白底和边距为二维码留出扫描所需的空白区。
          const Image(
            image: downloadQr,
            width: _brandIconSize,
            height: _brandIconSize,
            filterQuality: FilterQuality.none,
            semanticLabel: 'SnapClaim 下载二维码',
          ),
        ],
      ),
    );
  }
}
