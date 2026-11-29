// Drives the real index.html in jsdom, talking to the real Code.gs (mocked Google services).
const fs = require('fs');
const path = require('path');
const assert = require('assert');
const { JSDOM, VirtualConsole } = require('/tmp/jt/node_modules/jsdom');
const { load } = require('./mock_gas');

const htmlSource = fs.readFileSync(path.join(__dirname, '..', 'index.html'), 'utf8');
const m = load('test-secret-123');
m.env.UrlFetchApp.fetch = () => ({ getResponseCode: () => 200, getContentText: () => htmlSource });

const p2 = n => String(n).padStart(2, '0');
const iso = d => `${d.getFullYear()}-${p2(d.getMonth() + 1)}-${p2(d.getDate())}`;
const now = new Date();
const tomorrow = new Date(now.getTime() + 86400000);

const admin = (action, extra) => JSON.parse(m.call('portalApi', JSON.stringify(Object.assign({ action, secret: 'test-secret-123' }, extra))));
admin('sync', {
  church: 'Grace <b>Chapel</b>',
  giving_info: 'MoMo 024 000 0000',
  members: [{
    id: 7, name: 'Ama Mensah', phone: '0241234567', pin: '1234', group: 'Choir', gender: 'Female',
    dob: `1990-${p2(now.getMonth() + 1)}-${p2(now.getDate())}`, location: 'Accra', bio: 'Hello <script>window.__xss=1</script>',
    joined: '2026-01-05', attended: 4, attendance: [{ d: '2026-11-22', s: 'Sunday Service' }],
    giving: [{ d: '2026-11-22', c: 'Tithe', a: 1250.5 }], giving_total: 1250.5,
  }],
  announcements: [{ id: 1, title: '<img src=x onerror="window.__xss=2">Bad', body: 'See https://example.com now', pinned: true, created: '2026-11-20T10:00:00' }],
  sermons: [{ id: 1, title: 'Faith', speaker: 'Pastor J', date: '2026-11-15', summary: 'About faith', notes: 'Note line', video_url: 'https://youtu.be/abc', audio_url: 'javascript:alert(1)' }],
  events: [{ id: 5, title: 'Revival Night', date: iso(tomorrow), time: '18:00', location: 'Main Hall', details: 'Come' }],
  messages: [{ id: 1, to_type: 'member', to_value: '7', title: 'Welcome Ama', body: 'Glad you are here', created: '2026-11-21T09:00:00' }],
});

function openPortal(storage) {
  const vc = new VirtualConsole();
  const errors = [];
  vc.on('jsdomError', e => errors.push(String(e.message || e)));
  vc.on('error', e => errors.push(String(e)));
  const out = m.call('doGet', {});
  const dom = new JSDOM(out.html, {
    runScripts: 'dangerously', pretendToBeVisual: true, url: 'https://script.example/', virtualConsole: vc,
    beforeParse(window) {
      window.scrollTo = () => {}; window.print = () => {};
      if (storage) for (const k of Object.keys(storage)) window.localStorage.setItem(k, storage[k]);
      window.google = { script: { run: (() => {
        const make = () => {
          const h = {};
          const o = {
            withSuccessHandler(f) { h.ok = f; return o; },
            withFailureHandler(f) { h.fail = f; return o; },
            portalApi(payload) { setTimeout(() => { try { h.ok(m.call('portalApi', payload)); } catch (e) { h.fail && h.fail(e); } }, 0); },
          };
          return o;
        };
        return new Proxy({}, { get: (_, k) => make()[k] });
      })() } };
    },
  });
  return { dom, errors, doc: dom.window.document, win: dom.window };
}
const wait = (ms = 30) => new Promise(r => setTimeout(r, ms));
let pass = 0;
async function ok(name, fn) {
  try { await fn(); pass++; console.log('  ok  ', name); } catch (e) { console.log('  FAIL', name, '\n      ', e.message); process.exitCode = 1; }
}

(async () => {
  console.log('Portal page tests');
  const a = openPortal();
  await wait();
  await ok('login screen shows church name (escaped) and verse', () => {
    const t = a.doc.getElementById('login').textContent;
    assert.ok(t.includes('Grace <b>Chapel</b>'), t.slice(0, 120));
    assert.ok(a.doc.querySelector('#login .verse'));
    assert.strictEqual(a.doc.querySelectorAll('#login b').length, 1, 'only the verse reference is bold, church name not injected as html');
  });
  await ok('wrong PIN shows an error and stays on login', async () => {
    a.doc.getElementById('lp').value = '024 123 4567';
    a.doc.getElementById('lpin').value = '0000';
    a.doc.getElementById('lgo').click();
    await wait();
    assert.ok(a.doc.getElementById('lerr').textContent.includes('Wrong phone number or PIN'));
    assert.ok(!a.doc.getElementById('login').classList.contains('hidden'));
  });
  await ok('correct login opens the app on Home with birthday card and verse', async () => {
    a.doc.getElementById('lp').value = '024 123 4567';
    a.doc.getElementById('lpin').value = '1234';
    a.doc.getElementById('lgo').click();
    await wait();
    assert.ok(!a.doc.getElementById('app').classList.contains('hidden'), 'app visible');
    const v = a.doc.getElementById('view').textContent;
    assert.ok(v.includes('Happy birthday, Ama'));
    assert.ok(v.includes('Verse of the day'));
    assert.ok(v.includes('Revival Night'));
    assert.ok(v.includes('Welcome Ama'));
  });
  await ok('XSS in announcements/bio/church name is not executed', async () => {
    assert.strictEqual(a.win.__xss, undefined);
    a.doc.querySelector('[data-tab="inbox"]').click();
    await wait(5);
    a.doc.querySelector('[data-seg="announcements"]').click();
    await wait(5);
    const v = a.doc.getElementById('view');
    assert.ok(v.textContent.includes('<img src=x'), 'shown as text');
    assert.ok(v.querySelector('a[href="https://example.com"]'), 'plain links become clickable');
    assert.strictEqual(a.win.__xss, undefined);
  });
  await ok('sermons tab: watch link, unsafe audio link dropped, notes toggle', async () => {
    a.doc.querySelector('[data-tab="sermons"]').click();
    await wait(5);
    const v = a.doc.getElementById('view');
    assert.ok(v.querySelector('a[href="https://youtu.be/abc"]'));
    assert.ok(!v.innerHTML.includes('javascript:alert'));
    assert.ok(!v.textContent.includes('Note line'));
    v.querySelector('[data-act="toggle"]').click();
    await wait(5);
    assert.ok(a.doc.getElementById('view').textContent.includes('Note line'));
  });
  await ok('events tab: RSVP toggles and updates count', async () => {
    a.doc.querySelector('[data-tab="events"]').click();
    await wait(5);
    let btn = a.doc.querySelector('[data-act="rsvp"]');
    assert.ok(btn.textContent.includes('I will attend'));
    btn.click();
    await wait(40);
    btn = a.doc.querySelector('[data-act="rsvp"]');
    assert.ok(btn.textContent.includes('going'), btn.textContent);
    assert.ok(a.doc.getElementById('view').textContent.includes('1 going'));
  });
  await ok('prayer tab: submit a request, it appears under My requests', async () => {
    a.doc.querySelector('[data-tab="prayer"]').click();
    await wait(5);
    a.doc.getElementById('ptext').value = 'Please pray for my family';
    a.doc.getElementById('pshare').checked = true;
    a.doc.querySelector('[data-act="prayer"]').click();
    await wait(40);
    const v = a.doc.getElementById('view').textContent;
    assert.ok(v.includes('My requests') && v.includes('Please pray for my family'));
    assert.ok(v.includes('Waiting for approval'));
  });
  await ok('profile tab: details, QR, attendance, giving and how to give', async () => {
    a.doc.querySelector('[data-tab="me"]').click();
    await wait(5);
    const v = a.doc.getElementById('view');
    assert.ok(v.textContent.includes('Ama Mensah'));
    assert.ok(v.textContent.includes('+233241234567'));
    assert.ok(v.textContent.includes('GH₵ 1,250.50'));
    assert.ok(v.textContent.includes('MoMo 024 000 0000'));
    assert.ok(v.querySelector('img[src*="CHURCH-MEMBER%3A7"]'));
    assert.strictEqual(a.win.__xss, undefined);
  });
  await ok('log out returns to login and forgets the PIN', async () => {
    a.doc.querySelector('[data-act="logout"]').click();
    await wait(5);
    assert.ok(!a.doc.getElementById('login').classList.contains('hidden'));
    const saved = JSON.parse(a.win.localStorage.getItem('cp_login'));
    assert.strictEqual(saved.pin, undefined);
  });
  await ok('remembered login signs straight in on next visit', async () => {
    const b = openPortal({ cp_login: JSON.stringify({ phone: '0241234567', pin: '1234' }) });
    await wait(80);
    assert.ok(!b.doc.getElementById('app').classList.contains('hidden'));
    assert.ok(b.doc.getElementById('view').textContent.includes('Verse of the day'));
    assert.deepStrictEqual(b.errors, []);
  });
  await ok('no JavaScript errors were raised', () => assert.deepStrictEqual(a.errors, []));
  console.log(`\n${pass} checks passed`);
})();
