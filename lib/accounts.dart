import 'package:flutter/material.dart';

import 'db.dart';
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

// ------------------------------------------------------------------- Tab

class AccountsTab extends StatefulWidget {
  const AccountsTab({super.key});

  @override
  State<AccountsTab> createState() => _AccountsTabState();
}

class _AccountsTabState extends State<AccountsTab> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  String filter = 'all';
  List<Rec> items = [];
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
    final l = await Db.transactions(month);
    final t = await Db.totals(month);
    if (!mounted) return;
    setState(() {
      items = l;
      totals = t;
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
            builder: (_) => TransactionForm(type: type, existing: existing)));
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
                      color: tint,
                      fontSize: 15,
                      fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final income = totals['income'] ?? 0.0;
    final expense = totals['expense'] ?? 0.0;
    final balance = income - expense;
    final shown =
        items.where((t) => filter == 'all' || t['type'] == filter).toList();

    return Scaffold(
      body: withBg(Column(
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
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                _chip('All', 'all'),
                const SizedBox(width: 8),
                _chip('Income', 'income'),
                const SizedBox(width: 8),
                _chip('Expenses', 'expense'),
              ],
            ),
          ),
          Expanded(
            child: shown.isEmpty
                ? const EmptyState(
                    icon: Icons.account_balance_wallet_outlined,
                    title: 'No entries this month',
                    subtitle:
                        'Tap "Add entry" to record an offering, tithe, or expense.')
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 6, bottom: 96),
                    itemCount: shown.length,
                    itemBuilder: (context, i) {
                      final t = shown[i];
                      final isIncome = t['type'] == 'income';
                      final color = isIncome ? kGreen : kRed;
                      final amount = ((t['amount'] as num?) ?? 0).toDouble();
                      final who = t['member_name'] as String?;
                      final note = (t['note'] as String?) ?? '';
                      final d = parseDate(t['date'] as String);
                      final sub = [
                        fmtDate(d),
                        if (who != null && who.isNotEmpty) who,
                        if (note.isNotEmpty) note,
                      ].join('  •  ');
                      return AppCard(
                        onTap: () => _open(t['type'] as String, t),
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
                                  Text((t['category'] as String?) ?? '',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700)),
                                  Text(sub,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          color: kMuted, fontSize: 12)),
                                ],
                              ),
                            ),
                            Text(
                                '${isIncome ? '+' : '-'}${money(amount)}',
                                style: TextStyle(
                                    color: color, fontWeight: FontWeight.w800)),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      )),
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

// ------------------------------------------------------------------ Form

class TransactionForm extends StatefulWidget {
  final String type; // 'income' or 'expense'
  final Rec? existing;
  const TransactionForm({super.key, required this.type, this.existing});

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

  bool get isIncome => widget.type == 'income';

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
    final data = <String, Object?>{
      'type': widget.type,
      'category': category,
      'amount': value,
      'date': isoDate(date),
      'note': note.text.trim(),
      'member_id': isIncome ? memberId : null,
    };
    if (widget.existing != null) data['id'] = widget.existing!['id'];
    await Db.saveTransaction(data);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final ok = await confirm(context, 'Delete this entry?', 'This cannot be undone.');
    if (!ok) return;
    await Db.deleteTransaction(widget.existing!['id'] as int);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final cats = isIncome ? kIncomeCats : kExpenseCats;
    final color = isIncome ? kGreen : kRed;
    return Scaffold(
      appBar: AppBar(
        title: Text(isIncome ? 'Income' : 'Expense'),
        actions: [
          if (widget.existing != null)
            IconButton(icon: const Icon(Icons.delete_outline), onPressed: _delete),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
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
                    style: TextStyle(color: color, fontWeight: FontWeight.w700)),
                TextField(
                  controller: amount,
                  autofocus: widget.existing == null,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: TextStyle(
                      fontSize: 30, fontWeight: FontWeight.w800, color: color),
                  decoration: InputDecoration(
                    prefixText: 'GH₵ ',
                    prefixStyle: TextStyle(
                        fontSize: 30, fontWeight: FontWeight.w800, color: color),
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
          const SizedBox(height: 20),
          FilledButton(
              style: bigButton, onPressed: _save, child: const Text('Save entry')),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
