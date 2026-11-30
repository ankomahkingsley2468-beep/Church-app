import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'db.dart';
import 'util.dart';

const _pinKeys = [
  'pin_admin',
  'pin_pastor',
  'pin_secretary',
  'pin_usher',
  'pin_viewer'
];

Future<String> _photosDir() async {
  final dir = await getApplicationDocumentsDirectory();
  return p.join(dir.path, 'photos');
}

bool _isSqlite(List<int> bytes) {
  if (bytes.length < 16) return false;
  return String.fromCharCodes(bytes.sublist(0, 16)) == 'SQLite format 3\u0000';
}

/// Builds a ZIP with the database, member photos and church settings, then
/// opens the share sheet. Returns the file name.
Future<String> createBackup(SharedPreferences prefs, UserRole role) async {
  // Make sure the database file is fully written, then read it.
  await Db.open();
  await Db.close();
  final dbFile = File(await Db.dbPath());
  final archive = Archive();
  try {
    if (await dbFile.exists()) {
      final bytes = await dbFile.readAsBytes();
      archive.addFile(ArchiveFile('church.db', bytes.length, bytes));
    }
  } finally {
    await Db.open();
  }

  final photos = Directory(await _photosDir());
  if (await photos.exists()) {
    await for (final e in photos.list(followLinks: false)) {
      if (e is File) {
        final bytes = await e.readAsBytes();
        archive.addFile(
            ArchiveFile('photos/${p.basename(e.path)}', bytes.length, bytes));
      }
    }
  }

  final pins = <String, String>{};
  for (final k in _pinKeys) {
    final v = prefs.getString(k);
    if (v != null && v.isNotEmpty) pins[k] = v;
  }
  final meta = jsonEncode({
    'format': 1,
    'church': prefs.getString('church') ?? '',
    'created': DateTime.now().toIso8601String(),
    'salt': prefs.getString('pin_salt') ?? '',
    'pins': pins,
  });
  final metaBytes = utf8.encode(meta);
  archive.addFile(ArchiveFile('meta.json', metaBytes.length, metaBytes));

  final zipBytes = ZipEncoder().encode(archive);
  if (zipBytes == null) throw const FormatException('Could not create the ZIP');

  final now = DateTime.now();
  final name =
      'church_backup_${isoDate(now)}_${two(now.hour)}${two(now.minute)}.zip';
  final tmp = await getTemporaryDirectory();
  final out = File(p.join(tmp.path, name));
  await out.writeAsBytes(zipBytes);

  await recordBackupMeta(prefs, name, now);
  await Db.audit('admin', 'Created backup', name);

  await Share.shareXFiles(
    [XFile(out.path, mimeType: 'application/zip')],
    subject: 'Church backup',
  );
  return name;
}

class RestoreInfo {
  final String church;
  final bool hasPins;
  const RestoreInfo(this.church, this.hasPins);
}

/// Replaces this phone's data with the contents of a backup ZIP.
/// With [applySettings] the church name and role PINs from the backup are
/// copied too (used when setting up a new phone).
Future<RestoreInfo> restoreBackup(File zip, SharedPreferences prefs,
    {bool applySettings = false}) async {
  final archive = ZipDecoder().decodeBytes(await zip.readAsBytes());

  List<int>? dbBytes;
  Map<String, dynamic> meta = {};
  final photoFiles = <String, List<int>>{};

  for (final f in archive.files) {
    if (!f.isFile) continue;
    final name = f.name.replaceAll('\\', '/');
    final data = f.content as List<int>;
    if (name == 'church.db') {
      dbBytes = data;
    } else if (name == 'meta.json') {
      try {
        meta = jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
      } catch (_) {}
    } else if (name.startsWith('photos/')) {
      final base = p.basename(name);
      if (base.isNotEmpty && !base.startsWith('.')) photoFiles[base] = data;
    }
  }

  if (dbBytes == null) {
    throw const FormatException('This ZIP does not contain church data');
  }
  if (!_isSqlite(dbBytes)) {
    throw const FormatException('The data inside this backup is not valid');
  }

  await Db.close();
  final dbPath = await Db.dbPath();
  await Directory(p.dirname(dbPath)).create(recursive: true);
  for (final suffix in const ['-wal', '-shm', '-journal']) {
    final side = File('$dbPath$suffix');
    if (await side.exists()) await side.delete();
  }
  await File(dbPath).writeAsBytes(dbBytes);

  final photosPath = await _photosDir();
  final photosDir = Directory(photosPath);
  if (await photosDir.exists()) await photosDir.delete(recursive: true);
  await photosDir.create(recursive: true);
  for (final e in photoFiles.entries) {
    await File(p.join(photosPath, e.key)).writeAsBytes(e.value);
  }

  // Photos are stored by full path, which differs between phones.
  final db = await Db.open();
  final rows = await db.query('members', columns: ['id', 'photo']);
  for (final r in rows) {
    final raw = r['photo'] as String?;
    if (raw == null || raw.trim().isEmpty) continue;
    final local = p.join(photosPath, p.basename(raw));
    await db.update(
      'members',
      {'photo': File(local).existsSync() ? local : null},
      where: 'id=?',
      whereArgs: [r['id']],
    );
  }

  final church = (meta['church'] as String?) ?? '';
  var hasPins = false;
  if (applySettings) {
    if (church.isNotEmpty) await prefs.setString('church', church);
    final salt = (meta['salt'] as String?) ?? '';
    final pins = meta['pins'];
    if (salt.isNotEmpty && pins is Map) {
      await prefs.setString('pin_salt', salt);
      for (final k in _pinKeys) {
        final v = pins[k];
        if (v is String && v.isNotEmpty) {
          await prefs.setString(k, v);
          if (k == 'pin_admin') hasPins = true;
        }
      }
    }
    await prefs.remove('pin');
  }

  await Db.audit('admin', 'Restored backup', p.basename(zip.path));
  dataVersion.value++;
  return RestoreInfo(church, hasPins);
}
