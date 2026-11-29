import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'db.dart';
import 'util.dart';
import 'widgets.dart';

const _qrPrefix = 'CHURCH-MEMBER:';

/// Asks for a service name and date, creates it, then opens it.
Future<void> startNewService(BuildContext context, UserRole role) async {
  final result = await showModalBottomSheet<Map<String, String>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => const NewServiceSheet(),
  );
  if (result == null) return;
  final id = await Db.createService(result['name']!, result['date']!);
  if (!context.mounted) return;
  await Navigator.push(context,
      MaterialPageRoute(builder: (_) => ServiceScreen(serviceId: id, role: role)));
}

class NewServiceSheet extends StatefulWidget {
  const NewServiceSheet({super.key});

  @override
  State<NewServiceSheet> createState() => _NewServiceSheetState();
}

class _NewServiceSheetState extends State<NewServiceSheet> {
  final name = TextEditingController(text: 'Sunday Service');
  DateTime date = DateTime.now();
  static const presets = [
    'Sunday Service',
    'Midweek Service',
    'Prayer Meeting',
    'Special Service'
  ];

  Future<void> _pickDate() async {
    final d = await showDatePicker(
        context: context,
        initialDate: date,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100));
    if (d != null) setState(() => date = d);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 20, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('New service',
              style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w800, color: kNavy)),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            children: [
              for (final s in presets)
                ChoiceChip(
                  label: Text(s),
                  selected: name.text == s,
                  onSelected: (_) => setState(() => name.text = s),
                ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: name,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => setState(() {}),
            decoration: deco('Service name', icon: Icons.event_note),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _pickDate,
            icon: const Icon(Icons.calendar_today),
            label: Text('${weekdayName(date)}, ${fmtDate(date)}'),
            style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48)),
          ),
          const SizedBox(height: 16),
          FilledButton(
            style: bigButton,
            onPressed: () {
              final n = name.text.trim().isEmpty
                  ? 'Service'
                  : name.text.trim();
              Navigator.pop(context, {'name': n, 'date': isoDate(date)});
            },
            child: const Text('Start taking attendance'),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------- Tab

class AttendanceTab extends StatefulWidget {
  final UserRole role;
  const AttendanceTab({super.key, required this.role});

  @override
  State<AttendanceTab> createState() => _AttendanceTabState();
}

class _AttendanceTabState extends State<AttendanceTab> {
  List<Rec> services = [];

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
    final l = await Db.services();
    if (mounted) setState(() => services = l);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: withBg(Column(
        children: [
          GradientHeader(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Attendance',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 26,
                        fontWeight: FontWeight.w800)),
                Text('${services.length} service(s) recorded',
                    style: const TextStyle(color: Colors.white70)),
              ],
            ),
          ),
          Expanded(
            child: services.isEmpty
                ? const EmptyState(
                    icon: Icons.fact_check_outlined,
                    title: 'No services yet',
                    subtitle:
                        'Tap "New service", then scan member QR codes or tick names to mark attendance.')
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 10, bottom: 96),
                    itemCount: services.length,
                    itemBuilder: (context, i) {
                      final s = services[i];
                      final d = parseDate(s['date'] as String);
                      return AppCard(
                        onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => ServiceScreen(
                                    serviceId: s['id'] as int,
                                    role: widget.role))),
                        child: Row(
                          children: [
                            Container(
                              width: 46,
                              height: 46,
                              decoration: BoxDecoration(
                                color: kNavy.withAlpha(25),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Icon(Icons.event_available,
                                  color: kNavy),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(s['name'] as String,
                                      style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700)),
                                  Text('${weekdayName(d)}, ${fmtDate(d)}',
                                      style: const TextStyle(color: kMuted)),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: kGreen.withAlpha(30),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text('${s['cnt']} present',
                                  style: const TextStyle(
                                      color: kGreen,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12)),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      )),
      floatingActionButton: widget.role.canTakeAttendance
          ? FloatingActionButton.extended(
              backgroundColor: kNavy,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text('New service'),
              onPressed: () => startNewService(context, widget.role),
            )
          : null,
    );
  }
}

// --------------------------------------------------------- Service screen

class ServiceScreen extends StatefulWidget {
  final int serviceId;
  final UserRole role;
  const ServiceScreen({super.key, required this.serviceId, required this.role});

  @override
  State<ServiceScreen> createState() => _ServiceScreenState();
}

class _ServiceScreenState extends State<ServiceScreen> {
  Rec? service;
  List<Rec> attendees = [];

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
    final s = await Db.serviceById(widget.serviceId);
    final a = await Db.attendees(widget.serviceId);
    if (!mounted) return;
    setState(() {
      service = s;
      attendees = a;
    });
  }

  Future<void> _delete() async {
    final ok = await confirm(context, 'Delete this service?',
        'The attendance records for it will be removed.');
    if (!ok) return;
    await Db.deleteService(widget.serviceId);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = service;
    if (s == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final d = parseDate(s['date'] as String);
    final role = widget.role;
    return Scaffold(
      body: withBg(ListView(
        padding: EdgeInsets.zero,
        children: [
          GradientHeader(
            bottomPadding: 24,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_back, color: Colors.white),
                      onPressed: () => Navigator.pop(context),
                    ),
                    const Spacer(),
                    if (role.canDeleteServices)
                      IconButton(
                        icon: const Icon(Icons.delete_outline,
                            color: Colors.white),
                        onPressed: _delete,
                      ),
                  ],
                ),
                Text(s['name'] as String,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w800)),
                Text('${weekdayName(d)}, ${fmtDate(d)}',
                    style: const TextStyle(color: Colors.white70)),
                const SizedBox(height: 12),
                Text('${attendees.length} present',
                    style: const TextStyle(
                        color: kGold,
                        fontSize: 30,
                        fontWeight: FontWeight.w800)),
              ],
            ),
          ),
          if (role.canTakeAttendance)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: bigButton,
                    onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) =>
                                ScanScreen(serviceId: widget.serviceId))),
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('Scan QR'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) =>
                                ManualMarkScreen(serviceId: widget.serviceId))),
                    icon: const Icon(Icons.checklist),
                    label: const Text('Mark by name'),
                  ),
                ),
              ],
            ),
          ),
          const SectionTitle('Present'),
          if (attendees.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Text('Nobody marked yet. Scan a QR code or mark by name.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: kMuted)),
            ),
          for (final a in attendees)
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  avatar(a['photo'] as String?, (a['name'] as String?) ?? ''),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text((a['name'] as String?) ?? '',
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text('Arrived ${fmtTime((a['at_time'] as String?) ?? '')}',
                            style: const TextStyle(color: kMuted, fontSize: 12)),
                      ],
                    ),
                  ),
                  if (role.canTakeAttendance)
                  IconButton(
                    icon: const Icon(Icons.close, color: kMuted),
                    tooltip: 'Remove',
                    onPressed: () =>
                        Db.unmark(widget.serviceId, a['id'] as int),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 24),
        ],
      )),
    );
  }
}

// ------------------------------------------------------------ QR scanner

class ScanScreen extends StatefulWidget {
  final int serviceId;
  const ScanScreen({super.key, required this.serviceId});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  bool _busy = false;
  String? _last;
  DateTime _lastAt = DateTime.fromMillisecondsSinceEpoch(0);
  Rec? member;
  String status = 'Point the camera at a member QR code';
  Color statusColor = kMuted;
  int scanned = 0;

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_busy) return;
    for (final b in capture.barcodes) {
      final v = b.rawValue;
      if (v == null) continue;
      final now = DateTime.now();
      if (v == _last && now.difference(_lastAt).inSeconds < 3) return;
      _last = v;
      _lastAt = now;
      _busy = true;
      try {
        if (!v.startsWith(_qrPrefix)) {
          if (!mounted) return;
          setState(() {
            member = null;
            status = 'Not a member QR code';
            statusColor = kRed;
          });
          return;
        }
        final id = int.tryParse(v.substring(_qrPrefix.length));
        final m = id == null ? null : await Db.memberById(id);
        if (id == null || m == null) {
          if (!mounted) return;
          setState(() {
            member = null;
            status = 'Member not found in this register';
            statusColor = kRed;
          });
          return;
        }
        final added = await Db.markPresent(widget.serviceId, id);
        if (!mounted) return;
        setState(() {
          member = m;
          if (added) {
            scanned++;
            status = 'Marked present';
            statusColor = kGreen;
          } else {
            status = 'Already marked present';
            statusColor = kAmber;
          }
        });
      } finally {
        _busy = false;
      }
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = member;
    return Scaffold(
      appBar: AppBar(title: Text('Scan QR  •  $scanned marked')),
      body: Stack(
        children: [
          MobileScanner(onDetect: _onDetect),
          Center(
            child: Container(
              width: 250,
              height: 250,
              decoration: BoxDecoration(
                border: Border.all(color: kGold, width: 3),
                borderRadius: BorderRadius.circular(24),
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                children: [
                  if (m != null) ...[
                    avatar(m['photo'] as String?, (m['name'] as String?) ?? '',
                        r: 26),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (m != null)
                          Text((m['name'] as String?) ?? '',
                              style: const TextStyle(
                                  fontSize: 17, fontWeight: FontWeight.w800)),
                        Text(status,
                            style: TextStyle(
                                color: statusColor,
                                fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------- Manual marking

class ManualMarkScreen extends StatefulWidget {
  final int serviceId;
  const ManualMarkScreen({super.key, required this.serviceId});

  @override
  State<ManualMarkScreen> createState() => _ManualMarkScreenState();
}

class _ManualMarkScreenState extends State<ManualMarkScreen> {
  List<Rec> members = [];
  Set<int> present = {};
  final search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await Db.members(search.text.trim());
    final ids = await Db.presentIds(widget.serviceId);
    if (!mounted) return;
    setState(() {
      members = l;
      present = ids;
    });
  }

  Future<void> _toggle(int id) async {
    if (present.contains(id)) {
      await Db.unmark(widget.serviceId, id);
    } else {
      await Db.markPresent(widget.serviceId, id);
    }
    final ids = await Db.presentIds(widget.serviceId);
    if (mounted) setState(() => present = ids);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Mark by name  •  ${present.length} present')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: search,
              onChanged: (_) => _load(),
              decoration: searchDeco('Search members'),
            ),
          ),
          Expanded(
            child: members.isEmpty
                ? const EmptyState(
                    icon: Icons.people_outline,
                    title: 'No members found',
                    subtitle: 'Register members first, then mark them here.')
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: members.length,
                    itemBuilder: (context, i) {
                      final m = members[i];
                      final id = m['id'] as int;
                      final here = present.contains(id);
                      return AppCard(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        onTap: () => _toggle(id),
                        child: Row(
                          children: [
                            avatar(m['photo'] as String?,
                                (m['name'] as String?) ?? ''),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text((m['name'] as String?) ?? '',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600)),
                            ),
                            Icon(
                              here
                                  ? Icons.check_circle
                                  : Icons.radio_button_unchecked,
                              color: here ? kGreen : kMuted,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
