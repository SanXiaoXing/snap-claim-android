// 数据库迁移兼容性测试（真实 SQLite，sqflite_common_ffi）：
// - 模拟 v1 / v2 老库升级到当前 schema，验证老数据（报销单 + 明细）不丢失；
// - 新增列（archived / excess_amount）自动补默认值；
// - upgradeSchema 幂等：重复执行不因列已存在而崩溃；
// - 从旧版备份合并导入时缺列自动补默认值。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:snap_claim_android/core/backup/backup_service.dart';
import 'package:snap_claim_android/core/database/database.dart';
import 'package:snap_claim_android/features/invoice/models/claim.dart';
import 'package:snap_claim_android/features/invoice/models/record.dart';
import 'package:snap_claim_android/features/invoice/models/reimbursement_policy.dart';
import 'package:snap_claim_android/features/settings/models/stats_breakdown.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Directory tmpDir;

  setUp(() async {
    tmpDir = await Directory.systemTemp.createTemp('snapclaim_migrate_');
  });

  tearDown(() async {
    // 释放 AppDatabase 单例连接，避免占用临时目录文件导致删除失败。
    await AppDatabase.instance.close();
    if (await tmpDir.exists()) {
      await tmpDir.delete(recursive: true);
    }
  });

  String claimsColumns({bool withArchived = false, bool withExcess = false}) {
    final cols = <String>[
      'id TEXT PRIMARY KEY',
      'name TEXT NOT NULL DEFAULT \'\'',
      'start_date INTEGER NOT NULL',
      'end_date INTEGER NOT NULL',
      'saved_at INTEGER NOT NULL',
      'allowance REAL NOT NULL DEFAULT 0',
      if (withArchived) 'archived INTEGER NOT NULL DEFAULT 0',
      if (withExcess) 'excess_amount REAL NOT NULL DEFAULT 0',
    ];
    return cols.join(', ');
  }

  /// 创建老版本 schema 的数据库文件并写入一条报销单 + 两条明细。
  Future<String> createOldDb({
    required int version,
    bool withArchived = false,
    bool withExcess = false,
  }) async {
    final path = '${tmpDir.path}/old_v$version.db';
    final db = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: version,
        onCreate: (db, _) async {
          await db.execute('CREATE TABLE claims (${claimsColumns(
            withArchived: withArchived,
            withExcess: withExcess,
          )})');
          await db.execute('''
            CREATE TABLE records (
              id            TEXT PRIMARY KEY,
              claim_id      TEXT NOT NULL,
              category      TEXT NOT NULL,
              title         TEXT NOT NULL DEFAULT '',
              subtitle      TEXT NOT NULL DEFAULT '',
              amount        REAL NOT NULL DEFAULT 0,
              car_trip_type TEXT,
              sort_order    INTEGER NOT NULL DEFAULT 0,
              FOREIGN KEY (claim_id) REFERENCES claims(id) ON DELETE CASCADE
            )
          ''');
        },
      ),
    );
    await db.insert('claims', {
      'id': 'c_old_1',
      'name': '老报销单',
      'start_date': DateTime(2026, 7, 1).millisecondsSinceEpoch,
      'end_date': DateTime(2026, 7, 3).millisecondsSinceEpoch,
      'saved_at': DateTime(2026, 7, 3).millisecondsSinceEpoch,
      'allowance': 200.0,
      if (withArchived) 'archived': 1,
      if (withExcess) 'excess_amount': 150.0,
    });
    await db.insert('records', {
      'id': 'r_old_1',
      'claim_id': 'c_old_1',
      'category': 'train',
      'title': '火车票',
      'subtitle': '北京-上海',
      'amount': 553.0,
      'car_trip_type': null,
      'sort_order': 0,
    });
    await db.insert('records', {
      'id': 'r_old_2',
      'claim_id': 'c_old_1',
      'category': 'highway',
      'title': '高速费',
      'subtitle': '',
      'amount': 35.0,
      'car_trip_type': null,
      'sort_order': 1,
    });
    await db.close();
    return path;
  }

  /// 用当前 AppDatabase 的建表 / 升级逻辑打开数据库（模拟 App 升级启动）。
  Future<Database> openAsCurrent(String path) {
    return databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: AppDatabase.schemaVersion,
        onCreate: (db, _) => AppDatabase.createSchema(db),
        onUpgrade: (db, oldVersion, _) => AppDatabase.upgradeSchema(db, oldVersion),
      ),
    );
  }

  test('v1 老库（无 archived / excess_amount）升级后数据保留且新列默认 0', () async {
    final path = await createOldDb(version: 1);
    final db = await openAsCurrent(path);

    final claims = await db.query('claims');
    expect(claims.length, 1);
    expect(claims.first['id'], 'c_old_1');
    expect(claims.first['name'], '老报销单');
    expect(claims.first['allowance'], 200.0);
    // 新列由迁移补默认值，老数据不丢。
    expect(claims.first['archived'], 0);
    expect(claims.first['submitted_to_finance'], 0);
    expect(claims.first['excess_amount'], 0);

    final recs = await db.query(
      'records',
      where: 'claim_id = ?',
      whereArgs: ['c_old_1'],
      orderBy: 'sort_order ASC',
    );
    expect(recs.length, 2);
    expect(recs.first['title'], '火车票');
    expect(recs.last['amount'], 35.0);
    await db.close();
  });

  test('v2 老库（有 archived 无 excess_amount）升级后 archived 保留且 excess 默认 0', () async {
    final path = await createOldDb(version: 2, withArchived: true);
    final db = await openAsCurrent(path);

    final claims = await db.query('claims');
    expect(claims.length, 1);
    // 已归档状态保留。
    expect(claims.first['archived'], 1);
    // 新增列补默认值。
    expect(claims.first['excess_amount'], 0);
    expect(claims.first['allowance'], 200.0);
    await db.close();
  });

  test('upgradeSchema 幂等：在已是最新 schema 的库上重复执行不崩溃', () async {
    final path = '${tmpDir.path}/current.db';
    final db = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: AppDatabase.schemaVersion,
        onCreate: (db, _) => AppDatabase.createSchema(db),
      ),
    );
    // 手工重复执行迁移（模拟异常中断后重试），列已存在应被幂等跳过。
    await AppDatabase.upgradeSchema(db, 1);
    await AppDatabase.upgradeSchema(db, 2);
    await AppDatabase.upgradeSchema(db, AppDatabase.schemaVersion - 1);
    expect(await db.query('claims'), isEmpty);
    await db.close();
  });

  test('从 v1 老备份合并导入：缺列补默认值，老数据完整导入', () async {
    // 让 AppDatabase.instance 的当前库也落到临时目录，便于隔离验证。
    await databaseFactory.setDatabasesPath(tmpDir.path);
    // 老备份库（v1 schema，无 archived / excess_amount 列）。
    final backupPath = await createOldDb(version: 1);

    final merged = await AppDatabase.instance.mergeClaimsFromBackup(backupPath);
    expect(merged, 1);

    // 端到端验证：通过 AppDatabase 读回合并后的报销单。
    final claims = await AppDatabase.instance.getAllClaims();
    expect(claims.length, 1);
    expect(claims.first.name, '老报销单');
    // 老备份缺列，导入后自动补默认值。
    expect(claims.first.archived, isFalse);
    expect(claims.first.excessAmount, 0);
    expect(claims.first.allowance, 200.0);
    // 明细完整导入，不丢失。
    expect(claims.first.records.length, 2);
    expect(claims.first.records.first.title, '火车票');
    expect(claims.first.records.last.amount, 35.0);
  });

  test('旧库升级后删除归档报销单：统计数据随当前数据库实际数据重算', () async {
    await databaseFactory.setDatabasesPath(tmpDir.path);
    // v2 老库：两张已归档报销单（归档 = 已报销）。
    final path = await createOldDb(version: 2, withArchived: true);
    final db = await databaseFactory.openDatabase(path);
    await db.insert('claims', {
      'id': 'c_old_2',
      'name': '第二张报销单',
      'start_date': DateTime(2026, 8, 1).millisecondsSinceEpoch,
      'end_date': DateTime(2026, 8, 2).millisecondsSinceEpoch,
      'saved_at': DateTime(2026, 8, 2).millisecondsSinceEpoch,
      'allowance': 100.0,
      'archived': 1,
    });
    await db.insert('records', {
      'id': 'r_old_3',
      'claim_id': 'c_old_2',
      'category': 'train',
      'title': '火车票2',
      'subtitle': '',
      'amount': 300.0,
      'car_trip_type': null,
      'sort_order': 0,
    });
    await db.close();

    // 复制老库为 AppDatabase 使用的数据库文件，模拟「旧库直接运行当前版本程序」。
    await File(path).copy('${tmpDir.path}/snap_claim.db');

    // AppDatabase 首次打开触发 v2 → v3 迁移，随后删除一张归档报销单。
    final before = await AppDatabase.instance.getAllClaims();
    expect(before.length, 2);
    await AppDatabase.instance.deleteClaim('c_old_1');

    // 删除后重新读取：月度统计所依赖的数据源实时反映数据库实际数据。
    final after = await AppDatabase.instance.getAllClaims();
    expect(after.length, 1);
    expect(after.first.id, 'c_old_2');
    // 剩余报销单的退补金额（月度分布统计口径）随实际数据变化。
    expect(after.first.balanceAmount, 400.0); // 火车 300 + 差补 100
  });

  test('旧版规则缺少其他类别时使用默认归属', () {
    final policy = ReimbursementPolicy.decode(
      '{"dailyAllowanceCents":7505,"groups":{"train":"advance"}}',
    );
    expect(policy.dailyAllowanceCents, 7505);
    expect(policy.groupFor(ClaimExpense.train), SettlementGroup.advance);
    expect(policy.groupFor(ClaimExpense.other), SettlementGroup.other);
  });

  test('默认规则与单据规则独立保存，并按导入模式恢复', () async {
    await databaseFactory.setDatabasesPath(tmpDir.path);
    final appDb = AppDatabase.instance;
    final standard = await appDb.loadReimbursementPolicy();
    final custom = ReimbursementPolicy(
      dailyAllowanceCents: 7505,
      groups: {
        ClaimExpense.train: SettlementGroup.advance,
        ClaimExpense.cityCar: SettlementGroup.balance,
        ClaimExpense.roundTripCar: SettlementGroup.excluded,
        ClaimExpense.hotel: SettlementGroup.other,
        ClaimExpense.other: SettlementGroup.balance,
      },
    );
    final day = DateTime(2026, 7, 5, 23, 30);
    final oldClaim = Claim.draft(date: day, policy: standard);
    final newClaim = Claim.draft(
      date: day.add(const Duration(minutes: 1)),
      policy: custom,
      records: const [
        Record(
          id: 'train',
          category: RecordCategory.train,
          title: '',
          subtitle: '',
          amount: 80,
        ),
        Record(
          id: 'city',
          category: RecordCategory.car,
          title: '',
          subtitle: '',
          amount: 30,
        ),
        Record(
          id: 'round',
          category: RecordCategory.car,
          title: '',
          subtitle: '',
          amount: 40,
          carTripType: CarTripType.roundTrip,
        ),
        Record(
          id: 'hotel',
          category: RecordCategory.hotel,
          title: '',
          subtitle: '',
          amount: 25,
        ),
        Record(
          id: 'other',
          category: RecordCategory.other,
          title: '行李寄存',
          subtitle: '',
          amount: 15,
        ),
      ],
    ).copyWith(excessAmount: 10);
    expect(custom.allowanceFor(day, DateTime(2026, 7, 7)), 225.15);
    await appDb.upsertClaim(oldClaim);
    await appDb.saveReimbursementPolicy(custom);
    await appDb.upsertClaim(newClaim);

    final backupPath = '${tmpDir.path}/policy_backup.sqlite';
    await (await appDb.database).execute('VACUUM INTO ?', [backupPath]);
    await appDb.close();
    final localDir = await Directory('${tmpDir.path}/local').create();
    await databaseFactory.setDatabasesPath(localDir.path);

    expect(await appDb.mergeClaimsFromBackup(backupPath), 2);
    expect((await appDb.loadReimbursementPolicy()).dailyAllowanceCents, 10000);
    final merged = await appDb.getAllClaims();
    expect(merged.map((claim) => claim.balanceAmount), [110.05, 100.0]);
    expect(merged.first.records.last.category, RecordCategory.other);
    expect(
      merged.first.summaryRows.firstWhere((row) => row.label == '其他金额').amount,
      25,
    );
    expect(
      merged.first.summaryRows.firstWhere((row) => row.label == '预借金额').amount,
      80,
    );
    expect(merged.first.total, 275.05);
    final breakdown = StatsBreakdown.compute(merged);
    expect(breakdown.advance.slices.single.label, '火车');
    expect(breakdown.advance.net, 80);
    expect(breakdown.other.net, 25);
    expect(breakdown.other.slices.single.label, '酒店');
    expect(breakdown.balance.net, 210.05);
    expect(breakdown.balance.slices.map((slice) => slice.label), [
      '差补',
      '市内交通',
      '其他',
    ]);

    await BackupService.instance.restore(await File(backupPath).readAsBytes());
    final restoredPolicy = await appDb.loadReimbursementPolicy();
    expect(restoredPolicy.dailyAllowanceCents, 7505);
    expect(restoredPolicy.groupFor(ClaimExpense.hotel), SettlementGroup.other);
    expect(
      restoredPolicy.groupFor(ClaimExpense.other),
      SettlementGroup.balance,
    );
    expect(
      (await appDb.getAllClaims()).first.policy.groupFor(
        ClaimExpense.roundTripCar,
      ),
      SettlementGroup.excluded,
    );
  });
}
