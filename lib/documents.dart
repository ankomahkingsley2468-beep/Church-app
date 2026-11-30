import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import 'db.dart';
import 'util.dart';

final _navy = PdfColor.fromHex('#1E3A8A');
final _gold = PdfColor.fromHex('#F5B301');

String _s(Object? v) => v == null ? '' : v.toString();

Future<void> _sharePdf(pw.Document doc, String fileName) async {
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/$fileName');
  await file.writeAsBytes(await doc.save());
  await Share.shareXFiles([XFile(file.path, mimeType: 'application/pdf')],
      subject: fileName);
}

String _slug(String v) {
  final out = v.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
  return out.isEmpty ? 'file' : out;
}

// ---------------------------------------------------------------- Receipts

String receiptNo(int id) => 'R-${id.toString().padLeft(5, '0')}';

pw.Widget _line(String label, String value) {
  if (value.isEmpty) return pw.SizedBox();
  return pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 4),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(
            width: 105,
            child: pw.Text(label,
                style: pw.TextStyle(fontSize: 10.5, color: PdfColors.grey700))),
        pw.Expanded(
            child: pw.Text(value,
                style: pw.TextStyle(fontSize: 11.5, fontWeight: pw.FontWeight.bold))),
      ],
    ),
  );
}

/// Receipt for an income entry, payment voucher for an expense.
Future<void> shareReceipt(String church, Rec t) async {
  final id = (t['id'] as num?)?.toInt() ?? 0;
  final isIncome = t['type'] == 'income';
  final amount = ((t['amount'] as num?) ?? 0).toDouble();
  final d = parseDate(_s(t['date']));
  final who = _s(t['member_name']);
  final decided = _s(t['decided_at']);

  final doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a5,
      margin: const pw.EdgeInsets.all(28),
      build: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.symmetric(vertical: 14, horizontal: 12),
            decoration: pw.BoxDecoration(
              color: _navy,
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Column(
              children: [
                pw.Text(church,
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(
                        color: PdfColors.white,
                        fontSize: 18,
                        fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 3),
                pw.Text(isIncome ? 'OFFICIAL RECEIPT' : 'PAYMENT VOUCHER',
                    style: pw.TextStyle(
                        color: _gold, fontSize: 11, fontWeight: pw.FontWeight.bold)),
              ],
            ),
          ),
          pw.SizedBox(height: 16),
          _line('Number', receiptNo(id)),
          _line('Date', '${weekdayName(d)}, ${fmtDate(d)}'),
          _line(isIncome ? 'Received from' : 'Paid for',
              isIncome ? (who.isEmpty ? 'Church member / visitor' : who) : _s(t['category'])),
          if (isIncome) _line('Category', _s(t['category'])),
          _line('Note', _s(t['note'])),
          _line('Recorded by', _s(t['recorded_by'])),
          _line('Approved by',
              decided.isEmpty ? _s(t['decided_by']) : '${_s(t['decided_by'])} (${fmtDate(parseDate(decided))})'),
          pw.SizedBox(height: 14),
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.all(12),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: _navy, width: 1.5),
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('AMOUNT',
                    style: pw.TextStyle(
                        fontSize: 11, fontWeight: pw.FontWeight.bold, color: _navy)),
                pw.Text(moneyPlain(amount),
                    style: pw.TextStyle(
                        fontSize: 20, fontWeight: pw.FontWeight.bold, color: _navy)),
              ],
            ),
          ),
          pw.Spacer(),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              for (final label in const ['Received by', 'Authorised by'])
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Container(width: 110, height: 1, color: PdfColors.grey600),
                    pw.SizedBox(height: 3),
                    pw.Text(label,
                        style: pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                  ],
                ),
            ],
          ),
          pw.SizedBox(height: 10),
          pw.Center(
            child: pw.Text(
                isIncome ? 'Thank you. God bless you.' : 'Approved church expenditure.',
                style: pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
          ),
        ],
      ),
    ),
  );
  await _sharePdf(doc, '${isIncome ? 'receipt' : 'voucher'}_${receiptNo(id)}.pdf');
}

// ---------------------------------------------------------------- ID cards

final double _cardW = 85.6 * PdfPageFormat.mm;
final double _cardH = 54 * PdfPageFormat.mm;

pw.MemoryImage? _photoOf(Rec m) {
  try {
    final path = _s(m['photo']);
    if (path.isEmpty || !File(path).existsSync()) return null;
    final Uint8List bytes = File(path).readAsBytesSync();
    return pw.MemoryImage(bytes);
  } catch (_) {
    return null;
  }
}

pw.Widget _card(String church, Rec m, String branch) {
  final id = _s(m['id']);
  final name = _s(m['name']);
  final group = _s(m['group_name']).isEmpty ? 'General' : _s(m['group_name']);
  final title = [_s(m['leadership_role']), group].where((e) => e.isNotEmpty).join(' - ');
  final photo = _photoOf(m);

  return pw.Container(
    width: _cardW,
    height: _cardH,
    decoration: pw.BoxDecoration(
      color: PdfColors.white,
      border: pw.Border.all(color: _navy, width: 1),
      borderRadius: pw.BorderRadius.circular(6),
    ),
    child: pw.Column(
      children: [
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 6),
          decoration: pw.BoxDecoration(
            color: _navy,
            borderRadius: const pw.BorderRadius.only(
              topLeft: pw.Radius.circular(5),
              topRight: pw.Radius.circular(5),
            ),
          ),
          child: pw.Text(church.toUpperCase(),
              maxLines: 1,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(
                  color: PdfColors.white,
                  fontSize: 8.5,
                  fontWeight: pw.FontWeight.bold)),
        ),
        pw.Expanded(
          child: pw.Padding(
            padding: const pw.EdgeInsets.all(6),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Container(
                  width: 24 * PdfPageFormat.mm,
                  height: 28 * PdfPageFormat.mm,
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: _gold, width: 1.4),
                    color: PdfColors.grey200,
                  ),
                  child: photo != null
                      ? pw.ClipRect(
                          child: pw.Image(photo, fit: pw.BoxFit.cover))
                      : pw.Center(
                          child: pw.Text(
                              name.isEmpty ? '?' : name[0].toUpperCase(),
                              style: pw.TextStyle(
                                  fontSize: 22,
                                  color: _navy,
                                  fontWeight: pw.FontWeight.bold))),
                ),
                pw.SizedBox(width: 7),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    mainAxisAlignment: pw.MainAxisAlignment.center,
                    children: [
                      pw.Text(name,
                          maxLines: 2,
                          style: pw.TextStyle(
                              fontSize: 10, fontWeight: pw.FontWeight.bold)),
                      pw.SizedBox(height: 2),
                      pw.Text(title,
                          maxLines: 2,
                          style: pw.TextStyle(fontSize: 7.5, color: _navy)),
                      pw.SizedBox(height: 3),
                      pw.Text('Member No. $id',
                          style: pw.TextStyle(
                              fontSize: 8, fontWeight: pw.FontWeight.bold)),
                      if (_s(m['phone']).isNotEmpty)
                        pw.Text(_s(m['phone']),
                            style: pw.TextStyle(
                                fontSize: 7.5, color: PdfColors.grey700)),
                      if (branch.isNotEmpty)
                        pw.Text(branch,
                            style: pw.TextStyle(
                                fontSize: 7, color: PdfColors.grey700)),
                    ],
                  ),
                ),
                pw.SizedBox(width: 4),
                pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: 'CHURCH-MEMBER:$id',
                  width: 22 * PdfPageFormat.mm,
                  height: 22 * PdfPageFormat.mm,
                ),
              ],
            ),
          ),
        ),
        pw.Container(height: 4, color: _gold),
      ],
    ),
  );
}

Future<Map<int, String>> _branchNames() async {
  final out = <int, String>{};
  for (final b in await Db.branches()) {
    out[b['id'] as int] = _s(b['name']);
  }
  return out;
}

/// One member's ID card (credit-card size).
Future<void> shareIdCard(String church, Rec m) async {
  final names = await _branchNames();
  final branch = names.length > 1 ? (names[(m['branch_id'] as num?)?.toInt() ?? 1] ?? '') : '';
  final doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat(_cardW, _cardH, marginAll: 0),
      build: (ctx) => _card(church, m, branch),
    ),
  );
  await _sharePdf(doc, 'id_card_${_slug(_s(m['name']))}.pdf');
}

/// All members' ID cards on A4 sheets, 10 per page, ready to print and cut.
Future<void> shareIdCardSheet(String church) async {
  final members = await Db.members();
  final names = await _branchNames();
  final doc = pw.Document();
  for (var i = 0; i < members.length; i += 10) {
    final chunk = members.skip(i).take(10).toList();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(12 * PdfPageFormat.mm),
        build: (ctx) => pw.Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final m in chunk)
              _card(
                  church,
                  m,
                  names.length > 1
                      ? (names[(m['branch_id'] as num?)?.toInt() ?? 1] ?? '')
                      : ''),
          ],
        ),
      ),
    );
  }
  if (members.isEmpty) {
    doc.addPage(pw.Page(build: (ctx) => pw.Center(child: pw.Text('No members yet'))));
  }
  await _sharePdf(doc, 'member_id_cards_${isoDate(DateTime.now())}.pdf');
}
