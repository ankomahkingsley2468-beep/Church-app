/**
 * CHURCH MEMBER PORTAL - backend
 * Paste this whole file into script.google.com (New project), change
 * ADMIN_SECRET below, then Deploy > New deployment > Web app
 * (Execute as: Me, Who has access: Anyone).
 *
 * All data is stored in a Google Sheet named "Church Portal Data" that this
 * script creates in YOUR Google Drive the first time it runs.
 */

// 1) CHANGE THIS to a long secret only you know. Type the same one into the
//    admin app (More > Member portal > Setup).
const ADMIN_SECRET = 'CHANGE-ME-to-a-long-secret';

// 2) Time zone used for "today" (Ghana = Africa/Accra).
const TIME_ZONE = 'Africa/Accra';

// 3) Where the member screen (HTML page) is loaded from. Leave as it is.
const PORTAL_URL =
  'https://raw.githubusercontent.com/ankomahkingsley2468-beep/Church-app/main/portal/index.html';

// ---------------------------------------------------------------- Layout

const SHEETS = {
  members: ['id', 'name', 'phone', 'pin_hash', 'grp', 'gender', 'dob', 'location', 'bio', 'joined', 'attended'],
  details: ['id', 'photo', 'attendance', 'giving', 'giving_total'],
  announcements: ['id', 'title', 'body', 'pinned', 'created'],
  sermons: ['id', 'title', 'speaker', 'date', 'summary', 'notes', 'video_url', 'audio_url'],
  events: ['id', 'title', 'date', 'time', 'location', 'details'],
  messages: ['id', 'to_type', 'to_value', 'title', 'body', 'created'],
  prayers: ['id', 'member_id', 'name', 'text', 'share', 'approved', 'status', 'reply', 'created'],
  rsvps: ['event_id', 'member_id', 'name', 'created'],
  settings: ['key', 'value'],
};

const ADMIN_ACTIONS = { ping: 1, sync: 1, inbox: 1, prayer_update: 1 };
const MAX_CELL = 45000;

// ----------------------------------------------------------- Entry points

function doGet(e) {
  const church = getSetting_('church') || 'Our Church';
  const html = portalHtml_().replace('/*CHURCH*/', 'CHURCH_NAME = ' + JSON.stringify(church).replace(/</g, '\\u003c') + ';');
  return HtmlService.createHtmlOutput(html)
    .setTitle(church)
    .addMetaTag('viewport', 'width=device-width, initial-scale=1, viewport-fit=cover')
    .setXFrameOptionsMode(HtmlService.XFrameOptionsMode.ALLOWALL);
}

function doPost(e) {
  let out;
  try {
    out = handle_(JSON.parse(e.postData.contents));
  } catch (err) {
    out = { ok: false, error: 'Server error: ' + err };
  }
  return ContentService.createTextOutput(JSON.stringify(out)).setMimeType(ContentService.MimeType.JSON);
}

/** Called by the member page through google.script.run. */
function portalApi(json) {
  let out;
  try {
    out = handle_(JSON.parse(json));
  } catch (err) {
    out = { ok: false, error: 'Server error: ' + err };
  }
  return JSON.stringify(out);
}

/** Run this once from the editor if you want to create the data sheet early. */
function setup() {
  Object.keys(SHEETS).forEach(sheet_);
  return ss_().getUrl();
}

// --------------------------------------------------------------- Routing

function handle_(req) {
  const action = String(req.action || '');
  if (ADMIN_ACTIONS[action]) {
    const bad = adminCheck_(req);
    if (bad) return bad;
  }
  const writes = { sync: 1, prayer_update: 1, rsvp: 1, prayer: 1 };
  const lock = writes[action] ? LockService.getScriptLock() : null;
  if (lock) lock.waitLock(25000);
  try {
    switch (action) {
      case 'ping': return { ok: true, church: getSetting_('church') || '', time: nowIso_() };
      case 'sync': return doSync_(req);
      case 'inbox': return doInbox_();
      case 'prayer_update': return doPrayerUpdate_(req);
      case 'login': return doLogin_(req);
      case 'rsvp': return doRsvp_(req);
      case 'prayer': return doPrayer_(req);
      default: return { ok: false, error: 'Unknown request' };
    }
  } finally {
    if (lock) lock.releaseLock();
  }
}

function adminCheck_(req) {
  const cache = CacheService.getScriptCache();
  const fails = parseInt(cache.get('fail:admin') || '0', 10);
  if (fails >= 10) return { ok: false, error: 'Too many wrong attempts. Try again in 15 minutes.' };
  if (ADMIN_SECRET.indexOf('CHANGE-ME') === 0) {
    return { ok: false, error: 'Edit ADMIN_SECRET in the script first (it still says CHANGE-ME).' };
  }
  if (!req.secret || req.secret !== ADMIN_SECRET) {
    cache.put('fail:admin', String(fails + 1), 900);
    return { ok: false, error: 'The admin secret does not match the one in the script.' };
  }
  return null;
}

// ------------------------------------------------------------- Admin side

function doSync_(req) {
  const members = req.members || [];
  const salt = salt_();

  const memberRows = [];
  const detailRows = [];
  members.forEach(function (m) {
    const phone = normPhone_(m.phone);
    if (!phone || !m.pin) return; // cannot log in without both
    memberRows.push({
      id: String(m.id),
      name: clip_(m.name, 200),
      phone: phone,
      pin_hash: hashPin_(salt, phone, String(m.pin)),
      grp: clip_(m.group || '', 100),
      gender: clip_(m.gender || '', 20),
      dob: clip_(m.dob || '', 20),
      location: clip_(m.location || '', 300),
      bio: clip_(m.bio || '', 3000),
      joined: clip_(m.joined || '', 30),
      attended: String(m.attended || 0),
    });
    detailRows.push({
      id: String(m.id),
      photo: clip_(m.photo || '', MAX_CELL),
      attendance: clip_(JSON.stringify(m.attendance || []), MAX_CELL),
      giving: clip_(JSON.stringify(m.giving || []), MAX_CELL),
      giving_total: String(m.giving_total || 0),
    });
  });
  writeRows_('members', memberRows);
  writeRows_('details', detailRows);

  writeRows_('announcements', (req.announcements || []).map(function (a) {
    return { id: String(a.id), title: clip_(a.title, 300), body: clip_(a.body, 6000), pinned: a.pinned ? '1' : '0', created: clip_(a.created, 40) };
  }));
  writeRows_('sermons', (req.sermons || []).map(function (s) {
    return {
      id: String(s.id), title: clip_(s.title, 300), speaker: clip_(s.speaker, 200), date: clip_(s.date, 20),
      summary: clip_(s.summary, 3000), notes: clip_(s.notes, MAX_CELL), video_url: clip_(s.video_url, 500), audio_url: clip_(s.audio_url, 500),
    };
  }));
  writeRows_('events', (req.events || []).map(function (ev) {
    return { id: String(ev.id), title: clip_(ev.title, 300), date: clip_(ev.date, 20), time: clip_(ev.time, 40), location: clip_(ev.location, 300), details: clip_(ev.details, 4000) };
  }));
  writeRows_('messages', (req.messages || []).map(function (m) {
    return { id: String(m.id), to_type: clip_(m.to_type || 'all', 20), to_value: clip_(String(m.to_value || ''), 100), title: clip_(m.title, 300), body: clip_(m.body, 6000), created: clip_(m.created, 40) };
  }));

  setSetting_('church', clip_(req.church || '', 200));
  setSetting_('giving_info', clip_(req.giving_info || '', 3000));
  setSetting_('synced_at', nowIso_());

  return {
    ok: true,
    members: memberRows.length,
    skipped: members.length - memberRows.length,
    announcements: (req.announcements || []).length,
    sermons: (req.sermons || []).length,
    events: (req.events || []).length,
    messages: (req.messages || []).length,
  };
}

function doInbox_() {
  const prayers = readRows_('prayers').sort(byCreatedDesc_);
  const rsvps = readRows_('rsvps');
  const events = readRows_('events');
  const byEvent = {};
  rsvps.forEach(function (r) {
    (byEvent[r.event_id] = byEvent[r.event_id] || []).push(r.name);
  });
  const rsvpList = events.map(function (ev) {
    const names = byEvent[ev.id] || [];
    return { event_id: ev.id, title: ev.title, date: ev.date, count: names.length, names: names };
  });
  return { ok: true, prayers: prayers, rsvps: rsvpList };
}

function doPrayerUpdate_(req) {
  const sh = sheet_('prayers');
  const ids = readCol_('prayers', 1);
  const i = ids.indexOf(String(req.id));
  if (i < 0) return { ok: false, error: 'Request not found' };
  const row = i + 2;
  const headers = SHEETS.prayers;
  if (req.status !== undefined) sh.getRange(row, headers.indexOf('status') + 1).setValue(clip_(req.status, 20));
  if (req.reply !== undefined) sh.getRange(row, headers.indexOf('reply') + 1).setValue(clip_(req.reply, 3000));
  if (req.approved !== undefined) sh.getRange(row, headers.indexOf('approved') + 1).setValue(req.approved ? '1' : '0');
  return { ok: true };
}

// ------------------------------------------------------------ Member side

function authMember_(req) {
  const phone = normPhone_(req.phone);
  const pin = String(req.pin || '');
  const cache = CacheService.getScriptCache();
  const key = 'fail:' + phone;
  const fails = parseInt(cache.get(key) || '0', 10);
  if (fails >= 5) return { error: 'Too many wrong attempts. Please try again in 15 minutes.' };
  const salt = salt_();
  const hash = hashPin_(salt, phone, pin);
  const rows = readRows_('members');
  for (let i = 0; i < rows.length; i++) {
    if (rows[i].phone === phone && rows[i].pin_hash === hash) {
      cache.remove(key);
      return { member: rows[i] };
    }
  }
  cache.put(key, String(fails + 1), 900);
  return { error: 'Wrong phone number or PIN.' };
}

function doLogin_(req) {
  const a = authMember_(req);
  if (a.error) return { ok: false, error: a.error };
  return { ok: true, data: bundle_(a.member) };
}

function bundle_(m) {
  const today = todayIso_();
  const det = detailsFor_(m.id);

  const announcements = readRows_('announcements')
    .sort(function (x, y) {
      if (x.pinned !== y.pinned) return x.pinned === '1' ? -1 : 1;
      return byCreatedDesc_(x, y);
    })
    .slice(0, 40)
    .map(function (x) { return { id: x.id, title: x.title, body: x.body, pinned: x.pinned === '1', created: x.created }; });

  const sermons = readRows_('sermons')
    .sort(function (x, y) { return String(y.date).localeCompare(String(x.date)); })
    .slice(0, 40);

  const rsvps = readRows_('rsvps');
  const counts = {};
  const mine = {};
  rsvps.forEach(function (r) {
    counts[r.event_id] = (counts[r.event_id] || 0) + 1;
    if (String(r.member_id) === String(m.id)) mine[r.event_id] = true;
  });
  const allEvents = readRows_('events').map(function (ev) {
    return { id: ev.id, title: ev.title, date: ev.date, time: ev.time, location: ev.location, details: ev.details, going: !!mine[ev.id], count: counts[ev.id] || 0 };
  });
  const upcoming = allEvents.filter(function (ev) { return ev.date >= today; })
    .sort(function (x, y) { return String(x.date).localeCompare(String(y.date)); });
  const past = allEvents.filter(function (ev) { return ev.date < today; })
    .sort(function (x, y) { return String(y.date).localeCompare(String(x.date)); }).slice(0, 5);

  const messages = readRows_('messages')
    .filter(function (x) {
      if (x.to_type === 'all') return true;
      if (x.to_type === 'group') return x.to_value === m.grp;
      if (x.to_type === 'member') return String(x.to_value) === String(m.id);
      return false;
    })
    .sort(byCreatedDesc_)
    .slice(0, 50)
    .map(function (x) { return { id: x.id, title: x.title, body: x.body, created: x.created, personal: x.to_type === 'member' }; });

  const prayers = readRows_('prayers').sort(byCreatedDesc_);
  const wall = prayers
    .filter(function (p) { return p.share === '1' && p.approved === '1'; })
    .slice(0, 30)
    .map(function (p) { return { id: p.id, name: firstName_(p.name), text: p.text, created: p.created }; });
  const my = prayers
    .filter(function (p) { return String(p.member_id) === String(m.id); })
    .map(function (p) { return { id: p.id, text: p.text, status: p.status, reply: p.reply, created: p.created, share: p.share === '1', approved: p.approved === '1' }; });

  return {
    church: getSetting_('church') || '',
    giving_info: getSetting_('giving_info') || '',
    today: today,
    member: {
      id: m.id, name: m.name, phone: m.phone, grp: m.grp, gender: m.gender, dob: m.dob,
      location: m.location, bio: m.bio, joined: m.joined, attended: parseInt(m.attended || '0', 10),
      photo: det.photo || '',
      attendance: parseJson_(det.attendance, []),
      giving: parseJson_(det.giving, []),
      giving_total: parseFloat(det.giving_total || '0') || 0,
    },
    announcements: announcements,
    sermons: sermons,
    upcoming: upcoming,
    past: past,
    messages: messages,
    wall: wall,
    my_prayers: my,
  };
}

function doRsvp_(req) {
  const a = authMember_(req);
  if (a.error) return { ok: false, error: a.error };
  const m = a.member;
  const eid = String(req.event_id);
  const sh = sheet_('rsvps');
  const rows = readRows_('rsvps');
  let found = -1;
  for (let i = 0; i < rows.length; i++) {
    if (rows[i].event_id === eid && String(rows[i].member_id) === String(m.id)) { found = i; break; }
  }
  if (req.going && found < 0) {
    sh.appendRow([eid, String(m.id), m.name, nowIso_()]);
  } else if (!req.going && found >= 0) {
    sh.deleteRow(found + 2);
  }
  return { ok: true, data: bundle_(m) };
}

function doPrayer_(req) {
  const a = authMember_(req);
  if (a.error) return { ok: false, error: a.error };
  const m = a.member;
  const text = clip_(String(req.text || '').trim(), 3000);
  if (!text) return { ok: false, error: 'Please write your prayer request.' };
  sheet_('prayers').appendRow([
    Utilities.getUuid().slice(0, 8), String(m.id), m.name, text, req.share ? '1' : '0', '0', 'new', '', nowIso_(),
  ]);
  return { ok: true, data: bundle_(m) };
}

// ---------------------------------------------------------------- Helpers

function ss_() {
  const props = PropertiesService.getScriptProperties();
  const id = props.getProperty('SHEET_ID');
  let ss = null;
  if (id) {
    try { ss = SpreadsheetApp.openById(id); } catch (e) { ss = null; }
  }
  if (!ss) {
    ss = SpreadsheetApp.create('Church Portal Data');
    props.setProperty('SHEET_ID', ss.getId());
  }
  return ss;
}

function sheet_(name) {
  const ss = ss_();
  let sh = ss.getSheetByName(name);
  if (!sh) {
    sh = ss.insertSheet(name);
    const cols = SHEETS[name].length;
    sh.getRange(1, 1, sh.getMaxRows(), cols).setNumberFormat('@'); // keep everything as plain text
    sh.getRange(1, 1, 1, cols).setValues([SHEETS[name]]);
    sh.setFrozenRows(1);
  }
  return sh;
}

function readCol_(name, col) {
  const sh = sheet_(name);
  const last = sh.getLastRow();
  if (last < 2) return [];
  return sh.getRange(2, col, last - 1, 1).getValues().map(function (r) { return String(r[0]); });
}

function readRows_(name) {
  const sh = sheet_(name);
  const last = sh.getLastRow();
  if (last < 2) return [];
  const headers = SHEETS[name];
  return sh.getRange(2, 1, last - 1, headers.length).getValues().map(function (r) {
    const o = {};
    headers.forEach(function (h, i) { o[h] = String(r[i]); });
    return o;
  });
}

function writeRows_(name, rows) {
  const sh = sheet_(name);
  const headers = SHEETS[name];
  const last = sh.getLastRow();
  if (last > 1) sh.getRange(2, 1, last - 1, headers.length).clearContent();
  if (!rows.length) return;
  const vals = rows.map(function (o) {
    return headers.map(function (h) { return o[h] === undefined || o[h] === null ? '' : String(o[h]); });
  });
  if (sh.getMaxRows() < vals.length + 1) sh.insertRowsAfter(sh.getMaxRows(), vals.length + 1 - sh.getMaxRows());
  sh.getRange(2, 1, vals.length, headers.length).setNumberFormat('@');
  sh.getRange(2, 1, vals.length, headers.length).setValues(vals);
}

function detailsFor_(id) {
  const ids = readCol_('details', 1);
  const i = ids.indexOf(String(id));
  if (i < 0) return {};
  const headers = SHEETS.details;
  const vals = sheet_('details').getRange(i + 2, 1, 1, headers.length).getValues()[0];
  const o = {};
  headers.forEach(function (h, k) { o[h] = String(vals[k]); });
  return o;
}

function getSetting_(key) {
  const rows = readRows_('settings');
  for (let i = 0; i < rows.length; i++) if (rows[i].key === key) return rows[i].value;
  return '';
}

function setSetting_(key, value) {
  const sh = sheet_('settings');
  const keys = readCol_('settings', 1);
  const i = keys.indexOf(key);
  if (i >= 0) sh.getRange(i + 2, 2).setValue(String(value));
  else sh.appendRow([key, String(value)]);
}

function salt_() {
  let s = getSetting_('salt');
  if (!s) { s = Utilities.getUuid(); setSetting_('salt', s); }
  return s;
}

function hashPin_(salt, phone, pin) {
  const bytes = Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, salt + ':' + phone + ':' + pin);
  return bytes.map(function (b) { return ('0' + ((b < 0 ? b + 256 : b)).toString(16)).slice(-2); }).join('');
}

function normPhone_(raw) {
  let d = String(raw || '').replace(/[^0-9]/g, '');
  if (d.indexOf('00') === 0) d = d.slice(2);
  if (d.indexOf('233') === 0) return d;
  if (d.indexOf('0') === 0) return '233' + d.slice(1);
  if (d.length === 9) return '233' + d;
  return d;
}

function clip_(v, n) { return String(v === undefined || v === null ? '' : v).slice(0, n); }
function firstName_(n) { return String(n || '').trim().split(/\s+/)[0] || ''; }
function parseJson_(s, fallback) { try { return JSON.parse(s); } catch (e) { return fallback; } }
function nowIso_() { return Utilities.formatDate(new Date(), TIME_ZONE, "yyyy-MM-dd'T'HH:mm:ss"); }
function todayIso_() { return Utilities.formatDate(new Date(), TIME_ZONE, 'yyyy-MM-dd'); }
function byCreatedDesc_(a, b) { return String(b.created).localeCompare(String(a.created)); }

const FALLBACK_HTML =
  '<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">' +
  '<body style="font-family:sans-serif;padding:24px"><h2>Church portal</h2>' +
  '<p>The member page could not be loaded right now. Please check your internet connection and refresh.</p></body>';

function portalHtml_() {
  const cache = CacheService.getScriptCache();
  let html = cache.get('portal_html');
  if (!html) {
    try {
      const resp = UrlFetchApp.fetch(PORTAL_URL, { muteHttpExceptions: true });
      if (resp.getResponseCode() === 200) {
        html = resp.getContentText();
        if (html.length < 90000) cache.put('portal_html', html, 300);
      }
    } catch (e) { /* fall through to fallback */ }
  }
  return html || FALLBACK_HTML;
}
