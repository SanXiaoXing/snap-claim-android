import 'dart:convert';

import 'record.dart';

enum SettlementGroup {
  balance('退补'),
  advance('预借'),
  excluded('仅记账'),
  other('其他');

  final String label;

  const SettlementGroup(this.label);
}

enum ClaimExpense {
  train('火车', RecordCategory.train),
  flight('飞机', RecordCategory.flight),
  hotel('酒店', RecordCategory.hotel),
  cityCar('市内交通', RecordCategory.car),
  roundTripCar('往返交通', RecordCategory.car),
  highway('高速费', RecordCategory.highway),
  subway('地铁费', RecordCategory.subway),
  other('其他', RecordCategory.other);

  final String label;
  final RecordCategory category;

  const ClaimExpense(this.label, this.category);

  static ClaimExpense forRecord(Record record) => switch (record.category) {
    RecordCategory.train => train,
    RecordCategory.flight => flight,
    RecordCategory.hotel => hotel,
    RecordCategory.car => record.isRoundTripCar ? roundTripCar : cityCar,
    RecordCategory.highway => highway,
    RecordCategory.subway => subway,
    RecordCategory.other => other,
  };
}

/// 当前规则可作为新单的默认值。每张保存的报销单独立持有自己的规则。
class ReimbursementPolicy {
  /// 初始设置及旧单据的计算规则。旧单据缺少规则快照时使用此值。
  static const standard = ReimbursementPolicy._(10000, {
    ClaimExpense.train: SettlementGroup.balance,
    ClaimExpense.flight: SettlementGroup.advance,
    ClaimExpense.hotel: SettlementGroup.advance,
    ClaimExpense.cityCar: SettlementGroup.advance,
    ClaimExpense.roundTripCar: SettlementGroup.advance,
    ClaimExpense.highway: SettlementGroup.balance,
    ClaimExpense.subway: SettlementGroup.balance,
    ClaimExpense.other: SettlementGroup.other,
  });

  final int dailyAllowanceCents;
  final Map<ClaimExpense, SettlementGroup> _groups;

  const ReimbursementPolicy._(this.dailyAllowanceCents, this._groups);

  factory ReimbursementPolicy({
    required int dailyAllowanceCents,
    required Map<ClaimExpense, SettlementGroup> groups,
  }) {
    RangeError.checkNotNegative(dailyAllowanceCents, 'dailyAllowanceCents');
    return ReimbursementPolicy._(
      dailyAllowanceCents,
      Map.unmodifiable({...standard._groups, ...groups}),
    );
  }

  SettlementGroup groupFor(ClaimExpense expense) => _groups[expense]!;

  double allowanceFor(DateTime start, DateTime end) {
    final days =
        DateTime.utc(
          end.year,
          end.month,
          end.day,
        ).difference(DateTime.utc(start.year, start.month, start.day)).inDays +
        1;
    return days > 0 ? dailyAllowanceCents.toDouble() * days / 100 : 0;
  }

  String encode() => jsonEncode({
    'dailyAllowanceCents': dailyAllowanceCents,
    'groups': {
      for (final expense in ClaimExpense.values)
        expense.name: groupFor(expense).name,
    },
  });

  static ReimbursementPolicy decode(String? encoded) {
    if (encoded == null) return standard;
    final data = jsonDecode(encoded) as Map<String, dynamic>;
    final groups = data['groups'] as Map<String, dynamic>? ?? {};
    final namedGroups = SettlementGroup.values.asNameMap();
    return ReimbursementPolicy(
      dailyAllowanceCents:
          data['dailyAllowanceCents'] as int? ?? standard.dailyAllowanceCents,
      groups: {
        for (final expense in ClaimExpense.values)
          expense:
              namedGroups[groups[expense.name]] ?? standard.groupFor(expense),
      },
    );
  }
}
