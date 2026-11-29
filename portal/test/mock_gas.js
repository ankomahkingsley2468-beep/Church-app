// Minimal in-memory stand-ins for the Google Apps Script services used by Code.gs.
const crypto = require('crypto');
const vm = require('vm');
const fs = require('fs');

function makeSheet(name) {
  const s = { name, data: [[]], frozen: 0, maxRows: 1000 };
  const grow = (r, c) => {
    while (s.data.length < r) s.data.push([]);
    for (let i = 0; i < r; i++) while (s.data[i].length < c) s.data[i].push('');
  };
  s.getMaxRows = () => Math.max(s.maxRows, s.data.length);
  s.getLastRow = () => {
    let last = 0;
    s.data.forEach((row, i) => { if (row.some(v => v !== '' && v !== undefined)) last = i + 1; });
    return last;
  };
  s.setFrozenRows = n => { s.frozen = n; };
  s.insertRowsAfter = (_, n) => { s.maxRows += n; };
  s.appendRow = vals => {
    const last = s.getLastRow();
    s.data[last] = vals.map(String);
  };
  s.deleteRow = r => { s.data.splice(r - 1, 1); };
  s.getRange = (r, c, nr = 1, nc = 1) => ({
    getValues: () => {
      grow(r + nr - 1, c + nc - 1);
      return s.data.slice(r - 1, r - 1 + nr).map(row => row.slice(c - 1, c - 1 + nc));
    },
    setValues: vals => {
      grow(r + nr - 1, c + nc - 1);
      vals.forEach((row, i) => row.forEach((v, j) => { s.data[r - 1 + i][c - 1 + j] = v; }));
    },
    setValue: v => { grow(r, c); s.data[r - 1][c - 1] = v; },
    clearContent: () => {
      grow(r + nr - 1, c + nc - 1);
      for (let i = 0; i < nr; i++) for (let j = 0; j < nc; j++) s.data[r - 1 + i][c - 1 + j] = '';
    },
    setNumberFormat: () => {},
  });
  return s;
}

function makeEnv() {
  const props = {};
  const cache = {};
  const books = {};
  const env = {
    console,
    PropertiesService: { getScriptProperties: () => ({ getProperty: k => props[k] || null, setProperty: (k, v) => { props[k] = v; } }) },
    CacheService: { getScriptCache: () => ({ get: k => (k in cache ? cache[k] : null), put: (k, v) => { cache[k] = v; }, remove: k => { delete cache[k]; } }) },
    LockService: { getScriptLock: () => ({ waitLock() {}, releaseLock() {} }) },
    Utilities: {
      getUuid: () => crypto.randomUUID(),
      DigestAlgorithm: { SHA_256: 'sha256' },
      computeDigest: (alg, str) => Array.from(crypto.createHash('sha256').update(str, 'utf8').digest()).map(b => (b > 127 ? b - 256 : b)),
      formatDate: (d, tz, fmt) => {
        const p = n => String(n).padStart(2, '0');
        const date = `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}`;
        if (fmt === 'yyyy-MM-dd') return date;
        return `${date}T${p(d.getHours())}:${p(d.getMinutes())}:${p(d.getSeconds())}`;
      },
    },
    SpreadsheetApp: {
      create: name => {
        const id = 'sheet' + Object.keys(books).length;
        const sheets = {};
        const book = {
          getId: () => id, getUrl: () => 'https://docs.google.com/' + id,
          getSheetByName: n => sheets[n] || null,
          insertSheet: n => (sheets[n] = makeSheet(n)),
          _sheets: sheets,
        };
        books[id] = book;
        return book;
      },
      openById: id => { if (!books[id]) throw new Error('not found'); return books[id]; },
    },
    ContentService: { MimeType: { JSON: 'json' }, createTextOutput: t => ({ text: t, setMimeType() { return this; } }) },
    HtmlService: {
      XFrameOptionsMode: { ALLOWALL: 'allow' },
      createHtmlOutput: html => ({ html, setTitle() { return this; }, addMetaTag() { return this; }, setXFrameOptionsMode() { return this; } }),
    },
    UrlFetchApp: { fetch: () => ({ getResponseCode: () => 200, getContentText: () => '<html>/*CHURCH*/</html>' }) },
  };
  return { env, props, cache, books };
}

function load(secret) {
  const m = makeEnv();
  const ctx = vm.createContext(m.env);
  let code = fs.readFileSync(__dirname + '/../Code.gs', 'utf8');
  if (secret) code = code.replace("'CHANGE-ME-to-a-long-secret'", JSON.stringify(secret));
  vm.runInContext(code, ctx);
  m.ctx = ctx;
  m.call = (name, ...args) => {
    ctx.__args = args;
    return vm.runInContext(`${name}(...__args)`, ctx);
  };
  return m;
}

module.exports = { load };
