import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'db.dart';
import 'documents.dart';
import 'util.dart';
import 'widgets.dart';

const kGroups = [
  'General',
  'Choir',
  'Youth',
  'Men',
  'Women',
  'Children',
  'Ushers',
  'Elders',
];

String _group(Rec m) {
  final g = (m['group_name'] as String?) ?? '';
  return g.isEmpty ? 'General' : g;
}

int? _age(String? dob) {
  if (dob == null || dob.isEmpty) return null;
  final d = DateTime.tryParse(dob);
  if (d == null) return null;
  final now = DateTime.now();
  var a = now.year - d.year;
  if (now.month < d.month || (now.month == d.month && now.day < d.day)) a--;
  return a < 0 ? null : a;
}

// ----------------------------------------------------------------- Tab

class MembersTab extends StatefulWidget {
  final UserRole role;
  const MembersTab({super.key, required this.role});

  @override
  State<MembersTab> createState() => _MembersTabState();
}

class _MembersTabState extends State<MembersTab> {
  List<Rec> members = [];
  List<String> groups = [];
  String groupFilter = 'All';
  final search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
    dataVersion.addListener(_load);
  }

  @override
  void dispose() {
    dataVersion.removeListener(_load);
    search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final l = await Db.members(search.text.trim());
    final g = await Db.memberGroups();
    if (!mounted) return;
    setState(() {
      members = l;
      groups = [for (final r in g) (r['grp'] as String?) ?? 'General'];
      if (groupFilter != 'All' && !groups.contains(groupFilter)) {
        groupFilter = 'All';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final role = widget.role;
    final shown = members
        .where((m) => groupFilter == 'All' || _group(m) == groupFilter)
        .toList();

    return Scaffold(
      body: withBg(
        Column(
          children: [
            GradientHeader(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Members',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          fontWeight: FontWeight.w800)),
                  Text('${shown.length} shown',
                      style: const TextStyle(color: Colors.white70)),
                  const SizedBox(height: 14),
                  TextField(
                    controller: search,
                    onChanged: (_) => _load(),
                    decoration: searchDeco('Search name, phone or location'),
                  ),
                ],
              ),
            ),
            if (groups.length > 1)
              SizedBox(
                height: 52,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  children: [
                    for (final g in ['All', ...groups])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(g),
                          selected: groupFilter == g,
                          onSelected: (_) => setState(() => groupFilter = g),
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: shown.isEmpty
                  ? EmptyState(
                      icon: Icons.people_outline,
                      title: 'No members yet',
                      subtitle: role.canEditMembers
                          ? 'Tap "Add member" to register your first member.'
                          : 'Members registered by the church will appear here.')
                  : ListView.builder(
                      padding: const EdgeInsets.only(top: 8, bottom: 96),
                      itemCount: shown.length,
                      itemBuilder: (context, i) {
                        final m = shown[i];
                        final sub = [m['phone'], m['location']]
                            .where((e) => e != null && e.toString().isNotEmpty)
                            .join('  \u2022  ');
                        return AppCard(
                          onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => MemberDetail(
                                      id: m['id'] as int, role: role))),
                          child: Row(
                            children: [
                              avatar(m['photo'] as String?,
                                  (m['name'] as String?) ?? '',
                                  r: 26),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text((m['name'] as String?) ?? '',
                                        style: const TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700)),
                                    if (sub.isNotEmpty)
                                      Text(sub,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style:
                                              const TextStyle(color: kMuted)),
                                    Text(_group(m),
                                        style: const TextStyle(
                                            color: kNavy,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700)),
                                  ],
                                ),
                              ),
                              const Icon(Icons.chevron_right, color: kMuted),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      floatingActionButton: role.canEditMembers
          ? FloatingActionButton.extended(
              backgroundColor: kNavy,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.person_add),
              label: const Text('Add member'),
              onPressed: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => MemberForm(role: role))),
            )
          : null,
    );
  }
}

// ------------------------------------------------------------ Member picker

/// Opens a searchable list and returns the chosen member (or null).
Future<Rec?> pickMember(BuildContext context) {
  return Navigator.push<Rec>(
      context, MaterialPageRoute(builder: (_) => const MemberPicker()));
}

class MemberPicker extends StatefulWidget {
  const MemberPicker({super.key});

  @override
  State<MemberPicker> createState() => _MemberPickerState();
}

class _MemberPickerState extends State<MemberPicker> {
  List<Rec> members = [];
  final search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await Db.members(search.text.trim());
    if (mounted) setState(() => members = l);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Choose member')),
      body: withBg(
        Column(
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
                      icon: Icons.search_off,
                      title: 'No members found',
                      subtitle: 'Try a different name.')
                  : ListView.builder(
                      itemCount: members.length,
                      itemBuilder: (context, i) {
                        final m = members[i];
                        return AppCard(
                          onTap: () => Navigator.pop(context, m),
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
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ Member form

class MemberForm extends StatefulWidget {
  final Rec? member;
  final UserRole role;
  const MemberForm({super.key, this.member, required this.role});

  @override
  State<MemberForm> createState() => _MemberFormState();
}

class _MemberFormState extends State<MemberForm> {
  final _key = GlobalKey<FormState>();
  late final TextEditingController name, phone, location, card, insurance, bio;
  String? photo;
  String gender = '';
  String? dob;
  String group = 'General';
  String leadership = '';
  int branchId = 1;
  List<String> deptNames = List<String>.from(kGroups);
  List<Rec> branchList = [];

  @override
  void initState() {
    super.initState();
    final m = widget.member;
    String v(String k) => (m?[k] ?? '') as String;
    name = TextEditingController(text: v('name'));
    phone = TextEditingController(text: v('phone'));
    location = TextEditingController(text: v('location'));
    card = TextEditingController(text: v('ghana_card'));
    insurance = TextEditingController(text: v('insurance'));
    bio = TextEditingController(text: v('bio'));
    photo = m?['photo'] as String?;
    gender = v('gender');
    final d = v('dob');
    dob = d.isEmpty ? null : d;
    if (m != null) group = _group(m);
    leadership = v('leadership_role');
    branchId = (m?['branch_id'] as int?) ?? Db.currentBranch;
    _loadExtras();
  }

  Future<void> _loadExtras() async {
    final d = await Db.departments();
    final b = await Db.branches();
    if (!mounted) return;
    setState(() {
      final names = [for (final r in d) (r['name'] as String?) ?? '']
          .where((e) => e.isNotEmpty)
          .toList();
      if (names.isNotEmpty) deptNames = names;
      branchList = b;
    });
  }

  Future<void> _pick(ImageSource src) async {
    final x = await ImagePicker()
        .pickImage(source: src, maxWidth: 800, imageQuality: 70);
    if (x == null) return;
    final dir = await getApplicationDocumentsDirectory();
    final folder = Directory(p.join(dir.path, 'photos'));
    await folder.create(recursive: true);
    final dest =
        p.join(folder.path, '${DateTime.now().millisecondsSinceEpoch}.jpg');
    await File(x.path).copy(dest);
    setState(() => photo = dest);
  }

  void _photoMenu() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(children: [
          ListTile(
            leading: const Icon(Icons.photo_camera),
            title: const Text('Take photo'),
            onTap: () {
              Navigator.pop(ctx);
              _pick(ImageSource.camera);
            },
          ),
          ListTile(
            leading: const Icon(Icons.photo_library),
            title: const Text('Choose from gallery'),
            onTap: () {
              Navigator.pop(ctx);
              _pick(ImageSource.gallery);
            },
          ),
        ]),
      ),
    );
  }

  Future<void> _pickDob() async {
    final initial = dob == null ? DateTime(1990) : parseDate(dob!);
    final d = await showDatePicker(
        context: context,
        initialDate: initial,
        firstDate: DateTime(1900),
        lastDate: DateTime.now());
    if (d != null) setState(() => dob = isoDate(d));
  }

  Future<void> _save() async {
    if (!_key.currentState!.validate()) return;
    final data = <String, Object?>{
      'name': name.text.trim(),
      'phone': phone.text.trim(),
      'location': location.text.trim(),
      'bio': bio.text.trim(),
      'photo': photo,
      'gender': gender,
      'dob': dob ?? '',
      'group_name': group,
      'leadership_role': leadership,
      'branch_id': branchId,
    };
    if (widget.role.canSeeIds) {
      data['ghana_card'] = card.text.trim();
      data['insurance'] = insurance.text.trim();
    }
    if (widget.member != null) data['id'] = widget.member!['id'];
    await Db.saveMember(data);
    if (mounted) Navigator.pop(context, true);
  }

  Widget _field(TextEditingController c, String label, IconData icon,
      {TextInputType? type, int lines = 1, bool required = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextFormField(
        controller: c,
        keyboardType: type,
        maxLines: lines,
        textCapitalization: type == null
            ? TextCapitalization.sentences
            : TextCapitalization.none,
        validator: required
            ? (v) => (v == null || v.trim().isEmpty) ? 'Required' : null
            : null,
        decoration: deco(label, icon: icon),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final groups = deptNames.contains(group) ? deptNames : [...deptNames, group];
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.member == null ? 'Add member' : 'Edit member')),
      body: withBg(
        Form(
          key: _key,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Center(
                child: GestureDetector(
                  onTap: _photoMenu,
                  child: Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      avatar(photo, name.text, r: 58),
                      const CircleAvatar(
                        radius: 17,
                        backgroundColor: kNavy,
                        child: Icon(Icons.camera_alt,
                            size: 16, color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              const Center(
                child:
                    Text('Tap to add a photo', style: TextStyle(color: kMuted)),
              ),
              const SizedBox(height: 18),
              _field(name, 'Full name', Icons.person_outline, required: true),
              _field(phone, 'Phone number', Icons.phone_outlined,
                  type: TextInputType.phone),
              _field(location, 'Location / address', Icons.place_outlined),
              if (widget.role.canSeeIds) ...[
                _field(card, 'Ghana Card number', Icons.badge_outlined,
                    type: TextInputType.text),
                _field(insurance, 'Health insurance (NHIS) number',
                    Icons.health_and_safety_outlined,
                    type: TextInputType.text),
              ],
              const Text('Gender',
                  style: TextStyle(fontWeight: FontWeight.w700, color: kNavy)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  for (final g in const ['Male', 'Female'])
                    ChoiceChip(
                      label: Text(g),
                      selected: gender == g,
                      onSelected: (_) =>
                          setState(() => gender = gender == g ? '' : g),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: _pickDob,
                icon: const Icon(Icons.cake_outlined),
                label: Text(dob == null
                    ? 'Date of birth (optional)'
                    : 'Born ${fmtDate(parseDate(dob!))}'),
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14))),
              ),
              if (dob != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() => dob = null),
                    child: const Text('Remove date of birth'),
                  ),
                ),
              const SizedBox(height: 10),
              const Text('Group / ministry',
                  style: TextStyle(fontWeight: FontWeight.w700, color: kNavy)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 2,
                children: [
                  for (final g in groups)
                    ChoiceChip(
                      label: Text(g),
                      selected: group == g,
                      onSelected: (_) => setState(() => group = g),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              const Text('Leadership role (if any)',
                  style: TextStyle(fontWeight: FontWeight.w700, color: kNavy)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 2,
                children: [
                  ChoiceChip(
                    label: const Text('None'),
                    selected: leadership.isEmpty,
                    onSelected: (_) => setState(() => leadership = ''),
                  ),
                  for (final t in kLeadershipTitles)
                    ChoiceChip(
                      label: Text(t),
                      selected: leadership == t,
                      onSelected: (_) => setState(() => leadership = t),
                    ),
                ],
              ),
              if (branchList.length > 1 && widget.role.canSeeAllBranches) ...[
                const SizedBox(height: 14),
                const Text('Branch',
                    style: TextStyle(fontWeight: FontWeight.w700, color: kNavy)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final b in branchList)
                      ChoiceChip(
                        label: Text((b['name'] as String?) ?? ''),
                        selected: branchId == b['id'],
                        onSelected: (_) =>
                            setState(() => branchId = b['id'] as int),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              _field(bio, 'Bio', Icons.notes, lines: 4),
              FilledButton(
                  style: bigButton,
                  onPressed: _save,
                  child: const Text('Save member')),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------- Member detail

class MemberDetail extends StatefulWidget {
  final int id;
  final UserRole role;
  const MemberDetail({super.key, required this.id, required this.role});

  @override
  State<MemberDetail> createState() => _MemberDetailState();
}

class _MemberDetailState extends State<MemberDetail> {
  Rec? m;
  int attended = 0;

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
    final r = await Db.memberById(widget.id);
    final c = await Db.memberAttendanceCount(widget.id);
    if (mounted) {
      setState(() {
        m = r;
        attended = c;
      });
    }
  }

  Future<void> _delete() async {
    final ok = await confirm(context, 'Delete member?',
        'This also removes their attendance records.');
    if (!ok) return;
    await Db.deleteMember(widget.id);
    if (mounted) Navigator.pop(context);
  }

  Widget _row(IconData icon, String label, Object? value) {
    final text = value?.toString() ?? '';
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: kNavy, size: 22),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(fontSize: 12, color: kMuted)),
                Text(text, style: const TextStyle(fontSize: 15)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mem = m;
    final role = widget.role;
    if (mem == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final name = (mem['name'] as String?) ?? '';
    final dob = mem['dob'] as String?;
    final age = _age(dob);
    final dobText = (dob == null || dob.isEmpty)
        ? ''
        : '${fmtDate(parseDate(dob))}${age == null ? '' : '  (age $age)'}';

    return Scaffold(
      body: withBg(
        ListView(
          padding: EdgeInsets.zero,
          children: [
            GradientHeader(
              bottomPadding: 24,
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                        onPressed: () => Navigator.pop(context),
                      ),
                      const Spacer(),
                      if (role.canEditMembers)
                        IconButton(
                          icon: const Icon(Icons.edit, color: Colors.white),
                          onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) =>
                                      MemberForm(member: mem, role: role))),
                        ),
                      if (role.canDeleteMembers)
                        IconButton(
                          icon: const Icon(Icons.delete_outline,
                              color: Colors.white),
                          onPressed: _delete,
                        ),
                    ],
                  ),
                  CircleAvatar(
                    radius: 56,
                    backgroundColor: kGold,
                    child: CircleAvatar(
                      radius: 53,
                      backgroundColor: Colors.white,
                      child: avatar(mem['photo'] as String?, name, r: 50),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(name,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text('${_group(mem)}  \u2022  attended $attended service(s)',
                      style: const TextStyle(color: Colors.white70)),
                ],
              ),
            ),
            const SectionTitle('Details'),
            AppCard(
              child: Column(
                children: [
                  _row(Icons.phone_outlined, 'Phone', mem['phone']),
                  _row(Icons.place_outlined, 'Location', mem['location']),
                  _row(Icons.person_outline, 'Gender', mem['gender']),
                  _row(Icons.workspace_premium, 'Leadership role',
                      mem['leadership_role']),
                  _row(Icons.cake_outlined, 'Date of birth', dobText),
                  if (role.canSeeIds) ...[
                    _row(Icons.badge_outlined, 'Ghana Card', mem['ghana_card']),
                    _row(Icons.health_and_safety_outlined, 'Health insurance',
                        mem['insurance']),
                  ],
                  _row(Icons.notes, 'Bio', mem['bio']),
                ],
              ),
            ),
            const SectionTitle('Member QR code'),
            AppCard(
              child: Column(
                children: [
                  QrImageView(
                    data: 'CHURCH-MEMBER:${mem['id']}',
                    version: QrVersions.auto,
                    size: 200,
                    backgroundColor: Colors.white,
                  ),
                  const Text('Scan this at the door to mark attendance',
                      style: TextStyle(color: kMuted, fontSize: 12)),
                ],
              ),
            ),
            if (role.canEditMembers)
              AppCard(
                child: FilledButton.icon(
                  style: bigButton,
                  onPressed: () async {
                    final prefs = await SharedPreferences.getInstance();
                    try {
                      await shareIdCard(prefs.getString('church') ?? 'Church', mem);
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Could not create the ID card: $e')));
                      }
                    }
                  },
                  icon: const Icon(Icons.badge),
                  label: const Text('Church ID card (PDF)'),
                ),
              ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
