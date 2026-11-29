// 应用根组件：持有主题模式与报销单数据，装配 MaterialApp。
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/database/database.dart';
import '../core/utils/app_shortcuts.dart';
import '../core/utils/claim_reminders.dart';
import '../core/utils/entry_action.dart';
import '../core/utils/home_widgets.dart';
import '../core/utils/ocr.dart';
import '../core/utils/shared_image.dart';
import '../features/invoice/models/claim.dart';
import '../features/invoice/models/record.dart';
import '../features/invoice/models/reimbursement_policy.dart';
import '../features/invoice/pages/editor_page.dart';
import '../features/invoice/pages/main_shell.dart';
import '../features/invoice/widgets/ocr_preview_dialog.dart';
import 'theme.dart';

class SnapClaimApp extends StatefulWidget {
  const SnapClaimApp({super.key});

  @override
  State<SnapClaimApp> createState() => _SnapClaimAppState();
}

class _SnapClaimAppState extends State<SnapClaimApp>
    with WidgetsBindingObserver {
  final _navKey = GlobalKey<NavigatorState>();
  final _shellKey = GlobalKey<MainShellState>();
  StreamSubscription<List<String>>? _sharedSub;
  StreamSubscription<EntryAction>? _entrySub;
  StreamSubscription<void>? _reminderSub;
  Timer? _dateTick;
  Future<void>? _initFuture;
  int _initialTab = kTabIndexHome;

  static const _themePrefsKey = 'themeMode';

  ThemeMode _themeMode = ThemeMode.system;
  List<Claim> _claims = [];
  ReimbursementPolicy _policy = ReimbursementPolicy.standard;
  bool _loading = true;

  /// 最近一次已处理的入口 action 键，用于吞掉冷启动重复投递。
  String? _lastEntryKey;
  DateTime? _lastEntryAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SharedImageReceiver.init();
    // 先监听入口 action，再绑定桌面入口：冷启动点击回调不丢。
    // 分发统一走 _dispatchEntryAction，内部会等 _init 完成，避免内存列表尚空。
    _entrySub = EntryActionReceiver.onAction.listen((action) {
      // ignore: discarded_futures
      _dispatchEntryAction(action);
    });
    _reminderSub = ClaimReminders.onChanged.listen((_) => _reloadClaims());
    _scheduleDateTick();
    AppShortcuts.bind();
    _initFuture = _init();
    _consumePendingSharedImages();
    _consumePendingEntryActions();
    _sharedSub = SharedImageReceiver.onSharedImages.listen(_handleSharedImages);
  }

  Future<void> _init() async {
    List<Claim> claims;
    try {
      claims = await AppDatabase.instance.getAllClaims();
    } catch (e) {
      debugPrint('加载报销单失败（列表将为空）: $e');
      claims = [];
    }
    final policy = await _loadPolicy();
    var themeMode = ThemeMode.system;
    try {
      final prefs = await SharedPreferences.getInstance();
      themeMode = _themeModeFromName(prefs.getString(_themePrefsKey));
    } catch (e) {
      debugPrint('读取主题设置失败（使用跟随系统）: $e');
    }
    if (!mounted) return;
    setState(() {
      _claims = claims;
      _policy = policy;
      _themeMode = themeMode;
      _loading = false;
    });
    await AppShortcuts.refresh(claims);
    await HomeWidgets.refreshAll(claims);
    await ClaimReminders.sync();
  }

  Future<ReimbursementPolicy> _loadPolicy() async {
    try {
      return await AppDatabase.instance.loadReimbursementPolicy();
    } catch (e) {
      debugPrint('读取报销规则失败（使用默认规则）: $e');
      return ReimbursementPolicy.standard;
    }
  }

  Future<void> _savePolicy(ReimbursementPolicy policy) async {
    await AppDatabase.instance.saveReimbursementPolicy(policy);
    if (mounted) setState(() => _policy = policy);
  }

  Future<void> _reloadAfterRestore() async {
    final policy = await _loadPolicy();
    if (!mounted) return;
    setState(() => _policy = policy);
    await _reloadClaims();
  }

  void _setThemeMode(ThemeMode mode) {
    setState(() => _themeMode = mode);
    _persist(() async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_themePrefsKey, mode.name);
    }, '保存主题设置');
  }

  static ThemeMode _themeModeFromName(String? name) =>
      ThemeMode.values.asNameMap()[name] ?? ThemeMode.system;

  @override
  void dispose() {
    _entrySub?.cancel();
    _reminderSub?.cancel();
    _dateTick?.cancel();
    _sharedSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_loading) {
      _scheduleDateTick();
      // 通知快捷操作在原生接收器中直接更新 SQLite；回到前台后刷新卡片。
      _reloadClaims();
    }
  }

  void _scheduleDateTick() {
    _dateTick?.cancel();
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    _dateTick = Timer(
      tomorrow.difference(now) + const Duration(seconds: 1),
      () {
        if (!mounted) return;
        setState(() {}); // 日期变化时刷新剩余天数与卡片警告色。
        _scheduleDateTick();
      },
    );
  }

  void _afterClaimsChanged() {
    AppShortcuts.refresh(_claims);
    HomeWidgets.refreshAll(_claims);
  }

  void _saveClaim(Claim claim) {
    setState(() {
      final idx = _claims.indexWhere((e) => e.id == claim.id);
      if (idx >= 0) {
        final next = [..._claims];
        next[idx] = claim;
        _claims = next;
      } else {
        _claims = [claim, ..._claims];
      }
    });
    _afterClaimsChanged();
    _persist(() async {
      await AppDatabase.instance.upsertClaim(claim);
      await ClaimReminders.sync();
    }, '保存报销单');
  }

  void _archiveClaim(Claim claim) {
    final archived = claim.copyWith(archived: true);
    setState(() {
      final idx = _claims.indexWhere((e) => e.id == claim.id);
      if (idx >= 0) {
        final next = [..._claims];
        next[idx] = archived;
        _claims = next;
      }
    });
    _afterClaimsChanged();
    _persist(() async {
      await AppDatabase.instance.upsertClaim(archived);
      await ClaimReminders.sync();
    }, '归档报销单');
  }

  void _restoreClaim(Claim claim) {
    final restored = claim.copyWith(archived: false);
    setState(() {
      final idx = _claims.indexWhere((e) => e.id == claim.id);
      if (idx >= 0) {
        final next = [..._claims];
        next[idx] = restored;
        _claims = next;
      }
    });
    _afterClaimsChanged();
    _persist(() async {
      await AppDatabase.instance.upsertClaim(restored);
      await ClaimReminders.sync();
    }, '撤销归档');
  }

  void _deleteClaim(Claim claim) {
    setState(() {
      _claims = _claims.where((e) => e.id != claim.id).toList();
    });
    _afterClaimsChanged();
    _persist(() async {
      await AppDatabase.instance.deleteClaim(claim.id);
      await ClaimReminders.sync();
    }, '删除报销单');
  }

  Future<void> _reloadClaims() async {
    List<Claim> claims;
    try {
      claims = await AppDatabase.instance.getAllClaims();
    } catch (e) {
      debugPrint('加载报销单失败（列表将为空）: $e');
      claims = [];
    }
    if (!mounted) return;
    setState(() => _claims = claims);
    await AppShortcuts.refresh(claims);
    await HomeWidgets.refreshAll(claims);
    await ClaimReminders.sync();
  }

  void _persist(Future<void> Function() op, String what) {
    op().catchError((Object e) {
      debugPrint('$what失败（数据未写入磁盘，重启应用后可能丢失）: $e');
    });
  }

  Future<void> _consumePendingSharedImages() async {
    final paths = await SharedImageReceiver.takePending();
    if (paths.isEmpty) return;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await _handleSharedImages(paths);
  }

  Future<void> _consumePendingEntryActions() async {
    await _initFuture;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    for (final action in EntryActionReceiver.takePending()) {
      if (!mounted) return;
      await _dispatchEntryAction(action);
    }
  }

  /// 入口 action 分发：先等数据就绪，再按短窗去重，避免冷启动双投递。
  Future<void> _dispatchEntryAction(EntryAction action) async {
    await _initFuture;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;

    final key = entryActionDedupeKey(action);
    final now = DateTime.now();
    if (_lastEntryKey == key &&
        _lastEntryAt != null &&
        now.difference(_lastEntryAt!) < kEntryActionDedupeWindow) {
      return;
    }
    _lastEntryKey = key;
    _lastEntryAt = now;

    switch (action.kind) {
      case EntryActionKind.openMine:
        final shell = _shellKey.currentState;
        if (shell != null) {
          shell.selectTab(kTabIndexMine);
        } else if (mounted && _initialTab != kTabIndexMine) {
          setState(() => _initialTab = kTabIndexMine);
        }
      case EntryActionKind.newClaim:
        await _pushEditor(Claim.draft(date: DateTime.now(), policy: _policy));
      case EntryActionKind.editClaim:
        var claim = _claims.where((c) => c.id == action.claimId).firstOrNull;
        if (claim == null) {
          // 内存列表可能尚未同步（或被清空）：回源数据库再查一次。
          try {
            final all = await AppDatabase.instance.getAllClaims();
            claim = all.where((c) => c.id == action.claimId).firstOrNull;
            if (mounted) {
              setState(() => _claims = all);
              await AppShortcuts.refresh(all);
              await HomeWidgets.refreshAll(all);
            }
          } catch (e) {
            debugPrint('入口打开报销单时回源数据库失败: $e');
          }
        }
        if (claim == null) {
          await WidgetsBinding.instance.endOfFrame;
          if (!mounted || _navKey.currentContext == null) return;
          showAppSnack(_navKey.currentContext!, '报销单不存在');
          return;
        }
        await _pushEditor(claim);
    }
  }

  Future<void> _pushEditor(Claim claim) async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || _navKey.currentState == null) return;
    _navKey.currentState!.push(
      MaterialPageRoute(
        builder: (_) => EditorPage(claim: claim, onSave: _saveClaim),
      ),
    );
  }

  Future<void> _handleSharedImages(List<String> paths) async {
    await _initFuture;
    if (!mounted) return;
    final context = _navKey.currentContext;
    if (context == null) return;
    for (final path in paths) {
      if (!context.mounted) return;
      final result = await recognizeImageFile(context, path);
      if (!context.mounted) return;
      if (result == null || result.error != null) {
        showAppSnack(context, result?.error ?? '识别失败，请重试', ms: 1600);
        continue;
      }
      if (result.records.isEmpty) {
        showAppSnack(context, '未识别到票据信息，请换一张清晰的截图', ms: 1600);
        continue;
      }
      final added = await showDialog<List<Record>>(
        context: context,
        builder: (_) => OcrPreviewDialog(initial: result.records),
      );
      if (!context.mounted || added == null || added.isEmpty) continue;
      final claim = Claim.draft(
        date: DateTime.now(),
        policy: _policy,
        records: added,
      );
      _navKey.currentState?.push(
        MaterialPageRoute(
          builder: (_) => EditorPage(
            claim: claim,
            onSave: _saveClaim,
            promptSaveOnExit: true,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SnapClaim',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navKey,
      theme: buildLightTheme(),
      darkTheme: buildDarkTheme(),
      themeMode: _themeMode,
      themeAnimationDuration: const Duration(milliseconds: 300),
      themeAnimationCurve: Curves.easeOutCubic,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: _loading
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : MainShell(
              key: _shellKey,
              claims: _claims,
              onSaveClaim: _saveClaim,
              onArchiveClaim: _archiveClaim,
              onRestoreClaim: _restoreClaim,
              onDeleteClaim: _deleteClaim,
              onDataRestored: _reloadAfterRestore,
              policy: _policy,
              onSavePolicy: _savePolicy,
              themeMode: _themeMode,
              onChangeThemeMode: _setThemeMode,
              initialTab: _initialTab,
            ),
    );
  }
}
