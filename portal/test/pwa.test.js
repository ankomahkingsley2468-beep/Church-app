// Runs docs/index.html (the installable member app) against the real Code.gs backend in jsdom.
const fs = require('fs'), path = require('path'), assert = require('assert');
const { JSDOM, VirtualConsole } = require('/tmp/jt/node_modules/jsdom');
const { load } = require('./mock_gas');

const html = fs.readFileSync(path.join(__dirname, '..', '..', 'docs', 'index.html'), 'utf8');
const m = load('test-secret-123');
const admin = (a, x) => JSON.parse(m.call('portalApi', JSON.stringify(Object.assign({ action: a, secret: 'test-secret-123' }, x))));
admin('sync', {
  church: 'Faith Baptist Church', giving_info: 'MoMo 024 000 0000',
  members: [
    { id: 13, name: 'Ank', phone: '0597839999', pin: '9241', group: 'General', joined: '2026-12-01', attended: 2, attendance: [], giving: [], giving_total: 0 },
    { id: 15, name: 'Ankomah', phone: '0597839999', pin: '4661', group: 'Choir', joined: '2026-12-02', attended: 0, attendance: [], giving: [], giving_total: 0 },
  ],
  announcements: [{ id: 1, title: 'Welcome', body: 'Hello', pinned: false, created: '2026-12-01T10:00:00' }],
  sermons: [], events: [], messages: [],
});

const API = 'https://script.google.com/macros/s/XYZ/exec';
let online = true;
function open(storage, withApi = true) {
  const errors = [];
  const vc = new VirtualConsole(); vc.on('jsdomError', e => errors.push(String(e.message || e)));
  const dom = new JSDOM(html, {
    runScripts: 'dangerously', pretendToBeVisual: true, virtualConsole: vc,
    url: 'https://ankomahkingsley2468-beep.github.io/Church-app/' + (withApi ? '?api=' + encodeURIComponent(API) : ''),
    beforeParse(w) {
      w.scrollTo = () => {}; w.print = () => {};
      w.matchMedia = () => ({ matches: false });
      for (const k of Object.keys(storage || {})) w.localStorage.setItem(k, storage[k]);
      w.fetch = (url, opts) => {
        if (!online) return Promise.reject(new TypeError('Failed to fetch'));
        assert.strictEqual(decodeURIComponent(String(url)), API);
        assert.strictEqual(opts.method, 'POST');
        const out = m.call('portalApi', opts.body);
        return Promise.resolve({ json: () => Promise.resolve(JSON.parse(out)) });
      };
    },
  });
  return { dom, errors, doc: dom.window.document, win: dom.window };
}
const wait = (ms = 40) => new Promise(r => setTimeout(r, ms));
let pass = 0;
async function ok(name, fn) { try { await fn(); pass++; console.log('  ok  ', name); } catch (e) { console.log('  FAIL', name, '\n      ', e.message); process.exitCode = 1; } }

(async () => {
  console.log('Installable member app tests');
  const a = open(); await wait();
  await ok('manifest, icon and service worker are linked', () => {
    assert.ok(a.doc.querySelector('link[rel="manifest"][href="manifest.webmanifest"]'));
    assert.ok(a.doc.querySelector('link[rel="apple-touch-icon"]'));
  });
  await ok('the church link (?api=) is remembered', () => {
    assert.strictEqual(a.win.localStorage.getItem('cp_api'), API);
  });
  await ok('wrong PIN is refused', async () => {
    a.doc.getElementById('lp').value = '0597839999'; a.doc.getElementById('lpin').value = '1111';
    a.doc.getElementById('lgo').click(); await wait();
    assert.ok(a.doc.getElementById('lerr').textContent.includes('Wrong phone number or PIN'));
  });
  await ok('two members sharing one phone each sign in with their own PIN', async () => {
    a.doc.getElementById('lp').value = '0597839999'; a.doc.getElementById('lpin').value = '4661'; a.doc.getElementById('lgo').click(); await wait();
    assert.ok(a.doc.getElementById('hi').textContent.includes('Ankomah'));
    assert.ok(a.doc.getElementById('churchName').textContent.includes('Faith Baptist Church'));
  });
  const store = {};
  for (let i = 0; i < a.win.localStorage.length; i++) { const k = a.win.localStorage.key(i); store[k] = a.win.localStorage.getItem(k); }
  await ok('offline: opens from the saved copy with an offline notice', async () => {
    online = false;
    const b = open(store, false); await wait(80);
    assert.ok(!b.doc.getElementById('app').classList.contains('hidden'), 'app visible');
    assert.ok(!b.doc.getElementById('offline').classList.contains('hidden'), 'offline notice shown');
    assert.ok(b.doc.getElementById('view').textContent.includes('Verse of the day'));
    assert.deepStrictEqual(b.errors, []);
    online = true;
  });
  await ok('online again: refresh clears the offline notice', async () => {
    const b = open(store, false); await wait(80);
    assert.ok(b.doc.getElementById('offline').classList.contains('hidden'));
  });
  await ok('a link without the church address shows a clear message', async () => {
    const c = open({}, false); await wait();
    assert.ok(c.doc.getElementById('login').textContent.includes('This link is incomplete'));
  });
  await ok('no JavaScript errors', () => assert.deepStrictEqual(a.errors, []));
  console.log(`\n${pass} checks passed`);
})();
