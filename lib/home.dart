import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'accounts.dart';
import 'attendance.dart';
import 'backup.dart';
import 'cloud_screen.dart';
import 'db.dart';
import 'members.dart';
import 'util.dart';
import 'widgets.dart';

class HomeTab extends StatefulWidget {
  final SharedPreferences prefs;
  final UserRole role;
  final VoidCallback onLock;
  final void Function(int) goTo;
  final int moreIndex;
  const HomeTab({
    super.key,
    required this.prefs,
    required this.role,
    required this.onLock,
    required this.goTo,
    required this.moreIndex,
  });

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  int members = 0;
  Rec? lastService;
  Map<String, double> totals = {'income': 0.0, 'expense': 0.0};
  List<Rec> birthdays = [];
  bool _backingUp = false;
  bool _bannerDismissed = false;
  int pending = 0;

  @override
  void initState() {
    super.initState();
    _load();
    dataVersion.addListener(_load);
  }

  @override
  void dispose() {
    dataVersion.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final m = await Db.memberCount();
    final s = await Db.services();
    final t = await Db.totals(DateTime.now());
    final b = await Db.birthdays(30);
    final pc = await Db.pendingCount();
    if (!mounted) return;
    setState(() {
      members = m;
      lastService = s.isEmpty ? null : s.first;
      totals = t;
      birthdays = b;
      pending = pc;
    });
  }

  void _push(Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  Future<void> _quickBackup() async {
    if (_backingUp) return;
    setState(() => _backingUp = true);
    try {
      final name = await createBackup(widget.prefs, widget.role);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Backup created: $name')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Backup failed: $e')));
    } finally {
      if (mounted) setState(() => _backingUp = false);
    }
  }

  Widget _backupBanner(BackupMeta meta) {
    final days = meta.daysAgo;
    final text = days == null
        ? 'No backup yet. Save a copy of your members and photos so nothing is lost if this phone is lost.'
        : 'Your last backup was $days day(s) ago. Make a fresh copy to stay safe.';
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4DB),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kAmber),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(Icons.backup_outlined, color: Color(0xFFB45309)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Backup reminder',
                    style: TextStyle(
                        fontWeight: FontWeight.w800, color: Color(0xFF92400E))),
                const SizedBox(height: 2),
                Text(text,
                    style: const TextStyle(
                        fontSize: 12, color: Color(0xFF78350F))),
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    backgroundColor: kAmber.withAlpha(55),
                    foregroundColor: const Color(0xFF78350F),
                  ),
                  onPressed: _backingUp ? null : _quickBackup,
                  icon: const Icon(Icons.archive_outlined, size: 16),
                  label: Text(_backingUp ? 'Backing up...' : 'Back up now',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Dismiss',
            onPressed: () => setState(() => _bannerDismissed = true),
            icon: const Icon(Icons.close, size: 18, color: Color(0xFF92400E)),
          ),
        ],
      ),
    );
  }

  Widget _pendingBanner() {
    return AppCard(
      onTap: () => widget.goTo(3),
      child: Row(
        children: [
          const Icon(Icons.pending_actions, color: kAmber),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
                '$pending finance entr${pending == 1 ? 'y needs' : 'ies need'} your approval',
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          const Icon(Icons.chevron_right, color: kMuted),
        ],
      ),
    );
  }

  Widget _birthdayCard() {
    final shown = birthdays.take(5).toList();
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        children: [
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            InkWell(
              onTap: () => _push(MemberDetail(
                  id: shown[i]['id'] as int, role: widget.role)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    avatar(shown[i]['photo'] as String?,
                        (shown[i]['name'] as String?) ?? ''),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text((shown[i]['name'] as String?) ?? '',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    Builder(builder: (_) {
                      final d = shown[i]['days'] as int;
                      final today = d == 0;
                      return Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: (today ? kGold : kNavy).withAlpha(30),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          today ? 'Today!' : (d == 1 ? 'Tomorrow' : 'In $d days'),
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: today ? kAmber : kNavy),
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final role = widget.role;
    final name = widget.prefs.getString('church') ?? 'Church Register';
    final now = DateTime.now();
    final ls = lastService;
    final income = totals['income'] ?? 0.0;
    final expense = totals['expense'] ?? 0.0;
    final balance = income - expense;
    final verse = verseOfDay();
    final meta = readBackupMeta(widget.prefs);
    final showBanner = role.isAdmin && meta.isOverdue && !_bannerDismissed;

    final actions = <Widget>[
      if (role.canEditMembers)
        _Action(
            icon: Icons.person_add,
            label: 'Add\nmember',
            color: kNavy,
            onTap: () => _push(MemberForm(role: role))),
      if (role.canTakeAttendance)
        _Action(
            icon: Icons.qr_code_scanner,
            label: 'Take\nattendance',
            color: kAmber,
            onTap: () => startNewService(context, role)),
      if (role.canViewAccounts)
        _Action(
            icon: Icons.add_circle,
            label: 'Add\nincome',
            color: kGreen,
            onTap: () => _push(TransactionForm(type: 'income', role: role))),
      if (role.canViewAccounts)
        _Action(
            icon: Icons.remove_circle,
            label: 'Add\nexpense',
            color: kRed,
            onTap: () => _push(TransactionForm(type: 'expense', role: role))),
    ];

    return Scaffold(
      body: withBg(
        ListView(
          padding: EdgeInsets.zero,
          children: [
            GradientHeader(
              bottomPadding: 22,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(greeting(),
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 14)),
                      ),
                      CloudChip(prefs: widget.prefs, role: role),
                      const SizedBox(width: 6),
                      RoleBadge(role.label),
                      IconButton(
                        onPressed: widget.onLock,
                        tooltip: 'Lock or switch role',
                        icon: const Icon(Icons.lock_outline,
                            color: Colors.white),
                      ),
                    ],
                  ),
                  Text(name,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text('${weekdayName(now)}, ${fmtDate(now)}',
                      style: const TextStyle(
                          color: Colors.white70, fontSize: 13)),
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white.withAlpha(28),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('\u201C${verse[0]}\u201D',
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontStyle: FontStyle.italic,
                                height: 1.35)),
                        const SizedBox(height: 4),
                        Text('\u2014 ${verse[1]}',
                            style: const TextStyle(
                                color: kGold,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (showBanner) _backupBanner(meta),
            if (role.canApproveFinance && pending > 0) _pendingBanner(),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: StatCard(
                            icon: Icons.people,
                            label: 'Members',
                            value: '$members',
                            color: kNavy),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: StatCard(
                            icon: Icons.fact_check,
                            label: ls == null
                                ? 'Last service'
                                : (ls['name'] as String? ?? 'Last service'),
                            value: ls == null ? '-' : '${ls['cnt']} present',
                            color: kAmber),
                      ),
                    ],
                  ),
                  if (role.canViewAccounts) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: StatCard(
                              icon: Icons.south_west,
                              label: 'Income (${monthShort(now)})',
                              value: money(income),
                              color: kGreen),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: StatCard(
                              icon: Icons.north_east,
                              label: 'Expenses (${monthShort(now)})',
                              value: money(expense),
                              color: kRed),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    StatCard(
                        icon: Icons.account_balance_wallet,
                        label: 'Balance for ${monthLabel(now)}',
                        value: money(balance),
                        color: balance < 0 ? kRed : kNavy),
                  ],
                ],
              ),
            ),
            if (actions.isNotEmpty) ...[
              const SectionTitle('Quick actions'),
              AppCard(
                padding:
                    const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
                child: Row(children: actions),
              ),
            ],
            if (birthdays.isNotEmpty) ...[
              const SectionTitle('Upcoming birthdays'),
              _birthdayCard(),
            ],
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

class _Action extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  const _Action(
      {required this.icon,
      required this.label,
      required this.color,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Column(
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: color.withAlpha(32),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(icon, color: color),
            ),
            const SizedBox(height: 8),
            Text(label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}
