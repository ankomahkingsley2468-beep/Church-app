import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'accounts.dart';
import 'attendance.dart';
import 'auth.dart';
import 'backup.dart';
import 'cloud.dart';
import 'db.dart';
import 'home.dart';
import 'members.dart';
import 'more.dart';
import 'util.dart';
import 'widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ChurchApp());
}

class ChurchApp extends StatelessWidget {
  const ChurchApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Church Register',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: kNavy),
          scaffoldBackgroundColor: kBg,
          appBarTheme: const AppBarTheme(
            backgroundColor: kNavy,
            foregroundColor: Colors.white,
            elevation: 0,
            centerTitle: true,
          ),
        ),
        home: const Gate(),
      );
}

// ------------------------------------------------------------------- Gate

class Gate extends StatefulWidget {
  const Gate({super.key});

  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> with WidgetsBindingObserver {
  SharedPreferences? prefs;
  UserRole? activeRole;
  UserRole? lastRole;
  DateTime? _backgroundedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SharedPreferences.getInstance().then((sp) async {
      await ensureSalt(sp);
      if (mounted) setState(() => prefs = sp);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final pr = prefs;
    if (pr == null || activeRole == null) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _backgroundedAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final leftAt = _backgroundedAt;
      _backgroundedAt = null;
      final mins = readAutoLockMinutes(pr);
      if (leftAt != null &&
          mins > 0 &&
          DateTime.now().difference(leftAt) >= Duration(minutes: mins)) {
        _lock();
      }
    }
  }

  void _signIn(UserRole role) {
    auditActor = role.label;
    final sp = prefs;
    if (sp != null) Db.applyBranchPrefs(sp, role);
    setState(() {
      lastRole = role;
      activeRole = role;
    });
  }

  void _lock() {
    _backgroundedAt = null;
    setState(() {
      lastRole = activeRole;
      activeRole = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pr = prefs;
    if (pr == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!isInitialized(pr)) {
      return SetupScreen(
        prefs: pr,
        onDone: _signIn,
        onRestored: () => setState(() {}),
      );
    }
    final role = activeRole;
    if (role == null) {
      return LoginScreen(
        prefs: pr,
        initialRole: lastRole,
        onOk: _signIn,
      );
    }
    return MainShell(
      key: ValueKey(role),
      prefs: pr,
      role: role,
      onLock: _lock,
    );
  }
}

// ------------------------------------------------------------------ Setup

class SetupScreen extends StatefulWidget {
  final SharedPreferences prefs;
  final void Function(UserRole role) onDone;
  final VoidCallback onRestored;
  const SetupScreen(
      {super.key,
      required this.prefs,
      required this.onDone,
      required this.onRestored});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final name = TextEditingController();
  final adminPin = TextEditingController();
  final adminPin2 = TextEditingController();
  final pastorPin = TextEditingController();
  final secretaryPin = TextEditingController();
  final usherPin = TextEditingController();
  final viewerPin = TextEditingController();
  String? error;
  String? info;
  bool busy = false;

  bool _badOptional(TextEditingController c) =>
      c.text.isNotEmpty && c.text.length < 4;

  Future<void> _save() async {
    if (name.text.trim().isEmpty) {
      setState(() => error = 'Enter the church name');
      return;
    }
    if (adminPin.text.length < 4) {
      setState(() => error = 'Admin PIN must be at least 4 digits');
      return;
    }
    if (adminPin.text != adminPin2.text) {
      setState(() => error = 'The two Admin PINs do not match');
      return;
    }
    if (_badOptional(secretaryPin) ||
        _badOptional(pastorPin) ||
        _badOptional(usherPin) ||
        _badOptional(viewerPin)) {
      setState(() => error = 'Staff PINs must be at least 4 digits');
      return;
    }
    await widget.prefs.setString('church', name.text.trim());
    await setRolePin(widget.prefs, UserRole.admin, adminPin.text);
    if (pastorPin.text.isNotEmpty) {
      await setRolePin(widget.prefs, UserRole.pastor, pastorPin.text);
    }
    if (secretaryPin.text.isNotEmpty) {
      await setRolePin(widget.prefs, UserRole.secretary, secretaryPin.text);
    }
    if (usherPin.text.isNotEmpty) {
      await setRolePin(widget.prefs, UserRole.usher, usherPin.text);
    }
    if (viewerPin.text.isNotEmpty) {
      await setRolePin(widget.prefs, UserRole.viewer, viewerPin.text);
    }
    widget.onDone(UserRole.admin);
  }

  Future<void> _restore() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      info = null;
    });
    try {
      final res = await FilePicker.platform
          .pickFiles(type: FileType.custom, allowedExtensions: const ['zip']);
      final path = res?.files.single.path;
      if (path == null) return;
      final r = await restoreBackup(File(path), widget.prefs,
          applySettings: true);
      if (r.hasPins) {
        widget.onRestored();
      } else {
        setState(() {
          if (r.church.isNotEmpty) name.text = r.church;
          info = 'Data restored. Now set an Admin PIN below to continue.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = 'Restore failed: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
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

  @override
  Widget build(BuildContext context) {
    return AuthShell(
      heading: 'Welcome',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Set up your church register',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 17, fontWeight: FontWeight.w800, color: kNavy)),
          const SizedBox(height: 16),
          TextField(
            controller: name,
            textCapitalization: TextCapitalization.words,
            decoration: deco('Church name', icon: Icons.church_outlined),
          ),
          const SizedBox(height: 12),
          _pinField(adminPin, 'Admin PIN (4 to 8 digits)', Icons.lock_outline),
          _pinField(adminPin2, 'Confirm Admin PIN', Icons.lock_outline),
          const SizedBox(height: 4),
          const Text('Optional staff PINs (you can add them later)',
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w700, color: kMuted)),
          const SizedBox(height: 8),
          _pinField(pastorPin, 'Pastor / Finance PIN',
              Icons.account_balance_wallet_outlined),
          _pinField(secretaryPin, 'Financial Secretary PIN', Icons.receipt_long),
          _pinField(usherPin, 'Usher PIN', Icons.fact_check_outlined),
          _pinField(viewerPin, 'Member / Viewer PIN', Icons.visibility_outlined),
          if (info != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(info!, style: const TextStyle(color: kGreen)),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(error!, style: const TextStyle(color: kRed)),
            ),
          FilledButton(
              style: bigButton, onPressed: _save, child: const Text('Start')),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: busy ? null : _restore,
            icon: const Icon(Icons.restore),
            label: Text(busy ? 'Restoring...' : 'Restore from a backup file'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Setting up a second phone? Restore the backup from the admin phone to get the same members and PINs.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: kMuted),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ Login

class LoginScreen extends StatefulWidget {
  final SharedPreferences prefs;
  final UserRole? initialRole;
  final void Function(UserRole role) onOk;
  const LoginScreen(
      {super.key, required this.prefs, this.initialRole, required this.onOk});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final pin = TextEditingController();
  late UserRole selected;
  String? error;
  bool checking = false;

  @override
  void initState() {
    super.initState();
    selected = widget.initialRole ?? UserRole.admin;
  }

  Future<void> _check() async {
    if (checking) return;
    setState(() {
      checking = true;
      error = null;
    });
    final ok = await verifyRolePin(widget.prefs, selected, pin.text);
    if (!mounted) return;
    setState(() => checking = false);
    if (ok) {
      widget.onOk(selected);
    } else {
      setState(() => error = 'Wrong PIN for ${selected.label}');
      pin.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final roles = UserRole.values
        .where((r) => r == UserRole.admin || hasRolePin(widget.prefs, r))
        .toList();
    if (!roles.contains(selected)) selected = UserRole.admin;

    return AuthShell(
      heading: widget.prefs.getString('church') ?? 'Church Register',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${greeting()}, welcome',
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 17, fontWeight: FontWeight.w800, color: kNavy)),
          const SizedBox(height: 4),
          const Text('Choose your role and enter your PIN',
              textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final r in roles)
                ChoiceChip(
                  label: Text(r.label),
                  selected: selected == r,
                  onSelected: (_) => setState(() {
                    selected = r;
                    error = null;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(selected.description,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, color: kMuted)),
          const SizedBox(height: 14),
          TextField(
            controller: pin,
            obscureText: true,
            autofocus: true,
            keyboardType: TextInputType.number,
            onSubmitted: (_) => _check(),
            decoration: deco('${selected.label} PIN', icon: Icons.lock_outline)
                .copyWith(errorText: error),
          ),
          const SizedBox(height: 16),
          FilledButton(
            style: bigButton,
            onPressed: checking ? null : _check,
            child: Text(checking ? 'Checking...' : 'Unlock'),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ Shell

class MainShell extends StatefulWidget {
  final SharedPreferences prefs;
  final UserRole role;
  final VoidCallback onLock;
  const MainShell(
      {super.key,
      required this.prefs,
      required this.role,
      required this.onLock});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int index = 0;

  @override
  void initState() {
    super.initState();
    // Starts automatic upload/download when cloud sync has been set up.
    CloudSync.instance.start(widget.prefs);
  }

  @override
  void dispose() {
    CloudSync.instance.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final role = widget.role;
    final showAccounts = role.canViewAccounts;
    final moreIndex = showAccounts ? 4 : 3;

    final tabs = <Widget>[
      HomeTab(
        prefs: widget.prefs,
        role: role,
        onLock: widget.onLock,
        goTo: (i) => setState(() => index = i),
        moreIndex: moreIndex,
      ),
      MembersTab(role: role),
      AttendanceTab(role: role),
      if (showAccounts) AccountsTab(role: role),
      MoreTab(prefs: widget.prefs, role: role, onLock: widget.onLock),
    ];

    final destinations = <NavigationDestination>[
      const NavigationDestination(
          icon: Icon(Icons.dashboard_outlined),
          selectedIcon: Icon(Icons.dashboard),
          label: 'Home'),
      const NavigationDestination(
          icon: Icon(Icons.people_outline),
          selectedIcon: Icon(Icons.people),
          label: 'Members'),
      const NavigationDestination(
          icon: Icon(Icons.fact_check_outlined),
          selectedIcon: Icon(Icons.fact_check),
          label: 'Attendance'),
      if (showAccounts)
        const NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet),
            label: 'Accounts'),
      const NavigationDestination(
          icon: Icon(Icons.apps_outlined),
          selectedIcon: Icon(Icons.apps),
          label: 'More'),
    ];

    final int safeIndex = index.clamp(0, tabs.length - 1).toInt();

    return Scaffold(
      body: IndexedStack(index: safeIndex, children: tabs),
      bottomNavigationBar: NavigationBar(
        selectedIndex: safeIndex,
        onDestinationSelected: (i) => setState(() => index = i),
        backgroundColor: Colors.white,
        indicatorColor: const Color(0xFFDDE5FF),
        destinations: destinations,
      ),
    );
  }
}
