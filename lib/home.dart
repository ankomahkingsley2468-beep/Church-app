import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'accounts.dart';
import 'attendance.dart';
import 'db.dart';
import 'members.dart';
import 'util.dart';
import 'widgets.dart';

class HomeTab extends StatefulWidget {
  final SharedPreferences prefs;
  final VoidCallback onLock;
  final void Function(int) goTo;
  const HomeTab(
      {super.key,
      required this.prefs,
      required this.onLock,
      required this.goTo});

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  int members = 0;
  Rec? lastService;
  Map<String, double> totals = {'income': 0.0, 'expense': 0.0};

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
    if (!mounted) return;
    setState(() {
      members = m;
      lastService = s.isEmpty ? null : s.first;
      totals = t;
    });
  }

  void _push(Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.prefs.getString('church') ?? 'Church Register';
    final now = DateTime.now();
    final ls = lastService;
    final income = totals['income'] ?? 0.0;
    final expense = totals['expense'] ?? 0.0;
    final balance = income - expense;

    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          GradientHeader(
            bottomPadding: 26,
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
                    IconButton(
                      onPressed: widget.onLock,
                      tooltip: 'Lock',
                      icon: const Icon(Icons.lock_outline, color: Colors.white),
                    ),
                  ],
                ),
                Text(name,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 26,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text('${weekdayName(now)}, ${fmtDate(now)}',
                    style:
                        const TextStyle(color: Colors.white70, fontSize: 13)),
              ],
            ),
          ),
          const SizedBox(height: 16),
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
            ),
          ),
          const SectionTitle('Quick actions'),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
            child: Row(
              children: [
                _Action(
                    icon: Icons.person_add,
                    label: 'Add\nmember',
                    color: kNavy,
                    onTap: () => _push(const MemberForm())),
                _Action(
                    icon: Icons.qr_code_scanner,
                    label: 'Take\nattendance',
                    color: kAmber,
                    onTap: () => startNewService(context)),
                _Action(
                    icon: Icons.add_circle,
                    label: 'Add\nincome',
                    color: kGreen,
                    onTap: () => _push(const TransactionForm(type: 'income'))),
                _Action(
                    icon: Icons.remove_circle,
                    label: 'Add\nexpense',
                    color: kRed,
                    onTap: () => _push(const TransactionForm(type: 'expense'))),
              ],
            ),
          ),
          const SizedBox(height: 24),
        ],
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
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}
