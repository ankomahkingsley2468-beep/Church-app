import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'analysis.dart';
import 'db.dart';
import 'export.dart';
import 'messages.dart';
import 'util.dart';
import 'widgets.dart';

class MoreTab extends StatelessWidget {
  final SharedPreferences prefs;
  const MoreTab({super.key, required this.prefs});

  String get church => prefs.getString('church') ?? 'Church';

  Widget _item(BuildContext context, IconData icon, Color color, String title,
      String subtitle, Widget page) {
    return AppCard(
      onTap: () =>
          Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: color.withAlpha(32),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700)),
                Text(subtitle,
                    style: const TextStyle(color: kMuted, fontSize: 12)),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: kMuted),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          GradientHeader(
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('More',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 26,
                        fontWeight: FontWeight.w800)),
                Text('Reports, messages and settings',
                    style: TextStyle(color: Colors.white70)),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(top: 10, bottom: 24),
              children: [
                _item(context, Icons.insights, kNavy, 'Church analysis',
                    'Attendance, growth and account charts',
                    const AnalysisScreen()),
                _item(context, Icons.ios_share, kGreen, 'Export reports',
                    'PDF, CSV (Excel) and Word files',
                    ExportScreen(church: church)),
                _item(context, Icons.sms, kAmber, 'Send messages',
                    'SMS and WhatsApp to members',
                    MessagesScreen(church: church)),
                _item(context, Icons.settings, kMuted, 'Settings',
                    'Church name and admin PIN', SettingsScreen(prefs: prefs)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- Export

class ExportScreen extends StatefulWidget {
  final String church;
  const ExportScreen({super.key, required this.church});

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  bool busy = false;

  Future<void> _run(Future<Report> Function() build, String format) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final r = await build();
      await shareReport(r, format);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not create the file: $e')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _card(String title, String subtitle, IconData icon,
      Future<Report> Function() build,
      {Widget? extra}) {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: kNavy),
              const SizedBox(width: 10),
              Expanded(
                child: Text(title,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(subtitle, style: const TextStyle(color: kMuted, fontSize: 12)),
          if (extra != null) extra,
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _fmt('PDF', Icons.picture_as_pdf, build, 'pdf')),
              const SizedBox(width: 8),
              Expanded(child: _fmt('Excel', Icons.table_chart, build, 'csv')),
              const SizedBox(width: 8),
              Expanded(child: _fmt('Word', Icons.description, build, 'doc')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _fmt(String label, IconData icon, Future<Report> Function() build,
      String format) {
    return OutlinedButton.icon(
      onPressed: busy ? null : () => _run(build, format),
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final church = widget.church;
    return Scaffold(
      appBar: AppBar(title: const Text('Export reports')),
      body: ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 24),
        children: [
          if (busy) const LinearProgressIndicator(),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 8, 20, 4),
            child: Text(
                'Pick a report and a format. Your phone\'s share menu opens so you can save it to Files, send it on WhatsApp, or print it.',
                style: TextStyle(color: kMuted)),
          ),
          _card('Members register', 'Names, phone, location, Ghana Card, NHIS',
              Icons.people, () => membersReport(church)),
          _card('Attendance summary', 'Every service with the number present',
              Icons.fact_check, () => attendanceSummaryReport(church)),
          _card('Attendance by member', 'How often each member attended',
              Icons.how_to_reg, () => memberAttendanceReport(church)),
          _card(
            'Accounts',
            'Income and expenses for one month',
            Icons.account_balance_wallet,
            () => accountsReport(church, month),
            extra: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => setState(() =>
                      month = DateTime(month.year, month.month - 1)),
                ),
                Expanded(
                  child: Text(monthLabel(month),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () => setState(() =>
                      month = DateTime(month.year, month.month + 1)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------------- Settings

class SettingsScreen extends StatefulWidget {
  final SharedPreferences prefs;
  const SettingsScreen({super.key, required this.prefs});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController name;
  final oldPin = TextEditingController();
  final newPin = TextEditingController();
  final newPin2 = TextEditingController();
  String? nameMsg;
  String? pinMsg;
  bool pinOk = false;

  @override
  void initState() {
    super.initState();
    name = TextEditingController(text: widget.prefs.getString('church') ?? '');
  }

  Future<void> _saveName() async {
    final n = name.text.trim();
    if (n.isEmpty) {
      setState(() => nameMsg = 'Enter the church name');
      return;
    }
    await widget.prefs.setString('church', n);
    dataVersion.value++;
    setState(() => nameMsg = 'Saved');
  }

  Future<void> _savePin() async {
    if (hashPin(oldPin.text) != widget.prefs.getString('pin')) {
      setState(() {
        pinOk = false;
        pinMsg = 'Current PIN is wrong';
      });
      return;
    }
    if (newPin.text.length < 4) {
      setState(() {
        pinOk = false;
        pinMsg = 'New PIN must be at least 4 digits';
      });
      return;
    }
    if (newPin.text != newPin2.text) {
      setState(() {
        pinOk = false;
        pinMsg = 'The new PINs do not match';
      });
      return;
    }
    await widget.prefs.setString('pin', hashPin(newPin.text));
    oldPin.clear();
    newPin.clear();
    newPin2.clear();
    setState(() {
      pinOk = true;
      pinMsg = 'PIN changed';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Church name',
              style: TextStyle(fontWeight: FontWeight.w800, color: kNavy)),
          const SizedBox(height: 8),
          TextField(
            controller: name,
            textCapitalization: TextCapitalization.words,
            decoration: deco('Church name', icon: Icons.church_outlined),
          ),
          if (nameMsg != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(nameMsg!,
                  style: TextStyle(
                      color: nameMsg == 'Saved' ? kGreen : kRed)),
            ),
          const SizedBox(height: 10),
          FilledButton(
              style: bigButton,
              onPressed: _saveName,
              child: const Text('Save name')),
          const SizedBox(height: 28),
          const Text('Change admin PIN',
              style: TextStyle(fontWeight: FontWeight.w800, color: kNavy)),
          const SizedBox(height: 8),
          TextField(
            controller: oldPin,
            obscureText: true,
            keyboardType: TextInputType.number,
            decoration: deco('Current PIN', icon: Icons.lock_outline),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: newPin,
            obscureText: true,
            keyboardType: TextInputType.number,
            decoration: deco('New PIN', icon: Icons.lock_reset),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: newPin2,
            obscureText: true,
            keyboardType: TextInputType.number,
            decoration: deco('Confirm new PIN', icon: Icons.lock_reset),
          ),
          if (pinMsg != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(pinMsg!,
                  style: TextStyle(color: pinOk ? kGreen : kRed)),
            ),
          const SizedBox(height: 10),
          FilledButton(
              style: bigButton,
              onPressed: _savePin,
              child: const Text('Change PIN')),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
