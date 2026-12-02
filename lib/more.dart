import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'analysis.dart';
import 'export.dart';
import 'cloud_screen.dart';
import 'documents.dart';
import 'messages.dart';
import 'organization.dart';
import 'portal.dart';
import 'settings.dart';
import 'util.dart';
import 'widgets.dart';

class MoreTab extends StatelessWidget {
  final SharedPreferences prefs;
  final UserRole role;
  final VoidCallback onLock;
  const MoreTab(
      {super.key,
      required this.prefs,
      required this.role,
      required this.onLock});

  String get church => prefs.getString('church') ?? 'Church';

  Widget _item(BuildContext context, IconData icon, Color color, String title,
      String subtitle,
      {Widget? page, VoidCallback? onTap}) {
    return AppCard(
      onTap: onTap ??
          () => Navigator.push(
              context, MaterialPageRoute(builder: (_) => page!)),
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
      body: withBg(
        Column(
          children: [
            GradientHeader(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('More',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          fontWeight: FontWeight.w800)),
                  Row(
                    children: [
                      const Expanded(
                        child: Text('Reports, messages and settings',
                            style: TextStyle(color: Colors.white70)),
                      ),
                      RoleBadge(role.label),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(top: 10, bottom: 24),
                children: [
                  if (role.canViewAnalysis)
                    _item(context, Icons.insights, kNavy, 'Church analysis',
                        'Attendance, growth and account charts',
                        page: const AnalysisScreen()),
                  if (role.canExport)
                    _item(context, Icons.ios_share, kGreen, 'Export reports',
                        'PDF, CSV (Excel) and Word files',
                        page: ExportScreen(church: church)),
                  if (role.canManagePortal)
                    _item(context, Icons.public, kGreen, 'Member portal',
                        'Announcements, sermons, events and member sign-in',
                        page: PortalHub(prefs: prefs, role: role)),
                  if (role.canManagePortal)
                    _item(context, Icons.groups, kBlue, 'Departments',
                        'Choir, youth, ushers and their leaders',
                        page: DepartmentsScreen(role: role)),
                  _item(context, Icons.workspace_premium, kAmber, 'Leadership',
                      'Pastors, elders, deacons and department heads',
                      page: LeadershipScreen(role: role)),
                  if (role.canSeeAllBranches)
                    _item(context, Icons.account_tree, kNavy, 'Branches',
                        'Branch list, switch view and consolidated figures',
                        page: BranchesScreen(prefs: prefs, role: role)),
                  _item(context, Icons.cloud_sync, kBlue, 'Cloud sync',
                      'Online database and automatic sync between phones',
                      page: CloudScreen(prefs: prefs, role: role)),
                  if (role.canMessage)
                    _item(context, Icons.sms, kAmber, 'Send messages',
                        'SMS and WhatsApp to members',
                        page: MessagesScreen(church: church)),
                  _item(
                      context,
                      Icons.settings,
                      kMuted,
                      'Settings',
                      role.isAdmin
                          ? 'Church name, PINs, backup and restore'
                          : 'Your PIN and auto-lock',
                      page: SettingsScreen(prefs: prefs, role: role)),
                  if (role.isAdmin)
                    _item(context, Icons.history, kBlue, 'Audit log',
                        'Who changed what, and when',
                        page: const AuditLogScreen()),
                  _item(context, Icons.switch_account, kRed,
                      'Lock or switch role', 'Sign out and choose a role',
                      onTap: onLock),
                ],
              ),
            ),
          ],
        ),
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

  Future<void> _idCards() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await shareIdCardSheet(widget.church);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not create the ID cards: $e')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final church = widget.church;
    return Scaffold(
      appBar: AppBar(title: const Text('Export reports')),
      body: withBg(ListView(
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
          _card('Branch summary', 'Every branch side by side for the month',
              Icons.account_tree, () => branchReport(church, month)),
          AppCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.badge, color: kNavy),
                    SizedBox(width: 10),
                    Text('Member ID cards',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  ],
                ),
                const SizedBox(height: 2),
                const Text(
                    'Photo, name, member number and QR code. 10 cards per A4 page, ready to print and cut.',
                    style: TextStyle(color: kMuted, fontSize: 12)),
                const SizedBox(height: 12),
                FilledButton.icon(
                  style: bigButton,
                  onPressed: busy ? null : _idCards,
                  icon: const Icon(Icons.picture_as_pdf),
                  label: const Text('Create ID cards (PDF)'),
                ),
              ],
            ),
          ),
        ],
      )),
    );
  }
}
