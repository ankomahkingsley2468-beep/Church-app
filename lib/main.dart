import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'accounts.dart';
import 'attendance.dart';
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
      return SetupScreen(
          prefs: pr, onDone: () => setState(() => unlocked = true));
    }
    if (!unlocked) {
      return LoginScreen(
          prefs: pr, onOk: () => setState(() => unlocked = true));
    }
    return MainShell(
        prefs: pr, onLock: () => setState(() => unlocked = false));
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
    return AuthShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Welcome',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 24, fontWeight: FontWeight.w800, color: kNavy)),
          const SizedBox(height: 4),
          const Text('Set up your church register',
              textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
          const SizedBox(height: 22),
          TextField(
            controller: name,
            textCapitalization: TextCapitalization.words,
            decoration: deco('Church name', icon: Icons.church_outlined),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: pin,
            obscureText: true,
            keyboardType: TextInputType.number,
            decoration: deco('Admin PIN (4 to 8 digits)', icon: Icons.lock_outline),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: pin2,
            obscureText: true,
            keyboardType: TextInputType.number,
            decoration: deco('Confirm PIN', icon: Icons.lock_outline),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(error!, style: const TextStyle(color: kRed)),
            ),
          const SizedBox(height: 20),
          FilledButton(
              style: bigButton, onPressed: _save, child: const Text('Start')),
          const SizedBox(height: 12),
          const Text(
            'Remember this PIN. It cannot be recovered if forgotten.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: kMuted),
          ),
        ],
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
      setState(() => error = 'Wrong PIN, try again');
      pin.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.prefs.getString('church') ?? 'Church Register',
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 22, fontWeight: FontWeight.w800, color: kNavy)),
          const SizedBox(height: 4),
          const Text('Enter your admin PIN',
              textAlign: TextAlign.center, style: TextStyle(color: kMuted)),
          const SizedBox(height: 22),
          TextField(
            controller: pin,
            obscureText: true,
            autofocus: true,
            keyboardType: TextInputType.number,
            onSubmitted: (_) => _check(),
            decoration: deco('PIN', icon: Icons.lock_outline)
                .copyWith(errorText: error),
          ),
          const SizedBox(height: 18),
          FilledButton(
              style: bigButton, onPressed: _check, child: const Text('Unlock')),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ Shell

class MainShell extends StatefulWidget {
  final SharedPreferences prefs;
  final VoidCallback onLock;
  const MainShell({super.key, required this.prefs, required this.onLock});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: index,
        children: [
          HomeTab(
            prefs: widget.prefs,
            onLock: widget.onLock,
            goTo: (i) => setState(() => index = i),
          ),
          const MembersTab(),
          const AttendanceTab(),
          const AccountsTab(),
          MoreTab(prefs: widget.prefs),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => setState(() => index = i),
        backgroundColor: Colors.white,
        indicatorColor: const Color(0xFFDDE5FF),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard),
              label: 'Home'),
          NavigationDestination(
              icon: Icon(Icons.people_outline),
              selectedIcon: Icon(Icons.people),
              label: 'Members'),
          NavigationDestination(
              icon: Icon(Icons.fact_check_outlined),
              selectedIcon: Icon(Icons.fact_check),
              label: 'Attendance'),
          NavigationDestination(
              icon: Icon(Icons.account_balance_wallet_outlined),
              selectedIcon: Icon(Icons.account_balance_wallet),
              label: 'Accounts'),
          NavigationDestination(
              icon: Icon(Icons.apps_outlined),
              selectedIcon: Icon(Icons.apps),
              label: 'More'),
        ],
      ),
    );
  }
}
