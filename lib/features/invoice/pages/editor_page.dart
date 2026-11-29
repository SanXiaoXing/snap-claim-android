// 报销单编辑页：表单 + 汇总 + 明细编辑/删除 + 追加记录 FAB。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../../app/theme.dart';
import '../../../core/utils/format.dart';
import '../../../core/utils/ocr.dart';
import '../../../core/utils/qr_parser.dart';
import '../models/claim.dart';
import '../models/record.dart';
import '../widgets/app_top_bar.dart';
import '../widgets/chips.dart';
import '../widgets/empty_hint.dart';
import '../widgets/field_widgets.dart';
import '../widgets/ocr_preview_dialog.dart';
import '../widgets/record_row.dart';
import '../widgets/summary_card.dart';
import 'qr_scanner_page.dart';

class EditorPage extends StatefulWidget {
  final Claim claim;
  final ValueChanged<Claim> onSave;

  /// 退出时是否强制弹「保存 / 不保存 / 取消」确认。
  /// 系统分享直达创建的新报销单已预填 OCR 明细，但尚未持久化：
  /// _isDirty 与初始值一致会被误判为"无修改"而直接放行返回，
  /// 故开启本开关，让干净状态下的返回也走保存确认，避免数据静默丢失。
  final bool promptSaveOnExit;

  const EditorPage({
    super.key,
    required this.claim,
    required this.onSave,
    this.promptSaveOnExit = false,
  });

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  late final TextEditingController _nameCtrl;
  late DateTime _start;
  late DateTime _end;
  late List<Record> _records;
  // 超标金额由添加明细弹层单独设置。
  late double _excess;
  // 名称是否自动跟随日期（新建时默认为日期范围，未被手动修改）。
  bool _nameAuto = false;
  // 初始名称（用于脏值判断：与 _nameCtrl 文本比对）。
  late final String _initialName;
  // 显式跳过后续 Pop 拦截（保存 / 丢弃路径），避免保存后又被回弹拦下。
  bool _skipPopGuard = false;

  @override
  void initState() {
    super.initState();
    _start = widget.claim.startDate;
    _end = widget.claim.endDate;
    _records = [...widget.claim.records];
    // 新建报销单：名称默认为「起始日期-结束日期」（如 20260701-20260723）。
    // 注意：_fmtDateRange 依赖 _start/_end，须在日期初始化之后调用。
    if (widget.claim.name.isEmpty) {
      _nameAuto = true;
      _initialName = _fmtDateRange();
    } else {
      _initialName = widget.claim.name;
    }
    _nameCtrl = TextEditingController(text: _initialName);
    // 超标金额初值：既有报销单已填则沿用，否则为 0。
    _excess = widget.claim.excessAmount;
  }

  /// 名称的日期范围格式：起始日期-结束日期。
  String _fmtDateRange() => '${fmtDateCompact(_start)}-${fmtDateCompact(_end)}';

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Claim _buildCurrent() => widget.claim.copyWith(
    name: _nameCtrl.text.trim().isEmpty
        ? _fmtDateRange()
        : _nameCtrl.text.trim(),
    startDate: _start,
    endDate: _end,
    records: _records,
    allowance: _allowance,
    excessAmount: _excess,
    savedAt: DateTime.now(),
  );

  double get _allowance {
    final claim = widget.claim;
    if (DateUtils.isSameDay(_start, claim.startDate) &&
        DateUtils.isSameDay(_end, claim.endDate)) {
      return claim.allowance;
    }
    return claim.policy.allowanceFor(_start, _end);
  }

  Future<void> _pickDateRange() async {
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: DateTimeRange(start: _start, end: _end),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (!mounted || picked == null) return;
    setState(() {
      _start = picked.start;
      _end = picked.end;
      // 名称未被手动修改时，跟随新的日期范围。
      if (_nameAuto) {
        _nameCtrl.text = _fmtDateRange();
      }
    });
  }

  void _save() {
    widget.onSave(_buildCurrent());
    // 跳过后续 Pop 拦截，避免 _save 已经 pop 时再次被回弹拦下。
    _skipPopGuard = true;
    // 返回 true 告知调用方：本次编辑确实保存了修改。
    Navigator.of(context).pop(true);
  }

  /// 当前表单相对原始报销单是否被修改：
  /// 比较名称、起止日期、超标金额、明细数量与每条明细的关键字段。
  bool get _isDirty {
    if (_nameCtrl.text != _initialName) return true;
    if (_start != widget.claim.startDate) return true;
    if (_end != widget.claim.endDate) return true;
    if (_excess != widget.claim.excessAmount) return true;
    final orig = widget.claim.records;
    if (_records.length != orig.length) return true;
    for (var i = 0; i < _records.length; i++) {
      final c = _records[i];
      final o = orig[i];
      if (c.id != o.id ||
          c.amount != o.amount ||
          c.category != o.category ||
          c.carTripType != o.carTripType ||
          c.title != o.title ||
          c.subtitle != o.subtitle) {
        return true;
      }
    }
    return false;
  }

  /// 处理退出请求：脏状态（或 [promptSaveOnExit] 强制）下弹
  /// 「保存 / 不保存 / 取消」对话框，由用户决定保存、丢弃修改或留在页面。
  Future<void> _handleBack() async {
    if (!widget.promptSaveOnExit && !_isDirty) {
      // 未做修改直接退出：返回 false，调用方（详情页）应留在原地。
      Navigator.of(context).pop(false);
      return;
    }
    final action = await showDialog<_ExitAction>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _ExitConfirmDialog(),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case _ExitAction.save:
        // 走 _save，逻辑同顶部「保存」按钮：保存数据并 pop。
        _save();
      case _ExitAction.discard:
        // 丢弃修改直接退出，跳过 Pop 拦截。
        _skipPopGuard = true;
        Navigator.of(context).pop(false);
      case _ExitAction.cancel:
        // 留在当前页，什么也不做。
        break;
    }
  }

  Future<void> _addDetails() async {
    FocusScope.of(context).unfocus();
    _AddDraft draft = (
      category: null,
      trip: CarTripType.city,
      input: '',
      excess: false,
    );
    String? importError;
    while (true) {
      if (!mounted) return;
      final result = await showModalBottomSheet<_AddResult>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: context.colors.bgSecondary,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        clipBehavior: Clip.antiAlias,
        builder: (_) => _QuickAddSheet(draft: draft, importError: importError),
      );
      if (!mounted || result == null) return;
      draft = result.draft;
      importError = null;
      switch (result.action) {
        case _AddAction.manual:
          _applyManualEntry(draft);
          return;
        case _AddAction.image:
          if (await _ocrToAdd((error) => importError = error)) return;
        case _AddAction.scan:
          if (await _scanToAdd()) return;
      }
    }
  }

  void _applyManualEntry(_AddDraft draft) {
    final amount = _entryAmount(draft.input) ?? 0.0;
    if (draft.excess) {
      final excess = amount > 0 ? amount : 0.0;
      setState(() => _excess = excess);
      HapticFeedback.lightImpact();
      _toast(excess > 0 ? '已填写超标金额 ${fmtMoney(excess)}' : '已清除超标金额');
      return;
    }
    final category = draft.category!;
    final record = Record(
      id: nextRecordId(),
      category: category,
      title: category.label,
      subtitle: '',
      amount: amount,
      carTripType: category == RecordCategory.car ? draft.trip : null,
    );
    setState(() => _records = [..._records, record]);
    HapticFeedback.lightImpact();
    _toast('已添加：${category.label} ${fmtMoney(amount)}');
  }

  Future<void> _editRecord(Record record) async {
    final updated = await showDialog<Record>(
      context: context,
      builder: (_) => _EditRecordDialog(initial: record),
    );
    if (!mounted || updated == null) return;
    final index = _records.indexWhere((r) => r.id == record.id);
    if (index < 0) return;
    setState(() => _records[index] = updated);
  }

  /// 打开扫码页；本次扫到的所有可识别明细统一追加到当前报销单，
  /// 未识别的内容按原文展示。
  Future<bool> _scanToAdd() async {
    final results = await Navigator.of(context).push<List<QrParseResult>>(
      MaterialPageRoute(builder: (_) => const QrScannerPage()),
    );
    if (!mounted || results == null || results.isEmpty) return false;
    final records = [
      for (final r in results)
        if (r.record != null) r.record!,
    ];
    final raws = [
      for (final r in results)
        if (r.record == null) r.raw,
    ];
    if (records.isNotEmpty) {
      setState(() => _records = [..._records, ...records]);
      _toast(
        records.length == 1
            ? '已添加：${records.first.title}'
            : '已添加 ${records.length} 条明细',
      );
    }
    if (raws.isNotEmpty) {
      _showRawContent(raws.join('\n\n——\n\n'));
    }
    return true;
  }

  /// 拍照 / 选图走 OCR 识别，弹可编辑预览，确认后追加到当前报销单。
  Future<bool> _ocrToAdd(ValueChanged<String> onError) async {
    final result = await pickImageAndOcr(context);
    if (!mounted || result == null) return false;
    if (result.error != null) {
      onError(result.error!);
      return false;
    }
    if (result.records.isEmpty) {
      onError('未识别到票据信息，请换一张清晰的截图');
      return false;
    }
    final added = await showDialog<List<Record>>(
      context: context,
      builder: (_) => OcrPreviewDialog(initial: result.records),
    );
    if (!mounted || added == null || added.isEmpty) return false;
    setState(() => _records = [..._records, ...added]);
    // 批量追加成功：触感确认（扫码路径的识别反馈已由扫码页在识别成功时给出）。
    HapticFeedback.lightImpact();
    _toast('已添加 ${added.length} 条明细');
    return true;
  }

  void _showRawContent(String raw) {
    final c = context.colors;
    showDialog<void>(
      context: context,
      builder: (ctx) => AppDialog(
        title: '扫码结果',
        content: Text(
          raw,
          style: TextStyle(fontSize: 14, color: c.fgMuted, height: 1.5),
        ),
        actions: [appDialogButton(ctx, label: '关闭')],
      ),
    );
  }

  void _toast(String msg) {
    showAppSnack(context, msg, ms: 1200);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final current = _buildCurrent();
    final counts = current.tagCounts;
    // 拦截系统返回 / 手势返回：未改动且未强制确认时直接放行，
    // 否则走 _handleBack 弹确认框（脏状态或分享直达的新单）。
    return PopScope(
      canPop: _skipPopGuard || (!widget.promptSaveOnExit && !_isDirty),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBack();
      },
      child: Scaffold(
        backgroundColor: c.bg,
        floatingActionButton: Padding(
          padding: const EdgeInsetsDirectional.only(end: 4, bottom: 8),
          child: SizedBox.square(
            dimension: floatingButtonDiameter,
            child: FloatingActionButton(
              heroTag: null,
              tooltip: '添加明细',
              shape: const CircleBorder(),
              backgroundColor: c.accent,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              onPressed: _addDetails,
              child: const Icon(Icons.add, size: 24),
            ),
          ),
        ),
        body: Column(
          children: [
            AppTopBar(
              leading: AppIconButton(
                icon: Icons.chevron_left,
                onTap: _handleBack,
              ),
              title: '报销单',
              trailing: TextButton(
                onPressed: _save,
                style: TextButton.styleFrom(
                  foregroundColor: c.accent,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  textStyle: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: const Text('保存'),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 表单卡片。
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: cardDecoration(c),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FieldLabel('报销单名称'),
                          TextField(
                            controller: _nameCtrl,
                            onChanged: (v) {
                              // 用户手动编辑名称后，不再自动跟随日期。
                              if (v.trim() != _fmtDateRange()) {
                                _nameAuto = false;
                              }
                            },
                            style: TextStyle(
                              fontSize: 15,
                              color: c.fg,
                              fontWeight: FontWeight.w600,
                            ),
                            decoration: InputDecoration(
                              hintText: '请输入报销单名称',
                              hintStyle: TextStyle(color: c.fgSoft),
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 6,
                              ),
                              enabledBorder: UnderlineInputBorder(
                                borderSide: BorderSide(color: c.border),
                              ),
                              focusedBorder: UnderlineInputBorder(
                                borderSide: BorderSide(
                                  color: c.accent,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),
                          FieldLabel('出差日期'),
                          const SizedBox(height: 6),
                          DateRangePill(
                            start: _start,
                            end: _end,
                            onTap: _pickDateRange,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    SummaryCard(claim: current),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Text(
                          '明细记录（${_records.length}）',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: c.fg,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '点击编辑 · 左滑删除',
                          style: TextStyle(fontSize: 10, color: c.fgSoft),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TagSummary(counts: counts),
                    if (_records.isEmpty)
                      EmptyHint(
                        icon: Icons.receipt_long_outlined,
                        text: '暂无明细，点击右下角按钮添加',
                        card: true,
                      )
                    else
                      Column(
                        children: [
                          for (final record in _records)
                            DismissibleRecordRow(
                              key: ValueKey(record.id),
                              record: record,
                              dismissKey: ValueKey(record.id),
                              onEdit: () => _editRecord(record),
                              onDismissed: () => setState(
                                () => _records.removeWhere(
                                  (e) => e.id == record.id,
                                ),
                              ),
                              onTripTypeChanged:
                                  record.category == RecordCategory.car
                                  ? (t) => setState(() {
                                      final index = _records.indexWhere(
                                        (e) => e.id == record.id,
                                      );
                                      if (index < 0) return;
                                      final r = _records[index];
                                      _records[index] = Record(
                                        id: r.id,
                                        category: r.category,
                                        title: r.title,
                                        subtitle: r.subtitle,
                                        amount: r.amount,
                                        carTripType: t,
                                      );
                                    })
                                  : null,
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _AddAction { manual, image, scan }

typedef _AddDraft = ({
  RecordCategory? category,
  CarTripType trip,
  String input,
  bool excess,
});

typedef _AddResult = ({_AddAction action, _AddDraft draft});

double? _entryAmount(String input) {
  final value = double.tryParse(input.trim().replaceAll(',', '.'));
  return value != null && value.isFinite ? value : null;
}

class _QuickAddSheet extends StatefulWidget {
  final _AddDraft draft;
  final String? importError;

  const _QuickAddSheet({required this.draft, this.importError});

  @override
  State<_QuickAddSheet> createState() => _QuickAddSheetState();
}

class _QuickAddSheetState extends State<_QuickAddSheet> {
  late RecordCategory? _category = widget.draft.category;
  late CarTripType _trip = widget.draft.trip;
  late bool _excess = widget.draft.excess;
  late final _amount = TextEditingController(text: widget.draft.input);
  final _amountFocus = FocusNode();

  @override
  void dispose() {
    _amount.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  bool get _canAdd {
    final value = _entryAmount(_amount.text);
    return _excess
        ? value != null || _amount.text.trim().isEmpty
        : _category != null && value != null && value > 0;
  }

  void _finish(_AddAction action) {
    Navigator.of(context).pop<_AddResult>((
      action: action,
      draft: (
        category: _category,
        trip: _trip,
        input: _amount.text,
        excess: _excess,
      ),
    ));
  }

  void _selectCategory(RecordCategory category) {
    setState(() {
      _category = category;
      _excess = false;
    });
    if (category != RecordCategory.car) _amountFocus.requestFocus();
  }

  Widget _choice(
    String label,
    bool selected,
    VoidCallback onPressed, {
    RecordCategory? category,
  }) {
    final c = context.colors;
    final brightness = Theme.of(context).brightness;
    final tint = category?.badgeFg(brightness) ?? c.accent;
    final borderColor = category?.base ?? (selected ? c.accent : c.border);
    return Semantics(
      selected: selected,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          foregroundColor: selected ? tint : c.fg,
          backgroundColor: selected
              ? (category?.badgeBg(brightness) ?? c.accentBg)
              : c.card,
          side: BorderSide(color: borderColor, width: selected ? 1.5 : 1),
          shape: category != null
              ? const StadiumBorder()
              : RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            if (category != null) Icon(category.icon, color: tint, size: 16),
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: selected
                    ? const TextStyle(fontWeight: FontWeight.w700)
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _importButton(_AddAction action, IconData icon, String label) {
    final c = context.colors;
    return OutlinedButton.icon(
      onPressed: () => _finish(action),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        foregroundColor: c.fgMuted,
        side: BorderSide(color: c.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: Icon(icon, size: 18),
      label: Text(label, textAlign: TextAlign.center),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final headerStyle = TextButton.styleFrom(
      foregroundColor: c.accent,
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 8),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppTopBar(
              title: '添加明细',
              leading: TextButton(
                style: headerStyle,
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('取消'),
              ),
              trailing: TextButton(
                style: headerStyle.copyWith(
                  minimumSize: const WidgetStatePropertyAll(Size(56, 44)),
                ),
                onPressed: _canAdd ? () => _finish(_AddAction.manual) : null,
                child: const Text('添加'),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.importError case final error?)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(error, style: TextStyle(color: c.danger)),
                      ),
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                      decoration: cardDecoration(c),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '费用类别',
                                  style: TextStyle(
                                    color: c.fgMuted,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Semantics(
                                selected: _excess,
                                child: TextButton(
                                  style: headerStyle.copyWith(
                                    backgroundColor: _excess
                                        ? WidgetStatePropertyAll(c.accentBg)
                                        : null,
                                  ),
                                  onPressed: () {
                                    setState(() => _excess = true);
                                    _amountFocus.requestFocus();
                                  },
                                  child: const Text('超标金额'),
                                ),
                              ),
                            ],
                          ),
                          for (
                            var offset = 0;
                            offset < RecordCategory.values.length;
                            offset += 3
                          )
                            Row(
                              spacing: 8,
                              children: [
                                for (final category
                                    in RecordCategory.values
                                        .skip(offset)
                                        .take(3))
                                  Expanded(
                                    child: _choice(
                                      category.label,
                                      !_excess && _category == category,
                                      () => _selectCategory(category),
                                      category: category,
                                    ),
                                  ),
                                for (
                                  var remaining =
                                      RecordCategory.values.length - offset;
                                  remaining < 3;
                                  remaining++
                                )
                                  const Spacer(),
                              ],
                            ),
                          if (!_excess && _category == RecordCategory.car)
                            Row(
                              spacing: 8,
                              children: [
                                for (final trip in CarTripType.values)
                                  Expanded(
                                    child: _choice(
                                      trip.label,
                                      _trip == trip,
                                      () {
                                        setState(() => _trip = trip);
                                        _amountFocus.requestFocus();
                                      },
                                    ),
                                  ),
                              ],
                            ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _amount,
                            focusNode: _amountFocus,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            textInputAction: TextInputAction.done,
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                              color: c.fg,
                            ),
                            decoration: ocrInputDecoration(c, hint: '0.00')
                                .copyWith(
                                  labelText: _excess ? '超标金额' : '金额',
                                  floatingLabelBehavior:
                                      FloatingLabelBehavior.always,
                                  filled: true,
                                  fillColor: c.bgSecondary,
                                  prefixText: '¥ ',
                                ),
                            onChanged: (_) => setState(() {}),
                            onSubmitted: (_) {
                              if (_canAdd) _finish(_AddAction.manual);
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      spacing: 8,
                      children: [
                        Expanded(
                          child: _importButton(
                            _AddAction.image,
                            Icons.image_outlined,
                            '图片识别',
                          ),
                        ),
                        Expanded(
                          child: _importButton(
                            _AddAction.scan,
                            Icons.qr_code_scanner,
                            '扫二维码',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 预填已有明细，保存时沿用原 ID。
class _EditRecordDialog extends StatefulWidget {
  final Record initial;

  const _EditRecordDialog({required this.initial});

  @override
  State<_EditRecordDialog> createState() => _EditRecordDialogState();
}

class _EditRecordDialogState extends State<_EditRecordDialog> {
  late RecordCategory _category;
  late CarTripType _carTripType;
  late final TextEditingController _amountCtrl;
  late final TextEditingController _titleCtrl;
  late final TextEditingController _subtitleCtrl;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _category = initial.category;
    _carTripType = initial.carTripType ?? CarTripType.city;
    _amountCtrl = TextEditingController(text: initial.amount.toString());
    _titleCtrl = TextEditingController(text: initial.title);
    _subtitleCtrl = TextEditingController(text: initial.subtitle);
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _titleCtrl.dispose();
    _subtitleCtrl.dispose();
    super.dispose();
  }

  void _confirm() {
    final amount = double.tryParse(_amountCtrl.text.trim()) ?? 0;
    if (!amount.isFinite || amount <= 0) return;
    final title = _titleCtrl.text.trim();
    Navigator.of(context).pop(
      Record(
        id: widget.initial.id,
        category: _category,
        title: title.isEmpty ? _category.label : title,
        subtitle: _subtitleCtrl.text.trim(),
        amount: amount,
        carTripType: _category == RecordCategory.car ? _carTripType : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AppDialog(
      title: '编辑明细',
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '选择类型',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: c.fgMuted,
              ),
            ),
            const SizedBox(height: 10),
            // 类型选择网格。
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final cat in RecordCategory.values)
                  GestureDetector(
                    onTap: () => setState(() {
                      if (_titleCtrl.text == _category.label) {
                        _titleCtrl.text = cat.label;
                      }
                      _category = cat;
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: _category == cat ? cat.base : c.bgSecondary,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _category == cat ? cat.base : c.border,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            cat.icon,
                            size: 16,
                            color: _category == cat ? Colors.white : c.fgMuted,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            cat.label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _category == cat ? Colors.white : c.fg,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _titleCtrl,
              decoration: ocrInputDecoration(c, hint: '标题'),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _subtitleCtrl,
              decoration: ocrInputDecoration(c, hint: '备注（可选）'),
              textInputAction: TextInputAction.next,
            ),
            // 用车可选市内/往返。
            if (_category == RecordCategory.car) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  for (final t in CarTripType.values) ...[
                    CarTripChip(
                      label: t.label,
                      selected: _carTripType == t,
                      onTap: () => setState(() => _carTripType = t),
                    ),
                    if (t != CarTripType.values.last) const SizedBox(width: 8),
                  ],
                ],
              ),
            ],
            const SizedBox(height: 16),
            Text(
              '金额',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: c.fgMuted,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _amountCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              autofocus: true,
              style: TextStyle(fontSize: 15, color: c.fg),
              decoration: ocrInputDecoration(c, hint: '请输入金额'),
              onSubmitted: (_) => _confirm(),
            ),
          ],
        ),
      ),
      actions: [
        appDialogButton(context),
        FilledButton(onPressed: _confirm, child: const Text('保存')),
      ],
    );
  }
}

/// 退出编辑时的用户选择：保存修改 / 丢弃修改 / 留在页面。
enum _ExitAction { save, discard, cancel }

/// 脏状态下退出编辑的确认对话框：
/// - 不保存：直接退出，修改丢弃。
/// - 取消：留在当前页继续编辑。
/// - 保存：保存修改后退出。
class _ExitConfirmDialog extends StatelessWidget {
  const _ExitConfirmDialog();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AppDialog(
      title: '保存修改？',
      content: Text(
        '当前报销单有未保存的修改，是否保存？',
        style: TextStyle(fontSize: 14, color: c.fgMuted, height: 1.5),
      ),
      actionsAlignment: MainAxisAlignment.end,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(_ExitAction.discard),
          child: Text('不保存', style: TextStyle(fontSize: 14, color: c.fgMuted)),
        ),
        appDialogButton(
          context,
          onPressed: () => Navigator.of(context).pop(_ExitAction.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ExitAction.save),
          child: const Text('保存'),
        ),
      ],
    );
  }
}
