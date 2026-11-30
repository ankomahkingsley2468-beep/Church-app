import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'db.dart';
import 'members.dart';
import 'util.dart';
import 'widgets.dart';

String _t(Object? v) => v == null ? '' : v.toString();

// ------------------------------------------------------------ Departments

class DepartmentsScreen extends StatefulWidget {
  final UserRole role;
  const DepartmentsScreen({super.key, required this.role});

  @override
  State<DepartmentsScreen> createState() => _DepartmentsScreenState();
}

class _DepartmentsScreenState extends State<DepartmentsScreen> {
  List<Rec> items = [];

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
    final l = await Db.departments();
    if (mounted) setState(() => items = l);
  }

  Future<void> _edit([Rec? dept]) async {
    final name = TextEditingController(text: _t(dept?['name']));
    final desc = TextEditingController(text: _t(dept?['description']));
    int? leaderId = dept?['leader_id'] as int?;
    String leaderName = _t(dept?['leader_name']);
    String? error;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
              20, 20, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(dept == null ? 'New department' : 'Edit department',
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w800, color: kNavy)),
              const SizedBox(height: 14),
              TextField(
                controller: name,
                textCapitalization: TextCapitalization.words,
                decoration: deco('Department name', icon: Icons.groups),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: desc,
                minLines: 2,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: deco('What it does (optional)', icon: Icons.notes),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final m = await pickMember(context);
                  if (m == null) return;
                  setSheet(() {
                    leaderId = m['id'] as int;
                    leaderName = _t(m['name']);
                  });
                },
                icon: const Icon(Icons.workspace_premium),
                label: Text(leaderName.isEmpty
                    ? 'Choose the leader'
                    : 'Leader: $leaderName'),
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14))),
              ),
              if (leaderId != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setSheet(() {
                      leaderId = null;
                      leaderName = '';
                    }),
                    child: const Text('Remove leader'),
                  ),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(error!, style: const TextStyle(color: kRed)),
                ),
              const SizedBox(height: 14),
              FilledButton(
                style: bigButton,
                onPressed: () async {
                  if (name.text.trim().isEmpty) {
                    setSheet(() => error = 'Enter a name');
                    return;
                  }
                  final data = <String, Object?>{
                    'name': name.text.trim(),
                    'description': desc.text.trim(),
                    'leader_id': leaderId,
                  };
                  if (dept != null) data['id'] = dept['id'];
                  await Db.saveDepartment(data);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Save'),
              ),
              if (dept != null)
                TextButton(
                  onPressed: () async {
                    final ok = await confirm(ctx, 'Delete department?',
                        'Members keep their group name. Only the department entry is removed.');
                    if (!ok) return;
                    await Db.deleteDepartment(dept['id'] as int);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: const Text('Delete department',
                      style: TextStyle(color: kRed)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Departments')),
      body: withBg(
        items.isEmpty
            ? const EmptyState(
                icon: Icons.groups,
                title: 'No departments',
                subtitle: 'Add departments like Choir, Youth or Ushers.')
            : ListView.builder(
                padding: const EdgeInsets.only(top: 8, bottom: 96),
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final d = items[i];
                  final leader = _t(d['leader_name']);
                  return AppCard(
                    onTap: () => _edit(d),
                    child: Row(
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: kNavy.withAlpha(25),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(Icons.groups, color: kNavy),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_t(d['name']),
                                  style: const TextStyle(
                                      fontSize: 16, fontWeight: FontWeight.w700)),
                              Text(
                                  leader.isEmpty
                                      ? 'No leader yet'
                                      : 'Leader: $leader',
                                  style: const TextStyle(
                                      color: kMuted, fontSize: 12)),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 5),
                          decoration: BoxDecoration(
                            color: kNavy.withAlpha(22),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text('${d['cnt'] ?? 0} members',
                              style: const TextStyle(
                                  color: kNavy,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12)),
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: kNavy,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('New department'),
        onPressed: () => _edit(),
      ),
    );
  }
}

// ------------------------------------------------------------- Leadership

class LeadershipScreen extends StatefulWidget {
  final UserRole role;
  const LeadershipScreen({super.key, required this.role});

  @override
  State<LeadershipScreen> createState() => _LeadershipScreenState();
}

class _LeadershipScreenState extends State<LeadershipScreen> {
  List<Rec> leaders = [];
  List<Rec> deptLeaders = [];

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
    final l = await Db.leaders();
    final d = (await Db.departments())
        .where((x) => x['leader_id'] != null)
        .toList();
    if (mounted) {
      setState(() {
        leaders = l;
        deptLeaders = d;
      });
    }
  }

  void _open(int id) {
    Navigator.push(context,
        MaterialPageRoute(builder: (_) => MemberDetail(id: id, role: widget.role)));
  }

  @override
  Widget build(BuildContext context) {
    // Department heads who have no leadership title are still shown.
    final titled = {for (final m in leaders) m['id'] as int};
    final extra =
        deptLeaders.where((d) => !titled.contains(d['leader_id'] as int)).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Leadership')),
      body: withBg(
        leaders.isEmpty && extra.isEmpty
            ? const EmptyState(
                icon: Icons.workspace_premium,
                title: 'No leaders listed',
                subtitle:
                    'Give a member a leadership role (edit the member) or choose a department leader.')
            : ListView(
                padding: const EdgeInsets.only(top: 8, bottom: 24),
                children: [
                  for (final m in leaders)
                    AppCard(
                      onTap: () => _open(m['id'] as int),
                      child: Row(
                        children: [
                          avatar(m['photo'] as String?, _t(m['name']), r: 26),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(_t(m['name']),
                                    style: const TextStyle(
                                        fontSize: 16, fontWeight: FontWeight.w700)),
                                Text(_t(m['leadership_role']),
                                    style: const TextStyle(
                                        color: kNavy,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12)),
                                Text(
                                    _t(m['group_name']).isEmpty
                                        ? 'General'
                                        : _t(m['group_name']),
                                    style: const TextStyle(
                                        color: kMuted, fontSize: 12)),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right, color: kMuted),
                        ],
                      ),
                    ),
                  if (extra.isNotEmpty) const SectionTitle('Department leaders'),
                  for (final d in extra)
                    AppCard(
                      onTap: () => _open(d['leader_id'] as int),
                      child: Row(
                        children: [
                          const CircleAvatar(
                              backgroundColor: Color(0xFFE0E7FF),
                              child: Icon(Icons.groups, color: kNavy)),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(_t(d['leader_name']),
                                    style: const TextStyle(
                                        fontSize: 16, fontWeight: FontWeight.w700)),
                                Text('Leader of ${_t(d['name'])}',
                                    style: const TextStyle(
                                        color: kMuted, fontSize: 12)),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right, color: kMuted),
                        ],
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

// --------------------------------------------------------------- Branches

/// Compact per-branch figures used in Analysis and on the Branches screen.
Widget branchSummaryBody(List<Rec> rows) {
  return Column(
    children: [
      for (final r in rows)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_t(r['name']),
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 15, color: kNavy)),
              const SizedBox(height: 6),
              Row(
                children: [
                  _mini('Members', '${r['members']}', kNavy),
                  const SizedBox(width: 8),
                  _mini('Avg attendance',
                      ((r['avg'] as num?) ?? 0).toStringAsFixed(0), kAmber),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _mini('Income', money(((r['income'] as num?) ?? 0)), kGreen),
                  const SizedBox(width: 8),
                  _mini('Expenses', money(((r['expense'] as num?) ?? 0)), kRed),
                ],
              ),
            ],
          ),
        ),
    ],
  );
}

Widget _mini(String label, String value, Color color) {
  return Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
      decoration: BoxDecoration(
        color: color.withAlpha(24),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value,
                style: TextStyle(
                    fontWeight: FontWeight.w800, fontSize: 15, color: color)),
          ),
          Text(label, style: const TextStyle(fontSize: 11, color: kMuted)),
        ],
      ),
    ),
  );
}

class BranchesScreen extends StatefulWidget {
  final SharedPreferences prefs;
  final UserRole role;
  const BranchesScreen({super.key, required this.prefs, required this.role});

  @override
  State<BranchesScreen> createState() => _BranchesScreenState();
}

class _BranchesScreenState extends State<BranchesScreen> {
  List<Rec> branches = [];
  List<Rec> summary = [];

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
    final b = await Db.branches();
    final s = await Db.branchSummary(DateTime.now());
    if (mounted) {
      setState(() {
        branches = b;
        summary = s;
      });
    }
  }

  int get _view => widget.prefs.getInt('branch_view') ?? 0;
  int get _home => widget.prefs.getInt('branch_home') ?? 1;

  Future<void> _setView(int v) async {
    await widget.prefs.setInt('branch_view', v);
    Db.applyBranchPrefs(widget.prefs, widget.role);
    dataVersion.value++;
    setState(() {});
  }

  Future<void> _setHome(int v) async {
    await widget.prefs.setInt('branch_home', v);
    Db.applyBranchPrefs(widget.prefs, widget.role);
    dataVersion.value++;
    setState(() {});
  }

  Future<void> _edit([Rec? b]) async {
    final name = TextEditingController(text: _t(b?['name']));
    final location = TextEditingController(text: _t(b?['location']));
    final pastor = TextEditingController(text: _t(b?['pastor']));
    String? error;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
              20, 20, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(b == null ? 'New branch' : 'Edit branch',
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w800, color: kNavy)),
              const SizedBox(height: 14),
              TextField(
                controller: name,
                textCapitalization: TextCapitalization.words,
                decoration: deco('Branch name', icon: Icons.account_tree),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: location,
                textCapitalization: TextCapitalization.words,
                decoration: deco('Town / location', icon: Icons.place_outlined),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pastor,
                textCapitalization: TextCapitalization.words,
                decoration: deco('Branch pastor', icon: Icons.person_outline),
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(error!, style: const TextStyle(color: kRed)),
                ),
              const SizedBox(height: 14),
              FilledButton(
                style: bigButton,
                onPressed: () async {
                  if (name.text.trim().isEmpty) {
                    setSheet(() => error = 'Enter the branch name');
                    return;
                  }
                  final data = <String, Object?>{
                    'name': name.text.trim(),
                    'location': location.text.trim(),
                    'pastor': pastor.text.trim(),
                  };
                  if (b != null) data['id'] = b['id'];
                  await Db.saveBranch(data);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Save'),
              ),
              if (b != null && b['id'] != 1)
                TextButton(
                  onPressed: () async {
                    final err = await Db.deleteBranch(b['id'] as int);
                    if (!ctx.mounted) return;
                    if (err != null) {
                      setSheet(() => error = err);
                    } else {
                      Navigator.pop(ctx);
                    }
                  },
                  child: const Text('Delete branch',
                      style: TextStyle(color: kRed)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canSwitch = widget.role.canSeeAllBranches;
    return Scaffold(
      appBar: AppBar(title: const Text('Branches')),
      body: withBg(
        ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 96),
          children: [
            if (canSwitch) ...[
              const SectionTitle('Viewing'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                        label: const Text('All branches'),
                        selected: _view == 0,
                        onSelected: (_) => _setView(0)),
                    for (final b in branches)
                      ChoiceChip(
                          label: Text(_t(b['name'])),
                          selected: _view == b['id'],
                          onSelected: (_) => _setView(b['id'] as int)),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 6, 20, 0),
                child: Text(
                    'All branches shows the consolidated picture. Choosing one branch shows only its members, attendance and accounts.',
                    style: TextStyle(color: kMuted, fontSize: 12)),
              ),
              const SectionTitle('This phone records for'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final b in branches)
                      ChoiceChip(
                          label: Text(_t(b['name'])),
                          selected: _home == b['id'],
                          onSelected: (_) => _setHome(b['id'] as int)),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 6, 20, 0),
                child: Text(
                    'New members, services and money entries made on this phone are saved under this branch.',
                    style: TextStyle(color: kMuted, fontSize: 12)),
              ),
            ],
            const SectionTitle('All branches'),
            for (final b in branches)
              AppCard(
                onTap: widget.role.isAdmin ? () => _edit(b) : null,
                child: Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: kNavy.withAlpha(25),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.account_tree, color: kNavy),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_t(b['name']),
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w700)),
                          Text(
                              [_t(b['location']), _t(b['pastor'])]
                                  .where((e) => e.isNotEmpty)
                                  .join('  \u2022  '),
                              style: const TextStyle(color: kMuted, fontSize: 12)),
                        ],
                      ),
                    ),
                    if (widget.role.isAdmin)
                      const Icon(Icons.edit, color: kMuted, size: 18),
                  ],
                ),
              ),
            if (summary.length > 1) ...[
              const SectionTitle('This month by branch'),
              AppCard(
                padding: const EdgeInsets.all(14),
                child: branchSummaryBody(summary),
              ),
            ],
          ],
        ),
      ),
      floatingActionButton: widget.role.isAdmin
          ? FloatingActionButton.extended(
              backgroundColor: kNavy,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text('New branch'),
              onPressed: () => _edit(),
            )
          : null,
    );
  }
}
