import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud.dart';
import 'db.dart';
import 'util.dart';
import 'widgets.dart';

String _t(Object? v) => v == null ? '' : v.toString();

String _ago(DateTime? d) {
  if (d == null) return 'never';
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  return '${fmtDate(d)} ${two(d.hour)}:${two(d.minute)}';
}

/// Small status pill shown on the Home header.
class CloudChip extends StatefulWidget {
  final SharedPreferences prefs;
  final UserRole role;
  const CloudChip({super.key, required this.prefs, required this.role});

  @override
  State<CloudChip> createState() => _CloudChipState();
}

class _CloudChipState extends State<CloudChip> {
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<CloudState>(
      valueListenable: cloudState,
      builder: (context, s, _) {
        IconData icon;
        String label;
        if (!s.ready) {
          icon = Icons.cloud_off;
          label = 'Cloud off';
        } else if (s.syncing) {
          icon = Icons.sync;
          label = 'Syncing';
        } else if (s.error != null && s.pending > 0) {
          icon = Icons.cloud_off;
          label = 'Offline \u2022 ${s.pending}';
        } else if (s.error != null) {
          icon = Icons.error_outline;
          label = 'Sync problem';
        } else if (s.pending > 0) {
          icon = Icons.cloud_upload;
          label = '${s.pending} pending';
        } else {
          icon = Icons.cloud_done;
          label = 'Synced';
        }
        return GestureDetector(
          onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) =>
                      CloudScreen(prefs: widget.prefs, role: widget.role))),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withAlpha(40),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 13, color: Colors.white),
                const SizedBox(width: 4),
                Text(label,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        );
      },
    );
  }
}

class CloudScreen extends StatefulWidget {
  final SharedPreferences prefs;
  final UserRole role;
  const CloudScreen({super.key, required this.prefs, required this.role});

  @override
  State<CloudScreen> createState() => _CloudScreenState();
}

class _CloudScreenState extends State<CloudScreen> {
  late final CloudClient client;
  late final TextEditingController url, key, email, password, churchName, code;
  bool busy = false;
  bool showPass = false;
  String? msg;
  bool msgOk = true;
  List<Rec> logs = [];
  List<Rec> conflicts = [];

  @override
  void initState() {
    super.initState();
    client = CloudClient(widget.prefs);
    url = TextEditingController(text: client.url);
    key = TextEditingController(text: client.key);
    email = TextEditingController(text: client.email);
    password = TextEditingController();
    churchName = TextEditingController(
        text: widget.prefs.getString('church') ?? '');
    code = TextEditingController();
    cloudState.addListener(_onState);
    _loadLogs();
  }

  @override
  void dispose() {
    cloudState.removeListener(_onState);
    super.dispose();
  }

  void _onState() {
    if (mounted) {
      setState(() {});
      _loadLogs();
    }
  }

  Future<void> _loadLogs() async {
    final l = await Db.syncLogs();
    final c = await Db.syncConflicts();
    if (mounted) {
      setState(() {
        logs = l;
        conflicts = c;
      });
    }
  }

  Future<void> _run(Future<void> Function() job, {String? okMessage}) async {
    if (busy) return;
    setState(() {
      busy = true;
      msg = null;
    });
    try {
      await job();
      if (mounted) {
        setState(() {
          msgOk = true;
          msg = okMessage;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          msgOk = false;
          msg = e.toString();
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
      await CloudSync.instance.refreshState();
    }
  }

  Future<void> _saveConnection() async {
    await widget.prefs.setString('cloud_url', url.text.trim());
    await widget.prefs.setString('cloud_key', key.text.trim());
    await Db.audit('admin', 'Saved cloud connection');
  }

  Future<void> _afterSignIn() async {
    final info = await client.churchInfo();
    if (info != null) {
      CloudSync.instance.start(widget.prefs);
      CloudSync.instance.syncNow();
    }
  }

  Widget _step(String n, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
              radius: 11,
              backgroundColor: kNavy,
              child: Text(n,
                  style: const TextStyle(color: Colors.white, fontSize: 12))),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
  }

  Widget _message() {
    if (msg == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(msg!,
          style: TextStyle(
              color: msgOk ? kGreen : kRed, fontWeight: FontWeight.w600)),
    );
  }

  Widget _card(Widget child) => AppCard(
      padding: const EdgeInsets.all(16),
      child: child);

  // ------------------------------------------------------------ sections

  Widget _setupCard() {
    return _card(Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Step 1: connect to your online database',
            style: TextStyle(fontWeight: FontWeight.w800, color: kNavy, fontSize: 15)),
        const SizedBox(height: 10),
        _step('1', 'Create a free account and a new project at supabase.com.'),
        _step('2', 'Open SQL Editor, paste the database script (copy it with the button below), and tap Run.'),
        _step('3', 'Open Authentication, Sign In / Providers, Email, and turn off "Confirm email". Save.'),
        _step('4', 'Open Project Settings, Data API (or API) and copy the Project URL. Then copy the anon / publishable key from API Keys.'),
        OutlinedButton.icon(
          onPressed: () async {
            await Clipboard.setData(const ClipboardData(text: kSchemaLink));
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text('Link copied. Open it in your browser and copy all the text.')));
          },
          icon: const Icon(Icons.copy),
          label: const Text('Copy the database script link'),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: url,
          keyboardType: TextInputType.url,
          decoration: deco('Project URL', icon: Icons.link, hint: 'https://xxxx.supabase.co'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: key,
          decoration: deco('Anon / publishable key', icon: Icons.key),
        ),
        const SizedBox(height: 12),
        FilledButton(
          style: bigButton,
          onPressed: busy
              ? null
              : () => _run(() async {
                    await _saveConnection();
                    setState(() {});
                  }, okMessage: 'Saved'),
          child: const Text('Save connection'),
        ),
        _message(),
      ],
    ));
  }

  Widget _accountCard() {
    return _card(Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Step 2: sign in',
            style: TextStyle(fontWeight: FontWeight.w800, color: kNavy, fontSize: 15)),
        const SizedBox(height: 4),
        const Text(
            'This is the church\u2019s online account (not a member PIN). Use the same account on every staff phone. The first time, tap Create account.',
            style: TextStyle(color: kMuted, fontSize: 12)),
        const SizedBox(height: 12),
        TextField(
          controller: email,
          keyboardType: TextInputType.emailAddress,
          decoration: deco('Email', icon: Icons.email_outlined),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: password,
          obscureText: !showPass,
          decoration: deco('Password (6+ characters)', icon: Icons.lock_outline).copyWith(
            suffixIcon: IconButton(
              icon: Icon(showPass ? Icons.visibility_off : Icons.visibility),
              onPressed: () => setState(() => showPass = !showPass),
            ),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(
          style: bigButton,
          onPressed: busy
              ? null
              : () => _run(() async {
                    await client.signIn(email.text, password.text);
                    password.clear();
                    await _afterSignIn();
                  }),
          child: const Text('Sign in'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: busy
              ? null
              : () => _run(() async {
                    await client.signUp(email.text, password.text);
                    password.clear();
                    await _afterSignIn();
                  }),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          child: const Text('Create account'),
        ),
        TextButton(
          onPressed: busy
              ? null
              : () => _run(() async {
                    await widget.prefs.remove('cloud_url');
                    await widget.prefs.remove('cloud_key');
                    url.clear();
                    key.clear();
                  }),
          child: const Text('Change the project URL or key'),
        ),
        _message(),
      ],
    ));
  }

  Widget _churchCard() {
    return _card(Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Step 3: your church',
            style: TextStyle(fontWeight: FontWeight.w800, color: kNavy, fontSize: 15)),
        const SizedBox(height: 4),
        Text('Signed in as ${client.email}.',
            style: const TextStyle(color: kMuted, fontSize: 12)),
        const SizedBox(height: 12),
        const Text('First phone: create the church',
            style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        TextField(
          controller: churchName,
          textCapitalization: TextCapitalization.words,
          decoration: deco('Church name', icon: Icons.church_outlined),
        ),
        const SizedBox(height: 10),
        FilledButton(
          style: bigButton,
          onPressed: busy
              ? null
              : () => _run(() async {
                    await client.createChurch(churchName.text);
                    await _afterSignIn();
                  }),
          child: const Text('Create church and start syncing'),
        ),
        const SizedBox(height: 16),
        const Text('Another phone: join with the invite code',
            style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        TextField(
          controller: code,
          decoration: deco('Invite code', icon: Icons.vpn_key_outlined),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: busy
              ? null
              : () => _run(() async {
                    await client.joinChurch(code.text);
                    await _afterSignIn();
                  }),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          child: const Text('Join church'),
        ),
        TextButton(
          onPressed: busy ? null : () => _run(() async {
                await client.signOut();
                setState(() {});
              }),
          child: const Text('Sign out'),
        ),
        _message(),
      ],
    ));
  }

  Widget _readyCard() {
    final s = cloudState.value;
    final church = widget.prefs.getString('cloud_church') ?? '';
    final inviteCode = widget.prefs.getString('cloud_code') ?? '';
    final role = widget.prefs.getString('cloud_role') ?? '';
    final Color color = s.error != null ? kAmber : kGreen;
    final status = s.syncing
        ? 'Syncing now...'
        : (s.error != null
            ? s.error!
            : (s.pending > 0
                ? '${s.pending} change(s) waiting to upload'
                : 'Everything is up to date'));
    return _card(Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(s.error != null ? Icons.cloud_off : Icons.cloud_done, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Text(church.isEmpty ? 'Connected' : church,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(status, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
        const SizedBox(height: 2),
        Text('Last successful sync: ${_ago(s.lastOk)}',
            style: const TextStyle(color: kMuted, fontSize: 12)),
        Text('Account: ${client.email}${role.isEmpty ? '' : ' ($role)'}',
            style: const TextStyle(color: kMuted, fontSize: 12)),
        const SizedBox(height: 12),
        FilledButton.icon(
          style: bigButton,
          onPressed: busy || s.syncing
              ? null
              : () => _run(() async {
                    final r = await CloudSync.instance.syncNow();
                    await _loadLogs();
                    if (!mounted) return;
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(r)));
                  }),
          icon: const Icon(Icons.sync),
          label: Text(s.syncing ? 'Syncing...' : 'Sync now'),
        ),
        if (widget.role.isAdmin && inviteCode.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF4F6FB),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Invite code for other staff phones',
                          style: TextStyle(fontSize: 12, color: kMuted)),
                      Text(inviteCode,
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: 1)),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.copy),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: inviteCode));
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Invite code copied')));
                  },
                ),
              ],
            ),
          ),
        ],
        if (widget.role.isAdmin)
          TextButton(
            onPressed: busy
                ? null
                : () async {
                    final ok = await confirm(
                        context,
                        'Sign out of cloud sync?',
                        'This phone keeps its data but stops syncing. Signing in again uploads everything once more.',
                        action: 'Sign out');
                    if (!ok) return;
                    await _run(() async {
                      CloudSync.instance.stop();
                      await client.signOut();
                    });
                    if (mounted) setState(() {});
                  },
            child: const Text('Sign out of cloud sync'),
          ),
        _message(),
      ],
    ));
  }

  Widget _history() {
    if (logs.isEmpty) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 8),
        child: Text('No syncs recorded yet.', style: TextStyle(color: kMuted)),
      );
    }
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Column(
        children: [
          for (var i = 0; i < logs.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(logs[i]['ok'] == 1 ? Icons.check_circle : Icons.error,
                      size: 18, color: logs[i]['ok'] == 1 ? kGreen : kRed),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_t(logs[i]['message']),
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        Text(
                            '${_ago(DateTime.tryParse(_t(logs[i]['at'])))}  \u2022  ${_t(logs[i]['kind'])}',
                            style: const TextStyle(fontSize: 11, color: kMuted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _conflictList() {
    if (conflicts.isEmpty) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 8),
        child: Text('No conflicts. When two phones change the same thing, the details appear here.',
            style: TextStyle(color: kMuted, fontSize: 12)),
      );
    }
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Column(
        children: [
          for (var i = 0; i < conflicts.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${_t(conflicts[i]['label'])}  \u2022  ${_t(conflicts[i]['field'])}',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  Text(
                      'This phone: ${_t(conflicts[i]['local_value'])}   Other phone: ${_t(conflicts[i]['server_value'])}',
                      style: const TextStyle(fontSize: 12)),
                  Text(_t(conflicts[i]['resolution']),
                      style: const TextStyle(fontSize: 11, color: kMuted)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = widget.role.isAdmin;
    final Widget main;
    if (!client.configured) {
      main = isAdmin
          ? _setupCard()
          : _card(const Text(
              'Cloud sync has not been set up. Ask the church admin to connect it.'));
    } else if (!client.signedIn) {
      main = isAdmin
          ? _accountCard()
          : _card(const Text('Ask the church admin to sign this phone in to cloud sync.'));
    } else if (!client.hasChurch) {
      main = isAdmin
          ? _churchCard()
          : _card(const Text('Ask the church admin to finish setting up cloud sync.'));
    } else {
      main = _readyCard();
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Cloud sync')),
      body: withBg(
        ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 32),
          children: [
            main,
            if (client.configured && client.signedIn && client.hasChurch) ...[
              const SectionTitle('How it works'),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(
                    'Work offline as usual. Changes are saved on the phone and uploaded automatically when the internet returns. Changes from other staff phones download automatically. Each record has its own unique id, so nothing is duplicated or blindly overwritten. If two phones edit the same field, the earlier change is kept in the list below.',
                    style: TextStyle(color: kMuted, fontSize: 12, height: 1.4)),
              ),
              const SectionTitle('Sync history'),
              _history(),
              const SectionTitle('Conflicts'),
              _conflictList(),
              const SectionTitle('Not synced yet'),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(
                    'Member photos stay on the phone that took them for now. The audit log and PINs are never uploaded.',
                    style: TextStyle(color: kMuted, fontSize: 12)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
