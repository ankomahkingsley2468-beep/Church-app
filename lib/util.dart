import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December'
];
const _short = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
];
const _days = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'
];

String hashPin(String pin) =>
    sha256.convert(utf8.encode('church-app-salt:$pin')).toString();

String two(int n) => n.toString().padLeft(2, '0');

String weekdayName(DateTime d) => _days[d.weekday - 1];

String monthShort(DateTime d) => _short[d.month - 1];

String monthLabel(DateTime d) => '${_months[d.month - 1]} ${d.year}';

String fmtDate(DateTime d) => '${d.day} ${_short[d.month - 1]} ${d.year}';

String isoDate(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}';

DateTime parseDate(String s) => DateTime.tryParse(s) ?? DateTime.now();

String fmtTime(String iso) {
  final t = DateTime.tryParse(iso);
  if (t == null) return '';
  return '${two(t.hour)}:${two(t.minute)}';
}

String greeting() {
  final h = DateTime.now().hour;
  if (h < 12) return 'Good morning';
  if (h < 17) return 'Good afternoon';
  return 'Good evening';
}

String money(num v) {
  final neg = v < 0;
  final parts = v.abs().toStringAsFixed(2).split('.');
  final whole = parts[0];
  final buf = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) buf.write(',');
    buf.write(whole[i]);
  }
  return '${neg ? '-' : ''}GH₵ ${buf.toString()}.${parts[1]}';
}

/// Money text that the PDF default font can draw (no cedi sign).
String moneyPlain(num v) => money(v).replaceFirst('GH₵', 'GHS');

// ------------------------------------------------------------------ Roles

enum UserRole {
  admin('admin', 'Admin'),
  pastor('pastor', 'Pastor / Finance'),
  secretary('secretary', 'Financial Secretary'),
  usher('usher', 'Usher'),
  viewer('viewer', 'Member / Viewer');

  final String key;
  final String label;
  const UserRole(this.key, this.label);

  bool get isAdmin => this == UserRole.admin;
  bool get canEditMembers => this != UserRole.viewer;
  bool get canDeleteMembers => this == UserRole.admin;
  bool get canSeeIds => this == UserRole.admin || this == UserRole.pastor;
  bool get canTakeAttendance => this != UserRole.viewer;
  bool get canDeleteServices => this == UserRole.admin || this == UserRole.pastor;
  bool get canViewAccounts =>
      this == UserRole.admin || this == UserRole.pastor || this == UserRole.secretary;
  bool get canApproveFinance => this == UserRole.admin || this == UserRole.pastor;
  bool get canDeleteFinance => this == UserRole.admin || this == UserRole.pastor;
  bool get canSeeAllBranches => this == UserRole.admin || this == UserRole.pastor;
  bool get canViewAnalysis => this == UserRole.admin || this == UserRole.pastor;
  bool get canExport => this == UserRole.admin || this == UserRole.pastor;
  bool get canMessage => this != UserRole.viewer;
  bool get canManagePortal => this == UserRole.admin || this == UserRole.pastor;

  String get description {
    switch (this) {
      case UserRole.admin:
        return 'Full access: members, attendance, accounts, settings, PINs, backups and audit log.';
      case UserRole.pastor:
        return 'Members with ID details, attendance, accounts, analysis, exports and messages.';
      case UserRole.secretary:
        return 'Records tithes, offerings and expenses. Entries wait for the pastor to approve. No member ID numbers.';
      case UserRole.usher:
        return 'Register members, take attendance and send messages. No accounts or ID numbers.';
      case UserRole.viewer:
        return 'Read-only view of the member directory, attendance and birthdays.';
    }
  }

  static UserRole fromKey(String? raw) {
    for (final r in UserRole.values) {
      if (r.key == raw) return r;
    }
    return UserRole.viewer;
  }
}

String generateSalt([int byteLength = 16]) {
  final rng = Random.secure();
  final bytes = List<int>.generate(byteLength, (_) => rng.nextInt(256));
  return base64UrlEncode(bytes);
}

String hashPinWithSalt(String pin, String salt) =>
    sha256.convert(utf8.encode('$salt:$pin')).toString();

// -------------------------------------------------------------- Auto-lock

const String kAutoLockPref = 'auto_lock_minutes';
const List<int> kAutoLockOptions = [0, 1, 5, 15, 30];

String autoLockLabel(int minutes) {
  if (minutes <= 0) return 'Off';
  if (minutes == 1) return '1 min';
  return '$minutes min';
}

int readAutoLockMinutes(SharedPreferences prefs) {
  final raw = prefs.getInt(kAutoLockPref) ?? 5;
  return kAutoLockOptions.contains(raw) ? raw : 5;
}

// ----------------------------------------------------------------- Backup

const int kBackupReminderDays = 7;

class BackupMeta {
  final DateTime? lastBackupAt;
  final String? fileName;
  const BackupMeta({this.lastBackupAt, this.fileName});

  int? get daysAgo {
    final ts = lastBackupAt;
    if (ts == null) return null;
    final d = DateTime.now().difference(ts).inDays;
    return d < 0 ? 0 : d;
  }

  bool get isOverdue {
    final d = daysAgo;
    return d == null || d >= kBackupReminderDays;
  }
}

BackupMeta readBackupMeta(SharedPreferences prefs) {
  final iso = prefs.getString('last_backup_at');
  final file = prefs.getString('last_backup_file');
  return BackupMeta(
    lastBackupAt: iso == null ? null : DateTime.tryParse(iso),
    fileName: (file == null || file.isEmpty) ? null : file,
  );
}

Future<void> recordBackupMeta(
    SharedPreferences prefs, String fileName, DateTime at) async {
  await prefs.setString('last_backup_at', at.toIso8601String());
  await prefs.setString('last_backup_file', fileName);
}

// -------------------------------------------------------- Birthdays, verses

/// Days until the next birthday for an ISO date of birth, or null.
int? daysUntilBirthday(String? dob) {
  if (dob == null || dob.isEmpty) return null;
  final d = DateTime.tryParse(dob);
  if (d == null) return null;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  var next = DateTime(now.year, d.month, d.day);
  if (next.isBefore(today)) next = DateTime(now.year + 1, d.month, d.day);
  return next.difference(today).inDays;
}

const List<List<String>> _verses = [
  [
    'I was glad when they said unto me, Let us go into the house of the LORD.',
    'Psalm 122:1'
  ],
  [
    'Be strong and of a good courage; be not afraid, neither be thou dismayed: for the LORD thy God is with thee whithersoever thou goest.',
    'Joshua 1:9'
  ],
  ['The LORD is my shepherd; I shall not want.', 'Psalm 23:1'],
  [
    'Trust in the LORD with all thine heart; and lean not unto thine own understanding.',
    'Proverbs 3:5'
  ],
  [
    'I can do all things through Christ which strengtheneth me.',
    'Philippians 4:13'
  ],
  [
    'Enter into his gates with thanksgiving, and into his courts with praise: be thankful unto him, and bless his name.',
    'Psalm 100:4'
  ],
  [
    'For I know the thoughts that I think toward you, saith the LORD, thoughts of peace, and not of evil, to give you an expected end.',
    'Jeremiah 29:11'
  ],
];

/// A verse that changes each day: [text, reference].
List<String> verseOfDay() {
  final n = DateTime.now();
  return _verses[(n.year * 372 + n.month * 31 + n.day) % _verses.length];
}

const List<String> kDefaultDepartments = [
  'General', 'Choir', 'Youth', 'Men', 'Women', 'Children', 'Ushers', 'Elders',
];

const List<String> kLeadershipTitles = [
  'Pastor', 'Assistant Pastor', 'Elder', 'Deacon', 'Deaconess', 'Evangelist',
  'Financial Secretary', 'Treasurer', 'Secretary', 'Choir Master',
  'Youth Leader', 'Women Leader', 'Men Leader', 'Head Usher',
];
