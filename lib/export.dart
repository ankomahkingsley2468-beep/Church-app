import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import 'db.dart';
import 'util.dart';

class Report {
  final String title;
  final String subtitle;
  final List<String> headers;
  final List<List<String>> rows;
  final List<String> notes;
  Report({
    required this.title,
    required this.subtitle,
    required this.headers,
    required this.rows,
    this.notes = const [],
  });
}

String _s(Object? v) => v == null ? '' : v.toString();

// ------------------------------------------------------------ Report data

Future<Report> membersReport(String church) async {
  final list = await Db.members();
  final rows = <List<String>>[];
  for (var i = 0; i < list.length; i++) {
    final m = list[i];
    rows.add([
      '${i + 1}',
      _s(m['name']),
      _s(m['phone']),
      _s(m['location']),
      _s(m['ghana_card']),
      _s(m['insurance']),
    ]);
  }
  return Report(
    title: 'Members register',
    subtitle: '$church - ${fmtDate(DateTime.now())} - ${list.length} members',
    headers: ['#', 'Name', 'Phone', 'Location', 'Ghana Card', 'NHIS'],
    rows: rows,
  );
}

Future<Report> attendanceSummaryReport(String church) async {
  final list = await Db.services();
  final rows = <List<String>>[];
  var total = 0;
  for (final s in list) {
    final d = parseDate(s['date'] as String);
    final c = ((s['cnt'] as num?) ?? 0).toInt();
    total += c;
    rows.add([fmtDate(d), weekdayName(d), _s(s['name']), '$c']);
  }
  final avg = list.isEmpty ? 0 : (total / list.length);
  return Report(
    title: 'Attendance summary',
    subtitle: '$church - ${fmtDate(DateTime.now())}',
    headers: ['Date', 'Day', 'Service', 'Present'],
    rows: rows,
    notes: [
      'Services recorded: ${list.length}',
      'Average attendance: ${avg.toStringAsFixed(1)}',
    ],
  );
}

Future<Report> memberAttendanceReport(String church) async {
  final stats = await Db.memberAttendanceStats();
  final services = (await Db.services()).length;
  final rows = <List<String>>[];
  for (var i = 0; i < stats.length; i++) {
    final c = ((stats[i]['c'] as num?) ?? 0).toInt();
    final pct = services == 0 ? '-' : '${(c * 100 / services).round()}%';
    rows.add(['${i + 1}', _s(stats[i]['name']), '$c', pct]);
  }
  return Report(
    title: 'Attendance by member',
    subtitle: '$church - ${fmtDate(DateTime.now())} - $services services',
    headers: ['#', 'Name', 'Services attended', 'Rate'],
    rows: rows,
  );
}

Future<Report> accountsReport(String church, DateTime month) async {
  final items = await Db.transactions(month);
  final totals = await Db.totals(month);
  final income = totals['income'] ?? 0.0;
  final expense = totals['expense'] ?? 0.0;
  final rows = <List<String>>[];
  for (final t in items) {
    final isIncome = t['type'] == 'income';
    final amount = ((t['amount'] as num?) ?? 0).toDouble();
    rows.add([
      fmtDate(parseDate(t['date'] as String)),
      isIncome ? 'Income' : 'Expense',
      _s(t['category']),
      _s(t['member_name']),
      _s(t['note']),
      '${isIncome ? '+' : '-'}${moneyPlain(amount)}',
      _s(t['status']).isEmpty ? 'approved' : _s(t['status']),
    ]);
  }
  return Report(
    title: 'Accounts ${monthLabel(month)}',
    subtitle: '$church - ${monthLabel(month)}',
    headers: ['Date', 'Type', 'Category', 'Member', 'Note', 'Amount', 'Status'],
    rows: rows,
    notes: [
      'Total income: ${moneyPlain(income)}',
      'Total expenses: ${moneyPlain(expense)}',
      'Balance: ${moneyPlain(income - expense)}',
      'Totals count approved entries only.',
    ],
  );
}

// ---------------------------------------------------------------- Writers

String _csvCell(String v) {
  if (v.contains(',') || v.contains('"') || v.contains('\n')) {
    return '"${v.replaceAll('"', '""')}"';
  }
  return v;
}

String _toCsv(Report r) {
  final b = StringBuffer('\uFEFF');
  b.writeln(_csvCell(r.title));
  b.writeln(_csvCell(r.subtitle));
  b.writeln();
  b.writeln(r.headers.map(_csvCell).join(','));
  for (final row in r.rows) {
    b.writeln(row.map(_csvCell).join(','));
  }
  if (r.notes.isNotEmpty) {
    b.writeln();
    for (final n in r.notes) {
      b.writeln(_csvCell(n));
    }
  }
  return b.toString();
}

String _esc(String v) => v
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

String _toDoc(Report r) {
  final b = StringBuffer();
  b.writeln(
      '<html xmlns:o="urn:schemas-microsoft-com:office:office" xmlns:w="urn:schemas-microsoft-com:office:word" xmlns="http://www.w3.org/TR/REC-html40">');
  b.writeln('<head><meta charset="utf-8"><title>${_esc(r.title)}</title>');
  b.writeln(
      '<style>body{font-family:Calibri,Arial,sans-serif}table{border-collapse:collapse;width:100%}th{background:#1E3A8A;color:#ffffff;text-align:left}td,th{border:1px solid #999999;padding:4px 6px;font-size:11pt}</style></head><body>');
  b.writeln('<h2>${_esc(r.title)}</h2><p>${_esc(r.subtitle)}</p>');
  b.writeln('<table><tr>');
  for (final h in r.headers) {
    b.write('<th>${_esc(h)}</th>');
  }
  b.writeln('</tr>');
  for (final row in r.rows) {
    b.write('<tr>');
    for (final c in row) {
      b.write('<td>${_esc(c)}</td>');
    }
    b.writeln('</tr>');
  }
  b.writeln('</table>');
  for (final n in r.notes) {
    b.writeln('<p><b>${_esc(n)}</b></p>');
  }
  b.writeln('</body></html>');
  return b.toString();
}

Future<List<int>> _toPdf(Report r) async {
  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}',
            style: pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
      ),
      build: (ctx) => [
        pw.Text(r.title,
            style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 4),
        pw.Text(r.subtitle,
            style: pw.TextStyle(fontSize: 11, color: PdfColors.grey700)),
        pw.SizedBox(height: 14),
        pw.TableHelper.fromTextArray(
          headers: r.headers,
          data: r.rows,
          headerStyle: pw.TextStyle(
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white),
          headerDecoration: pw.BoxDecoration(color: PdfColors.indigo900),
          cellStyle: pw.TextStyle(fontSize: 9),
          cellAlignment: pw.Alignment.centerLeft,
          cellPadding: const pw.EdgeInsets.all(4),
        ),
        pw.SizedBox(height: 12),
        for (final n in r.notes)
          pw.Text(n,
              style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
      ],
    ),
  );
  return doc.save();
}

/// Builds the file in the requested format ('pdf', 'csv' or 'doc') and opens
/// the phone's share sheet so it can be saved, printed or sent.
Future<void> shareReport(Report r, String format) async {
  final dir = await getTemporaryDirectory();
  final slug = r.title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
  final path = '${dir.path}/${slug}_${isoDate(DateTime.now())}.$format';
  final file = File(path);
  String mime;
  if (format == 'pdf') {
    await file.writeAsBytes(await _toPdf(r));
    mime = 'application/pdf';
  } else if (format == 'csv') {
    await file.writeAsString(_toCsv(r));
    mime = 'text/csv';
  } else {
    await file.writeAsString(_toDoc(r));
    mime = 'application/msword';
  }
  await Share.shareXFiles([XFile(path, mimeType: mime)], subject: r.title);
}

Future<Report> branchReport(String church, DateTime month) async {
  final list = await Db.branchSummary(month);
  final rows = <List<String>>[];
  var members = 0;
  var income = 0.0;
  var expense = 0.0;
  for (final r in list) {
    final inc = ((r['income'] as num?) ?? 0).toDouble();
    final exp = ((r['expense'] as num?) ?? 0).toDouble();
    members += ((r['members'] as num?) ?? 0).toInt();
    income += inc;
    expense += exp;
    rows.add([
      _s(r['name']),
      '${r['members']}',
      '${r['services']}',
      ((r['avg'] as num?) ?? 0).toStringAsFixed(0),
      moneyPlain(inc),
      moneyPlain(exp),
      moneyPlain(inc - exp),
    ]);
  }
  return Report(
    title: 'Branch summary ${monthLabel(month)}',
    subtitle: '$church - consolidated report',
    headers: ['Branch', 'Members', 'Services', 'Avg attendance', 'Income', 'Expenses', 'Balance'],
    rows: rows,
    notes: [
      'All branches: $members members',
      'Income ${moneyPlain(income)}, expenses ${moneyPlain(expense)}, balance ${moneyPlain(income - expense)}',
      'Money figures are approved entries for the month.',
    ],
  );
}
