import 'package:flutter/material.dart';

import 'db.dart';
import 'organization.dart';
import 'util.dart';
import 'widgets.dart';

// ---------------------------------------------------------------- Chart

class BarChart extends StatelessWidget {
  final List<String> labels;
  final List<List<double>> series;
  final List<Color> colors;
  final double height;
  const BarChart({
    super.key,
    required this.labels,
    required this.series,
    required this.colors,
    this.height = 180,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _BarPainter(labels, series, colors)),
    );
  }
}

class _BarPainter extends CustomPainter {
  final List<String> labels;
  final List<List<double>> series;
  final List<Color> colors;
  _BarPainter(this.labels, this.series, this.colors);

  void _text(Canvas canvas, String s, double cx, double y, double size,
      Color color, FontWeight weight) {
    final tp = TextPainter(
      text: TextSpan(
          text: s,
          style: TextStyle(fontSize: size, color: color, fontWeight: weight)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(cx - tp.width / 2, y));
  }

  String _num(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(0);

  @override
  void paint(Canvas canvas, Size size) {
    if (labels.isEmpty || series.isEmpty) return;
    const top = 16.0;
    const bottom = 22.0;
    final chartH = size.height - top - bottom;
    var maxV = 0.0;
    for (final s in series) {
      for (final v in s) {
        if (v > maxV) maxV = v;
      }
    }
    if (maxV <= 0) maxV = 1;

    final n = labels.length;
    final slot = size.width / n;
    final groupW = slot * 0.7;
    final barW = groupW / series.length;
    final baseY = top + chartH;

    canvas.drawLine(
      Offset(0, baseY),
      Offset(size.width, baseY),
      Paint()
        ..color = const Color(0xFFD9DEEA)
        ..strokeWidth = 1,
    );

    for (var i = 0; i < n; i++) {
      final x0 = slot * i + (slot - groupW) / 2;
      for (var j = 0; j < series.length; j++) {
        final v = i < series[j].length ? series[j][i] : 0.0;
        final h = chartH * v / maxV;
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(x0 + barW * j, baseY - h, barW - 2, h),
          const Radius.circular(4),
        );
        canvas.drawRRect(rect, Paint()..color = colors[j]);
        if (series.length == 1 && v > 0) {
          _text(canvas, _num(v), x0 + barW * j + (barW - 2) / 2, baseY - h - 14,
              10, kMuted, FontWeight.w700);
        }
      }
      _text(canvas, labels[i], slot * i + slot / 2, baseY + 5, 10, kMuted,
          FontWeight.w500);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

// --------------------------------------------------------------- Screen

class AnalysisScreen extends StatefulWidget {
  const AnalysisScreen({super.key});

  @override
  State<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends State<AnalysisScreen> {
  bool loaded = false;

  // attendance
  List<String> attLabels = [];
  List<double> attValues = [];
  double attAvg = 0;
  double attBest = 0;
  double? attChange; // percent vs previous service

  // members
  int memberTotal = 0;
  List<String> memLabels = [];
  List<double> memNew = [];

  // money
  List<String> moneyLabels = [];
  List<double> income6 = [];
  List<double> expense6 = [];
  List<Rec> incCats = [];
  List<Rec> expCats = [];
  List<Rec> groupRows = [];
  List<Rec> genderRows = [];
  List<Rec> branchRows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final now = DateTime.now();

    // Attendance for the last 12 services, oldest first.
    final all = await Db.services();
    final recent = all.take(12).toList().reversed.toList();
    final labels = <String>[];
    final values = <double>[];
    for (final s in recent) {
      final d = parseDate(s['date'] as String);
      labels.add('${d.day}/${d.month}');
      values.add(((s['cnt'] as num?) ?? 0).toDouble());
    }
    double avg = 0;
    double best = 0;
    for (final v in values) {
      avg += v;
      if (v > best) best = v;
    }
    if (values.isNotEmpty) avg = avg / values.length;
    double? change;
    if (values.length >= 2 && values[values.length - 2] > 0) {
      final prev = values[values.length - 2];
      change = (values.last - prev) * 100 / prev;
    }

    // New members for the last 6 months.
    final months = <DateTime>[
      for (var i = 5; i >= 0; i--) DateTime(now.year, now.month - i)
    ];
    String key(DateTime d) => '${d.year}-${two(d.month)}';
    final perMonth = await Db.membersPerMonth();
    final newMap = <String, double>{};
    for (final r in perMonth) {
      newMap[r['ym'] as String] = ((r['c'] as num?) ?? 0).toDouble();
    }

    // Income and expenses for the last 6 months.
    final flow = await Db.cashflow();
    final inc = <String, double>{};
    final exp = <String, double>{};
    for (final r in flow) {
      final k = r['ym'] as String;
      final v = ((r['total'] as num?) ?? 0).toDouble();
      if (r['type'] == 'income') {
        inc[k] = v;
      } else {
        exp[k] = v;
      }
    }

    final total = await Db.memberCount();
    final ic = await Db.categoryTotals(now, 'income');
    final ec = await Db.categoryTotals(now, 'expense');
    final gr = await Db.memberGroups();
    final ge = await Db.genderCounts();
    final br = await Db.branchSummary(now);

    if (!mounted) return;
    setState(() {
      attLabels = labels;
      attValues = values;
      attAvg = avg;
      attBest = best;
      attChange = change;
      memberTotal = total;
      memLabels = [for (final m in months) monthShort(m)];
      memNew = [for (final m in months) newMap[key(m)] ?? 0.0];
      moneyLabels = [for (final m in months) monthShort(m)];
      income6 = [for (final m in months) inc[key(m)] ?? 0.0];
      expense6 = [for (final m in months) exp[key(m)] ?? 0.0];
      incCats = ic;
      expCats = ec;
      groupRows = gr;
      genderRows = ge;
      branchRows = br;
      loaded = true;
    });
  }

  Widget _card(String title, String subtitle, Widget child) {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: const TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w800, color: kNavy)),
          if (subtitle.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(subtitle,
                  style: const TextStyle(color: kMuted, fontSize: 12)),
            ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }

  Widget _pill(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
        decoration: BoxDecoration(
          color: color.withAlpha(25),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(value,
                style: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w800, color: color)),
            Text(label,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, color: kMuted)),
          ],
        ),
      ),
    );
  }

  Widget _legend(String label, Color color) {
    return Padding(
      padding: const EdgeInsets.only(right: 16),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }

  Widget _cats(List<Rec> cats, Color color) {
    if (cats.isEmpty) {
      return const Text('Nothing recorded this month.',
          style: TextStyle(color: kMuted));
    }
    final top = cats.take(5).toList();
    final maxV = ((top.first['total'] as num?) ?? 1).toDouble();
    return Column(
      children: [
        for (final c in top)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                        child: Text((c['category'] as String?) ?? 'Other',
                            style: const TextStyle(fontWeight: FontWeight.w600))),
                    Text(money(((c['total'] as num?) ?? 0).toDouble()),
                        style: TextStyle(
                            fontWeight: FontWeight.w700, color: color)),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: maxV <= 0
                        ? 0.0
                        : (((c['total'] as num?) ?? 0).toDouble() / maxV)
                            .clamp(0.0, 1.0)
                            .toDouble(),
                    minHeight: 8,
                    color: color,
                    backgroundColor: color.withAlpha(30),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _countBars(List<Rec> rows, String labelKey, Color color) {
    if (rows.isEmpty) {
      return const Text('No members yet.', style: TextStyle(color: kMuted));
    }
    var maxV = 1.0;
    for (final r in rows) {
      final v = ((r['c'] as num?) ?? 0).toDouble();
      if (v > maxV) maxV = v;
    }
    return Column(
      children: [
        for (final r in rows.take(8))
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                        child: Text((r[labelKey] as String?) ?? '',
                            style: const TextStyle(fontWeight: FontWeight.w600))),
                    Text('${((r['c'] as num?) ?? 0).toInt()}',
                        style: TextStyle(
                            fontWeight: FontWeight.w700, color: color)),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: (((r['c'] as num?) ?? 0).toDouble() / maxV)
                        .clamp(0.0, 1.0)
                        .toDouble(),
                    minHeight: 8,
                    color: color,
                    backgroundColor: color.withAlpha(30),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!loaded) {
      return Scaffold(
        appBar: AppBar(title: const Text('Church analysis')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final change = attChange;
    final changeText = change == null
        ? '-'
        : '${change >= 0 ? '+' : ''}${change.toStringAsFixed(0)}%';
    final changeColor = change == null
        ? kMuted
        : (change >= 0 ? kGreen : kRed);
    final newThisMonth = memNew.isEmpty ? 0 : memNew.last.toInt();

    return Scaffold(
      appBar: AppBar(title: const Text('Church analysis')),
      body: withBg(ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 32),
        children: [
          _card(
            'Attendance trend',
            attValues.isEmpty
                ? 'No services recorded yet'
                : 'Last ${attValues.length} service(s)',
            attValues.isEmpty
                ? const Text('Record a service to see your attendance trend.',
                    style: TextStyle(color: kMuted))
                : Column(
                    children: [
                      BarChart(
                          labels: attLabels,
                          series: [attValues],
                          colors: const [kNavy]),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          _pill('Average', attAvg.toStringAsFixed(0), kNavy),
                          const SizedBox(width: 8),
                          _pill('Best', attBest.toStringAsFixed(0), kAmber),
                          const SizedBox(width: 8),
                          _pill('Vs previous', changeText, changeColor),
                        ],
                      ),
                    ],
                  ),
          ),
          _card(
            'Membership growth',
            'New members registered per month',
            Column(
              children: [
                BarChart(
                    labels: memLabels,
                    series: [memNew],
                    colors: const [kBlue],
                    height: 150),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _pill('Total members', '$memberTotal', kNavy),
                    const SizedBox(width: 8),
                    _pill('New this month', '$newThisMonth', kGreen),
                  ],
                ),
              ],
            ),
          ),
          if (branchRows.length > 1)
            _card('Branches', 'This month, side by side',
                branchSummaryBody(branchRows)),
          _card('Members by group', 'Choir, youth, men, women and more',
              _countBars(groupRows, 'grp', kBlue)),
          _card('Gender', 'Members by gender',
              _countBars(genderRows, 'g', kAmber)),
          _card(
            'Income and expenses',
            'Last 6 months',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BarChart(
                    labels: moneyLabels,
                    series: [income6, expense6],
                    colors: const [kGreen, kRed]),
                const SizedBox(height: 10),
                Row(children: [
                  _legend('Income', kGreen),
                  _legend('Expenses', kRed),
                ]),
              ],
            ),
          ),
          _card('Where income came from',
              'This month, by category', _cats(incCats, kGreen)),
          _card('Where money went',
              'This month, by category', _cats(expCats, kRed)),
        ],
      )),
    );
  }
}
