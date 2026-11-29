import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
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

  static Future<Database> open() async {
    if (_db != null && _db!.isOpen) return _db!;
    final path = await dbPath();
    _db = await openDatabase(
      path,
      version: 4,
      onCreate: (db, v) async {
        await _createMembers(db);
        await _createV2(db);
        await _createAudit(db);
        await _createV4(db);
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
    if (q.isEmpty) {
      return db.query('members', orderBy: 'name COLLATE NOCASE');
    }
    final like = '%$q%';
    return db.query(
      'members',
      where: 'name LIKE ? OR phone LIKE ? OR location LIKE ?',
      whereArgs: [like, like, like],
      orderBy: 'name COLLATE NOCASE',
    );
  }

  static Future<Rec?> memberById(int id) async {
    final db = await open();
    final rows = await db.query('members', where: 'id=?', whereArgs: [id]);
    return rows.isEmpty ? null : rows.first;
  }

  static Future<int> memberCount() async {
    final db = await open();
    return Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM members')) ??
        0;
  }

  static Future<void> saveMember(Rec m) async {
    final db = await open();
    final data = Map<String, Object?>.from(m);
    final isNew = data['id'] == null;
    if (isNew) {
      data.remove('id');
      data['created'] = DateTime.now().toIso8601String();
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
    return db.rawQuery('$_serviceSql ORDER BY s.date DESC, s.id DESC');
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
        'SELECT t.*, m.name AS member_name FROM transactions t LEFT JOIN members m ON m.id = t.member_id WHERE t.date >= ? AND t.date < ? ORDER BY t.date DESC, t.id DESC',
        _monthRange(month));
  }

  static Future<Map<String, double>> totals(DateTime month) async {
    final db = await open();
    final rows = await db.rawQuery(
        'SELECT type, SUM(amount) AS total FROM transactions WHERE date >= ? AND date < ? GROUP BY type',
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
      await db.insert('transactions', data);
    } else {
      await db
          .update('transactions', data, where: 'id=?', whereArgs: [data['id']]);
    }
    await audit(
        'finance',
        isNew ? 'Recorded ${data['type']}' : 'Edited ${data['type']}',
        '${data['category']} - ${((data['amount'] as num?) ?? 0).toStringAsFixed(2)} (${data['date']})');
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
        'SELECT m.id, m.name, COUNT(a.id) AS c FROM members m LEFT JOIN attendance a ON a.member_id = m.id GROUP BY m.id ORDER BY c DESC, m.name COLLATE NOCASE');
  }

  static Future<List<Rec>> membersPerMonth() async {
    final db = await open();
    return db.rawQuery(
        'SELECT substr(created, 1, 7) AS ym, COUNT(*) AS c FROM members WHERE created IS NOT NULL GROUP BY ym ORDER BY ym');
  }

  static Future<List<Rec>> cashflow() async {
    final db = await open();
    return db.rawQuery(
        'SELECT substr(date, 1, 7) AS ym, type, SUM(amount) AS total FROM transactions GROUP BY ym, type ORDER BY ym');
  }

  static Future<List<Rec>> categoryTotals(DateTime month, String type) async {
    final db = await open();
    final args = <Object?>[type, ..._monthRange(month)];
    return db.rawQuery(
        'SELECT category, SUM(amount) AS total FROM transactions WHERE type=? AND date >= ? AND date < ? GROUP BY category ORDER BY total DESC',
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
    final rows = await db.query('members',
        where: "dob IS NOT NULL AND dob != ''");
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
        "SELECT COALESCE(NULLIF(group_name, ''), 'General') AS grp, COUNT(*) AS c FROM members GROUP BY grp ORDER BY c DESC");
  }

  static Future<List<Rec>> genderCounts() async {
    final db = await open();
    return db.rawQuery(
        "SELECT COALESCE(NULLIF(gender, ''), 'Not set') AS g, COUNT(*) AS c FROM members GROUP BY g ORDER BY c DESC");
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
        "SELECT member_id, category, amount, date FROM transactions WHERE type='income' AND member_id IS NOT NULL ORDER BY date DESC, id DESC");
  }
}
