import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'auth.dart';
import 'backup.dart';
import 'db.dart';
import 'util.dart';
import 'widgets.dart';

// -------------------------------------------------------------- Settings

class SettingsScreen extends StatefulWidget {
  final SharedPreferences prefs;
  final UserRole role;
  const SettingsScreen({super.key, required this.prefs, required this.role});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController name;
  final oldPin = TextEditingController();
  final newPin = TextEditingController();
  final newPin2 = TextEditingController();
  final adminPin = TextEditingController();
  final staffPin = TextEditingController();
  final staffPin2 = TextEditingController();

  UserRole staffRole = UserRole.pastor;
  String? nameMsg;
  String? pinMsg;
  bool pinOk = false;
  String? staffMsg;
  bool staffOk = false;
  String? backupMsg;
  bool backupOk = true;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    name = TextEditingController(text: widget.prefs.getString('church') ?? '');
  }

  Future<void> _saveName() async {
    final n = name.text.trim();
    if (n.isEmpty) {
      setState(() => nameMsg = 'Enter the church name');
      return;
    }
    await widget.prefs.setString('church', n);
    await Db.audit('admin', 'Changed church name', n);
    dataVersion.value++;
    setState(() => nameMsg = 'Saved');
  }

  Future<void> _saveMyPin() async {
    if (!await verifyRolePin(widget.prefs, widget.role, oldPin.text)) {
      setState(() {
        pinOk = false;
        pinMsg = 'Current PIN is wrong';
      });
      return;
    }
    if (newPin.text.length < 4) {
      setState(() {
        pinOk = false;
        pinMsg = 'New PIN must be at least 4 digits';
      });
      return;
    }
    if (newPin.text != newPin2.text) {
      setState(() {
        pinOk = false;
        pinMsg = 'The new PINs do not match';
      });
      return;
    }
    await setRolePin(widget.prefs, widget.role, newPin.text);
    await Db.audit('admin', 'Changed own PIN', widget.role.label);
    oldPin.clear();
    newPin.clear();
    newPin2.clear();
    setState(() {
      pinOk = true;
      pinMsg = 'PIN changed';
    });
  }

  Future<bool> _adminOk() async {
    if (await verifyRolePin(widget.prefs, UserRole.admin, adminPin.text)) {
      return true;
    }
    setState(() {
      staffOk = false;
      staffMsg = 'Enter your Admin PIN first';
    });
    return false;
  }

  Future<void> _setStaffPin() async {
    if (!await _adminOk()) return;
    if (staffPin.text.length < 4) {
      setState(() {
        staffOk = false;
        staffMsg = 'The PIN must be at least 4 digits';
      });
      return;
    }
    if (staffPin.text != staffPin2.text) {
      setState(() {
        staffOk = false;
        staffMsg = 'The two PINs do not match';
      });
      return;
    }
    await setRolePin(widget.prefs, staffRole, staffPin.text);
    await Db.audit('admin', 'Set PIN', staffRole.label);
    adminPin.clear();
    staffPin.clear();
    staffPin2.clear();
    setState(() {
      staffOk = true;
      staffMsg = '${staffRole.label} PIN saved';
    });
  }

  Future<void> _disableStaffPin() async {
    if (!await _adminOk()) return;
    await clearRolePin(widget.prefs, staffRole);
    await Db.audit('admin', 'Removed PIN', staffRole.label);
    adminPin.clear();
    setState(() {
      staffOk = true;
      staffMsg = '${staffRole.label} PIN removed';
    });
  }

  Future<void> _backup() async {
    if (busy) return;
    setState(() {
      busy = true;
      backupMsg = null;
    });
    try {
      final file = await createBackup(widget.prefs, widget.role);
      if (mounted) {
        setState(() {
          backupOk = true;
          backupMsg = 'Backup created: $file';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          backupOk = false;
          backupMsg = 'Backup failed: $e';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _restore() async {
    if (busy) return;
    final ok = await confirm(
      context,
      'Restore backup?',
      'This replaces all members, photos, attendance and accounts on this phone with the backup.',
      action: 'Restore',
    );
    if (!ok || !mounted) return;
    setState(() {
      busy = true;
      backupMsg = null;
    });
    try {
      final res = await FilePicker.platform
          .pickFiles(type: FileType.custom, allowedExtensions: const ['zip']);
      final path = res?.files.single.path;
      if (path == null) return;
      await restoreBackup(File(path), widget.prefs);
      if (mounted) {
        setState(() {
          backupOk = true;
          backupMsg = 'Restored from ${p.basename(path)}';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          backupOk = false;
          backupMsg = 'Restore failed: $e';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 8),
        child: Text(text,
            style: const TextStyle(
                fontSize: 16, fontWeight: FontWeight.w800, color: kNavy)),
      );

  Widget _msg(String? text, bool ok) {
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(text, style: TextStyle(color: ok ? kGreen : kRed)),
    );
  }

  Widget _pinField(TextEditingController c, String label, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: c,
        obscureText: true,
        keyboardType: TextInputType.number,
        decoration: deco(label, icon: icon),
      ),
    );
  }

  Widget _backupCard() {
    final meta = readBackupMeta(widget.prefs);
    final days = meta.daysAgo;
    final text = days == null
        ? 'No backup made yet.'
        : (days == 0
            ? 'Last backup: today (${meta.fileName ?? ''})'
            : 'Last backup: $days day(s) ago (${meta.fileName ?? ''})');
    final color = meta.isOverdue ? kAmber : kGreen;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withAlpha(110)),
      ),
      child: Row(
        children: [
          Icon(meta.isOverdue ? Icons.warning_amber : Icons.verified,
              color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final role = widget.role;
    final autoLock = readAutoLockMinutes(widget.prefs);
    final staffRoles = [
      UserRole.pastor,
      UserRole.secretary,
      UserRole.usher,
      UserRole.viewer
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: withBg(
        ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          children: [
            if (role.isAdmin) ...[
              _heading('Church name'),
              TextField(
                controller: name,
                textCapitalization: TextCapitalization.words,
                decoration: deco('Church name', icon: Icons.church_outlined),
              ),
              _msg(nameMsg, nameMsg == 'Saved'),
              const SizedBox(height: 10),
              FilledButton(
                  style: bigButton,
                  onPressed: _saveName,
                  child: const Text('Save name')),
            ],
            _heading('Change my PIN (${role.label})'),
            _pinField(oldPin, 'Current PIN', Icons.lock_outline),
            _pinField(newPin, 'New PIN', Icons.lock_reset),
            _pinField(newPin2, 'Confirm new PIN', Icons.lock_reset),
            _msg(pinMsg, pinOk),
            const SizedBox(height: 6),
            FilledButton(
                style: bigButton,
                onPressed: _saveMyPin,
                child: const Text('Change PIN')),
            _heading('Auto-lock'),
            const Text(
                'Lock the app after it has been left for this long.',
                style: TextStyle(color: kMuted, fontSize: 12)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final m in kAutoLockOptions)
                  ChoiceChip(
                    label: Text(autoLockLabel(m)),
                    selected: autoLock == m,
                    onSelected: (_) async {
                      await widget.prefs.setInt(kAutoLockPref, m);
                      setState(() {});
                    },
                  ),
              ],
            ),
            if (role.isAdmin) ...[
              _heading('Staff PINs'),
              const Text(
                  'Give pastors, ushers and members their own PIN. Each role only sees what it needs.',
                  style: TextStyle(color: kMuted, fontSize: 12)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  for (final r in staffRoles)
                    ChoiceChip(
                      label: Text(r.label),
                      selected: staffRole == r,
                      onSelected: (_) => setState(() {
                        staffRole = r;
                        staffMsg = null;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(staffRole.description,
                  style: const TextStyle(fontSize: 12, color: kMuted)),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                    hasRolePin(widget.prefs, staffRole)
                        ? 'A PIN is set for this role.'
                        : 'No PIN yet. This role cannot sign in.',
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: hasRolePin(widget.prefs, staffRole)
                            ? kGreen
                            : kAmber)),
              ),
              _pinField(adminPin, 'Your Admin PIN', Icons.admin_panel_settings),
              _pinField(staffPin, 'New ${staffRole.label} PIN', Icons.pin),
              _pinField(staffPin2, 'Confirm PIN', Icons.pin),
              _msg(staffMsg, staffOk),
              const SizedBox(height: 6),
              FilledButton(
                  style: bigButton,
                  onPressed: _setStaffPin,
                  child: Text('Save ${staffRole.label} PIN')),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _disableStaffPin,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                  foregroundColor: kRed,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                child: const Text('Remove this PIN'),
              ),
              _heading('Backup and linking phones'),
              _backupCard(),
              const SizedBox(height: 10),
              const Text(
                  'A backup is one ZIP file with all members, photos, attendance and accounts. Send it to another phone (WhatsApp, Bluetooth, Drive) and restore it there to link the phones. The file is not encrypted, so only share it with people you trust.',
                  style: TextStyle(color: kMuted, fontSize: 12, height: 1.4)),
              const SizedBox(height: 12),
              FilledButton.icon(
                style: bigButton,
                onPressed: busy ? null : _backup,
                icon: const Icon(Icons.archive_outlined),
                label: Text(busy ? 'Working...' : 'Create backup (ZIP)'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: busy ? null : _restore,
                icon: const Icon(Icons.restore),
                label: const Text('Restore from a backup file'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
              ),
              _msg(backupMsg, backupOk),
            ],
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------- Audit log

class AuditLogScreen extends StatefulWidget {
  const AuditLogScreen({super.key});

  @override
  State<AuditLogScreen> createState() => _AuditLogScreenState();
}

class _AuditLogScreenState extends State<AuditLogScreen> {
  String category = 'all';
  List<Rec> rows = [];

  static const _cats = ['all', 'members', 'attendance', 'finance', 'admin'];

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
    final l = await Db.auditLogs(category: category);
    if (mounted) setState(() => rows = l);
  }

  IconData _icon(String c) {
    switch (c) {
      case 'members':
        return Icons.people;
      case 'attendance':
        return Icons.fact_check;
      case 'finance':
        return Icons.account_balance_wallet;
      default:
        return Icons.admin_panel_settings;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Audit log')),
      body: withBg(
        Column(
          children: [
            SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                children: [
                  for (final c in _cats)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(c == 'all'
                            ? 'All'
                            : c[0].toUpperCase() + c.substring(1)),
                        selected: category == c,
                        onSelected: (_) {
                          setState(() => category = c);
                          _load();
                        },
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: rows.isEmpty
                  ? const EmptyState(
                      icon: Icons.history,
                      title: 'Nothing recorded yet',
                      subtitle:
                          'Changes to members, attendance, accounts and settings will be listed here.')
                  : ListView.builder(
                      padding: const EdgeInsets.only(top: 4, bottom: 24),
                      itemCount: rows.length,
                      itemBuilder: (context, i) {
                        final r = rows[i];
                        final cat = (r['category'] as String?) ?? '';
                        final created = (r['created'] as String?) ?? '';
                        final t = DateTime.tryParse(created);
                        final when = t == null
                            ? ''
                            : '${fmtDate(t)}  ${fmtTime(created)}';
                        final detail = (r['detail'] as String?) ?? '';
                        return AppCard(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              CircleAvatar(
                                radius: 18,
                                backgroundColor: kNavy.withAlpha(25),
                                child: Icon(_icon(cat), size: 18, color: kNavy),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text((r['action'] as String?) ?? '',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w700)),
                                    if (detail.isNotEmpty)
                                      Text(detail,
                                          style: const TextStyle(fontSize: 13)),
                                    Text('${r['actor'] ?? ''}  \u2022  $when',
                                        style: const TextStyle(
                                            color: kMuted, fontSize: 11)),
                                  ],
                                ),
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
