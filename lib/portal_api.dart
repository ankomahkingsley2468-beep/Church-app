import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import 'db.dart';

/// Where the admin app can be downloaded (latest GitHub release).
const kApkLink =
    'https://github.com/ankomahkingsley2468-beep/Church-app/releases/latest/download/church-register.apk';

/// The Apps Script code members' portal runs on.
const kBackendCodeLink =
    'https://raw.githubusercontent.com/ankomahkingsley2468-beep/Church-app/main/portal/Code.gs';

/// Where the installable member app is hosted (free GitHub Pages).
const kPwaBase = 'https://ankomahkingsley2468-beep.github.io/Church-app/';

class PortalException implements Exception {
  final String message;
  PortalException(this.message);
  @override
  String toString() => message;
}

String portalUrl(SharedPreferences prefs) =>
    (prefs.getString('portal_url') ?? '').trim();

/// The link members open: the installable app, or the plain Apps Script page.
String memberLink(SharedPreferences prefs) {
  final u = portalUrl(prefs);
  if (u.isEmpty) return '';
  if (prefs.getBool('portal_pwa') ?? true) {
    return '$kPwaBase?api=${Uri.encodeComponent(u)}';
  }
  return u;
}

bool portalConfigured(SharedPreferences prefs) =>
    portalUrl(prefs).isNotEmpty &&
    (prefs.getString('portal_secret') ?? '').isNotEmpty;

/// Sends one request to the church's Google Apps Script and returns its JSON.
Future<Map<String, dynamic>> portalCall(
    SharedPreferences prefs, Map<String, dynamic> body) async {
  final url = portalUrl(prefs);
  final secret = prefs.getString('portal_secret') ?? '';
  if (url.isEmpty || secret.isEmpty) {
    throw PortalException(
        'Add your portal link and secret first (Member portal, Setup).');
  }
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) {
    throw PortalException('The portal link does not look right.');
  }

  final client = http.Client();
  try {
    final req = http.Request('POST', uri)
      ..followRedirects = false
      ..headers['Content-Type'] = 'text/plain;charset=utf-8'
      ..body = jsonEncode({...body, 'secret': secret});
    var resp = await http.Response.fromStream(
        await client.send(req).timeout(const Duration(minutes: 4)));
    // Google answers a POST with a redirect to the real result.
    var hops = 0;
    while ({301, 302, 303, 307, 308}.contains(resp.statusCode) && hops < 5) {
      final loc = resp.headers['location'];
      if (loc == null) break;
      resp = await client
          .get(Uri.parse(loc))
          .timeout(const Duration(minutes: 2));
      hops++;
    }
    final text = utf8.decode(resp.bodyBytes);
    Map<String, dynamic> data;
    try {
      data = jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      throw PortalException(
          'The portal did not answer correctly. Check that the link is the Web app URL and that access is set to "Anyone".');
    }
    if (data['ok'] != true) {
      throw PortalException((data['error'] ?? 'The portal refused the request.')
          .toString());
    }
    return data;
  } on PortalException {
    rethrow;
  } on SocketException {
    throw PortalException('No internet connection.');
  } on http.ClientException catch (e) {
    throw PortalException('Connection problem: ${e.message}');
  } on Exception catch (e) {
    throw PortalException('Could not reach the portal: $e');
  } finally {
    client.close();
  }
}

String? _makeThumb(String path) {
  try {
    final bytes = File(path).readAsBytesSync();
    final im = img.decodeImage(bytes);
    if (im == null) return null;
    final small = img.copyResize(im, width: 140);
    final jpg = img.encodeJpg(small, quality: 55);
    final out = 'data:image/jpeg;base64,${base64Encode(jpg)}';
    return out.length < 40000 ? out : null;
  } catch (_) {
    return null;
  }
}

String _s(Object? v) => v == null ? '' : v.toString();

/// Collects everything members may see and sends it to the portal.
Future<Map<String, dynamic>> portalSync(
  SharedPreferences prefs, {
  void Function(String status)? onStatus,
}) async {
  // Members see everything from their own church, whichever branch is being viewed.
  final saved = Db.branchFilter;
  Db.branchFilter = null;
  try {
    return await _portalSyncInner(prefs, onStatus: onStatus);
  } finally {
    Db.branchFilter = saved;
  }
}

Future<Map<String, dynamic>> _portalSyncInner(
  SharedPreferences prefs, {
  void Function(String status)? onStatus,
}) async {
  onStatus?.call('Preparing data...');
  await Db.ensurePortalPins();
  final members = await Db.members();
  final attRows = await Db.allAttendanceRows();
  final givRows = await Db.allGivingRows();

  final att = <int, List<Rec>>{};
  for (final r in attRows) {
    (att[r['member_id'] as int] ??= []).add(r);
  }
  final giv = <int, List<Rec>>{};
  for (final r in givRows) {
    (giv[r['member_id'] as int] ??= []).add(r);
  }

  final withPhotos = prefs.getBool('portal_photos') ?? true;
  final year = DateTime.now().year.toString();
  final out = <Map<String, Object?>>[];

  for (var i = 0; i < members.length; i++) {
    final m = members[i];
    final id = m['id'] as int;
    String? photo;
    final path = m['photo'] as String?;
    if (withPhotos && path != null && path.isNotEmpty && File(path).existsSync()) {
      if (i % 5 == 0) {
        onStatus?.call('Preparing photos ${i + 1} of ${members.length}...');
      }
      photo = await compute(_makeThumb, path);
    }
    final a = att[id] ?? const <Rec>[];
    final g = giv[id] ?? const <Rec>[];
    var total = 0.0;
    for (final r in g) {
      if (_s(r['date']).startsWith(year)) {
        total += ((r['amount'] as num?) ?? 0).toDouble();
      }
    }
    final created = _s(m['created']);
    final group = _s(m['group_name']);
    out.add({
      'id': id,
      'name': _s(m['name']),
      'phone': _s(m['phone']),
      'pin': _s(m['portal_pin']),
      'group': group.isEmpty ? 'General' : group,
      'gender': _s(m['gender']),
      'dob': _s(m['dob']),
      'location': _s(m['location']),
      'bio': _s(m['bio']),
      'joined': created.length >= 10 ? created.substring(0, 10) : '',
      'attended': a.length,
      'attendance': [
        for (final r in a.take(30)) {'d': _s(r['date']), 's': _s(r['name'])}
      ],
      'giving': [
        for (final r in g.take(40))
          {
            'd': _s(r['date']),
            'c': _s(r['category']),
            'a': ((r['amount'] as num?) ?? 0).toDouble(),
          }
      ],
      'giving_total': total,
      'photo': photo ?? '',
    });
  }

  final announcements = await Db.contentList('announcements');
  final sermons = await Db.contentList('sermons');
  final events = await Db.contentList('events');
  final messages = await Db.contentList('messages');

  onStatus?.call('Sending to your church portal...');
  final res = await portalCall(prefs, {
    'action': 'sync',
    'church': prefs.getString('church') ?? '',
    'giving_info': prefs.getString('giving_info') ?? '',
    'members': out,
    'announcements': [
      for (final a in announcements)
        {
          'id': a['id'],
          'title': _s(a['title']),
          'body': _s(a['body']),
          'pinned': a['pinned'] == 1,
          'created': _s(a['created']),
        }
    ],
    'sermons': [
      for (final s in sermons)
        {
          'id': s['id'],
          'title': _s(s['title']),
          'speaker': _s(s['speaker']),
          'date': _s(s['date']),
          'summary': _s(s['summary']),
          'notes': _s(s['notes']),
          'video_url': _s(s['video_url']),
          'audio_url': _s(s['audio_url']),
        }
    ],
    'events': [
      for (final e in events)
        {
          'id': e['id'],
          'title': _s(e['title']),
          'date': _s(e['date']),
          'time': _s(e['time']),
          'location': _s(e['location']),
          'details': _s(e['details']),
        }
    ],
    'messages': [
      for (final m in messages)
        {
          'id': m['id'],
          'to_type': _s(m['to_type']),
          'to_value': _s(m['to_value']),
          'title': _s(m['title']),
          'body': _s(m['body']),
          'created': _s(m['created']),
        }
    ],
  });

  await prefs.setString('portal_last_sync', DateTime.now().toIso8601String());
  await Db.audit(
      'portal',
      'Published to members',
      '${res['members']} members, ${res['announcements']} announcements, ${res['sermons']} sermons, ${res['events']} events');
  return res;
}
