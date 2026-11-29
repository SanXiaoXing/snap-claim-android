// 报销统计：年度统计与费用构成。
import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/utils/format.dart';
import '../../invoice/models/claim.dart';
import '../../invoice/models/record.dart';
import '../../invoice/widgets/app_top_bar.dart';
import '../models/stats_breakdown.dart';

class StatsPage extends StatelessWidget {
  final List<Claim> claims;

  const StatsPage({super.key, required this.claims});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final now = DateTime.now();

    // 仅统计今年的报销单。
    final yearClaims = claims
        .where((cl) => cl.startDate.year == now.year)
        .toList();
    final allRecords = yearClaims.expand((cl) => cl.records).toList();
    final allTotal = yearClaims.fold(0.0, (s, cl) => s + cl.total);
    // 累计退补金额 = 今年报销单的退补金额之和。
    final totalBalance = yearClaims.fold(0.0, (s, cl) => s + cl.balanceAmount);
    final allDays = yearClaims.fold(0, (s, cl) {
      final d = cl.endDate.difference(cl.startDate).inDays + 1;
      return s + (d > 0 ? d : 1);
    });

    // 最高单笔。
    final maxRecord = allRecords.isEmpty
        ? null
        : allRecords.reduce((a, b) => a.amount > b.amount ? a : b);

    // 最忙月份。
    final monthCounts = <int, int>{};
    for (final cl in yearClaims) {
      final m = cl.startDate.month;
      monthCounts[m] = (monthCounts[m] ?? 0) + 1;
    }
    final busiest = monthCounts.isEmpty
        ? null
        : monthCounts.entries.reduce((a, b) => a.value > b.value ? a : b);

    // 各类别统计（用于「最常出行方式」等按明细类别的统计）。
    final catCounts = <RecordCategory, int>{};
    final catTotals = <RecordCategory, double>{};
    for (final r in allRecords) {
      catCounts[r.category] = (catCounts[r.category] ?? 0) + 1;
      catTotals[r.category] = (catTotals[r.category] ?? 0) + r.amount;
    }

    // 类别占比按报销单保存的规则分组，
    // 用车拆成市内交通 / 往返交通，超标金额作为扣减项，与数据库内容保持一致。
    final breakdown = StatsBreakdown.compute(yearClaims);

    // 最常出行方式：只在出行方式之间比较（酒店属于住宿，不算出行方式）。
    const travelCategories = <RecordCategory>{
      RecordCategory.train,
      RecordCategory.flight,
      RecordCategory.car,
      RecordCategory.highway,
      RecordCategory.subway,
    };
    final travels = catCounts.entries
        .where((e) => travelCategories.contains(e.key) && e.value > 0)
        .toList();
    final topEntry = travels.isEmpty
        ? null
        : travels.reduce((a, b) => a.value > b.value ? a : b);
    final topCat = topEntry?.key;
    final topCatCount = topEntry?.value ?? 0;

    // 最贵的一次出差。
    final priciestClaim = yearClaims.isEmpty
        ? null
        : yearClaims.reduce((a, b) => a.total > b.total ? a : b);

    // 平均每张报销单金额。
    final avgPerClaim = yearClaims.isNotEmpty
        ? allTotal / yearClaims.length
        : 0.0;

    // 日均差补。
    final totalAllowance = yearClaims.fold(0.0, (s, cl) => s + cl.allowance);
    final avgDailyAllowance = allDays > 0 ? totalAllowance / allDays : 0.0;

    // 火车票数量。
    final trainCount = catCounts[RecordCategory.train] ?? 0;

    // 月份分布按退补金额统计，与「累计退补金额」使用同一口径。
    final monthlyTotals = List.filled(12, 0.0);
    for (final cl in yearClaims) {
      final m = cl.startDate.month - 1;
      monthlyTotals[m] += cl.balanceAmount;
    }

    return Scaffold(
      backgroundColor: c.bg,
      body: Column(
        children: [
          AppTopBar(
            leading: AppIconButton(
              icon: Icons.chevron_left,
              onTap: () => Navigator.of(context).pop(),
            ),
            title: '报销统计',
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20,
                0,
                20,
                24 + MediaQuery.paddingOf(context).bottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _AnnualTotal(
                    year: now.year,
                    claimCount: yearClaims.length,
                    recordCount: allRecords.length,
                    total: totalBalance,
                    monthlyChart: _MonthlyChart(
                      amounts: monthlyTotals,
                      monthCounts: monthCounts,
                      currentMonth: now.month,
                    ),
                  ),
                  const SizedBox(height: 24),
                  const _SectionTitle('核心指标'),
                  const SizedBox(height: 12),
                  _MetricTile(
                    icon: Icons.receipt_long_outlined,
                    color: _expenseColor(context, '火车'),
                    label: '最高单笔费用',
                    value: maxRecord == null ? '—' : _money(maxRecord.amount),
                    detail: maxRecord?.category.label,
                  ),
                  const SizedBox(height: 8),
                  _MetricPair(
                    first: _MetricTile(
                      icon: Icons.payments_outlined,
                      color: _expenseColor(context, '差补'),
                      label: '日均出差补贴',
                      value: _money(avgDailyAllowance),
                    ),
                    second: _MetricTile(
                      icon: Icons.calendar_month_outlined,
                      color: _expenseColor(context, '市内交通'),
                      label: '报销单最多的月份',
                      value: busiest == null ? '—' : '${busiest.key} 月',
                      detail: busiest == null ? null : '${busiest.value} 张报销单',
                    ),
                  ),
                  const SizedBox(height: 24),
                  const _SectionTitle('出差与报销'),
                  const SizedBox(height: 12),
                  _MetricPair(
                    first: _MetricTile(
                      icon: Icons.work_outline,
                      color: _expenseColor(context, '市内交通'),
                      label: '累计出差天数',
                      value: '$allDays 天',
                    ),
                    second: _MetricTile(
                      icon: Icons.train_outlined,
                      color: _expenseColor(context, '火车'),
                      label: '火车票数量',
                      value: '$trainCount 张',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    decoration: _panelDecoration(c),
                    child: _LedgerRows(
                      rows: [
                        _LedgerRow(
                          label: '最常出行方式',
                          value: topCat?.label ?? '—',
                          note: topCat == null
                              ? null
                              : '$topCatCount 次 · ${_money(catTotals[topCat]!)}',
                        ),
                        _LedgerRow(
                          label: '最高报销单金额',
                          value: priciestClaim == null
                              ? '—'
                              : _money(priciestClaim.total),
                          detail: priciestClaim?.name,
                        ),
                        _LedgerRow(
                          label: '平均每单金额',
                          value: yearClaims.isEmpty ? '—' : _money(avgPerClaim),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  const _SectionTitle('费用构成', detail: '退补占比按扣减前金额计算'),
                  const SizedBox(height: 12),
                  _BreakdownCard(group: breakdown.balance),
                  const SizedBox(height: 12),
                  _BreakdownCard(group: breakdown.advance),
                  if (!breakdown.other.isEmpty) ...[
                    const SizedBox(height: 12),
                    _BreakdownCard(group: breakdown.other),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

const _annualSurface = Color(0xFF123C33);
const _annualLabel = Color(0xFFB7D8CC);
const _annualInk = Color(0xFFF2FFF9);
const _positiveLine = Color(0xFF66E5B7);
const _negativeLine = Color(0xFFFFB495);

Color _expenseColor(BuildContext context, String label) {
  final color = summaryRowStyles[label]?.color ?? context.colors.accent;
  final dark = Theme.of(context).brightness == Brightness.dark;
  return Color.lerp(color, dark ? Colors.white : Colors.black, 0.23)!;
}

String _money(double amount) =>
    amount < 0 ? '-${fmtMoney(amount.abs())}' : fmtMoney(amount);

TextStyle _secondaryText(AppColorScheme c) =>
    TextStyle(fontSize: 12, height: 1.4, color: c.fgMuted);

BoxDecoration _panelDecoration(AppColorScheme c) => BoxDecoration(
  color: c.card,
  borderRadius: BorderRadius.circular(16),
  border: Border.all(color: c.border),
);

class _Figure extends StatelessWidget {
  const _Figure(
    this.value, {
    super.key,
    this.size = 14,
    this.color,
    this.alignment,
  });

  final String value;
  final double size;
  final Color? color;
  final TextAlign? alignment;

  @override
  Widget build(BuildContext context) {
    return Text(
      value,
      textAlign: alignment,
      style: TextStyle(
        color: color ?? context.colors.fg,
        fontSize: size,
        height: 1.25,
        fontWeight: FontWeight.w500,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

class _AnnualTotal extends StatelessWidget {
  const _AnnualTotal({
    required this.year,
    required this.claimCount,
    required this.recordCount,
    required this.total,
    required this.monthlyChart,
  });

  final int year;
  final int claimCount;
  final int recordCount;
  final double total;
  final Widget monthlyChart;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _annualSurface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$year 年度累计退补',
            style: const TextStyle(fontSize: 13, color: _annualLabel),
          ),
          const SizedBox(height: 4),
          _Figure(_money(total), size: 36, color: _annualInk),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                '$claimCount 张报销单',
                style: const TextStyle(fontSize: 12, color: _annualLabel),
              ),
              Text(
                '$recordCount 条票据明细',
                style: const TextStyle(fontSize: 12, color: _annualLabel),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(height: 1, color: Color(0xFF42675D)),
          const SizedBox(height: 16),
          monthlyChart,
        ],
      ),
    );
  }
}

class _MetricPair extends StatelessWidget {
  const _MetricPair({required this.first, required this.second});

  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth <
            MediaQuery.textScalerOf(context).scale(232)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, const SizedBox(height: 8), second],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: first),
              const SizedBox(width: 8),
              Expanded(child: second),
            ],
          ),
        );
      },
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    this.detail,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: _panelDecoration(c).copyWith(
        color: Color.alphaBlend(color.withValues(alpha: 0.08), c.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(label, style: TextStyle(fontSize: 12, color: c.fg)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _Figure(value, size: 24, color: color),
          if (detail case final text?) ...[
            const SizedBox(height: 4),
            Text(text, style: _secondaryText(c)),
          ],
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.detail});

  final String title;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      header: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: c.fg,
            ),
          ),
          if (detail case final text?) ...[
            const SizedBox(height: 4),
            Text(text, style: _secondaryText(c)),
          ],
        ],
      ),
    );
  }
}

class _LedgerRows extends StatelessWidget {
  const _LedgerRows({required this.rows});

  final List<_LedgerRow> rows;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) Divider(height: 1, color: context.colors.border),
          rows[i],
        ],
      ],
    );
  }
}

class _LedgerRow extends StatelessWidget {
  const _LedgerRow({
    required this.label,
    required this.value,
    this.detail,
    this.note,
    this.deduction = false,
    this.marker,
  });

  final String label;
  final String value;
  final String? detail;
  final String? note;
  final bool deduction;
  final Color? marker;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final deductionColor = Theme.of(context).brightness == Brightness.dark
        ? c.danger
        : const Color(0xFFB42318);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (marker case final color?) ...[
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                        ),
                        child: const SizedBox.square(dimension: 8),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.25,
                          color: c.fg,
                        ),
                      ),
                    ),
                  ],
                ),
                if (detail case final text?) ...[
                  const SizedBox(height: 4),
                  Text(text, style: _secondaryText(c)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _Figure(
                  value,
                  color: deduction ? deductionColor : null,
                  alignment: TextAlign.end,
                ),
                if (note case final text?) ...[
                  const SizedBox(height: 4),
                  Text(
                    text,
                    textAlign: TextAlign.end,
                    style: _secondaryText(c),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthlyChart extends StatefulWidget {
  const _MonthlyChart({
    required this.amounts,
    required this.monthCounts,
    required this.currentMonth,
  });

  final List<double> amounts;
  final Map<int, int> monthCounts;
  final int currentMonth;

  @override
  State<_MonthlyChart> createState() => _MonthlyChartState();
}

class _MonthlyChartState extends State<_MonthlyChart> {
  int? _selectedMonth;

  @override
  Widget build(BuildContext context) {
    final counts = widget.monthCounts;
    const muted = TextStyle(fontSize: 12, color: _annualLabel);
    const heading = Text(
      '月度分布',
      style: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: _annualInk,
      ),
    );
    if (counts.isEmpty) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          heading,
          SizedBox(height: 8),
          Text('暂无月度退补记录', style: muted),
        ],
      );
    }

    final last = counts.keys.reduce((a, b) => a > b ? a : b);
    final selected =
        _selectedMonth ??
        (counts.containsKey(widget.currentMonth) ? widget.currentMonth : last);
    final amount = widget.amounts[selected - 1];
    final lastPlotted = last > widget.currentMonth ? last : widget.currentMonth;
    final compactLabels = MediaQuery.textScalerOf(context).scale(11) > 14;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading,
        const SizedBox(height: 4),
        const Text('按出差开始月份汇总退补金额', style: muted),
        const SizedBox(height: 12),
        SizedBox(
          height: 172,
          child: Stack(
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 144,
                child: CustomPaint(
                  painter: _MonthlyCurve(
                    amounts: widget.amounts,
                    lastMonth: lastPlotted,
                    selected: selected,
                    hasRecords: counts.containsKey(selected),
                  ),
                ),
              ),
              Positioned.fill(
                child: Material(
                  type: MaterialType.transparency,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var month = 1; month <= 12; month++)
                        Expanded(
                          child: Semantics(
                            selected: selected == month,
                            label:
                                '$month 月，${counts.containsKey(month) ? _money(widget.amounts[month - 1]) : '无单据'}',
                            child: InkWell(
                              key: ValueKey('stats-month-$month'),
                              borderRadius: BorderRadius.circular(4),
                              overlayColor: WidgetStatePropertyAll(
                                Colors.white.withValues(alpha: 0.08),
                              ),
                              onTap: () =>
                                  setState(() => _selectedMonth = month),
                              child: Align(
                                alignment: Alignment.bottomCenter,
                                child: ExcludeSemantics(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      !compactLabels ||
                                              month.isOdd ||
                                              month == 12 ||
                                              month == selected
                                          ? '$month'
                                          : '',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: selected == month
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                        color: selected == month
                                            ? _annualInk
                                            : _annualLabel,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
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
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF204C41),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Semantics(
            liveRegion: true,
            child: Row(
              children: [
                Expanded(child: Text('$selected 月退补', style: muted)),
                const SizedBox(width: 8),
                Expanded(
                  child: _Figure(
                    counts.containsKey(selected) ? _money(amount) : '无单据',
                    key: const ValueKey('stats-month-amount'),
                    color: amount < 0 ? _negativeLine : _annualInk,
                    alignment: TextAlign.end,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MonthlyCurve extends CustomPainter {
  const _MonthlyCurve({
    required this.amounts,
    required this.lastMonth,
    required this.selected,
    required this.hasRecords,
  });

  final List<double> amounts;
  final int lastMonth;
  final int selected;
  final bool hasRecords;

  @override
  void paint(Canvas canvas, Size size) {
    var low = 0.0;
    var high = 0.0;
    for (final amount in amounts) {
      if (amount < low) low = amount;
      if (amount > high) high = amount;
    }
    final magnitude = high > -low ? high : -low;
    final room = low < 0 && high > 0 ? size.height / 2 : size.height - 24;
    final scale = magnitude == 0 ? 0.0 : (room - 12) / magnitude;
    final zero = switch ((low < 0, high > 0)) {
      (false, true) => size.height - 20,
      (true, false) => 20.0,
      _ => size.height / 2,
    };
    Offset point(int month) => Offset(
      size.width * (month - 0.5) / amounts.length,
      zero - amounts[month - 1] * scale,
    );

    final grid = Paint()..color = const Color(0xFF30564C);
    for (final fraction in [0.125, 0.3125, 0.6875, 0.875]) {
      final y = size.height * fraction;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    canvas.drawLine(
      Offset(0, zero),
      Offset(size.width, zero),
      Paint()..color = const Color(0xFF789C90),
    );

    final first = point(1);
    final last = point(lastMonth);
    final curve = Path()..moveTo(first.dx, first.dy);
    final line = Path();
    var drawing = false;
    for (var month = 2; month <= lastMonth; month++) {
      final from = point(month - 1);
      final to = point(month);
      final midX = (from.dx + to.dx) / 2;
      // The curve stays between the adjacent monthly totals.
      curve.cubicTo(midX, from.dy, midX, to.dy, to.dx, to.dy);
      if (from.dy == zero && to.dy == zero) {
        drawing = false;
        continue;
      }
      if (!drawing) line.moveTo(from.dx, from.dy);
      line.cubicTo(midX, from.dy, midX, to.dy, to.dx, to.dy);
      drawing = true;
    }
    final area = curve
      ..lineTo(last.dx, zero)
      ..lineTo(first.dx, zero)
      ..close();
    final positive = Rect.fromLTRB(0, 0, size.width, zero);
    final negative = Rect.fromLTRB(0, zero, size.width, size.height);
    _paintCurve(canvas, negative, line, area, _negativeLine, above: false);
    _paintCurve(canvas, positive, line, area, _positiveLine, above: true);
    if (lastMonth == 1 && first.dy != zero) {
      canvas.drawCircle(
        first,
        3,
        Paint()..color = first.dy < zero ? _positiveLine : _negativeLine,
      );
    }

    final focus = point(selected);
    canvas.drawLine(
      Offset(focus.dx, 4),
      Offset(focus.dx, size.height - 4),
      Paint()..color = _annualLabel.withValues(alpha: 0.40),
    );
    if (hasRecords) {
      canvas.drawCircle(focus, 6, Paint()..color = _annualSurface);
      canvas.drawCircle(
        focus,
        4,
        Paint()..color = focus.dy > zero ? _negativeLine : _positiveLine,
      );
    }
  }

  void _paintCurve(
    Canvas canvas,
    Rect bounds,
    Path line,
    Path area,
    Color ink, {
    required bool above,
  }) {
    canvas.save();
    // Let the two strokes meet without cutting their anti-aliased edges.
    canvas.clipRect(bounds.inflate(0.5));
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: above ? Alignment.topCenter : Alignment.bottomCenter,
          end: above ? Alignment.bottomCenter : Alignment.topCenter,
          colors: [ink.withValues(alpha: 0.32), ink.withValues(alpha: 0.02)],
        ).createShader(bounds),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MonthlyCurve oldDelegate) =>
      oldDelegate.amounts != amounts ||
      oldDelegate.lastMonth != lastMonth ||
      oldDelegate.selected != selected ||
      oldDelegate.hasRecords != hasRecords;
}

class _BreakdownCard extends StatelessWidget {
  const _BreakdownCard({required this.group});

  final StatsGroup group;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: _panelDecoration(c),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _LedgerRow(label: group.title, value: _money(group.net), note: '合计'),
          if (group.denominator > 0 &&
              group.slices.every((slice) => slice.amount > 0))
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Row(
                  children: [
                    for (final slice in group.slices)
                      Expanded(
                        flex: (slice.ratio * 10000).round().clamp(1, 10000),
                        child: ColoredBox(
                          color: _expenseColor(context, slice.label),
                          child: const SizedBox(height: 8),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          if (group.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('暂无数据', style: _secondaryText(c)),
            )
          else
            _LedgerRows(
              rows: [
                for (final slice in group.slices)
                  _LedgerRow(
                    label: slice.label,
                    detail: slice.count == 0 ? null : '${slice.count} 笔',
                    value: _money(slice.amount),
                    note: slice.percentText,
                    marker: _expenseColor(context, slice.label),
                  ),
                if (group.hasDeduction)
                  _LedgerRow(
                    label: group.deductionLabel,
                    detail: '从退补金额中扣减',
                    value: _money(-group.deduction),
                    note: group.denominator > 0
                        ? '-${(group.deductionRatio * 100).toStringAsFixed(1)}%'
                        : null,
                    deduction: true,
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
