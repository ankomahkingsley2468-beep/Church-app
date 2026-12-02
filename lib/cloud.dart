import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'db.dart';

const kSchemaLink =
    'https://raw.githubusercontent.com/ankomahkingsley2468-beep/Church-app/main/supabase/schema.sql';

class CloudException implements Exception {
  final String message;
  CloudException(this.message);
  @override
  String toString() => message;
}

class CloudState {
  final bool ready; // configured, signed in and attached to a church
  final bool syncing;
  final int pending;
  final DateTime? lastOk;
  final String? error;
  const CloudState({
    this.ready = false,
    this.syncing = false,
    this.pending = 0,
    this.lastOk,
    this.error,
  });
}

final ValueNotifier<CloudState> cloudState =
    ValueNotifier<CloudState>(const CloudState());

// -------------------------------------------------------------- REST client

class CloudClient {
  final SharedPreferences prefs;
  CloudClient(this.prefs);

  String get url {
    var u = (prefs.getString('cloud_url') ?? '').trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }

  String get key => (prefs.getString('cloud_key') ?? '').trim();
  bool get configured => url.isNotEmpty && key.isNotEmpty;
  bool get signedIn => (prefs.getString('cloud_refresh') ?? '').isNotEmpty;
  bool get hasChurch => (prefs.getString('cloud_church') ?? '').isNotEmpty;
  String get email => prefs.getString('cloud_email') ?? '';

  Map<String, String> _headers({String? bearer}) => {
        'apikey': key,
        'Content-Type': 'application/json',
        if (bearer != null) 'Authorization': 'Bearer $bearer',
      };

  Future<http.Response> _send(Future<http.Response> Function() call) async {
    try {
      return await call().timeout(const Duration(seconds: 90));
    } on SocketException {
      throw CloudException('No internet connection.');
    } on TimeoutException {
      throw CloudException('The connection timed out.');
    } on http.ClientException catch (e) {
      throw CloudException('Connection problem: ${e.message}');
    }
  }

  dynamic _decode(http.Response r) {
    try {
      final text = utf8.decode(r.bodyBytes);
      return text.isEmpty ? null : jsonDecode(text);
    } catch (_) {
      return null;
    }
  }

  String _err(dynamic body, http.Response r) {
    if (body is Map) {
      for (final k in const ['message', 'msg', 'error_description', 'error']) {
        final v = body[k];
        if (v is String && v.isNotEmpty) return v;
      }
    }
    if (r.statusCode == 404) {
      return 'Not found. Check the Project URL, and that you ran the database script.';
    }
    return 'Request failed (${r.statusCode}).';
  }

  Future<void> _storeSession(Map<dynamic, dynamic> j) async {
    final access = j['access_token'];
    final refresh = j['refresh_token'];
    if (access is! String || refresh is! String) {
      throw CloudException('Sign-in did not return a session.');
    }
    final exp = (j['expires_in'] as num?)?.toInt() ?? 3600;
    await prefs.setString('cloud_access', access);
    await prefs.setString('cloud_refresh', refresh);
    await prefs.setInt('cloud_expires',
        DateTime.now().millisecondsSinceEpoch ~/ 1000 + exp - 60);
  }

  Future<void> signIn(String email, String password) async {
    final r = await _send(() => http.post(
          Uri.parse('$url/auth/v1/token?grant_type=password'),
          headers: _headers(),
          body: jsonEncode({'email': email.trim(), 'password': password}),
        ));
    final j = _decode(r);
    if (r.statusCode != 200 || j is! Map) throw CloudException(_err(j, r));
    await _storeSession(j);
    await prefs.setString('cloud_email', email.trim());
  }

  Future<void> signUp(String email, String password) async {
    final r = await _send(() => http.post(
          Uri.parse('$url/auth/v1/signup'),
          headers: _headers(),
          body: jsonEncode({'email': email.trim(), 'password': password}),
        ));
    final j = _decode(r);
    if (r.statusCode >= 400 || j is! Map) throw CloudException(_err(j, r));
    if (j['access_token'] is String) {
      await _storeSession(j);
      await prefs.setString('cloud_email', email.trim());
      return;
    }
    throw CloudException(
        'Account created, but Supabase wants the email confirmed first. In Supabase turn off "Confirm email" (Authentication, Sign In / Providers, Email), then tap Sign in.');
  }

  Future<void> _refresh() async {
    final refresh = prefs.getString('cloud_refresh') ?? '';
    final r = await _send(() => http.post(
          Uri.parse('$url/auth/v1/token?grant_type=refresh_token'),
          headers: _headers(),
          body: jsonEncode({'refresh_token': refresh}),
        ));
    final j = _decode(r);
    if (r.statusCode != 200 || j is! Map) {
      if (r.statusCode >= 400 && r.statusCode < 500) {
        throw CloudException('Your cloud session expired. Please sign in again.');
      }
      throw CloudException(_err(j, r));
    }
    await _storeSession(j);
  }

  Future<String> _token() async {
    final exp = prefs.getInt('cloud_expires') ?? 0;
    if (DateTime.now().millisecondsSinceEpoch ~/ 1000 >= exp) await _refresh();
    return prefs.getString('cloud_access') ?? '';
  }

  Future<dynamic> rpc(String fn, Map<String, dynamic> body) async {
    var token = await _token();
    Future<http.Response> post(String t) => http.post(
          Uri.parse('$url/rest/v1/rpc/$fn'),
          headers: _headers(bearer: t),
          body: jsonEncode(body),
        );
    var r = await _send(() => post(token));
    if (r.statusCode == 401) {
      await _refresh();
      token = prefs.getString('cloud_access') ?? '';
      r = await _send(() => post(token));
    }
    final j = _decode(r);
    if (r.statusCode >= 400) throw CloudException(_err(j, r));
    return j;
  }

  Future<Map<String, dynamic>?> churchInfo() async {
    final j = await rpc('church_info', {});
    if (j is Map) {
      await _saveChurch(Map<String, dynamic>.from(j));
      return Map<String, dynamic>.from(j);
    }
    return null;
  }

  Future<void> _saveChurch(Map<String, dynamic> j) async {
    await prefs.setString('cloud_church', (j['name'] ?? '').toString());
    await prefs.setString('cloud_code', (j['invite_code'] ?? '').toString());
    await prefs.setString('cloud_role', (j['role'] ?? '').toString());
  }

  Future<void> createChurch(String name) async {
    final j = await rpc('create_church', {'church_name': name});
    if (j is Map) await _saveChurch(Map<String, dynamic>.from(j));
  }

  Future<void> joinChurch(String code) async {
    final j = await rpc('join_church', {'code': code});
    if (j is Map) {
      await _saveChurch(Map<String, dynamic>.from(j));
      await churchInfo();
    }
  }

  Future<void> signOut() async {
    for (final k in const [
      'cloud_access',
      'cloud_refresh',
      'cloud_expires',
      'cloud_church',
      'cloud_code',
      'cloud_role',
      'cloud_last_seq',
      'cloud_last_ok',
    ]) {
      await prefs.remove(k);
    }
    await Db.resetSyncState();
  }
}

// ------------------------------------------------------------- Sync engine

const _fk = <String, Map<String, String>>{
  'members': {'branch_id': 'branches'},
  'departments': {'leader_id': 'members'},
  'services': {'branch_id': 'branches'},
  'attendance': {'service_id': 'services', 'member_id': 'members'},
  'transactions': {'member_id': 'members', 'branch_id': 'branches'},
};

const _skip = {'id', 'uid', 'rev', 'dirty', 'base'};

class _Item {
  final String table;
  final String uid;
  final int baseRev;
  final Map<String, Object?>? data;
  final bool deleted;
  final String json;
  _Item(this.table, this.uid, this.baseRev, this.data, this.deleted, this.json);

  Map<String, Object?> toJson() => {
        'tbl': table,
        'uid': uid,
        'base_rev': baseRev,
        'data': data,
        'deleted': deleted,
      };
}

class _Log {
  int pushed = 0;
  int pulled = 0;
  int conflicts = 0;
  int notes = 0;
}

class _Merge {
  final Map<String, Object?> data;
  final List<List<Object?>> clashes; // field, local, server
  _Merge(this.data, this.clashes);
}

class CloudSync {
  CloudSync._();
  static final CloudSync instance = CloudSync._();

  SharedPreferences? _prefs;
  Timer? _timer;
  Timer? _debounce;
  bool _running = false;
  bool _selfBump = false;
  String? _lastError;
  final Map<String, Set<String>> _columns = {};

  void start(SharedPreferences prefs) {
    _prefs = prefs;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 2), (_) => syncNow(auto: true));
    dataVersion.removeListener(_onData);
    dataVersion.addListener(_onData);
    Future<void>.delayed(const Duration(seconds: 3), () {
      syncNow(auto: true);
    });
    refreshState();
  }

  void stop() {
    _timer?.cancel();
    _debounce?.cancel();
    dataVersion.removeListener(_onData);
  }

  void _onData() {
    if (_selfBump) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 20), () => syncNow(auto: true));
    refreshState();
  }

  bool get _ready {
    final p = _prefs;
    if (p == null) return false;
    final c = CloudClient(p);
    return c.configured && c.signedIn && c.hasChurch;
  }

  Future<void> refreshState() async {
    final p = _prefs;
    if (p == null) return;
    int pending = 0;
    try {
      pending = await Db.syncPending();
    } catch (_) {}
    final ok = p.getString('cloud_last_ok');
    cloudState.value = CloudState(
      ready: _ready,
      syncing: _running,
      pending: pending,
      lastOk: ok == null ? null : DateTime.tryParse(ok),
      error: _lastError,
    );
  }

  /// Returns a short message describing what happened.
  Future<String> syncNow({bool auto = false}) async {
    final prefs = _prefs;
    if (prefs == null || !_ready) return 'Cloud sync is not set up yet.';
    if (_running) return 'A sync is already running.';
    _running = true;
    await refreshState();
    final log = _Log();
    String message;
    var ok = true;
    try {
      final client = CloudClient(prefs);
      for (var round = 0; round < 3; round++) {
        final again = await _push(client, log);
        if (!again) break;
      }
      await _pull(client, prefs, log);
      await prefs.setString('cloud_last_ok', DateTime.now().toIso8601String());
      _lastError = null;
      message = log.pushed + log.pulled + log.conflicts == 0
          ? 'Everything is up to date.'
          : 'Sent ${log.pushed}, received ${log.pulled}${log.conflicts > 0 ? ', merged ${log.conflicts} conflict(s)' : ''}.';
    } on CloudException catch (e) {
      ok = false;
      _lastError = e.message;
      message = e.message;
    } catch (e) {
      ok = false;
      _lastError = 'Sync problem: $e';
      message = _lastError!;
    } finally {
      _running = false;
    }
    final offline = message.startsWith('No internet') || message.contains('timed out');
    final quiet = auto && ok && log.pushed + log.pulled + log.conflicts == 0;
    if (!quiet && !(auto && offline)) {
      await _writeLog(auto ? 'auto' : 'manual', log, ok, message);
    }
    await refreshState();
    return message;
  }

  Future<void> _writeLog(String kind, _Log log, bool ok, String message) async {
    final db = await Db.open();
    await db.insert('sync_log', {
      'at': DateTime.now().toIso8601String(),
      'kind': kind,
      'pushed': log.pushed,
      'pulled': log.pulled,
      'conflicts': log.conflicts,
      'ok': ok ? 1 : 0,
      'message': message,
    });
    await db.execute(
        'DELETE FROM sync_log WHERE id NOT IN (SELECT id FROM sync_log ORDER BY id DESC LIMIT 100)');
  }

  // ------------------------------------------------------------- helpers

  Future<T> _applying<T>(Database db, Future<T> Function(Transaction txn) body) {
    return db.transaction((txn) async {
      await txn.update('sync_state', {'value': '1'}, where: "key = 'applying'");
      try {
        return await body(txn);
      } finally {
        await txn.update('sync_state', {'value': '0'}, where: "key = 'applying'");
      }
    });
  }

  Future<Set<String>> _cols(DatabaseExecutor ex, String table) async {
    final cached = _columns[table];
    if (cached != null) return cached;
    final rows = await ex.rawQuery('PRAGMA table_info($table)');
    final out = {for (final r in rows) r['name'] as String};
    _columns[table] = out;
    return out;
  }

  Future<String?> _uidOf(DatabaseExecutor ex, String table, int id,
      Map<String, String?> cache) async {
    final key = '$table:$id';
    if (cache.containsKey(key)) return cache[key];
    final rows =
        await ex.query(table, columns: ['uid'], where: 'id = ?', whereArgs: [id]);
    final uid = rows.isEmpty ? null : rows.first['uid'] as String?;
    cache[key] = uid;
    return uid;
  }

  Future<Map<String, Object?>> _toData(DatabaseExecutor ex, String table,
      Rec row, Map<String, String?> cache) async {
    final fks = _fk[table] ?? const <String, String>{};
    final out = <String, Object?>{};
    for (final e in row.entries) {
      final k = e.key;
      if (_skip.contains(k)) continue;
      if (table == 'members' && k == 'photo') continue; // stays on the phone
      final parent = fks[k];
      if (parent != null) {
        final v = e.value;
        out[k] = v == null ? null : await _uidOf(ex, parent, (v as num).toInt(), cache);
      } else {
        out[k] = e.value;
      }
    }
    return out;
  }

  Future<Map<String, Object?>?> _valuesFromData(
      DatabaseExecutor ex, String table, Map<String, Object?> data) async {
    final fks = _fk[table] ?? const <String, String>{};
    final cols = await _cols(ex, table);
    final out = <String, Object?>{};
    for (final e in data.entries) {
      if (!cols.contains(e.key) || _skip.contains(e.key)) continue;
      final parent = fks[e.key];
      if (parent != null) {
        final v = e.value;
        if (v == null) {
          out[e.key] = null;
          continue;
        }
        final rows = await ex.query(parent,
            columns: ['id'], where: 'uid = ?', whereArgs: [v.toString()]);
        if (rows.isEmpty) return null; // parent not here yet
        out[e.key] = rows.first['id'];
      } else {
        out[e.key] = e.value;
      }
    }
    return out;
  }

  String _canon(Map<String, Object?> m) {
    final keys = m.keys.toList()..sort();
    return jsonEncode({for (final k in keys) k: m[k]});
  }

  Map<String, Object?> _parse(Object? json) {
    if (json is! String || json.isEmpty) return {};
    try {
      final d = jsonDecode(json);
      return d is Map ? Map<String, Object?>.from(d) : {};
    } catch (_) {
      return {};
    }
  }

  bool _eq(Object? a, Object? b) {
    if (a == b) return true;
    if (a is num && b is num) return a.toDouble() == b.toDouble();
    return false;
  }

  /// Three-way merge: keep whichever side changed a field; if both changed it
  /// differently the server value wins and the clash is recorded.
  _Merge _merge(Map<String, Object?> local, Map<String, Object?> base,
      Map<String, Object?> server) {
    final out = <String, Object?>{};
    final clashes = <List<Object?>>[];
    final keys = {...local.keys, ...base.keys, ...server.keys};
    for (final k in keys) {
      final l = local[k], b = base[k], s = server[k];
      if (_eq(l, b)) {
        out[k] = s;
      } else if (_eq(s, b) || _eq(l, s)) {
        out[k] = l;
      } else {
        out[k] = s;
        clashes.add([k, l, s]);
      }
    }
    return _Merge(out, clashes);
  }

  String _label(Map<String, Object?> data, String table) {
    for (final k in const ['name', 'title', 'category']) {
      final v = data[k];
      if (v is String && v.isNotEmpty) return v;
    }
    return table;
  }

  // ---------------------------------------------------------------- push

  Future<List<_Item>> _collectDirty(Database db) async {
    final cache = <String, String?>{};
    final items = <_Item>[];
    for (final t in Db.syncTables) {
      final rows = await db.query(t, where: 'dirty = 1');
      for (final row in rows) {
        final data = await _toData(db, t, row, cache);
        items.add(_Item(t, row['uid'] as String, ((row['rev'] as num?) ?? 0).toInt(),
            data, false, _canon(data)));
      }
    }
    final stones = await db.query('sync_tombstones');
    for (final s in stones) {
      items.add(_Item(s['tbl'] as String, s['uid'] as String,
          ((s['base_rev'] as num?) ?? 0).toInt(), null, true, ''));
    }
    return items;
  }

  /// Returns true when merged conflicts left something that must be sent again.
  Future<bool> _push(CloudClient client, _Log log) async {
    final db = await Db.open();
    final items = await _collectDirty(db);
    if (items.isEmpty) return false;
    var again = false;
    for (var i = 0; i < items.length; i += 150) {
      final chunk = items.sublist(i, i + 150 > items.length ? items.length : i + 150);
      final res = await client.rpc('sync_push', {
        'items': [for (final it in chunk) it.toJson()],
      });
      if (res is! Map) throw CloudException('The server answered unexpectedly.');
      final accepted = (res['accepted'] as List? ?? const []).cast<Map>();
      final conflicts = (res['conflicts'] as List? ?? const []).cast<Map>();
      final index = {for (final it in chunk) '${it.table}|${it.uid}': it};

      await _applying(db, (txn) async {
        final cache = <String, String?>{};
        for (final a in accepted) {
          final item = index['${a['tbl']}|${a['uid']}'];
          if (item == null) continue;
          if (item.deleted) {
            await txn.delete('sync_tombstones',
                where: 'tbl = ? AND uid = ?', whereArgs: [item.table, item.uid]);
            continue;
          }
          final rows = await txn
              .query(item.table, where: 'uid = ?', whereArgs: [item.uid]);
          if (rows.isEmpty) continue;
          final now = await _toData(txn, item.table, rows.first, cache);
          await txn.update(
              item.table,
              {
                'rev': a['rev'],
                'base': item.json,
                'dirty': _canon(now) == item.json ? 0 : 1,
              },
              where: 'uid = ?',
              whereArgs: [item.uid]);
        }
        log.pushed += accepted.length;
      });

      if (conflicts.isNotEmpty) {
        log.conflicts += conflicts.length;
        final r = await _applying(db, (txn) async {
          var needMore = false;
          final cache = <String, String?>{};
          for (final c in conflicts) {
            final item = index['${c['tbl']}|${c['uid']}'];
            if (item == null) continue;
            if (await _resolveConflict(txn, item, Map<String, dynamic>.from(c), cache)) {
              needMore = true;
            }
          }
          return needMore;
        });
        if (r) again = true;
      }
    }
    return again;
  }

  Future<void> _noteConflict(Transaction txn, String table, String label,
      String field, Object? local, Object? server, String resolution) async {
    await txn.insert('sync_conflicts', {
      'at': DateTime.now().toIso8601String(),
      'tbl': table,
      'label': label,
      'field': field,
      'local_value': local?.toString() ?? '',
      'server_value': server?.toString() ?? '',
      'resolution': resolution,
    });
    await txn.execute(
        'DELETE FROM sync_conflicts WHERE id NOT IN (SELECT id FROM sync_conflicts ORDER BY id DESC LIMIT 200)');
  }

  Future<bool> _resolveConflict(Transaction txn, _Item item,
      Map<String, dynamic> c, Map<String, String?> cache) async {
    final serverRev = ((c['rev'] as num?) ?? 0).toInt();
    final serverDeleted = c['deleted'] == true;
    final serverData = c['data'] is Map
        ? Map<String, Object?>.from(c['data'] as Map)
        : <String, Object?>{};

    if (item.deleted) {
      // We deleted it here, but someone changed it meanwhile: keep their version.
      await txn.delete('sync_tombstones',
          where: 'tbl = ? AND uid = ?', whereArgs: [item.table, item.uid]);
      if (!serverDeleted) {
        await _applyRecord(txn, item.table, item.uid, serverRev, serverData, false);
        await _noteConflict(txn, item.table, _label(serverData, item.table),
            '(record)', 'deleted here', 'changed elsewhere',
            'The record was kept because someone else changed it.');
      }
      return false;
    }

    final rows =
        await txn.query(item.table, where: 'uid = ?', whereArgs: [item.uid]);
    if (rows.isEmpty) return false;
    final row = rows.first;

    if (serverDeleted) {
      // Deleted elsewhere, edited here: bring it back with our edit.
      await txn.update(item.table, {'rev': serverRev, 'base': '{}', 'dirty': 1},
          where: 'uid = ?', whereArgs: [item.uid]);
      await _noteConflict(txn, item.table, _label(item.data ?? {}, item.table),
          '(record)', 'edited here', 'deleted elsewhere',
          'Your edit was kept and the record restored.');
      return true;
    }

    final local = await _toData(txn, item.table, row, cache);
    final merged = _merge(local, _parse(row['base']), serverData);
    final serverJson = _canon(serverData);
    final needsPush = _canon(merged.data) != serverJson;
    final values = await _valuesFromData(txn, item.table, merged.data);
    final update = <String, Object?>{
      ...?values,
      'rev': serverRev,
      'base': serverJson,
      'dirty': needsPush ? 1 : 0,
    };
    await txn.update(item.table, update, where: 'uid = ?', whereArgs: [item.uid]);
    for (final x in merged.clashes) {
      await _noteConflict(txn, item.table, _label(merged.data, item.table),
          x[0] as String, x[1], x[2], 'The other phone\u2019s value was kept.');
    }
    return needsPush;
  }

  // ---------------------------------------------------------------- pull

  int _rank(String table) => Db.syncTables.indexOf(table);

  /// Returns 'inserted', 'updated', 'deleted', 'skip' or 'deferred'.
  Future<String> _applyRecord(Transaction txn, String table, String uid, int rev,
      Map<String, Object?> data, bool deleted) async {
    final rows = await txn.query(table, where: 'uid = ?', whereArgs: [uid]);
    final existing = rows.isEmpty ? null : rows.first;

    if (deleted) {
      if (existing != null && (existing['dirty'] as num?)?.toInt() != 1) {
        await txn.delete(table, where: 'uid = ?', whereArgs: [uid]);
        return 'deleted';
      }
      return 'skip';
    }
    if (existing != null) {
      final dirty = (existing['dirty'] as num?)?.toInt() == 1;
      final localRev = ((existing['rev'] as num?) ?? 0).toInt();
      if (dirty || localRev >= rev) return 'skip';
    }
    final values = await _valuesFromData(txn, table, data);
    if (values == null) return 'deferred';
    final json = _canon(data);

    if (existing != null) {
      await txn.update(table, {...values, 'rev': rev, 'base': json, 'dirty': 0},
          where: 'uid = ?', whereArgs: [uid]);
      return 'updated';
    }
    try {
      await txn.insert(
          table, {...values, 'uid': uid, 'rev': rev, 'base': json, 'dirty': 0});
      return 'inserted';
    } on DatabaseException {
      // Same natural key already exists here under another id: adopt this one.
      int n = 0;
      if (table == 'departments' && values['name'] != null) {
        n = await txn.update(table, {...values, 'uid': uid, 'rev': rev, 'base': json, 'dirty': 0},
            where: 'name = ?', whereArgs: [values['name']]);
      } else if (table == 'attendance') {
        n = await txn.update(table, {...values, 'uid': uid, 'rev': rev, 'base': json, 'dirty': 0},
            where: 'service_id = ? AND member_id = ?',
            whereArgs: [values['service_id'], values['member_id']]);
      }
      return n > 0 ? 'updated' : 'skip';
    }
  }

  Future<void> _pull(CloudClient client, SharedPreferences prefs, _Log log) async {
    final since = prefs.getInt('cloud_last_seq') ?? 0;
    var cursor = since;
    final all = <Map<String, dynamic>>[];
    for (var guard = 0; guard < 200; guard++) {
      final r = await client.rpc('sync_pull', {'since': cursor, 'lim': 500});
      if (r is! Map) throw CloudException('The server answered unexpectedly.');
      final recs = (r['records'] as List? ?? const []);
      for (final x in recs) {
        all.add(Map<String, dynamic>.from(x as Map));
      }
      cursor = ((r['max_seq'] as num?) ?? cursor).toInt();
      if (r['more'] != true || recs.isEmpty) break;
    }
    if (all.isEmpty) return;

    all.sort((a, b) {
      final ra = _rank(a['tbl'] as String), rb = _rank(b['tbl'] as String);
      if (ra != rb) return ra.compareTo(rb);
      return ((a['seq'] as num?) ?? 0).compareTo((b['seq'] as num?) ?? 0);
    });

    final db = await Db.open();
    var changed = 0;
    var pending = all.where((r) => _rank(r['tbl'] as String) >= 0).toList();
    int? minUnresolved;

    for (var pass = 0; pass < 2 && pending.isNotEmpty; pass++) {
      final deferred = <Map<String, dynamic>>[];
      for (var i = 0; i < pending.length; i += 200) {
        final chunk = pending.sublist(i, i + 200 > pending.length ? pending.length : i + 200);
        await _applying(db, (txn) async {
          for (final rec in chunk) {
            final data = rec['data'] is Map
                ? Map<String, Object?>.from(rec['data'] as Map)
                : <String, Object?>{};
            final res = await _applyRecord(txn, rec['tbl'] as String,
                rec['uid'] as String, ((rec['rev'] as num?) ?? 0).toInt(),
                data, rec['deleted'] == true);
            if (res == 'deferred') {
              deferred.add(rec);
            } else if (res != 'skip') {
              changed++;
            }
          }
        });
      }
      pending = deferred;
    }
    for (final rec in pending) {
      final seq = ((rec['seq'] as num?) ?? 0).toInt();
      if (minUnresolved == null || seq < minUnresolved) minUnresolved = seq;
    }

    final next = minUnresolved != null ? minUnresolved - 1 : cursor;
    await prefs.setInt('cloud_last_seq', next < since ? since : next);
    log.pulled += changed;
    if (changed > 0) {
      _selfBump = true;
      dataVersion.value++;
      _selfBump = false;
    }
  }
}
