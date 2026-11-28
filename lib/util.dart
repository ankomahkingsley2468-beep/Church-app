import 'dart:convert';

import 'package:crypto/crypto.dart';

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
