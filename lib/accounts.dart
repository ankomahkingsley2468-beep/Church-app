import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'db.dart';
import 'documents.dart';
import 'members.dart';
import 'util.dart';
import 'widgets.dart';

const kIncomeCats = [
  'Offering',
  'Tithe',
  'Donation',
  'Thanksgiving',
  'Building fund',
  'Other income'
];
const kExpenseCats = [
  'Salaries',
  'Rent',
  'Utilities',
  'Welfare',
  'Equipment',
  'Outreach',
  'Transport',
  'Other expense'
];

String _t(Object? v) => v == null ? '' : v.toString();
String _status(Rec t) => _t(t['status']).isEmpty ? 'approved' : _t(t['status']);

Widget _statusPill(String status) {
  if (status == 'approved') return const SizedBox.shrink();
  final pending = status == 'pending';
  final color = pending ? kAmber : kRed;
  return Container(
    margin: const EdgeInsets.only(top: 3),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: color.withAlpha(30),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(pending ? 'Waiting for approval' : 'Rejected',
        style: TextStyle(color: color, fontSize: 10.5, fontWeight: FontWeight.w700)),
  );
}

Future<String?> _askReason(BuildContext context) async {
  final ctrl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Reject this entry'),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        minLines: 2,
        maxLines: 4,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(hintText: 'Reason (the secretary will see it)'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Reject')),
      ],
    ),
  );
}

// ------------------------------------------------------------------- Tab

class AccountsTab extends StatefulWidget {
  final UserRole role;
  const AccountsTab({super.key, required this.role});

  @override
  State<AccountsTab> createState() => _AccountsTabState();
}

class _AccountsTabState extends State<AccountsTab> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  String filter = 'all';
  List<Rec> items = [];
  Map<String, double> totals = {'income': 0.0, 'expense': 0.0};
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
    final l = await Db.transactions(month);
    final t = await Db.totals(month);
    final p = await Db.pendingCount();
    if (!mounted) return;
    setState(() {
      items = l;
      totals = t;
      pending = p;
    });
  }

  void _shift(int delta) {
    setState(() => month = DateTime(month.year, month.month + delta));
    _load();
  }

  void _open(String type, [Rec? existing]) {
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => TransactionForm(
                type: type, existing: existing, role: widget.role)));
  }

  void _addMenu() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: CircleAvatar(
                  backgroundColor: kGreen.withAlpha(35),
                  child: const Icon(Icons.south_west, color: kGreen)),
              title: const Text('Add income'),
              subtitle: const Text('Offering, tithe, donation'),
              onTap: () {
                Navigator.pop(ctx);
                _open('income');
              },
            ),
            ListTile(
              leading: CircleAvatar(
                  backgroundColor: kRed.withAlpha(35),
                  child: const Icon(Icons.north_east, color: kRed)),
              title: const Text('Add expense'),
              subtitle: const Text('Salaries, rent, utilities and more'),
              onTap: () {
                Navigator.pop(ctx);
                _open('expense');
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _chip(String label, String value) {
    return ChoiceChip(
      label: Text(label),
      selected: filter == value,
      onSelected: (_) => setState(() => filter = value),
    );
  }

  Widget _summary(String label, double value, Color tint) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(36),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: const TextStyle(color: Colors.white70, fontSize: 11)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(money(value),
                  style: TextStyle(
                      color: tint, fontSize: 15, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final role = widget.role;
    final income = totals['income'] ?? 0.0;
    final expense = totals['expense'] ?? 0.0;
    final balance = income - expense;
    final shown = items.where((t) {
      if (filter == 'all') return true;
      if (filter == 'pending') return _status(t) == 'pending';
      return t['type'] == filter;
    }).toList();

    return Scaffold(
      body: withBg(
        Column(
          children: [
            GradientHeader(
              bottomPadding: 18,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Accounts',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.chevron_left, color: Colors.white),
                        onPressed: () => _shift(-1),
                      ),
                      Expanded(
                        child: Text(monthLabel(month),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w600)),
                      ),
                      IconButton(
                        icon: const Icon(Icons.chevron_right, color: Colors.white),
                        onPressed: () => _shift(1),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      _summary('Income', income, const Color(0xFF86EFAC)),
                      const SizedBox(width: 8),
                      _summary('Expenses', expense, const Color(0xFFFCA5A5)),
                      const SizedBox(width: 8),
                      _summary('Balance', balance,
                          balance < 0 ? const Color(0xFFFCA5A5) : kGold),
                    ],
                  ),
                  const SizedBox(height: 4),
                  const Text('Totals count approved entries only.',
                      style: TextStyle(color: Colors.white60, fontSize: 11)),
                ],
              ),
            ),
            if (role.canApproveFinance && pending > 0)
              Container(
                margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF4DB),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: kAmber),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.pending_actions, color: Color(0xFFB45309)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('$pending entr${pending == 1 ? 'y is' : 'ies are'} waiting for your approval',
                          style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF78350F),
                              fontSize: 13)),
                    ),
                    TextButton(
                      onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => PendingApprovals(role: role))),
                      child: const Text('Review'),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _chip('All', 'all'),
                    const SizedBox(width: 8),
                    _chip('Income', 'income'),
                    const SizedBox(width: 8),
                    _chip('Expenses', 'expense'),
                    const SizedBox(width: 8),
                    _chip('Pending', 'pending'),
                  ],
                ),
              ),
            ),
            Expanded(
              child: shown.isEmpty
                  ? const EmptyState(
                      icon: Icons.account_balance_wallet_outlined,
                      title: 'No entries here',
                      subtitle:
                          'Tap "Add entry" to record an offering, tithe, or expense.')
                  : ListView.builder(
                      padding: const EdgeInsets.only(top: 6, bottom: 96),
                      itemCount: shown.length,
                      itemBuilder: (context, i) {
                        final t = shown[i];
                        final isIncome = t['type'] == 'income';
                        final status = _status(t);
                        final color = status == 'approved'
                            ? (isIncome ? kGreen : kRed)
                            : kMuted;
                        final amount = ((t['amount'] as num?) ?? 0).toDouble();
                        final who = t['member_name'] as String?;
                        final note = _t(t['note']);
                        final d = parseDate(_t(t['date']));
                        final sub = [
                          fmtDate(d),
                          if (who != null && who.isNotEmpty) who,
                          if (note.isNotEmpty) note,
                        ].join('  \u2022  ');
                        return AppCard(
                          onTap: () => _open(_t(t['type']), t),
                          child: Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: color.withAlpha(32),
                                child: Icon(
                                    isIncome ? Icons.south_west : Icons.north_east,
                                    color: color),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(_t(t['category']),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w700)),
                                    Text(sub,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            color: kMuted, fontSize: 12)),
                                    _statusPill(status),
                                  ],
                                ),
                              ),
                              Text('${isIncome ? '+' : '-'}${money(amount)}',
                                  style: TextStyle(
                                      color: color,
                                      fontWeight: FontWeight.w800,
                                      decoration: status == 'rejected'
                                          ? TextDecoration.lineThrough
                                          : null)),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: kNavy,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Add entry'),
        onPressed: _addMenu,
      ),
    );
  }
}

// ---------------------------------------------------------- Approvals list

class PendingApprovals extends StatefulWidget {
  final UserRole role;
  const PendingApprovals({super.key, required this.role});

  @override
  State<PendingApprovals> createState() => _PendingApprovalsState();
}

class _PendingApprovalsState extends State<PendingApprovals> {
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
    final l = await Db.pendingTransactions();
    if (mounted) setState(() => items = l);
  }

  Future<void> _reject(Rec t) async {
    final reason = await _askReason(context);
    if (reason == null) return;
    await Db.decideTransaction(t['id'] as int, false, reason: reason);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Waiting for approval')),
      body: withBg(
        items.isEmpty
            ? const EmptyState(
                icon: Icons.task_alt,
                title: 'All caught up',
                subtitle: 'Entries recorded by the financial secretary appear here for your approval.')
            : ListView.builder(
                padding: const EdgeInsets.only(top: 8, bottom: 24),
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final t = items[i];
                  final isIncome = t['type'] == 'income';
                  final amount = ((t['amount'] as num?) ?? 0).toDouble();
                  final who = _t(t['member_name']);
                  final note = _t(t['note']);
                  return AppCard(
                    padding: const EdgeInsets.all(14),
                    onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => TransactionForm(
                                type: _t(t['type']),
                                existing: t,
                                role: widget.role))),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                  '${_t(t['category'])}${who.isEmpty ? '' : ' - $who'}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800, fontSize: 15)),
                            ),
                            Text('${isIncome ? '+' : '-'}${money(amount)}',
                                style: TextStyle(
                                    color: isIncome ? kGreen : kRed,
                                    fontWeight: FontWeight.w800)),
                          ],
                        ),
                        Text(
                            '${fmtDate(parseDate(_t(t['date'])))}  \u2022  recorded by ${_t(t['recorded_by']).isEmpty ? 'unknown' : _t(t['recorded_by'])}',
                            style: const TextStyle(color: kMuted, fontSize: 12)),
                        if (note.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(note, style: const TextStyle(fontSize: 13)),
                          ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                    backgroundColor: kGreen,
                                    foregroundColor: Colors.white),
                                onPressed: () =>
                                    Db.decideTransaction(t['id'] as int, true),
                                icon: const Icon(Icons.check),
                                label: const Text('Approve'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(foregroundColor: kRed),
                                onPressed: () => _reject(t),
                                icon: const Icon(Icons.close),
                                label: const Text('Reject'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}

// ------------------------------------------------------------------ Form

class TransactionForm extends StatefulWidget {
  final String type; // 'income' or 'expense'
  final Rec? existing;
  final UserRole role;
  const TransactionForm(
      {super.key, required this.type, this.existing, required this.role});

  @override
  State<TransactionForm> createState() => _TransactionFormState();
}

class _TransactionFormState extends State<TransactionForm> {
  final amount = TextEditingController();
  final note = TextEditingController();
  late String category;
  DateTime date = DateTime.now();
  int? memberId;
  String? memberName;
  String? error;
  bool busy = false;

  bool get isIncome => widget.type == 'income';
  UserRole get role => widget.role;

  String get status {
    final e = widget.existing;
    return e == null ? 'approved' : _status(e);
  }

  /// A financial secretary cannot change entries the pastor already approved.
  bool get locked =>
      widget.existing != null && status == 'approved' && !role.canApproveFinance;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final cats = isIncome ? kIncomeCats : kExpenseCats;
    category = (e?['category'] as String?) ?? cats.first;
    if (e != null) {
      amount.text = ((e['amount'] as num?) ?? 0).toDouble().toStringAsFixed(2);
      note.text = (e['note'] as String?) ?? '';
      date = parseDate(e['date'] as String);
      memberId = e['member_id'] as int?;
      memberName = e['member_name'] as String?;
    }
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
        context: context,
        initialDate: date,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100));
    if (d != null) setState(() => date = d);
  }

  Future<void> _pickMember() async {
    final m = await pickMember(context);
    if (m == null) return;
    setState(() {
      memberId = m['id'] as int;
      memberName = m['name'] as String?;
    });
  }

  Future<void> _save() async {
    final value = double.tryParse(amount.text.replaceAll(',', '').trim());
    if (value == null || value <= 0) {
      setState(() => error = 'Enter an amount greater than zero');
      return;
    }
    final e = widget.existing;
    final data = <String, Object?>{
      'type': widget.type,
      'category': category,
      'amount': value,
      'date': isoDate(date),
      'note': note.text.trim(),
      'member_id': isIncome ? memberId : null,
    };
    if (role.canApproveFinance) {
      if (e == null) {
        data['status'] = 'approved';
        data['decided_by'] = auditActor;
        data['decided_at'] = DateTime.now().toIso8601String();
      }
    } else {
      // Secretary entries always go to the pastor for approval.
      data['status'] = 'pending';
      if (e != null) {
        data['decided_by'] = null;
        data['decided_at'] = null;
        data['reject_reason'] = null;
      }
    }
    if (e != null) data['id'] = e['id'];
    await Db.saveTransaction(data);
    if (!mounted) return;
    if (!role.canApproveFinance) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Saved. Waiting for the pastor to approve it.')));
    }
    Navigator.pop(context);
  }

  Future<void> _decide(bool approve) async {
    String reason = '';
    if (!approve) {
      final r = await _askReason(context);
      if (r == null) return;
      reason = r;
    }
    await Db.decideTransaction(widget.existing!['id'] as int, approve, reason: reason);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _receipt() async {
    setState(() => busy = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await shareReceipt(prefs.getString('church') ?? 'Church', widget.existing!);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not create the PDF: $e')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _delete() async {
    final ok = await confirm(context, 'Delete this entry?', 'This cannot be undone.');
    if (!ok) return;
    await Db.deleteTransaction(widget.existing!['id'] as int);
    if (mounted) Navigator.pop(context);
  }

  Widget _banner() {
    final e = widget.existing;
    if (e == null) return const SizedBox.shrink();
    Color color;
    String text;
    if (status == 'pending') {
      color = kAmber;
      text = 'Waiting for the pastor\u2019s approval. Not counted in totals yet.';
    } else if (status == 'rejected') {
      color = kRed;
      final r = _t(e['reject_reason']);
      text = 'Rejected${r.isEmpty ? '' : ': $r'}. ${role.canApproveFinance ? '' : 'Correct it and save to send it again.'}';
    } else {
      color = kGreen;
      final by = _t(e['decided_by']);
      text = by.isEmpty ? 'Approved.' : 'Approved by $by.';
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withAlpha(28),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withAlpha(120)),
      ),
      child: Text(text,
          style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cats = isIncome ? kIncomeCats : kExpenseCats;
    final color = isIncome ? kGreen : kRed;
    final e = widget.existing;

    return Scaffold(
      appBar: AppBar(
        title: Text(isIncome ? 'Income' : 'Expense'),
        actions: [
          if (e != null && role.canDeleteFinance)
            IconButton(icon: const Icon(Icons.delete_outline), onPressed: _delete),
        ],
      ),
      body: withBg(
        ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _banner(),
            IgnorePointer(
              ignoring: locked,
              child: Opacity(
                opacity: locked ? 0.65 : 1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: color.withAlpha(25),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(isIncome ? 'Amount received' : 'Amount spent',
                              style: TextStyle(
                                  color: color, fontWeight: FontWeight.w700)),
                          TextField(
                            controller: amount,
                            autofocus: e == null,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            style: TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.w800,
                                color: color),
                            decoration: InputDecoration(
                              prefixText: 'GH\u20B5 ',
                              prefixStyle: TextStyle(
                                  fontSize: 30,
                                  fontWeight: FontWeight.w800,
                                  color: color),
                              border: InputBorder.none,
                              hintText: '0.00',
                              errorText: error,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SectionTitle('Category'),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final c in cats)
                            ChoiceChip(
                              label: Text(c),
                              selected: category == c,
                              onSelected: (_) => setState(() => category = c),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: _pickDate,
                      icon: const Icon(Icons.calendar_today),
                      label: Text('${weekdayName(date)}, ${fmtDate(date)}'),
                      style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(50),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14))),
                    ),
                    if (isIncome) ...[
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _pickMember,
                        icon: const Icon(Icons.person_outline),
                        label: Text(memberName == null
                            ? 'Link to a member (optional)'
                            : 'Member: $memberName'),
                        style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(50),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14))),
                      ),
                      if (memberName != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () => setState(() {
                              memberId = null;
                              memberName = null;
                            }),
                            child: const Text('Remove member link'),
                          ),
                        ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: note,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: deco('Note (optional)', icon: Icons.notes),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            if (!locked)
              FilledButton(
                style: bigButton,
                onPressed: _save,
                child: Text(role.canApproveFinance
                    ? 'Save entry'
                    : (e == null ? 'Submit for approval' : 'Save and resubmit')),
              ),
            if (e != null && role.canApproveFinance && status != 'approved') ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(50),
                          backgroundColor: kGreen,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14))),
                      onPressed: () => _decide(true),
                      icon: const Icon(Icons.check),
                      label: const Text('Approve'),
                    ),
                  ),
                  if (status == 'pending') ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(50),
                            foregroundColor: kRed,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14))),
                        onPressed: () => _decide(false),
                        icon: const Icon(Icons.close),
                        label: const Text('Reject'),
                      ),
                    ),
                  ],
                ],
              ),
            ],
            if (e != null && status == 'approved') ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: busy ? null : _receipt,
                icon: const Icon(Icons.receipt_long),
                label: Text(busy
                    ? 'Creating PDF...'
                    : (isIncome ? 'Receipt (PDF)' : 'Payment voucher (PDF)')),
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14))),
              ),
            ],
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
