const assert = require('assert');
const { load } = require('./mock_gas');

let pass = 0;
function ok(name, fn) {
  try { fn(); pass++; console.log('  ok  ', name); } catch (e) { console.log('  FAIL', name, '\n      ', e.message); process.exitCode = 1; }
}

const m = load('test-secret-123');
const call = req => JSON.parse(m.call('portalApi', JSON.stringify(req)));
const admin = (action, extra = {}) => call(Object.assign({ action, secret: 'test-secret-123' }, extra));

const today = new Date();
const p2 = n => String(n).padStart(2, '0');
const iso = d => `${d.getFullYear()}-${p2(d.getMonth() + 1)}-${p2(d.getDate())}`;
const tomorrow = new Date(today.getTime() + 86400000);
const lastWeek = new Date(today.getTime() - 7 * 86400000);

console.log('Backend tests');

ok('admin action rejected with wrong secret', () => {
  const r = call({ action: 'ping', secret: 'nope' });
  assert.strictEqual(r.ok, false);
});
ok('ping with correct secret', () => {
  const r = admin('ping');
  assert.strictEqual(r.ok, true);
});

const payload = {
  church: 'Grace Chapel',
  giving_info: 'MoMo 024 000 0000 (Grace Chapel)',
  members: [
    { id: 1, name: 'Ama Mensah', phone: '024 123 4567', pin: '1234', group: 'Choir', gender: 'Female', dob: '1990-05-01', location: 'Accra', bio: 'Loves singing', joined: '2026-01-01', attended: 3,
      attendance: [{ d: '2026-11-22', s: 'Sunday Service' }], giving: [{ d: '2026-11-22', c: 'Tithe', a: 50 }], giving_total: 50, photo: 'data:image/jpeg;base64,AAAA' },
    { id: 2, name: 'Kofi Boateng', phone: '0551112222', pin: '9999', group: 'Youth', gender: 'Male', dob: '', location: '', bio: '', joined: '2026-02-01', attended: 1, attendance: [], giving: [], giving_total: 0 },
    { id: 3, name: 'No Phone', phone: '', pin: '1111' },
    { id: 4, name: 'Same Phone Twin', phone: '0241234567', pin: '5555', group: 'Men' },
  ],
  announcements: [
    { id: 1, title: 'Old news', body: 'a', pinned: false, created: '2026-11-01T10:00:00' },
    { id: 2, title: 'Pinned', body: 'b', pinned: true, created: '2026-10-01T10:00:00' },
    { id: 3, title: 'Newest', body: 'c', pinned: false, created: '2026-11-20T10:00:00' },
  ],
  sermons: [
    { id: 1, title: 'Faith', speaker: 'Pastor', date: '2026-11-01', summary: 's', notes: 'n', video_url: 'https://youtu.be/x', audio_url: '' },
    { id: 2, title: 'Hope', speaker: 'Pastor', date: '2026-11-15', summary: 's', notes: 'n', video_url: '', audio_url: '' },
  ],
  events: [
    { id: 10, title: 'Revival', date: iso(tomorrow), time: '18:00', location: 'Main hall', details: 'Come' },
    { id: 11, title: 'Old event', date: iso(lastWeek), time: '', location: '', details: '' },
  ],
  messages: [
    { id: 1, to_type: 'all', to_value: '', title: 'Hello all', body: 'x', created: '2026-11-10T08:00:00' },
    { id: 2, to_type: 'group', to_value: 'Choir', title: 'Choir practice', body: 'x', created: '2026-11-11T08:00:00' },
    { id: 3, to_type: 'group', to_value: 'Youth', title: 'Youth only', body: 'x', created: '2026-11-12T08:00:00' },
    { id: 4, to_type: 'member', to_value: '1', title: 'For Ama', body: 'x', created: '2026-11-13T08:00:00' },
    { id: 5, to_type: 'member', to_value: '2', title: 'For Kofi', body: 'x', created: '2026-11-14T08:00:00' },
  ],
};

ok('sync stores members and skips ones without phone', () => {
  const r = admin('sync', payload);
  assert.strictEqual(r.ok, true, JSON.stringify(r));
  assert.strictEqual(r.members, 3);
  assert.strictEqual(r.skipped, 1);
});

let ama;
ok('login works with spaces/leading zero in phone', () => {
  const r = call({ action: 'login', phone: '+233 24 123 4567', pin: '1234' });
  assert.strictEqual(r.ok, true, JSON.stringify(r));
  ama = r.data;
  assert.strictEqual(ama.member.name, 'Ama Mensah');
  assert.strictEqual(ama.church, 'Grace Chapel');
  assert.strictEqual(ama.member.photo, 'data:image/jpeg;base64,AAAA');
  assert.strictEqual(ama.member.giving_total, 50);
  assert.strictEqual(ama.member.attendance.length, 1);
});
ok('same phone, different PIN logs into the right person', () => {
  const r = call({ action: 'login', phone: '0241234567', pin: '5555' });
  assert.strictEqual(r.ok, true);
  assert.strictEqual(r.data.member.name, 'Same Phone Twin');
});
ok('announcements: pinned first then newest', () => {
  assert.deepStrictEqual(ama.announcements.map(a => a.title), ['Pinned', 'Newest', 'Old news']);
});
ok('sermons newest first', () => {
  assert.deepStrictEqual(ama.sermons.map(s => s.title), ['Hope', 'Faith']);
});
ok('events split into upcoming and past', () => {
  assert.deepStrictEqual(ama.upcoming.map(e => e.title), ['Revival']);
  assert.deepStrictEqual(ama.past.map(e => e.title), ['Old event']);
});
ok('messages filtered by audience (all, own group, personal)', () => {
  assert.deepStrictEqual(ama.messages.map(x => x.title).sort(), ['Choir practice', 'For Ama', 'Hello all']);
  const k = call({ action: 'login', phone: '0551112222', pin: '9999' }).data;
  assert.deepStrictEqual(k.messages.map(x => x.title).sort(), ['For Kofi', 'Hello all', 'Youth only']);
});
ok('no pin hash or other members leak in login response', () => {
  const text = JSON.stringify(ama);
  assert.ok(!text.includes('pin_hash'));
  assert.ok(!text.includes('Kofi Boateng'));
});
ok('wrong PIN rejected, then locked after 5 tries', () => {
  for (let i = 0; i < 5; i++) {
    const r = call({ action: 'login', phone: '0551112222', pin: '0000' });
    assert.strictEqual(r.ok, false);
  }
  const locked = call({ action: 'login', phone: '0551112222', pin: '9999' });
  assert.strictEqual(locked.ok, false);
  assert.ok(/Too many/.test(locked.error));
});
ok('RSVP going / not going', () => {
  let r = call({ action: 'rsvp', phone: '0241234567', pin: '1234', event_id: '10', going: true });
  assert.strictEqual(r.ok, true);
  assert.strictEqual(r.data.upcoming[0].going, true);
  assert.strictEqual(r.data.upcoming[0].count, 1);
  r = call({ action: 'rsvp', phone: '0241234567', pin: '1234', event_id: '10', going: true });
  assert.strictEqual(r.data.upcoming[0].count, 1, 'no duplicates');
  r = call({ action: 'rsvp', phone: '0241234567', pin: '1234', event_id: '10', going: false });
  assert.strictEqual(r.data.upcoming[0].going, false);
  assert.strictEqual(r.data.upcoming[0].count, 0);
  call({ action: 'rsvp', phone: '0241234567', pin: '1234', event_id: '10', going: true });
});
ok('prayer request: private first, hidden from the wall', () => {
  const r = call({ action: 'prayer', phone: '0241234567', pin: '1234', text: 'Please pray for my exams', share: true });
  assert.strictEqual(r.ok, true);
  assert.strictEqual(r.data.my_prayers.length, 1);
  assert.strictEqual(r.data.wall.length, 0);
});
let prayerId;
ok('admin inbox shows the prayer and the RSVP', () => {
  const r = admin('inbox');
  assert.strictEqual(r.ok, true);
  assert.strictEqual(r.prayers.length, 1);
  prayerId = r.prayers[0].id;
  assert.strictEqual(r.rsvps.find(x => x.event_id === '10').count, 1);
});
ok('approve prayer: appears on wall with first name only, reply visible to owner', () => {
  const u = admin('prayer_update', { id: prayerId, approved: true, status: 'praying', reply: 'We are praying' });
  assert.strictEqual(u.ok, true);
  const d = call({ action: 'login', phone: '0241234567', pin: '1234' }).data;
  assert.strictEqual(d.wall.length, 1);
  assert.strictEqual(d.wall[0].name, 'Ama');
  assert.strictEqual(d.my_prayers[0].reply, 'We are praying');
  assert.strictEqual(d.my_prayers[0].status, 'praying');
});
ok('re-sync keeps prayers and RSVPs', () => {
  admin('sync', payload);
  const r = admin('inbox');
  assert.strictEqual(r.prayers.length, 1);
  assert.strictEqual(r.rsvps.find(x => x.event_id === '10').count, 1);
});
ok('default secret is refused', () => {
  const fresh = load();
  const r = JSON.parse(fresh.call('portalApi', JSON.stringify({ action: 'ping', secret: 'CHANGE-ME-to-a-long-secret' })));
  assert.strictEqual(r.ok, false);
  assert.ok(/ADMIN_SECRET/.test(r.error));
});
ok('doGet injects the church name safely', () => {
  const out = m.call('doGet', {});
  assert.ok(out.html.includes('"Grace Chapel"'));
});
ok('doPost returns JSON', () => {
  const out = m.call('doPost', { postData: { contents: JSON.stringify({ action: 'ping', secret: 'test-secret-123' }) } });
  assert.strictEqual(JSON.parse(out.text).ok, true);
});

console.log(`\n${pass} checks passed`);
