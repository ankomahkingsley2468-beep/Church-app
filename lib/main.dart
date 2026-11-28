import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ChurchApp());
}

String hashPin(String pin) =>
    sha256.convert(utf8.encode('church-app-salt:$pin')).toString();

class ChurchApp extends StatelessWidget {
  const ChurchApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Church Register',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorSchemeSeed: const Color(0xFF3F51B5),
          useMaterial3: true,
        ),
        home: const Gate(),
      );
}

// ---------------------------------------------------------------- Database

class Db {
  static Database? _db;

  static Future<Database> open() async {
    if (_db != null) return _db!;
    final path = p.join(await getDatabasesPath(), 'church.db');
    _db = await openDatabase(path, version: 1, onCreate: (db, v) async {
      await db.execute('''
        CREATE TABLE members(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          phone TEXT,
          location TEXT,
          ghana_card TEXT,
          insurance TEXT,
          bio TEXT,
          photo TEXT,
          created TEXT
        )''');
    });
    return _db!;
  }

  static Future<List<Map<String, Object?>>> members([String q = '']) async {
    final db = await open();
    if (q.isEmpty) {
      return db.query('members', orderBy: 'name COLLATE NOCASE');
    }
    final like = '%$q%';
    return db.query(
      'members',
      where: 'name LIKE ? OR phone LIKE ? OR location LIKE ?',
      whereArgs: [like, like, like],
      orderBy: 'name COLLATE NOCASE',
    );
  }

  static Future<Map<String, Object?>?> byId(int id) async {
    final db = await open();
    final rows = await db.query('members', where: 'id=?', whereArgs: [id]);
    return rows.isEmpty ? null : rows.first;
  }

  static Future<void> save(Map<String, Object?> m) async {
    final db = await open();
    if (m['id'] == null) {
      m.remove('id');
      m['created'] = DateTime.now().toIso8601String();
      await db.insert('members', m);
    } else {
      await db.update('members', m, where: 'id=?', whereArgs: [m['id']]);
    }
  }

  static Future<void> delete(int id) async {
    final db = await open();
    await db.delete('members', where: 'id=?', whereArgs: [id]);
  }
}

// ------------------------------------------------------------------- Gate

class Gate extends StatefulWidget {
  const Gate({super.key});

  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> {
  SharedPreferences? prefs;
  bool unlocked = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((sp) => setState(() => prefs = sp));
  }

  @override
  Widget build(BuildContext context) {
    final pr = prefs;
    if (pr == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (pr.getString('pin') == null) {
      return SetupScreen(prefs: pr, onDone: () => setState(() => unlocked = true));
    }
    if (!unlocked) {
      return LoginScreen(prefs: pr, onOk: () => setState(() => unlocked = true));
    }
    return HomeScreen(prefs: pr, onLock: () => setState(() => unlocked = false));
  }
}

class SetupScreen extends StatefulWidget {
  final SharedPreferences prefs;
  final VoidCallback onDone;
  const SetupScreen({super.key, required this.prefs, required this.onDone});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final name = TextEditingController();
  final pin = TextEditingController();
  final pin2 = TextEditingController();
  String? error;

  Future<void> _save() async {
    if (name.text.trim().isEmpty) {
      setState(() => error = 'Enter the church name');
      return;
    }
    if (pin.text.length < 4) {
      setState(() => error = 'PIN must be at least 4 digits');
      return;
    }
    if (pin.text != pin2.text) {
      setState(() => error = 'The two PINs do not match');
      return;
    }
    await widget.prefs.setString('church', name.text.trim());
    await widget.prefs.setString('pin', hashPin(pin.text));
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 32),
            const Icon(Icons.church, size: 72),
            const SizedBox(height: 12),
            Text('Welcome',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 4),
            const Text('Set up your church register',
                textAlign: TextAlign.center),
            const SizedBox(height: 28),
            TextField(
              controller: name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                  labelText: 'Church name', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: pin,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'Admin PIN (4 to 8 digits)',
                  border: OutlineInputBorder()),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: pin2,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'Confirm PIN', border: OutlineInputBorder()),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            const SizedBox(height: 20),
            FilledButton(onPressed: _save, child: const Text('Start')),
            const SizedBox(height: 12),
            const Text(
              'Remember this PIN. It cannot be recovered if forgotten.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

class LoginScreen extends StatefulWidget {
  final SharedPreferences prefs;
  final VoidCallback onOk;
  const LoginScreen({super.key, required this.prefs, required this.onOk});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final pin = TextEditingController();
  String? error;

  void _check() {
    if (hashPin(pin.text) == widget.prefs.getString('pin')) {
      widget.onOk();
    } else {
      setState(() => error = 'Wrong PIN');
      pin.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 48),
            const Icon(Icons.lock, size: 64),
            const SizedBox(height: 12),
            Text(widget.prefs.getString('church') ?? 'Church Register',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 28),
            TextField(
              controller: pin,
              obscureText: true,
              autofocus: true,
              keyboardType: TextInputType.number,
              onSubmitted: (_) => _check(),
              decoration: InputDecoration(
                  labelText: 'Enter PIN',
                  errorText: error,
                  border: const OutlineInputBorder()),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _check, child: const Text('Unlock')),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------- Home

Widget avatar(String? photo, String name, {double r = 22}) {
  final has = photo != null && photo.isNotEmpty && File(photo).existsSync();
  return CircleAvatar(
    radius: r,
    backgroundImage: has ? FileImage(File(photo)) : null,
    child: has
        ? null
        : Text(name.isEmpty ? '?' : name[0].toUpperCase(),
            style: TextStyle(fontSize: r * 0.9)),
  );
}

class HomeScreen extends StatefulWidget {
  final SharedPreferences prefs;
  final VoidCallback onLock;
  const HomeScreen({super.key, required this.prefs, required this.onLock});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Map<String, Object?>> members = [];
  final search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await Db.members(search.text.trim());
    if (mounted) setState(() => members = list);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.prefs.getString('church') ?? 'Church Register'),
        actions: [
          IconButton(
              icon: const Icon(Icons.lock),
              tooltip: 'Lock',
              onPressed: widget.onLock),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: TextField(
              controller: search,
              onChanged: (_) => _load(),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: 'Search name, phone or location',
                isDense: true,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(28)),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('${members.length} member(s)'),
            ),
          ),
          Expanded(
            child: members.isEmpty
                ? const Center(child: Text('No members yet. Tap Add member.'))
                : ListView.builder(
                    itemCount: members.length,
                    itemBuilder: (context, i) {
                      final m = members[i];
                      final sub = [m['phone'], m['location']]
                          .where((e) => e != null && e.toString().isNotEmpty)
                          .join('  •  ');
                      return ListTile(
                        leading: avatar(
                            m['photo'] as String?, (m['name'] as String?) ?? ''),
                        title: Text((m['name'] as String?) ?? ''),
                        subtitle: sub.isEmpty ? null : Text(sub),
                        onTap: () async {
                          await Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) =>
                                      MemberDetail(id: m['id'] as int)));
                          _load();
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.person_add),
        label: const Text('Add member'),
        onPressed: () async {
          await Navigator.push(context,
              MaterialPageRoute(builder: (_) => const MemberForm()));
          _load();
        },
      ),
    );
  }
}

// ------------------------------------------------------------ Member form

class MemberForm extends StatefulWidget {
  final Map<String, Object?>? member;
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
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Wrap(children: [
          ListTile(
            leading: const Icon(Icons.photo_camera),
            title: const Text('Take photo'),
            onTap: () {
              Navigator.pop(context);
              _pick(ImageSource.camera);
            },
          ),
          ListTile(
            leading: const Icon(Icons.photo_library),
            title: const Text('Choose from gallery'),
            onTap: () {
              Navigator.pop(context);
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
    await Db.save(data);
    if (mounted) Navigator.pop(context, true);
  }

  Widget _field(TextEditingController c, String label,
      {TextInputType? type, int lines = 1, bool required = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextFormField(
        controller: c,
        keyboardType: type,
        maxLines: lines,
        textCapitalization:
            type == null ? TextCapitalization.sentences : TextCapitalization.none,
        validator: required
            ? (v) => (v == null || v.trim().isEmpty) ? 'Required' : null
            : null,
        decoration: InputDecoration(
            labelText: label, border: const OutlineInputBorder()),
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
                    avatar(photo, name.text, r: 56),
                    const CircleAvatar(
                        radius: 16, child: Icon(Icons.edit, size: 16)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            _field(name, 'Full name', required: true),
            _field(phone, 'Phone number', type: TextInputType.phone),
            _field(location, 'Location / address'),
            _field(card, 'Ghana Card number (GHA-XXXXXXXXX-X)',
                type: TextInputType.text),
            _field(insurance, 'Health insurance (NHIS) number',
                type: TextInputType.text),
            _field(bio, 'Bio', lines: 4),
            FilledButton(onPressed: _save, child: const Text('Save')),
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
  Map<String, Object?>? m;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await Db.byId(widget.id);
    if (mounted) setState(() => m = r);
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete member?'),
        content: const Text('This cannot be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) {
      await Db.delete(widget.id);
      if (mounted) Navigator.pop(context);
    }
  }

  Widget _info(IconData icon, String label, Object? value) {
    final text = value?.toString() ?? '';
    if (text.isEmpty) return const SizedBox.shrink();
    return ListTile(
      leading: Icon(icon),
      title: Text(text),
      subtitle: Text(label),
      dense: true,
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
      appBar: AppBar(
        title: Text(name),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit),
            onPressed: () async {
              await Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => MemberForm(member: mem)));
              _load();
            },
          ),
          IconButton(icon: const Icon(Icons.delete), onPressed: _delete),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(child: avatar(mem['photo'] as String?, name, r: 60)),
          const SizedBox(height: 12),
          Text(name,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 12),
          _info(Icons.phone, 'Phone', mem['phone']),
          _info(Icons.place, 'Location', mem['location']),
          _info(Icons.badge, 'Ghana Card', mem['ghana_card']),
          _info(Icons.health_and_safety, 'Health insurance', mem['insurance']),
          _info(Icons.notes, 'Bio', mem['bio']),
          const SizedBox(height: 16),
          const Text('Member QR code',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Center(
            child: Container(
              color: Colors.white,
              padding: const EdgeInsets.all(12),
              child: QrImageView(
                data: 'CHURCH-MEMBER:${mem['id']}',
                version: QrVersions.auto,
                size: 200,
              ),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
