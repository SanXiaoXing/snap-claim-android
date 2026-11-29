// 报销单模型。
import 'package:flutter/material.dart';

import '../../../core/utils/format.dart';
import 'record.dart';
import 'reimbursement_policy.dart';

/// 汇总行的图标与品牌色（label 与 [Claim.summaryRows] 的行名一一对应），
/// 供统计页 / 分享卡片等按行名取样式时复用，避免各文件重复写样式。
final summaryRowStyles = <String, ({IconData icon, Color color})>{
  '火车': (icon: RecordCategory.train.icon, color: RecordCategory.train.base),
  '飞机': (icon: RecordCategory.flight.icon, color: RecordCategory.flight.base),
  '酒店': (icon: RecordCategory.hotel.icon, color: RecordCategory.hotel.base),
  '市内交通': (icon: RecordCategory.car.icon, color: RecordCategory.car.base),
  '往返交通': (icon: Icons.sync_alt, color: Color(0xFF14B8A6)),
  '高速费': (
    icon: RecordCategory.highway.icon,
    color: RecordCategory.highway.base,
  ),
  '地铁费': (icon: RecordCategory.subway.icon, color: RecordCategory.subway.base),
  '其他': (icon: RecordCategory.other.icon, color: RecordCategory.other.base),
  '差补': (icon: Icons.payments_outlined, color: Color(0xFF6366F1)),
  '超标金额': (icon: Icons.warning_amber_outlined, color: Color(0xFFEF4444)),
  '预借金额': (
    icon: Icons.account_balance_wallet_outlined,
    color: Color(0xFF06B6D4),
  ),
  '退补金额': (icon: Icons.currency_exchange, color: Color(0xFFF97316)),
  '其他金额': (icon: Icons.calculate_outlined, color: RecordCategory.other.base),
};

/// 按年月（fmtYm 文本）分组报销单，组内保持原顺序。
Map<String, List<Claim>> groupClaimsByMonth(List<Claim> claims) {
  final groups = <String, List<Claim>>{};
  for (final claim in claims) {
    groups.putIfAbsent(fmtYm(claim.startDate), () => []).add(claim);
  }
  return groups;
}

/// 一张报销单。
@immutable
class Claim {
  final String id;
  final String name;
  final DateTime startDate;
  final DateTime endDate;
  final List<Record> records;
  final DateTime savedAt;
  final double allowance; // 差补
  final ReimbursementPolicy policy;

  /// 超出报销标准的金额由用户填写，并从退补金额中扣除。
  final double excessAmount;

  /// 是否已归档（归档 = 已报销）。
  final bool archived;

  /// 签字流程已完成并提交财务，尚待打款。归档仍表示钱已到账。
  final bool submittedToFinance;

  const Claim({
    required this.id,
    required this.name,
    required this.startDate,
    required this.endDate,
    required this.records,
    required this.savedAt,
    this.allowance = 0,
    this.policy = ReimbursementPolicy.standard,
    this.excessAmount = 0,
    this.archived = false,
    this.submittedToFinance = false,
  });

  factory Claim.draft({
    required DateTime date,
    required ReimbursementPolicy policy,
    List<Record> records = const [],
  }) => Claim(
    id: '${date.microsecondsSinceEpoch}',
    name: '',
    startDate: date,
    endDate: date,
    records: records,
    savedAt: date,
    policy: policy,
    allowance: policy.allowanceFor(date, date),
  );

  double get recordsTotal => records.fold(0.0, (s, r) => s + r.amount);

  /// 总金额 = 明细总额 + 差补 + 超标金额。
  double get total => recordsTotal + allowance + excessAmount;

  Map<RecordCategory, int> get tagCounts {
    final m = <RecordCategory, int>{};
    for (final r in records) {
      m[r.category] = (m[r.category] ?? 0) + 1;
    }
    return m;
  }

  /// 各类费用的金额及笔数，用于报销汇总和统计。
  Map<ClaimExpense, ({double amount, int count})> get expenseTotals {
    final totals = <ClaimExpense, ({double amount, int count})>{};
    for (final record in records) {
      final expense = ClaimExpense.forRecord(record);
      final current = totals[expense];
      totals[expense] = (
        amount: (current?.amount ?? 0) + record.amount,
        count: (current?.count ?? 0) + 1,
      );
    }
    return totals;
  }

  double _groupTotal(
    Map<ClaimExpense, ({double amount, int count})> totals,
    SettlementGroup group,
  ) => totals.entries
      .where((entry) => policy.groupFor(entry.key) == group)
      .fold(0.0, (sum, entry) => sum + entry.value.amount);

  double _balanceAmount(
    Map<ClaimExpense, ({double amount, int count})> totals,
  ) => _groupTotal(totals, SettlementGroup.balance) + allowance - excessAmount;

  double get balanceAmount => _balanceAmount(expenseTotals);

  /// 汇总各类费用、差补、超标以及各归属的金额。金额为 0 的行不展示。
  /// 每行直接携带图标与品牌色（取自 [summaryRowStyles]），渲染层不再按行名查样式。
  List<({String label, double amount, IconData icon, Color color})>
  get summaryRows {
    final totals = expenseTotals;
    final rows = <({String label, double amount})>[
      for (final expense in ClaimExpense.values)
        (label: expense.label, amount: totals[expense]?.amount ?? 0),
      (label: '差补', amount: allowance),
      (label: '超标金额', amount: excessAmount),
      (label: '预借金额', amount: _groupTotal(totals, SettlementGroup.advance)),
      (label: '退补金额', amount: _balanceAmount(totals)),
      (label: '其他金额', amount: _groupTotal(totals, SettlementGroup.other)),
    ];
    // 没有对应内容（金额为 0）的行不显示标签。
    return [
      for (final row in rows)
        if (row.amount != 0)
          (
            label: row.label,
            amount: row.amount,
            icon: summaryRowStyles[row.label]!.icon,
            color: summaryRowStyles[row.label]!.color,
          ),
    ];
  }

  Claim copyWith({
    String? name,
    DateTime? startDate,
    DateTime? endDate,
    List<Record>? records,
    DateTime? savedAt,
    double? allowance,
    double? excessAmount,
    bool? archived,
    bool? submittedToFinance,
  }) {
    return Claim(
      id: id,
      name: name ?? this.name,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      records: records ?? this.records,
      savedAt: savedAt ?? this.savedAt,
      allowance: allowance ?? this.allowance,
      policy: policy,
      excessAmount: excessAmount ?? this.excessAmount,
      archived: archived ?? this.archived,
      submittedToFinance: submittedToFinance ?? this.submittedToFinance,
    );
  }
}
