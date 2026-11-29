// 按每张报销单保存的规则计算年度费用构成。
import 'package:flutter/foundation.dart';

import '../../invoice/models/claim.dart';
import '../../invoice/models/reimbursement_policy.dart';

/// 构成分析中的一行（如「火车」「差补」「市内交通」）。
///
/// [label] 与 Claim.summaryRows 的行名保持一致，渲染层直接复用
/// summaryRowStyles[label] 取图标与品牌色，保证与报销汇总卡片配色统一。
@immutable
class StatsSlice {
  final String label;
  final double amount;

  /// 笔数；差补等非明细项没有笔数，为 0。
  final int count;

  /// 占所属分组分母的真实比例（0~1）。
  final double ratio;

  const StatsSlice({
    required this.label,
    required this.amount,
    required this.count,
    required this.ratio,
  });

  /// 百分比文本，例如 69.3%。
  String get percentText => '${(ratio * 100).toStringAsFixed(1)}%';
}

/// 一组费用构成分析。
@immutable
class StatsGroup {
  final String title;

  /// 口径说明，写清这组包含什么、是否计入报销。
  final String hint;
  final List<StatsSlice> slices;

  /// 计算占比用的分母：组内各项金额之和（扣减前的毛额）。
  final double denominator;

  /// 扣减项金额（超标金额），仅退补组使用，为 0 表示无扣减。
  final double deduction;
  final String deductionLabel;

  const StatsGroup({
    required this.title,
    required this.hint,
    required this.slices,
    required this.denominator,
    this.deduction = 0,
    this.deductionLabel = '超标金额',
  });

  /// 该组最终合计（毛额 − 扣减项），退补组即「累计退补金额」。
  double get net => denominator - deduction;

  /// 扣减项占毛额的比例，可以超过 100%。没有正毛额时返回 0。
  double get deductionRatio => denominator > 0 ? deduction / denominator : 0.0;

  bool get hasDeduction => deduction != 0;

  bool get isEmpty => slices.isEmpty && !hasDeduction;
}

/// 一年的费用构成分析。
@immutable
class StatsBreakdown {
  /// 退补构成（计入报销的部分）。
  final StatsGroup balance;

  /// 预借构成（公司预借，不计入报销）。
  final StatsGroup advance;

  /// 按各张单据的规则归到「其他」的费用。
  final StatsGroup other;

  const StatsBreakdown({
    required this.balance,
    required this.advance,
    required this.other,
  });

  /// 按各张单据保存的规则汇总费用。
  factory StatsBreakdown.compute(List<Claim> claims) {
    final totals =
        <(SettlementGroup, ClaimExpense), ({double amount, int count})>{};
    var allowance = 0.0;
    var excess = 0.0;

    for (final claim in claims) {
      allowance += claim.allowance;
      excess += claim.excessAmount;
      for (final entry in claim.expenseTotals.entries) {
        final group = claim.policy.groupFor(entry.key);
        if (group == SettlementGroup.excluded) continue;
        final key = (group, entry.key);
        final current = totals[key];
        totals[key] = (
          amount: (current?.amount ?? 0) + entry.value.amount,
          count: (current?.count ?? 0) + entry.value.count,
        );
      }
    }

    List<_RawItem> itemsFor(SettlementGroup group) => [
      for (final expense in ClaimExpense.values)
        if (totals[(group, expense)] case final entry?)
          _RawItem(expense.label, entry.amount, entry.count),
    ];

    final balanceItems = [
      ...itemsFor(SettlementGroup.balance),
      _RawItem('差补', allowance, 0),
    ];
    final balanceGross = balanceItems.fold(0.0, (s, e) => s + e.amount);
    final advanceItems = itemsFor(SettlementGroup.advance);
    final advanceGross = advanceItems.fold(0.0, (s, e) => s + e.amount);
    final otherItems = itemsFor(SettlementGroup.other);
    final otherGross = otherItems.fold(0.0, (s, e) => s + e.amount);

    return StatsBreakdown(
      balance: StatsGroup(
        title: '退补构成',
        hint: '按各单据的退补费用和差补汇总',
        slices: _toSlices(balanceItems, balanceGross),
        denominator: balanceGross,
        deduction: excess,
        deductionLabel: '超标金额',
      ),
      advance: StatsGroup(
        title: '预借构成',
        hint: '按各单据的预借费用汇总',
        slices: _toSlices(advanceItems, advanceGross),
        denominator: advanceGross,
      ),
      other: StatsGroup(
        title: '其他构成',
        hint: '按各单据归到「其他」的费用汇总',
        slices: _toSlices(otherItems, otherGross),
        denominator: otherGross,
      ),
    );
  }

  bool get isEmpty => balance.isEmpty && advance.isEmpty && other.isEmpty;
}

/// 计算占比前的中间项：名称 + 金额 + 笔数。
class _RawItem {
  final String label;
  final double amount;
  final int count;

  const _RawItem(this.label, this.amount, this.count);
}

/// 过滤金额为 0 的项（与报销汇总一致：没有对应内容就不显示），
/// 按金额降序排列，并计算每项占 [denominator] 的真实比例。
List<StatsSlice> _toSlices(List<_RawItem> items, double denominator) {
  final kept = [
    for (final e in items)
      if (e.amount != 0) e,
  ];
  kept.sort((a, b) => b.amount.compareTo(a.amount));
  return [
    for (final e in kept)
      StatsSlice(
        label: e.label,
        amount: e.amount,
        count: e.count,
        ratio: denominator > 0 ? (e.amount / denominator).clamp(0.0, 1.0) : 0.0,
      ),
  ];
}
