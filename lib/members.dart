import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'db.dart';
import 'widgets.dart';

// ----------------------------------------------------------------- Tab

class MembersTab extends StatefulWidget {
  const MembersTab({super.key});

  @override
  State<MembersTab> createState() => _MembersTabState();
}

class _MembersTabState extends State<MembersTab> {
  List<Rec> members = [];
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
    if (mounted) setState(() => members = l);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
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
                Text('${members.length} shown',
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
          Expanded(
            child: members.isEmpty
                ? const EmptyState(
                    icon: Icons.people_outline,
                    title: 'No members yet',
                    subtitle: 'Tap "Add member" to register your first member.')
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 8, bottom: 96),
                    itemCount: members.length,
                    itemBuilder: (context, i) {
                      final m = members[i];
                      final sub = [m['phone'], m['location']]
                          .where((e) => e != null && e.toString().isNotEmpty)
                          .join('  •  ');
                      return AppCard(
                        onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) =>
                                    MemberDetail(id: m['id'] as int))),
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
                                        style: const TextStyle(color: kMuted)),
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
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: kNavy,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.person_add),
        label: const Text('Add member'),
        onPressed: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => const MemberForm())),
      ),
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
    );
  }
}

// ------------------------------------------------------------ Member form

class MemberForm extends StatefulWidget {
  final Rec? member;
  const MemberForm({super.key, this.member});

  @override
  State<MemberForm> createState() => _MemberFormState();
}

class _MemberFormState extends State<MemberForm> {
  final _key = GlobalKey<FormState>();
  late final TextEditingController name, phone, location, card, insurance, bio;
  String? photo;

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

  Future<void> _save() async {
    if (!_key.currentState!.validate()) return;
    final data = <String, Object?>{
      'name': name.text.trim(),
      'phone': phone.text.trim(),
      'location': location.text.trim(),
      'ghana_card': card.text.trim(),
      'insurance': insurance.text.trim(),
      'bio': bio.text.trim(),
      'photo': photo,
    };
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
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.member == null ? 'Add member' : 'Edit member')),
      body: Form(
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
                      child: Icon(Icons.camera_alt, size: 16, color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            const Center(
              child: Text('Tap to add a photo', style: TextStyle(color: kMuted)),
            ),
            const SizedBox(height: 18),
            _field(name, 'Full name', Icons.person_outline, required: true),
            _field(phone, 'Phone number', Icons.phone_outlined,
                type: TextInputType.phone),
            _field(location, 'Location / address', Icons.place_outlined),
            _field(card, 'Ghana Card number', Icons.badge_outlined,
                type: TextInputType.text),
            _field(insurance, 'Health insurance (NHIS) number',
                Icons.health_and_safety_outlined,
                type: TextInputType.text),
            _field(bio, 'Bio', Icons.notes, lines: 4),
            const SizedBox(height: 4),
            FilledButton(
                style: bigButton, onPressed: _save, child: const Text('Save member')),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------- Member detail

class MemberDetail extends StatefulWidget {
  final int id;
  const MemberDetail({super.key, required this.id});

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
    final ok = await confirm(
        context, 'Delete member?', 'This also removes their attendance records.');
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
    if (mem == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final name = (mem['name'] as String?) ?? '';
    return Scaffold(
      body: ListView(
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
                    IconButton(
                      icon: const Icon(Icons.edit, color: Colors.white),
                      onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => MemberForm(member: mem))),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, color: Colors.white),
                      onPressed: _delete,
                    ),
                  ],
                ),
                CircleAvatar(
                  radius: 56,
                  backgroundColor: Colors.white,
                  child: avatar(mem['photo'] as String?, name, r: 52),
                ),
                const SizedBox(height: 12),
                Text(name,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text('Attended $attended service(s)',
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
                _row(Icons.badge_outlined, 'Ghana Card', mem['ghana_card']),
                _row(Icons.health_and_safety_outlined, 'Health insurance',
                    mem['insurance']),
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
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
