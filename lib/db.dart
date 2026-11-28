import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'util.dart';

typedef Rec = Map<String, Object?>;

/// Bumped after every write so open screens can refresh themselves.
final ValueNotifier<int> dataVersion = ValueNotifier<int>(0);
void _bump() => dataVersion.value++;

class Db {
  static Database? _db;

  static Future<Database> open() async {
    if (_db != null) return _db!;
    final path = p.join(await getDatabasesPath(), 'church.db');
    _db = await openDatabase(
      path,
      version: 2,
      onCreate: (db, v) async {
        await _createMembers(db);
        await _createV2(db);
      },
      onUpgrade: (db, oldV, newV) async {
        if (oldV < 2) await _createV2(db);
      },
    );
    return _db!;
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
        created TEXT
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
    if (data['id'] == null) {
      data.remove('id');
      data['created'] = DateTime.now().toIso8601String();
      await db.insert('members', data);
    } else {
      await db.update('members', data, where: 'id=?', whereArgs: [data['id']]);
    }
    _bump();
  }

  static Future<void> deleteMember(int id) async {
    final db = await open();
    await db.delete('attendance', where: 'member_id=?', whereArgs: [id]);
    await db.delete('members', where: 'id=?', whereArgs: [id]);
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
    _bump();
    return id;
  }

  static Future<void> deleteService(int id) async {
    final db = await open();
    await db.delete('attendance', where: 'service_id=?', whereArgs: [id]);
    await db.delete('services', where: 'id=?', whereArgs: [id]);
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
    if (data['id'] == null) {
      data.remove('id');
      await db.insert('transactions', data);
    } else {
      await db
          .update('transactions', data, where: 'id=?', whereArgs: [data['id']]);
    }
    _bump();
  }

  static Future<void> deleteTransaction(int id) async {
    final db = await open();
    await db.delete('transactions', where: 'id=?', whereArgs: [id]);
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
}
