import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'util.dart';

typedef Rec = Map<String, Object?>;

/// Bumped after every write so open screens can refresh themselves.
final ValueNotifier<int> dataVersion = ValueNotifier<int>(0);
void _bump() => dataVersion.value++;

/// Who is signed in right now (written into the audit log).
String auditActor = 'system';

class Db {
  static Database? _db;

  /// null = all branches (consolidated view).
  static int? branchFilter;

  /// Branch that new records are saved under.
  static int currentBranch = 1;

  static String _bsql(String col, {bool hasWhere = true}) {
    final f = branchFilter;
    if (f == null) return '';
    return '${hasWhere ? ' AND' : ' WHERE'} COALESCE($col, 1) = $f';
  }

  static void applyBranchPrefs(SharedPreferences prefs, UserRole role) {
    final home = prefs.getInt('branch_home') ?? 1;
    currentBranch = home;
    if (role.canSeeAllBranches) {
      final v = prefs.getInt('branch_view') ?? 0;
      branchFilter = v == 0 ? null : v;
      if (branchFilter != null) currentBranch = branchFilter!;
    } else {
      branchFilter = home;
    }
  }

  static Future<Database> open() async {
    if (_db != null && _db!.isOpen) return _db!;
    final path = await dbPath();
    _db = await openDatabase(
      path,
      version: 6,
      onCreate: (db, v) async {
        await _createMembers(db);
        await _createV2(db);
        await _createAudit(db);
        await _createV4(db);
        await _createV5(db);
        await _createV6(db);
      },
      onUpgrade: (db, oldV, newV) async {
        if (oldV < 2) await _createV2(db);
        if (oldV < 3) {
          await db.execute('ALTER TABLE members ADD COLUMN gender TEXT');
          await db.execute('ALTER TABLE members ADD COLUMN dob TEXT');
          await db.execute('ALTER TABLE members ADD COLUMN group_name TEXT');
          await _createAudit(db);
        }
        if (oldV < 4) await _createV4(db);
        if (oldV < 5) await _createV5(db);
        if (oldV < 6) await _createV6(db);
      },
    );
    return _db!;
  }

  static Future<String> dbPath() async =>
      p.join(await getDatabasesPath(), 'church.db');

  static Future<void> close() async {
    final current = _db;
    _db = null;
    if (current != null && current.isOpen) await current.close();
  }

  static Future<void> _createV4(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS announcements(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        body TEXT,
        pinned INTEGER DEFAULT 0,
        created TEXT NOT NULL
      )''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sermons(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        speaker TEXT,
        date TEXT,
        summary TEXT,
        notes TEXT,
        video_url TEXT,
        audio_url TEXT
      )''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS events(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        date TEXT,
        time TEXT,
        location TEXT,
        details TEXT
      )''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS messages(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        to_type TEXT,
        to_value TEXT,
        title TEXT NOT NULL,
        body TEXT,
        created TEXT NOT NULL
      )''');
    await db.execute('ALTER TABLE members ADD COLUMN portal_pin TEXT');
  }

  static Future<void> _createV5(Database db) async {
    await db.execute("ALTER TABLE transactions ADD COLUMN status TEXT DEFAULT 'approved'");
    await db.execute('ALTER TABLE transactions ADD COLUMN recorded_by TEXT');
    await db.execute('ALTER TABLE transactions ADD COLUMN decided_by TEXT');
    await db.execute('ALTER TABLE transactions ADD COLUMN decided_at TEXT');
    await db.execute('ALTER TABLE transactions ADD COLUMN reject_reason TEXT');
    await db.execute('ALTER TABLE transactions ADD COLUMN branch_id INTEGER DEFAULT 1');
    await db.execute('ALTER TABLE members ADD COLUMN branch_id INTEGER DEFAULT 1');
    await db.execute('ALTER TABLE members ADD COLUMN leadership_role TEXT');
    await db.execute('ALTER TABLE services ADD COLUMN branch_id INTEGER DEFAULT 1');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS branches(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        location TEXT,
        pastor TEXT
      )''');
    await db.insert('branches', {'id': 1, 'name': 'Main Branch'},
        conflictAlgorithm: ConflictAlgorithm.ignore);
    await db.execute('''
      CREATE TABLE IF NOT EXISTS departments(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        leader_id INTEGER,
        description TEXT
      )''');
    for (final d in kDefaultDepartments) {
      await db.insert('departments', {'name': d},
          conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }

  /// Tables that are copied to the central database.
  static const syncTables = [
    'branches',
    'departments',
    'members',
    'services',
    'attendance',
    'transactions',
    'announcements',
    'sermons',
    'events',
    'messages',
  ];

  /// Adds change tracking: every synced row gets a unique id (uid), the
  /// revision last seen on the server (rev), a "needs upload" flag (dirty)
  /// and the data as last synced (base, used to merge edits safely).
  static Future<void> _createV6(Database db) async {
    await db.execute('CREATE TABLE IF NOT EXISTS sync_state(key TEXT PRIMARY KEY, value TEXT)');
    await db.execute("INSERT OR IGNORE INTO sync_state(key, value) VALUES('applying', '0')");
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_tombstones(
        tbl TEXT NOT NULL,
        uid TEXT NOT NULL,
        base_rev INTEGER,
        created TEXT,
        PRIMARY KEY(tbl, uid)
      )''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_log(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        at TEXT NOT NULL,
        kind TEXT,
        pushed INTEGER DEFAULT 0,
        pulled INTEGER DEFAULT 0,
        conflicts INTEGER DEFAULT 0,
        ok INTEGER DEFAULT 1,
        message TEXT
      )''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_conflicts(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        at TEXT NOT NULL,
        tbl TEXT,
        label TEXT,
        field TEXT,
        local_value TEXT,
        server_value TEXT,
        resolution TEXT
      )''');
    for (final t in syncTables) {
      await db.execute('ALTER TABLE $t ADD COLUMN uid TEXT');
      await db.execute('ALTER TABLE $t ADD COLUMN rev INTEGER DEFAULT 0');
      await db.execute('ALTER TABLE $t ADD COLUMN dirty INTEGER DEFAULT 1');
      await db.execute('ALTER TABLE $t ADD COLUMN base TEXT');
      await db.execute('UPDATE $t SET uid = lower(hex(randomblob(16))) WHERE uid IS NULL');
      await db.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_${t}_uid ON $t(uid)');
      await db.execute(
          'CREATE TRIGGER IF NOT EXISTS trg_${t}_ai AFTER INSERT ON $t WHEN NEW.uid IS NULL BEGIN UPDATE $t SET uid = lower(hex(randomblob(16))) WHERE id = NEW.id; END');
      await db.execute(
          "CREATE TRIGGER IF NOT EXISTS trg_${t}_au AFTER UPDATE ON $t WHEN (SELECT value FROM sync_state WHERE key='applying') IS NOT '1' AND NEW.dirty = OLD.dirty AND NEW.rev = OLD.rev BEGIN UPDATE $t SET dirty = 1 WHERE id = NEW.id; END");
      await db.execute(
          "CREATE TRIGGER IF NOT EXISTS trg_${t}_ad AFTER DELETE ON $t WHEN OLD.rev > 0 AND (SELECT value FROM sync_state WHERE key='applying') IS NOT '1' BEGIN INSERT OR REPLACE INTO sync_tombstones(tbl, uid, base_rev, created) VALUES ('$t', OLD.uid, OLD.rev, datetime('now')); END");
    }
    // Every phone starts with the same main branch and default departments,
    // so they must share the same ids.
    await db.execute("UPDATE branches SET uid = 'branch-main' WHERE id = 1");
    for (final d in kDefaultDepartments) {
      await db.execute('UPDATE departments SET uid = ? WHERE name = ?',
          ['dept-${d.toLowerCase().replaceAll(' ', '-')}', d]);
    }
  }

  static Future<int> syncPending() async {
    final db = await open();
    var n = 0;
    for (final t in syncTables) {
      n += Sqflite.firstIntValue(
              await db.rawQuery('SELECT COUNT(*) FROM $t WHERE dirty = 1')) ??
          0;
    }
    n += Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM sync_tombstones')) ??
        0;
    return n;
  }

  /// Used when a phone is connected to a different cloud account: every
  /// record is treated as new again so it uploads to the new church.
  static Future<void> resetSyncState() async {
    final db = await open();
    for (final t in syncTables) {
      await db.execute('UPDATE $t SET rev = 0, base = NULL, dirty = 1');
    }
    await db.execute('DELETE FROM sync_tombstones');
  }

  static Future<List<Rec>> syncLogs() async {
    final db = await open();
    return db.query('sync_log', orderBy: 'id DESC', limit: 40);
  }

  static Future<List<Rec>> syncConflicts() async {
    final db = await open();
    return db.query('sync_conflicts', orderBy: 'id DESC', limit: 40);
  }

  static Future<void> _createAudit(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS audit_log(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        actor TEXT NOT NULL,
        category TEXT NOT NULL,
        action TEXT NOT NULL,
        detail TEXT,
        created TEXT NOT NULL
      )''');
  }

  static Future<void> _createMembers(Database db) async {
    await db.execute('''
      CREATE TABLE members(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        phone TEXT,
        location TEXT,
        ghana_card TEXT,
        insurance TEXT,
        bio TEXT,
        photo TEXT,
        created TEXT,
        gender TEXT,
        dob TEXT,
        group_name TEXT
      )''');
  }

  static Future<void> _createV2(Database db) async {
    await db.execute('''
      CREATE TABLE services(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        date TEXT NOT NULL,
        created TEXT
      )''');
    await db.execute('''
      CREATE TABLE attendance(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        service_id INTEGER NOT NULL,
        member_id INTEGER NOT NULL,
        time TEXT,
        UNIQUE(service_id, member_id)
      )''');
    await db.execute('''
      CREATE TABLE transactions(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        type TEXT NOT NULL,
        category TEXT,
        amount REAL NOT NULL,
        date TEXT NOT NULL,
        note TEXT,
        member_id INTEGER
      )''');
  }

  // ---------------------------------------------------------------- members

  static Future<List<Rec>> members([String q = '']) async {
    final db = await open();
    final where = <String>[];
    final args = <Object?>[];
    if (q.isNotEmpty) {
      where.add('(name LIKE ? OR phone LIKE ? OR location LIKE ?)');
      final like = '%$q%';
      args.addAll([like, like, like]);
    }
    final f = branchFilter;
    if (f != null) where.add('COALESCE(branch_id, 1) = $f');
    return db.query('members',
        where: where.isEmpty ? null : where.join(' AND '),
        whereArgs: args.isEmpty ? null : args,
        orderBy: 'name COLLATE NOCASE');
  }

  static Future<Rec?> memberById(int id) async {
    final db = await open();
    final rows = await db.query('members', where: 'id=?', whereArgs: [id]);
    return rows.isEmpty ? null : rows.first;
  }

  static Future<int> memberCount() async {
    final db = await open();
    return Sqflite.firstIntValue(await db.rawQuery(
            'SELECT COUNT(*) FROM members${_bsql('branch_id', hasWhere: false)}')) ??
        0;
  }

  static Future<void> saveMember(Rec m) async {
    final db = await open();
    final data = Map<String, Object?>.from(m);
    final isNew = data['id'] == null;
    if (isNew) {
      data.remove('id');
      data['created'] = DateTime.now().toIso8601String();
      data['branch_id'] ??= currentBranch;
      await db.insert('members', data);
    } else {
      await db.update('members', data, where: 'id=?', whereArgs: [data['id']]);
    }
    await audit('members', isNew ? 'Added member' : 'Edited member',
        (data['name'] ?? '').toString());
    _bump();
  }

  static Future<void> deleteMember(int id) async {
    final db = await open();
    final old = await memberById(id);
    await db.delete('attendance', where: 'member_id=?', whereArgs: [id]);
    await db.delete('members', where: 'id=?', whereArgs: [id]);
    await audit('members', 'Deleted member', (old?['name'] ?? '#$id').toString());
    _bump();
  }

  static Future<int> memberAttendanceCount(int memberId) async {
    final db = await open();
    return Sqflite.firstIntValue(await db.rawQuery(
            'SELECT COUNT(*) FROM attendance WHERE member_id=?', [memberId])) ??
        0;
  }

  // --------------------------------------------------------------- services

  static const _serviceSql =
      'SELECT s.*, (SELECT COUNT(*) FROM attendance a WHERE a.service_id = s.id) AS cnt FROM services s';

  static Future<List<Rec>> services() async {
    final db = await open();
    return db.rawQuery(
        '$_serviceSql${_bsql('s.branch_id', hasWhere: false)} ORDER BY s.date DESC, s.id DESC');
  }

  static Future<Rec?> serviceById(int id) async {
    final db = await open();
    final rows = await db.rawQuery('$_serviceSql WHERE s.id=?', [id]);
    return rows.isEmpty ? null : rows.first;
  }

  static Future<int> createService(String name, String date) async {
    final db = await open();
    final id = await db.insert('services', {
      'name': name,
      'date': date,
      'created': DateTime.now().toIso8601String(),
      'branch_id': currentBranch,
    });
    await audit('attendance', 'Started service', '$name ($date)');
    _bump();
    return id;
  }

  static Future<void> deleteService(int id) async {
    final db = await open();
    final old = await serviceById(id);
    await db.delete('attendance', where: 'service_id=?', whereArgs: [id]);
    await db.delete('services', where: 'id=?', whereArgs: [id]);
    await audit('attendance', 'Deleted service',
        '${old?['name'] ?? '#$id'} (${old?['date'] ?? ''})');
    _bump();
  }

  // ------------------------------------------------------------- attendance

  static Future<List<Rec>> attendees(int serviceId) async {
    final db = await open();
    return db.rawQuery(
        'SELECT m.*, a.time AS at_time FROM attendance a JOIN members m ON m.id = a.member_id WHERE a.service_id=? ORDER BY a.id DESC',
        [serviceId]);
  }

  static Future<Set<int>> presentIds(int serviceId) async {
    final db = await open();
    final rows = await db.query('attendance',
        columns: ['member_id'],
        where: 'service_id=?',
        whereArgs: [serviceId]);
    return rows.map((r) => r['member_id'] as int).toSet();
  }

  /// Returns true if newly marked, false if the member was already present.
  static Future<bool> markPresent(int serviceId, int memberId) async {
    final db = await open();
    final exists = await db.query('attendance',
        where: 'service_id=? AND member_id=?', whereArgs: [serviceId, memberId]);
    if (exists.isNotEmpty) return false;
    await db.insert('attendance', {
      'service_id': serviceId,
      'member_id': memberId,
      'time': DateTime.now().toIso8601String(),
    });
    _bump();
    return true;
  }

  static Future<void> unmark(int serviceId, int memberId) async {
    final db = await open();
    await db.delete('attendance',
        where: 'service_id=? AND member_id=?', whereArgs: [serviceId, memberId]);
    _bump();
  }

  // ----------------------------------------------------------- transactions

  static List<String> _monthRange(DateTime m) {
    final start = DateTime(m.year, m.month, 1);
    final next = DateTime(m.year, m.month + 1, 1);
    return [isoDate(start), isoDate(next)];
  }

  static Future<List<Rec>> transactions(DateTime month) async {
    final db = await open();
    return db.rawQuery(
        'SELECT t.*, m.name AS member_name FROM transactions t LEFT JOIN members m ON m.id = t.member_id WHERE t.date >= ? AND t.date < ?${_bsql('t.branch_id')} ORDER BY t.date DESC, t.id DESC',
        _monthRange(month));
  }

  static Future<Map<String, double>> totals(DateTime month) async {
    final db = await open();
    final rows = await db.rawQuery(
        "SELECT type, SUM(amount) AS total FROM transactions WHERE date >= ? AND date < ? AND COALESCE(status,'approved')='approved'${_bsql('branch_id')} GROUP BY type",
        _monthRange(month));
    final out = <String, double>{'income': 0.0, 'expense': 0.0};
    for (final r in rows) {
      out[r['type'] as String] = ((r['total'] as num?) ?? 0).toDouble();
    }
    return out;
  }

  static Future<void> saveTransaction(Rec t) async {
    final db = await open();
    final data = Map<String, Object?>.from(t);
    final isNew = data['id'] == null;
    if (isNew) {
      data.remove('id');
      data['branch_id'] ??= currentBranch;
      data['recorded_by'] = auditActor;
      data['status'] ??= 'approved';
      await db.insert('transactions', data);
    } else {
      await db
          .update('transactions', data, where: 'id=?', whereArgs: [data['id']]);
    }
    await audit(
        'finance',
        isNew ? 'Recorded ${data['type']}' : 'Edited ${data['type']}',
        '${data['category']} - ${((data['amount'] as num?) ?? 0).toStringAsFixed(2)} (${data['date']}) [${data['status']}]');
    _bump();
  }

  static Future<void> deleteTransaction(int id) async {
    final db = await open();
    final rows =
        await db.query('transactions', where: 'id=?', whereArgs: [id]);
    await db.delete('transactions', where: 'id=?', whereArgs: [id]);
    if (rows.isNotEmpty) {
      final t = rows.first;
      await audit(
          'finance',
          'Deleted ${t['type']}',
          '${t['category']} - ${((t['amount'] as num?) ?? 0).toStringAsFixed(2)}');
    } else {
      await audit('finance', 'Deleted transaction', '#$id');
    }
    _bump();
  }

  // --------------------------------------------------------------- analysis

  static Future<List<Rec>> memberAttendanceStats() async {
    final db = await open();
    return db.rawQuery(
        'SELECT m.id, m.name, COUNT(a.id) AS c FROM members m LEFT JOIN attendance a ON a.member_id = m.id${_bsql('m.branch_id', hasWhere: false)} GROUP BY m.id ORDER BY c DESC, m.name COLLATE NOCASE');
  }

  static Future<List<Rec>> membersPerMonth() async {
    final db = await open();
    return db.rawQuery(
        "SELECT substr(created, 1, 7) AS ym, COUNT(*) AS c FROM members WHERE created IS NOT NULL${_bsql('branch_id')} GROUP BY ym ORDER BY ym");
  }

  static Future<List<Rec>> cashflow() async {
    final db = await open();
    return db.rawQuery(
        "SELECT substr(date, 1, 7) AS ym, type, SUM(amount) AS total FROM transactions WHERE COALESCE(status,'approved')='approved'${_bsql('branch_id')} GROUP BY ym, type ORDER BY ym");
  }

  static Future<List<Rec>> categoryTotals(DateTime month, String type) async {
    final db = await open();
    final args = <Object?>[type, ..._monthRange(month)];
    return db.rawQuery(
        "SELECT category, SUM(amount) AS total FROM transactions WHERE type=? AND date >= ? AND date < ? AND COALESCE(status,'approved')='approved'${_bsql('branch_id')} GROUP BY category ORDER BY total DESC",
        args);
  }

  // ------------------------------------------------------------------ audit

  static Future<void> audit(String category, String action,
      [String detail = '']) async {
    final db = await open();
    await db.insert('audit_log', {
      'actor': auditActor,
      'category': category,
      'action': action,
      'detail': detail,
      'created': DateTime.now().toIso8601String(),
    });
  }

  static Future<List<Rec>> auditLogs({String category = 'all'}) async {
    final db = await open();
    if (category == 'all') {
      return db.query('audit_log', orderBy: 'created DESC, id DESC', limit: 500);
    }
    return db.query('audit_log',
        where: 'category=?',
        whereArgs: [category],
        orderBy: 'created DESC, id DESC',
        limit: 500);
  }

  // --------------------------------------------------- birthdays and groups

  /// Members whose birthday falls within [withinDays], soonest first.
  static Future<List<Rec>> birthdays(int withinDays) async {
    final db = await open();
    final f = branchFilter;
    final rows = await db.query('members',
        where:
            "dob IS NOT NULL AND dob != ''${f == null ? '' : ' AND COALESCE(branch_id, 1) = $f'}");
    final out = <Rec>[];
    for (final r in rows) {
      final days = daysUntilBirthday(r['dob'] as String?);
      if (days != null && days <= withinDays) {
        final m = Map<String, Object?>.from(r);
        m['days'] = days;
        out.add(m);
      }
    }
    out.sort((a, b) => (a['days'] as int).compareTo(b['days'] as int));
    return out;
  }

  static Future<List<Rec>> memberGroups() async {
    final db = await open();
    return db.rawQuery(
        "SELECT COALESCE(NULLIF(group_name, ''), 'General') AS grp, COUNT(*) AS c FROM members${_bsql('branch_id', hasWhere: false)} GROUP BY grp ORDER BY c DESC");
  }

  static Future<List<Rec>> genderCounts() async {
    final db = await open();
    return db.rawQuery(
        "SELECT COALESCE(NULLIF(gender, ''), 'Not set') AS g, COUNT(*) AS c FROM members${_bsql('branch_id', hasWhere: false)} GROUP BY g ORDER BY c DESC");
  }

  // ---------------------------------------------------------- member portal

  static const contentTables = {'announcements', 'sermons', 'events', 'messages'};
  static const _contentOrder = {
    'announcements': 'pinned DESC, created DESC, id DESC',
    'sermons': 'date DESC, id DESC',
    'events': 'date ASC, id ASC',
    'messages': 'created DESC, id DESC',
  };

  static Future<List<Rec>> contentList(String table) async {
    if (!contentTables.contains(table)) throw ArgumentError(table);
    final db = await open();
    return db.query(table, orderBy: _contentOrder[table]);
  }

  static Future<void> contentSave(String table, Rec r) async {
    if (!contentTables.contains(table)) throw ArgumentError(table);
    final db = await open();
    final data = Map<String, Object?>.from(r);
    final isNew = data['id'] == null;
    if (isNew) {
      data.remove('id');
      if (table == 'announcements' || table == 'messages') {
        data['created'] = DateTime.now().toIso8601String();
      }
      await db.insert(table, data);
    } else {
      await db.update(table, data, where: 'id=?', whereArgs: [data['id']]);
    }
    await audit('portal', isNew ? 'Added to $table' : 'Edited in $table',
        (data['title'] ?? '').toString());
    _bump();
  }

  static Future<void> contentDelete(String table, int id) async {
    if (!contentTables.contains(table)) throw ArgumentError(table);
    final db = await open();
    await db.delete(table, where: 'id=?', whereArgs: [id]);
    await audit('portal', 'Deleted from $table', '#$id');
    _bump();
  }

  static String _newPin() => (1000 + Random.secure().nextInt(9000)).toString();

  /// Gives every member a 4-digit portal PIN if they do not have one yet.
  static Future<void> ensurePortalPins() async {
    final db = await open();
    final rows = await db.query('members', columns: ['id', 'portal_pin']);
    for (final r in rows) {
      final pin = r['portal_pin'] as String?;
      if (pin == null || pin.isEmpty) {
        await db.update('members', {'portal_pin': _newPin()},
            where: 'id=?', whereArgs: [r['id']]);
      }
    }
  }

  static Future<String> resetPortalPin(int memberId) async {
    final db = await open();
    final pin = _newPin();
    await db.update('members', {'portal_pin': pin},
        where: 'id=?', whereArgs: [memberId]);
    await audit('portal', 'Reset member PIN', '#$memberId');
    _bump();
    return pin;
  }

  static Future<List<Rec>> allAttendanceRows() async {
    final db = await open();
    return db.rawQuery(
        'SELECT a.member_id AS member_id, s.name AS name, s.date AS date FROM attendance a JOIN services s ON s.id = a.service_id ORDER BY s.date DESC, a.id DESC');
  }

  static Future<List<Rec>> allGivingRows() async {
    final db = await open();
    return db.rawQuery(
        "SELECT member_id, category, amount, date FROM transactions WHERE type='income' AND member_id IS NOT NULL AND COALESCE(status,'approved')='approved' ORDER BY date DESC, id DESC");
  }

  // ------------------------------------------------- finance approvals

  static Future<void> decideTransaction(int id, bool approve,
      {String reason = ''}) async {
    final db = await open();
    await db.update(
        'transactions',
        {
          'status': approve ? 'approved' : 'rejected',
          'decided_by': auditActor,
          'decided_at': DateTime.now().toIso8601String(),
          'reject_reason': approve ? null : reason,
        },
        where: 'id=?',
        whereArgs: [id]);
    await audit('finance', approve ? 'Approved entry' : 'Rejected entry',
        '#$id${reason.isEmpty ? '' : ' - $reason'}');
    _bump();
  }

  static Future<int> pendingCount() async {
    final db = await open();
    return Sqflite.firstIntValue(await db.rawQuery(
            "SELECT COUNT(*) FROM transactions WHERE status='pending'${_bsql('branch_id')}")) ??
        0;
  }

  static Future<List<Rec>> pendingTransactions() async {
    final db = await open();
    return db.rawQuery(
        "SELECT t.*, m.name AS member_name FROM transactions t LEFT JOIN members m ON m.id = t.member_id WHERE t.status='pending'${_bsql('t.branch_id')} ORDER BY t.date DESC, t.id DESC");
  }

  // ----------------------------------------- departments and leadership

  static Future<List<Rec>> departments() async {
    final db = await open();
    return db.rawQuery(
        "SELECT d.*, m.name AS leader_name, (SELECT COUNT(*) FROM members x WHERE COALESCE(NULLIF(x.group_name, ''), 'General') = d.name) AS cnt FROM departments d LEFT JOIN members m ON m.id = d.leader_id ORDER BY d.name COLLATE NOCASE");
  }

  static Future<void> saveDepartment(Rec r) async {
    final db = await open();
    final data = Map<String, Object?>.from(r);
    final isNew = data['id'] == null;
    if (isNew) {
      data.remove('id');
      await db.insert('departments', data,
          conflictAlgorithm: ConflictAlgorithm.ignore);
    } else {
      final old = await db
          .query('departments', where: 'id=?', whereArgs: [data['id']]);
      await db.update('departments', data, where: 'id=?', whereArgs: [data['id']]);
      if (old.isNotEmpty && old.first['name'] != data['name']) {
        await db.update('members', {'group_name': data['name']},
            where: 'group_name=?', whereArgs: [old.first['name']]);
      }
    }
    await audit('members', isNew ? 'Added department' : 'Edited department',
        (data['name'] ?? '').toString());
    _bump();
  }

  static Future<void> deleteDepartment(int id) async {
    final db = await open();
    await db.delete('departments', where: 'id=?', whereArgs: [id]);
    await audit('members', 'Deleted department', '#$id');
    _bump();
  }

  static Future<List<Rec>> leaders() async {
    final db = await open();
    return db.rawQuery(
        "SELECT * FROM members WHERE leadership_role IS NOT NULL AND leadership_role != ''${_bsql('branch_id')} ORDER BY name COLLATE NOCASE");
  }

  // ----------------------------------------------------------- branches

  static Future<List<Rec>> branches() async {
    final db = await open();
    return db.query('branches', orderBy: 'id');
  }

  static Future<void> saveBranch(Rec r) async {
    final db = await open();
    final data = Map<String, Object?>.from(r);
    final isNew = data['id'] == null;
    if (isNew) {
      data.remove('id');
      await db.insert('branches', data);
    } else {
      await db.update('branches', data, where: 'id=?', whereArgs: [data['id']]);
    }
    await audit('admin', isNew ? 'Added branch' : 'Edited branch',
        (data['name'] ?? '').toString());
    _bump();
  }

  /// Returns an error message, or null when the branch was deleted.
  static Future<String?> deleteBranch(int id) async {
    if (id == 1) return 'The main branch cannot be deleted.';
    final db = await open();
    var used = 0;
    for (final t in const ['members', 'services', 'transactions']) {
      used += Sqflite.firstIntValue(await db
              .rawQuery('SELECT COUNT(*) FROM $t WHERE branch_id=?', [id])) ??
          0;
    }
    if (used > 0) return 'This branch already has records, so it cannot be deleted.';
    await db.delete('branches', where: 'id=?', whereArgs: [id]);
    await audit('admin', 'Deleted branch', '#$id');
    _bump();
    return null;
  }

  static Future<List<Rec>> branchSummary(DateTime month) async {
    final db = await open();
    final range = _monthRange(month);
    final out = <Rec>[];
    for (final b in await branches()) {
      final id = b['id'] as int;
      final members = Sqflite.firstIntValue(await db.rawQuery(
              'SELECT COUNT(*) FROM members WHERE COALESCE(branch_id,1)=?', [id])) ??
          0;
      final svc = await db.rawQuery(
          'SELECT COUNT(DISTINCT s.id) AS n, COUNT(a.id) AS present FROM services s LEFT JOIN attendance a ON a.service_id = s.id WHERE COALESCE(s.branch_id,1)=?',
          [id]);
      final n = ((svc.first['n'] as num?) ?? 0).toInt();
      final present = ((svc.first['present'] as num?) ?? 0).toInt();
      final money = await db.rawQuery(
          "SELECT type, SUM(amount) AS total FROM transactions WHERE COALESCE(status,'approved')='approved' AND COALESCE(branch_id,1)=? AND date >= ? AND date < ? GROUP BY type",
          [id, range[0], range[1]]);
      var income = 0.0;
      var expense = 0.0;
      for (final r in money) {
        final v = ((r['total'] as num?) ?? 0).toDouble();
        if (r['type'] == 'income') {
          income = v;
        } else {
          expense = v;
        }
      }
      out.add({
        'id': id,
        'name': b['name'],
        'location': b['location'],
        'members': members,
        'services': n,
        'avg': n == 0 ? 0.0 : present / n,
        'income': income,
        'expense': expense,
      });
    }
    return out;
  }
}
