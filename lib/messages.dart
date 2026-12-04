import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'db.dart';
import 'widgets.dart';

/// Turns a Ghana number such as 024 123 4567 into 233241234567.
String intlPhone(String raw) {
  var d = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('00')) d = d.substring(2);
  if (d.startsWith('233')) return d;
  if (d.startsWith('0')) return '233${d.substring(1)}';
  if (d.length == 9) return '233$d';
  return d;
}

/// A usable phone number: Ghana numbers must have 9 digits after 233.
bool validPhone(String raw) {
  final d = intlPhone(raw);
  if (d.startsWith('233')) return d.length == 12;
  return d.length >= 10 && d.length <= 15;
}

Future<bool> _open(Uri uri) async {
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

class MessagesScreen extends StatefulWidget {
  final String church;
  const MessagesScreen({super.key, required this.church});

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  final message = TextEditingController();
  final search = TextEditingController();
  List<Rec> members = [];
  final Set<int> selected = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await Db.members(search.text.trim());
    if (mounted) setState(() => members = l);
  }

  bool _hasPhone(Rec m) => validPhone((m['phone'] as String?) ?? '');

  List<Rec> get _chosen => members
      .where((m) => selected.contains(m['id'] as int) && _hasPhone(m))
      .toList();

  void _selectAll() {
    setState(() {
      for (final m in members) {
        if (_hasPhone(m)) selected.add(m['id'] as int);
      }
    });
  }

  void _template(String text) {
    setState(() => message.text = text);
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _sms() async {
    final list = _chosen;
    if (list.isEmpty || message.text.trim().isEmpty) return;
    final numbers = list
        .map((m) => '+${intlPhone((m['phone'] as String?) ?? '')}')
        .join(',');
    final uri =
        Uri.parse('sms:$numbers?body=${Uri.encodeComponent(message.text.trim())}');
    final ok = await _open(uri);
    if (!ok && mounted) _toast('Could not open the messaging app');
  }

  void _whatsapp() {
    final list = _chosen;
    if (list.isEmpty || message.text.trim().isEmpty) return;
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => SendQueue(members: list, message: message.text.trim())));
  }

  @override
  Widget build(BuildContext context) {
    final church = widget.church;
    final count = _chosen.length;
    final ready = count > 0 && message.text.trim().isNotEmpty;

    return Scaffold(
      appBar: AppBar(title: const Text('Send messages')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    ActionChip(
                      label: const Text('Service invite'),
                      onPressed: () => _template(
                          'Dear member, you are warmly invited to our service. We look forward to seeing you. God bless you. - $church'),
                    ),
                    ActionChip(
                      label: const Text('Announcement'),
                      onPressed: () => _template(
                          'Dear member, please note the following announcement from $church: '),
                    ),
                    ActionChip(
                      label: const Text('Thank you'),
                      onPressed: () => _template(
                          'Dear member, thank you for your faithful support and giving. God bless you. - $church'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: message,
                  minLines: 3,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) => setState(() {}),
                  decoration: deco('Your message', icon: Icons.edit_note),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: search,
                  onChanged: (_) => _load(),
                  decoration: searchDeco('Search members'),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text('$count selected',
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, color: kNavy)),
                    ),
                    TextButton(
                        onPressed: _selectAll, child: const Text('Select all')),
                    TextButton(
                        onPressed: () => setState(selected.clear),
                        child: const Text('Clear')),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: members.isEmpty
                ? const EmptyState(
                    icon: Icons.people_outline,
                    title: 'No members found',
                    subtitle: 'Register members with phone numbers first.')
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 12),
                    itemCount: members.length,
                    itemBuilder: (context, i) {
                      final m = members[i];
                      final id = m['id'] as int;
                      final has = _hasPhone(m);
                      final on = selected.contains(id);
                      return AppCard(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        onTap: has
                            ? () => setState(() {
                                  if (on) {
                                    selected.remove(id);
                                  } else {
                                    selected.add(id);
                                  }
                                })
                            : null,
                        child: Row(
                          children: [
                            avatar(m['photo'] as String?,
                                (m['name'] as String?) ?? ''),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text((m['name'] as String?) ?? '',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600)),
                                  Text(
                                      has
                                          ? ((m['phone'] as String?) ?? '')
                                          : 'No valid phone number',
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: has ? kMuted : kRed)),
                                ],
                              ),
                            ),
                            Icon(
                              on
                                  ? Icons.check_circle
                                  : Icons.radio_button_unchecked,
                              color: has ? (on ? kGreen : kMuted) : kMuted,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: bigButton,
                  onPressed: ready ? _sms : null,
                  icon: const Icon(Icons.sms),
                  label: const Text('SMS'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    backgroundColor: const Color(0xFF16A34A),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: ready ? _whatsapp : null,
                  icon: const Icon(Icons.chat),
                  label: const Text('WhatsApp'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// -------------------------------------------------------- WhatsApp queue

class SendQueue extends StatefulWidget {
  final List<Rec> members;
  final String message;
  const SendQueue({super.key, required this.members, required this.message});

  @override
  State<SendQueue> createState() => _SendQueueState();
}

class _SendQueueState extends State<SendQueue> {
  final Set<int> sent = {};

  Future<void> _send(Rec m) async {
    final number = intlPhone((m['phone'] as String?) ?? '');
    final uri = Uri.parse(
        'https://wa.me/$number?text=${Uri.encodeComponent(widget.message)}');
    final ok = await _open(uri);
    if (!mounted) return;
    if (ok) {
      setState(() => sent.add(m['id'] as int));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open WhatsApp')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text('WhatsApp  •  ${sent.length}/${widget.members.length} opened')),
      body: ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 24),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Text(
                'Tap Send next to a name. WhatsApp opens with your message ready; press send there, then come back for the next person.',
                style: TextStyle(color: kMuted)),
          ),
          for (final m in widget.members)
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  avatar(m['photo'] as String?, (m['name'] as String?) ?? ''),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text((m['name'] as String?) ?? '',
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text((m['phone'] as String?) ?? '',
                            style: const TextStyle(fontSize: 12, color: kMuted)),
                      ],
                    ),
                  ),
                  if (sent.contains(m['id'] as int))
                    const Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: Icon(Icons.check_circle, color: kGreen),
                    ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF16A34A),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => _send(m),
                    child: Text(sent.contains(m['id'] as int) ? 'Again' : 'Send'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
