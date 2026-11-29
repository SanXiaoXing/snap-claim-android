import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../invoice/models/reimbursement_policy.dart';
import '../../invoice/widgets/app_top_bar.dart';
import '../widgets/mine_row.dart';
import '../widgets/settings_option_picker.dart';

class ReimbursementSettingsPage extends StatefulWidget {
  final ReimbursementPolicy policy;
  final Future<void> Function(ReimbursementPolicy) onSave;

  const ReimbursementSettingsPage({
    super.key,
    required this.policy,
    required this.onSave,
  });

  @override
  State<ReimbursementSettingsPage> createState() =>
      _ReimbursementSettingsPageState();
}

class _ReimbursementSettingsPageState extends State<ReimbursementSettingsPage> {
  final _formKey = GlobalKey<FormState>();
  final _dailyRateKey = GlobalKey();
  late final _dailyRate = TextEditingController(text: _rateText(widget.policy));
  late final _groups = {
    for (final expense in ClaimExpense.values)
      expense: widget.policy.groupFor(expense),
  };
  bool _saving = false;

  static String _rateText(ReimbursementPolicy policy) =>
      (policy.dailyAllowanceCents / 100).toStringAsFixed(
        policy.dailyAllowanceCents % 100 == 0 ? 0 : 2,
      );

  @override
  void dispose() {
    _dailyRate.dispose();
    super.dispose();
  }

  int? _parseRate(String value) {
    final rate = value.trim();
    if (!RegExp(r'^\d{1,6}(\.\d{1,2})?$').hasMatch(rate)) return null;
    final parts = rate.split('.');
    final cents = parts.length == 2 ? int.parse(parts[1].padRight(2, '0')) : 0;
    return int.parse(parts.first) * 100 + cents;
  }

  void _reset() {
    setState(() {
      const standard = ReimbursementPolicy.standard;
      _dailyRate.text = _rateText(standard);
      for (final expense in ClaimExpense.values) {
        _groups[expense] = standard.groupFor(expense);
      }
      _formKey.currentState?.validate();
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) {
      await Scrollable.ensureVisible(_dailyRateKey.currentContext!);
      return;
    }
    final policy = ReimbursementPolicy(
      dailyAllowanceCents: _parseRate(_dailyRate.text)!,
      groups: _groups,
    );
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      await widget.onSave(policy);
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      showAppSnack(context, '报销规则保存失败，请重试');
    }
  }

  Widget _buildDailyAllowance(BuildContext context) {
    final c = context.colors;
    const outline = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
    );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: cardDecoration(c),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '每日出差补贴',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: c.fg,
                ),
              ),
              Text('元 / 天', style: TextStyle(fontSize: 13, color: c.fgMuted)),
            ],
          ),
          const SizedBox(height: 12),
          Semantics(
            key: _dailyRateKey,
            label: '每日出差补贴，单位为元每天',
            child: TextFormField(
              controller: _dailyRate,
              enabled: !_saving,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                height: 1.2,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: c.fg,
              ),
              decoration: InputDecoration(
                filled: true,
                fillColor: c.bgSecondary,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                border: outline,
                enabledBorder: outline.copyWith(
                  borderSide: BorderSide(color: c.border),
                ),
                disabledBorder: outline.copyWith(
                  borderSide: BorderSide(color: c.border),
                ),
                focusedBorder: outline.copyWith(
                  borderSide: BorderSide(color: c.accent, width: 1.5),
                ),
                errorMaxLines: 3,
              ),
              validator: (value) => _parseRate(value ?? '') == null
                  ? '请输入 0 至 999999.99 元，最多两位小数'
                  : null,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '按自然日计，含开始和结束当天。填 0 不计补贴。',
            style: TextStyle(fontSize: 13, color: c.fgMuted, height: 1.5),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: c.bg,
        body: Column(
          children: [
            AppTopBar(
              title: '报销规则',
              leading: AppIconButton(
                icon: Icons.chevron_left,
                onTap: _saving ? null : () => Navigator.of(context).pop(),
              ),
              leadingWidth: 64,
              trailingWidth: 64,
              trailing: _saving
                  ? const SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        semanticsLabel: '保存中',
                      ),
                    )
                  : TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                      ),
                      onPressed: _save,
                      child: const Text('保存'),
                    ),
            ),
            Expanded(
              child: Form(
                key: _formKey,
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    0,
                    20,
                    24 + MediaQuery.paddingOf(context).bottom,
                  ),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '规则仅应用于新建报销单。',
                        style: TextStyle(
                          fontSize: 13,
                          color: c.fgMuted,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _buildDailyAllowance(context),
                      const SizedBox(height: 28),
                      Text(
                        '费用归属',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: c.fg,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '退补金额 = 归入退补的费用 + 差补 − 超标金额\n'
                        '预借和其他分别汇总。仅记账的费用只计入总金额。',
                        style: TextStyle(
                          fontSize: 13,
                          color: c.fgMuted,
                          height: 1.65,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        decoration: cardDecoration(c),
                        child: Column(
                          children: [
                            for (final expense in ClaimExpense.values) ...[
                              if (expense != ClaimExpense.values.first)
                                const MineDivider(),
                              SettingsOptionPicker<SettlementGroup>(
                                key: ValueKey(expense),
                                icon: expense.category.icon,
                                title: expense.label,
                                options: SettlementGroup.values,
                                value: _groups[expense]!,
                                labelFor: (group) => group.label,
                                onChanged: _saving
                                    ? null
                                    : (group) => setState(
                                        () => _groups[expense] = group,
                                      ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _saving ? null : _reset,
                          child: const Text('恢复默认规则'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
