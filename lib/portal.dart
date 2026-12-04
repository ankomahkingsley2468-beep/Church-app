import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'db.dart';
import 'members.dart';
import 'messages.dart';
import 'portal_api.dart';
import 'util.dart';
import 'widgets.dart';

String _t(Object? v) => v == null ? '' : v.toString();

Future<bool> _launch(Uri uri) async {
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

// ------------------------------------------------------------------- Hub

class PortalHub extends StatefulWidget {
  final SharedPreferences prefs;
  final UserRole role;
  const PortalHub({super.key, required this.prefs, required this.role});

  @override
  State<PortalHub> createState() => _PortalHubState();
}

class _PortalHubState extends State<PortalHub> {
  Map<String, int> counts = {};
  bool busy = false;
  String status = '';
  String? resultMsg;
  bool resultOk = true;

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
    final c = <String, int>{};
    for (final t in Db.contentTables) {
      c[t] = (await Db.contentList(t)).length;
    }
    if (mounted) setState(() => counts = c);
  }

  Future<void> _publish() async {
    if (busy) return;
    setState(() {
      busy = true;
      status = 'Starting...';
      resultMsg = null;
    });
    try {
      final r = await portalSync(widget.prefs,
          onStatus: (s) {
            if (mounted) setState(() => status = s);
          });
      if (!mounted) return;
      final skipped = (r['skipped'] as num?)?.toInt() ?? 0;
      setState(() {
        resultOk = true;
        resultMsg =
            'Published: ${r['members']} members can sign in.${skipped > 0 ? ' $skipped member(s) skipped because they have no phone number.' : ''}';
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          resultOk = false;
          resultMsg = e.toString();
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _push(Widget page) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  Widget _item(IconData icon, Color color, String title, String subtitle,
      VoidCallback onTap) {
    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: color.withAlpha(32),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 15.5, fontWeight: FontWeight.w700)),
                Text(subtitle,
                    style: const TextStyle(color: kMuted, fontSize: 12)),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: kMuted),
        ],
      ),
    );
  }

  void _shareMenu() {
    final url = portalUrl(widget.prefs);
    final church = widget.prefs.getString('church') ?? 'our church';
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
              leading: const CircleAvatar(
                  backgroundColor: Color(0xFFE0E7FF),
                  child: Icon(Icons.android, color: kNavy)),
              title: const Text('Share the admin app'),
              subtitle: const Text('Download link for pastors and staff'),
              onTap: () {
                Navigator.pop(ctx);
                Share.share(
                    'Church Register (Android app for $church staff): $kApkLink');
              },
            ),
            ListTile(
              leading: const CircleAvatar(
                  backgroundColor: Color(0xFFDCFCE7),
                  child: Icon(Icons.public, color: kGreen)),
              title: const Text('Share the member portal link'),
              subtitle: Text(url.isEmpty
                  ? 'Set up the portal first'
                  : 'Members open it and sign in with their PIN'),
              onTap: url.isEmpty
                  ? null
                  : () {
                      Navigator.pop(ctx);
                      Share.share('Welcome to $church online. Open: ${memberLink(widget.prefs)}');
                    },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prefs = widget.prefs;
    final configured = portalConfigured(prefs);
    final last = prefs.getString('portal_last_sync');
    final lastAt = last == null ? null : DateTime.tryParse(last);
    String lastText = 'Not published yet';
    if (lastAt != null) {
      lastText = 'Last published ${fmtDate(lastAt)} at ${two(lastAt.hour)}:${two(lastAt.minute)}';
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Member portal')),
      body: withBg(
        ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 32),
          children: [
            AppCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(configured ? Icons.cloud_done : Icons.cloud_off,
                          color: configured ? kGreen : kAmber),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                            configured ? 'Portal connected' : 'Portal not set up yet',
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                      configured
                          ? lastText
                          : 'Members get their own page where they sign in, see their profile, announcements, sermons, events and messages from the pastor. Set it up once in Setup below.',
                      style: const TextStyle(color: kMuted, fontSize: 13)),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    style: bigButton,
                    onPressed: busy
                        ? null
                        : (configured
                            ? _publish
                            : () => _push(PortalSetup(prefs: prefs))),
                    icon: Icon(configured ? Icons.cloud_upload : Icons.settings),
                    label: Text(busy
                        ? 'Working...'
                        : (configured ? 'Publish to members' : 'Set up the portal')),
                  ),
                  if (busy) ...[
                    const SizedBox(height: 10),
                    const LinearProgressIndicator(),
                    const SizedBox(height: 6),
                    Text(status,
                        style: const TextStyle(color: kMuted, fontSize: 12)),
                  ],
                  if (resultMsg != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(resultMsg!,
                          style: TextStyle(
                              color: resultOk ? kGreen : kRed,
                              fontWeight: FontWeight.w600)),
                    ),
                  if (configured && !busy)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                          'After you add or change members, announcements, sermons, events or messages, tap Publish so members see them.',
                          style: TextStyle(color: kMuted, fontSize: 12)),
                    ),
                ],
              ),
            ),
            const SectionTitle('Invite and share'),
            _item(Icons.group_add, kGreen, 'Invite members',
                'Send each member the link and their PIN', () =>
                    _push(InviteScreen(prefs: prefs))),
            _item(Icons.share, kBlue, 'Share app links',
                'Admin app download and member portal link', _shareMenu),
            const SectionTitle('What members see'),
            _item(Icons.campaign, kAmber, 'Announcements',
                '${counts['announcements'] ?? 0} posted',
                () => _push(ContentScreen(type: kAnnouncements))),
            _item(Icons.menu_book, kNavy, 'Sermons',
                '${counts['sermons'] ?? 0} in the library',
                () => _push(ContentScreen(type: kSermons))),
            _item(Icons.event, kGreen, 'Events',
                '${counts['events'] ?? 0} listed',
                () => _push(ContentScreen(type: kEvents))),
            _item(Icons.mail, kBlue, 'Messages from the pastor',
                '${counts['messages'] ?? 0} sent',
                () => _push(ContentScreen(type: kMessages))),
            const SectionTitle('From members'),
            _item(Icons.volunteer_activism, kRed, 'Prayer requests and RSVPs',
                'Read, reply to and approve what members send',
                () => _push(InboxScreen(prefs: prefs))),
            const SectionTitle('Connection'),
            _item(Icons.settings, kMuted, 'Setup',
                'Portal link, secret and giving details',
                () => _push(PortalSetup(prefs: prefs))),
          ],
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------- Setup

class PortalSetup extends StatefulWidget {
  final SharedPreferences prefs;
  const PortalSetup({super.key, required this.prefs});

  @override
  State<PortalSetup> createState() => _PortalSetupState();
}

class _PortalSetupState extends State<PortalSetup> {
  late final TextEditingController url, secret, giving;
  bool showSecret = false;
  bool photos = true;
  bool pwa = true;
  String? msg;
  bool msgOk = true;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    final p = widget.prefs;
    url = TextEditingController(text: p.getString('portal_url') ?? '');
    secret = TextEditingController(text: p.getString('portal_secret') ?? '');
    giving = TextEditingController(text: p.getString('giving_info') ?? '');
    photos = p.getBool('portal_photos') ?? true;
    pwa = p.getBool('portal_pwa') ?? true;
  }

  Future<void> _save() async {
    final p = widget.prefs;
    await p.setString('portal_url', url.text.trim());
    await p.setString('portal_secret', secret.text.trim());
    await p.setString('giving_info', giving.text.trim());
    await p.setBool('portal_photos', photos);
    await p.setBool('portal_pwa', pwa);
    await Db.audit('admin', 'Updated portal setup');
    if (mounted) {
      setState(() {
        msgOk = true;
        msg = 'Saved';
      });
    }
  }

  Future<void> _test() async {
    await _save();
    if (!mounted) return;
    setState(() {
      busy = true;
      msg = null;
    });
    try {
      final r = await portalCall(widget.prefs, {'action': 'ping'});
      if (mounted) {
        setState(() {
          msgOk = true;
          msgOk = true;
          msg = 'Connected to your portal.${_t(r['church']).isEmpty ? '' : ' (${r['church']})'}';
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Portal setup')),
      body: withBg(
        ListView(
          padding: const EdgeInsets.all(16),
          children: [
            AppCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('One-time setup (about 5 minutes)',
                      style: TextStyle(
                          fontWeight: FontWeight.w800, color: kNavy, fontSize: 15)),
                  const SizedBox(height: 10),
                  _step('1', 'On a browser, open script.google.com and tap New project.'),
                  _step('2', 'Delete what is there and paste the portal code (copy it with the button below).'),
                  _step('3', 'In the code, change ADMIN_SECRET to your own long secret and save.'),
                  _step('4', 'Tap Deploy, then New deployment, then Web app. Set "Execute as" to Me and "Who has access" to Anyone. Allow the permissions.'),
                  _step('5', 'Copy the Web app URL and paste it below, with the same secret.'),
                  const SizedBox(height: 4),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(
                          const ClipboardData(text: kBackendCodeLink));
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text('Link copied. Open it in your browser and copy all the text.')));
                    },
                    icon: const Icon(Icons.copy),
                    label: const Text('Copy the portal code link'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: url,
              keyboardType: TextInputType.url,
              decoration: deco('Web app URL', icon: Icons.link),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: secret,
              obscureText: !showSecret,
              decoration: deco('Admin secret', icon: Icons.key).copyWith(
                suffixIcon: IconButton(
                  icon: Icon(showSecret ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => showSecret = !showSecret),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: giving,
              minLines: 2,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: deco('How members can give (shown in their profile)',
                      icon: Icons.volunteer_activism,
                      hint: 'e.g. MTN MoMo 024 000 0000 (Grace Chapel)'),
            ),
            const SizedBox(height: 14),
            const Text('Link members receive',
                style: TextStyle(fontWeight: FontWeight.w700, color: kNavy)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                    label: const Text('Installable app (recommended)'),
                    selected: pwa,
                    onSelected: (_) => setState(() => pwa = true)),
                ChoiceChip(
                    label: const Text('Simple web page'),
                    selected: !pwa,
                    onSelected: (_) => setState(() => pwa = false)),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
                'The installable app can be added to the phone\u2019s home screen and opens offline with the last saved information.',
                style: TextStyle(color: kMuted, fontSize: 12)),
            const SizedBox(height: 14),
            const Text('Member photos',
                style: TextStyle(fontWeight: FontWeight.w700, color: kNavy)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                    label: const Text('Show photos'),
                    selected: photos,
                    onSelected: (_) => setState(() => photos = true)),
                ChoiceChip(
                    label: const Text('No photos (faster)'),
                    selected: !photos,
                    onSelected: (_) => setState(() => photos = false)),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
                'Members only see their own profile. Ghana Card and health insurance numbers are never sent to the portal.',
                style: TextStyle(color: kMuted, fontSize: 12)),
            if (msg != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(msg!,
                    style: TextStyle(
                        color: msgOk ? kGreen : kRed, fontWeight: FontWeight.w600)),
              ),
            const SizedBox(height: 14),
            FilledButton(
                style: bigButton,
                onPressed: busy ? null : _save,
                child: const Text('Save')),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: busy ? null : _test,
              icon: const Icon(Icons.wifi_tethering),
              label: Text(busy ? 'Testing...' : 'Save and test connection'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- Invites

class InviteScreen extends StatefulWidget {
  final SharedPreferences prefs;
  const InviteScreen({super.key, required this.prefs});

  @override
  State<InviteScreen> createState() => _InviteScreenState();
}

class _InviteScreenState extends State<InviteScreen> {
  List<Rec> members = [];
  final search = TextEditingController();
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await Db.ensurePortalPins();
    final l = await Db.members(search.text.trim());
    if (mounted) {
      setState(() {
        members = l;
        loading = false;
      });
    }
  }

  String _message(Rec m) {
    final church = widget.prefs.getString('church') ?? 'our church';
    final name = _t(m['name']).split(' ').first;
    return 'Hello $name, welcome to $church online! Open ${memberLink(widget.prefs)} and sign in with your phone number ${_t(m['phone'])} and PIN ${_t(m['portal_pin'])}. God bless you.';
  }

  bool _valid(Rec m) => validPhone(_t(m['phone']));

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _whatsapp(Rec m) async {
    final ok = await _launch(Uri.parse(
        'https://wa.me/${intlPhone(_t(m['phone']))}?text=${Uri.encodeComponent(_message(m))}'));
    if (!ok && mounted) _toast('Could not open WhatsApp');
  }

  Future<void> _sms(Rec m) async {
    final ok = await _launch(Uri.parse(
        'sms:+${intlPhone(_t(m['phone']))}?body=${Uri.encodeComponent(_message(m))}'));
    if (!ok && mounted) _toast('Could not open the messaging app');
  }

  Future<void> _newPin(Rec m) async {
    await Db.resetPortalPin(m['id'] as int);
    await _load();
    if (mounted) _toast('New PIN created. Tap Publish so it works, then invite again.');
  }

  @override
  Widget build(BuildContext context) {
    final url = portalUrl(widget.prefs);
    return Scaffold(
      appBar: AppBar(title: const Text('Invite members')),
      body: withBg(
        Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (url.isEmpty)
                    const Text(
                        'Set up the portal first, then come back to invite members.',
                        style: TextStyle(color: kRed, fontWeight: FontWeight.w600))
                  else
                    const Text(
                        'Publish first so PINs work. Then send each member their invite with WhatsApp or SMS. Each message has the link, their phone number and their PIN.',
                        style: TextStyle(color: kMuted, fontSize: 12)),
                  const SizedBox(height: 10),
                  TextField(
                    controller: search,
                    onChanged: (_) => _load(),
                    decoration: searchDeco('Search members'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : members.isEmpty
                      ? const EmptyState(
                          icon: Icons.people_outline,
                          title: 'No members yet',
                          subtitle: 'Register members first.')
                      : ListView.builder(
                          padding: const EdgeInsets.only(top: 6, bottom: 24),
                          itemCount: members.length,
                          itemBuilder: (context, i) {
                            final m = members[i];
                            final valid = _valid(m);
                            return AppCard(
                              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                              child: Row(
                                children: [
                                  avatar(m['photo'] as String?, _t(m['name'])),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(_t(m['name']),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w700)),
                                        Text(
                                            valid
                                                ? '${_t(m['phone'])}   PIN ${_t(m['portal_pin'])}'
                                                : 'No valid phone number',
                                            style: TextStyle(
                                                fontSize: 12,
                                                color: valid ? kMuted : kRed)),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'WhatsApp invite',
                                    icon: const Icon(Icons.chat, color: kGreen),
                                    onPressed: valid && url.isNotEmpty
                                        ? () => _whatsapp(m)
                                        : null,
                                  ),
                                  IconButton(
                                    tooltip: 'SMS invite',
                                    icon: const Icon(Icons.sms, color: kNavy),
                                    onPressed:
                                        valid && url.isNotEmpty ? () => _sms(m) : null,
                                  ),
                                  PopupMenuButton<String>(
                                    onSelected: (v) {
                                      if (v == 'pin') _newPin(m);
                                    },
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(
                                          value: 'pin', child: Text('New PIN')),
                                    ],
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

// ---------------------------------------------------------------- Content

class FieldDef {
  final String key;
  final String label;
  final IconData icon;
  final int lines;
  final bool required;
  final String kind; // text, url, date, bool, audience
  const FieldDef(this.key, this.label, this.icon,
      {this.lines = 1, this.required = false, this.kind = 'text'});
}

class ContentType {
  final String table;
  final String title;
  final String single;
  final IconData icon;
  final String emptyText;
  final List<FieldDef> fields;
  final String Function(Rec) subtitle;
  const ContentType({
    required this.table,
    required this.title,
    required this.single,
    required this.icon,
    required this.emptyText,
    required this.fields,
    required this.subtitle,
  });
}

String _shortDate(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? '' : fmtDate(d);
}

final kAnnouncements = ContentType(
  table: 'announcements',
  title: 'Announcements',
  single: 'announcement',
  icon: Icons.campaign,
  emptyText: 'Post news for your members, like service changes or thank-yous.',
  fields: const [
    FieldDef('title', 'Title', Icons.title, required: true),
    FieldDef('body', 'Message', Icons.notes, lines: 6),
    FieldDef('pinned', 'Pin to the top', Icons.push_pin, kind: 'bool'),
  ],
  subtitle: (r) => _shortDate(_t(r['created'])),
);

final kSermons = ContentType(
  table: 'sermons',
  title: 'Sermons',
  single: 'sermon',
  icon: Icons.menu_book,
  emptyText: 'Share sermon summaries, notes and a YouTube or audio link.',
  fields: const [
    FieldDef('title', 'Sermon title', Icons.title, required: true),
    FieldDef('speaker', 'Preacher', Icons.person_outline),
    FieldDef('date', 'Date', Icons.event, kind: 'date'),
    FieldDef('summary', 'Short summary', Icons.short_text, lines: 3),
    FieldDef('notes', 'Sermon notes', Icons.notes, lines: 8),
    FieldDef('video_url', 'Video link (YouTube, Facebook...)', Icons.ondemand_video,
        kind: 'url'),
    FieldDef('audio_url', 'Audio link', Icons.headphones, kind: 'url'),
  ],
  subtitle: (r) => [_t(r['speaker']), _shortDate(_t(r['date']))]
      .where((e) => e.isNotEmpty)
      .join('  \u2022  '),
);

final kEvents = ContentType(
  table: 'events',
  title: 'Events',
  single: 'event',
  icon: Icons.event,
  emptyText: 'List upcoming programmes. Members can tell you they are coming.',
  fields: const [
    FieldDef('title', 'Event name', Icons.title, required: true),
    FieldDef('date', 'Date', Icons.event, kind: 'date', required: true),
    FieldDef('time', 'Time (e.g. 6:00 PM)', Icons.schedule),
    FieldDef('location', 'Place', Icons.place_outlined),
    FieldDef('details', 'Details', Icons.notes, lines: 4),
  ],
  subtitle: (r) => [_shortDate(_t(r['date'])), _t(r['time']), _t(r['location'])]
      .where((e) => e.isNotEmpty)
      .join('  \u2022  '),
);

final kMessages = ContentType(
  table: 'messages',
  title: 'Messages from the pastor',
  single: 'message',
  icon: Icons.mail,
  emptyText:
      'Send a message to everyone, to one group, or to one member. They read it in their portal inbox.',
  fields: const [
    FieldDef('audience', 'Send to', Icons.groups, kind: 'audience'),
    FieldDef('title', 'Title', Icons.title, required: true),
    FieldDef('body', 'Message', Icons.notes, lines: 6),
  ],
  subtitle: (r) {
    final to = _t(r['to_type']);
    final who = to == 'group'
        ? 'Group: ${_t(r['to_value'])}'
        : (to == 'member' ? 'One member' : 'Everyone');
    return '$who  \u2022  ${_shortDate(_t(r['created']))}';
  },
);

class ContentScreen extends StatefulWidget {
  final ContentType type;
  const ContentScreen({super.key, required this.type});

  @override
  State<ContentScreen> createState() => _ContentScreenState();
}

class _ContentScreenState extends State<ContentScreen> {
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
    final l = await Db.contentList(widget.type.table);
    if (mounted) setState(() => items = l);
  }

  void _open([Rec? item]) {
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => ContentForm(type: widget.type, item: item)));
  }

  @override
  Widget build(BuildContext context) {
    final type = widget.type;
    return Scaffold(
      appBar: AppBar(title: Text(type.title)),
      body: withBg(
        items.isEmpty
            ? EmptyState(
                icon: type.icon, title: 'Nothing here yet', subtitle: type.emptyText)
            : ListView.builder(
                padding: const EdgeInsets.only(top: 8, bottom: 96),
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final r = items[i];
                  final sub = type.subtitle(r);
                  return AppCard(
                    onTap: () => _open(r),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: kNavy.withAlpha(25),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(
                              r['pinned'] == 1 ? Icons.push_pin : type.icon,
                              color: kNavy),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_t(r['title']),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 15.5, fontWeight: FontWeight.w700)),
                              if (sub.isNotEmpty)
                                Text(sub,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: kMuted, fontSize: 12)),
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
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: kNavy,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: Text('New ${type.single}'),
        onPressed: () => _open(),
      ),
    );
  }
}

class ContentForm extends StatefulWidget {
  final ContentType type;
  final Rec? item;
  const ContentForm({super.key, required this.type, this.item});

  @override
  State<ContentForm> createState() => _ContentFormState();
}

class _ContentFormState extends State<ContentForm> {
  final Map<String, TextEditingController> c = {};
  final Map<String, String> dates = {};
  final Map<String, bool> flags = {};
  String toType = 'all';
  String toValue = '';
  String memberLabel = '';
  List<String> groups = List<String>.from(kGroups);
  String? error;

  @override
  void initState() {
    super.initState();
    final it = widget.item;
    for (final f in widget.type.fields) {
      switch (f.kind) {
        case 'date':
          dates[f.key] = _t(it?[f.key]);
          break;
        case 'bool':
          flags[f.key] = it?[f.key] == 1;
          break;
        case 'audience':
          toType = _t(it?['to_type']).isEmpty ? 'all' : _t(it?['to_type']);
          toValue = _t(it?['to_value']);
          break;
        default:
          c[f.key] = TextEditingController(text: _t(it?[f.key]));
      }
    }
    _loadExtras();
  }

  Future<void> _loadExtras() async {
    final g = await Db.memberGroups();
    final names = <String>{...kGroups};
    for (final r in g) {
      names.add(_t(r['grp']));
    }
    String label = '';
    if (toType == 'member') {
      final id = int.tryParse(toValue);
      if (id != null) {
        final m = await Db.memberById(id);
        label = _t(m?['name']);
      }
    }
    if (mounted) {
      setState(() {
        groups = names.toList();
        memberLabel = label;
      });
    }
  }

  Future<void> _pickDate(String key) async {
    final cur = DateTime.tryParse(dates[key] ?? '') ?? DateTime.now();
    final d = await showDatePicker(
        context: context,
        initialDate: cur,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100));
    if (d != null) setState(() => dates[key] = isoDate(d));
  }

  Future<void> _pickMemberFor() async {
    final m = await pickMember(context);
    if (m == null) return;
    setState(() {
      toType = 'member';
      toValue = _t(m['id']);
      memberLabel = _t(m['name']);
    });
  }

  Future<void> _save() async {
    final data = <String, Object?>{};
    for (final f in widget.type.fields) {
      switch (f.kind) {
        case 'date':
          data[f.key] = dates[f.key] ?? '';
          break;
        case 'bool':
          data[f.key] = (flags[f.key] ?? false) ? 1 : 0;
          break;
        case 'audience':
          data['to_type'] = toType;
          data['to_value'] = toType == 'all' ? '' : toValue;
          break;
        default:
          data[f.key] = c[f.key]!.text.trim();
      }
      if (f.required && _t(data[f.key]).isEmpty) {
        setState(() => error = '${f.label} is required');
        return;
      }
    }
    if (toType != 'all' && widget.type.fields.any((f) => f.kind == 'audience')) {
      if (toValue.isEmpty) {
        setState(() => error = 'Choose who this is for');
        return;
      }
    }
    if (widget.item != null) data['id'] = widget.item!['id'];
    await Db.contentSave(widget.type.table, data);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Saved. Tap Publish in Member portal so members see it.')));
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final ok = await confirm(
        context, 'Delete this ${widget.type.single}?', 'This cannot be undone.');
    if (!ok) return;
    await Db.contentDelete(widget.type.table, widget.item!['id'] as int);
    if (mounted) Navigator.pop(context);
  }

  Widget _audience() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Send to',
            style: TextStyle(fontWeight: FontWeight.w700, color: kNavy)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
                label: const Text('Everyone'),
                selected: toType == 'all',
                onSelected: (_) => setState(() {
                      toType = 'all';
                      toValue = '';
                    })),
            ChoiceChip(
                label: const Text('A group'),
                selected: toType == 'group',
                onSelected: (_) => setState(() {
                      toType = 'group';
                      toValue = '';
                    })),
            ChoiceChip(
                label: const Text('One member'),
                selected: toType == 'member',
                onSelected: (_) => _pickMemberFor()),
          ],
        ),
        if (toType == 'group')
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 2,
              children: [
                for (final g in groups)
                  ChoiceChip(
                    label: Text(g),
                    selected: toValue == g,
                    onSelected: (_) => setState(() => toValue = g),
                  ),
              ],
            ),
          ),
        if (toType == 'member' && memberLabel.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('To: $memberLabel',
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        const SizedBox(height: 14),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final type = widget.type;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.item == null ? 'New ${type.single}' : 'Edit ${type.single}'),
        actions: [
          if (widget.item != null)
            IconButton(icon: const Icon(Icons.delete_outline), onPressed: _delete),
        ],
      ),
      body: withBg(
        ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final f in type.fields) ...[
              if (f.kind == 'audience')
                _audience()
              else if (f.kind == 'date')
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: OutlinedButton.icon(
                    onPressed: () => _pickDate(f.key),
                    icon: Icon(f.icon),
                    label: Text((dates[f.key] ?? '').isEmpty
                        ? f.label
                        : '${f.label}: ${_shortDate(dates[f.key]!)}'),
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14))),
                  ),
                )
              else if (f.kind == 'bool')
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: FilterChip(
                    avatar: Icon(f.icon, size: 18),
                    label: Text(f.label),
                    selected: flags[f.key] ?? false,
                    onSelected: (v) => setState(() => flags[f.key] = v),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: TextField(
                    controller: c[f.key],
                    minLines: f.lines,
                    maxLines: f.lines == 1 ? 1 : f.lines + 4,
                    keyboardType: f.kind == 'url' ? TextInputType.url : null,
                    textCapitalization: f.kind == 'url'
                        ? TextCapitalization.none
                        : TextCapitalization.sentences,
                    decoration: deco(f.label, icon: f.icon),
                  ),
                ),
            ],
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(error!, style: const TextStyle(color: kRed)),
              ),
            FilledButton(
                style: bigButton, onPressed: _save, child: const Text('Save')),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ Inbox

class InboxScreen extends StatefulWidget {
  final SharedPreferences prefs;
  const InboxScreen({super.key, required this.prefs});

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  bool loading = true;
  String? error;
  List<Map<String, dynamic>> prayers = [];
  List<Map<String, dynamic>> rsvps = [];
  int tab = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final r = await portalCall(widget.prefs, {'action': 'inbox'});
      if (!mounted) return;
      setState(() {
        prayers = [
          for (final p in (r['prayers'] as List? ?? const []))
            Map<String, dynamic>.from(p as Map)
        ];
        rsvps = [
          for (final p in (r['rsvps'] as List? ?? const []))
            Map<String, dynamic>.from(p as Map)
        ];
        loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
          loading = false;
        });
      }
    }
  }

  Future<void> _update(Map<String, dynamic> p, Map<String, dynamic> change) async {
    try {
      await portalCall(widget.prefs, {
        'action': 'prayer_update',
        'id': _t(p['id']),
        ...change,
      });
      if (!mounted) return;
      setState(() {
        change.forEach((k, v) {
          p[k] = k == 'approved' ? (v == true ? '1' : '0') : v;
        });
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> _reply(Map<String, dynamic> p) async {
    final ctrl = TextEditingController(text: _t(p['reply']));
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Reply to ${_t(p['name']).split(' ').first}'),
        content: TextField(
          controller: ctrl,
          minLines: 3,
          maxLines: 6,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
              hintText: 'A word of encouragement or prayer'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('Send')),
        ],
      ),
    );
    if (text == null) return;
    await _update(p, {
      'reply': text,
      if (_t(p['status']) == 'new') 'status': 'praying',
    });
  }

  Widget _prayerCard(Map<String, dynamic> p) {
    final status = _t(p['status']).isEmpty ? 'new' : _t(p['status']);
    final share = _t(p['share']) == '1';
    final approved = _t(p['approved']) == '1';
    final created = DateTime.tryParse(_t(p['created']));
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(_t(p['name']),
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 15)),
              ),
              Text(created == null ? '' : fmtDate(created),
                  style: const TextStyle(color: kMuted, fontSize: 12)),
            ],
          ),
          const SizedBox(height: 6),
          Text(_t(p['text'])),
          if (_t(p['reply']).isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFEEF2FF),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text('Your reply: ${_t(p['reply'])}',
                  style: const TextStyle(fontSize: 13)),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 0,
            children: [
              for (final s in const ['new', 'praying', 'answered'])
                ChoiceChip(
                  label: Text(s == 'new'
                      ? 'New'
                      : (s == 'praying' ? 'Praying' : 'Answered')),
                  selected: status == s,
                  onSelected: (_) => _update(p, {'status': s}),
                ),
              if (share)
                FilterChip(
                  label: const Text('Show on prayer wall'),
                  selected: approved,
                  onSelected: (v) => _update(p, {'approved': v}),
                ),
              ActionChip(
                avatar: const Icon(Icons.reply, size: 16),
                label: const Text('Reply'),
                onPressed: () => _reply(p),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _rsvpCard(Map<String, dynamic> r) {
    final names = [for (final n in (r['names'] as List? ?? const [])) _t(n)];
    final d = DateTime.tryParse(_t(r['date']));
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(_t(r['title']),
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 15)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: kGreen.withAlpha(30),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text('${r['count'] ?? 0} going',
                    style: const TextStyle(
                        color: kGreen, fontWeight: FontWeight.w700, fontSize: 12)),
              ),
            ],
          ),
          if (d != null)
            Text(fmtDate(d), style: const TextStyle(color: kMuted, fontSize: 12)),
          if (names.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(names.join(', '), style: const TextStyle(fontSize: 13)),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Prayer requests and RSVPs'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
        ],
      ),
      body: withBg(
        loading
            ? const Center(child: CircularProgressIndicator())
            : error != null
                ? EmptyState(
                    icon: Icons.cloud_off,
                    title: 'Could not load',
                    subtitle: error!)
                : Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
                        child: Row(
                          children: [
                            ChoiceChip(
                                label: Text('Prayer requests (${prayers.length})'),
                                selected: tab == 0,
                                onSelected: (_) => setState(() => tab = 0)),
                            const SizedBox(width: 8),
                            ChoiceChip(
                                label: const Text('Event RSVPs'),
                                selected: tab == 1,
                                onSelected: (_) => setState(() => tab = 1)),
                          ],
                        ),
                      ),
                      Expanded(
                        child: tab == 0
                            ? (prayers.isEmpty
                                ? const EmptyState(
                                    icon: Icons.volunteer_activism,
                                    title: 'No prayer requests yet',
                                    subtitle:
                                        'When members send a request from their portal it appears here.')
                                : ListView(
                                    padding: const EdgeInsets.only(top: 6, bottom: 24),
                                    children: [for (final p in prayers) _prayerCard(p)],
                                  ))
                            : (rsvps.isEmpty
                                ? const EmptyState(
                                    icon: Icons.event,
                                    title: 'No events yet',
                                    subtitle: 'Add events and publish them first.')
                                : ListView(
                                    padding: const EdgeInsets.only(top: 6, bottom: 24),
                                    children: [for (final r in rsvps) _rsvpCard(r)],
                                  )),
                      ),
                    ],
                  ),
      ),
    );
  }
}
