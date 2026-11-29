import 'package:shared_preferences/shared_preferences.dart';

import 'util.dart';

String _key(UserRole r) => 'pin_${r.key}';

Future<String> ensureSalt(SharedPreferences prefs) async {
  var salt = prefs.getString('pin_salt');
  if (salt == null || salt.isEmpty) {
    salt = generateSalt();
    await prefs.setString('pin_salt', salt);
  }
  return salt;
}

Future<void> setRolePin(
    SharedPreferences prefs, UserRole role, String pin) async {
  final salt = await ensureSalt(prefs);
  await prefs.setString(_key(role), hashPinWithSalt(pin, salt));
}

Future<void> clearRolePin(SharedPreferences prefs, UserRole role) async {
  if (role == UserRole.admin) return;
  await prefs.remove(_key(role));
}

bool hasRolePin(SharedPreferences prefs, UserRole role) {
  final v = prefs.getString(_key(role));
  return v != null && v.isNotEmpty;
}

/// True once an admin PIN exists (including PINs made by older versions).
bool isInitialized(SharedPreferences prefs) {
  if (hasRolePin(prefs, UserRole.admin)) return true;
  final legacy = prefs.getString('pin');
  return legacy != null && legacy.isNotEmpty;
}

Future<bool> verifyRolePin(
    SharedPreferences prefs, UserRole role, String pin) async {
  final stored = prefs.getString(_key(role));
  if (stored != null && stored.isNotEmpty) {
    final salt = await ensureSalt(prefs);
    return hashPinWithSalt(pin, salt) == stored;
  }
  if (role == UserRole.admin) {
    // PIN created by an earlier version of the app: accept it once and
    // upgrade it to the salted format.
    final legacy = prefs.getString('pin');
    if (legacy != null && legacy.isNotEmpty && hashPin(pin) == legacy) {
      await setRolePin(prefs, UserRole.admin, pin);
      await prefs.remove('pin');
      return true;
    }
  }
  return false;
}
