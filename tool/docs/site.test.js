// Runs the built site (../../site) in jsdom behind a tiny static server.
// Usage: python tool/build_docs.py && (cd tool/docs && npm install && npm test)
const http = require('http'), fs = require('fs'), path = require('path');
const { JSDOM } = require('jsdom');

const SITE = path.resolve(__dirname, '..', '..', 'site');
const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css' };

let failures = 0;
const check = (cond, msg) => { console.log(`  ${cond ? 'ok  ' : 'FAIL'} ${msg}`); if (!cond) failures++; };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function open(base, page) {
  const dom = await JSDOM.fromURL(`${base}/${page}`, {
    runScripts: 'dangerously', resources: 'usable', pretendToBeVisual: true,
    beforeParse(w) {
      w.matchMedia = () => ({ matches: false });
      w.IntersectionObserver = class { observe() {} };
      w.navigator.clipboard = { writeText: async (t) => { w.__copied = t; } };
    },
  });
  await sleep(500);
  return dom.window;
}

(async () => {
  if (!fs.existsSync(SITE)) { console.error('site/ not built. Run: python tool/build_docs.py'); process.exit(2); }
  const server = http.createServer((req, res) => {
    const f = path.join(SITE, req.url.split('?')[0].replace(/\/$/, '/index.html'));
    if (!f.startsWith(SITE) || !fs.existsSync(f)) { res.writeHead(404); return res.end('nope'); }
    res.writeHead(200, { 'content-type': TYPES[path.extname(f)] || 'text/plain' });
    res.end(fs.readFileSync(f));
  }).listen(0);
  const base = `http://127.0.0.1:${server.address().port}`;

  console.log('every page loads without script errors');
  for (const f of fs.readdirSync(SITE).filter((n) => n.endsWith('.html'))) {
    const errors = [];
    const dom = await JSDOM.fromURL(`${base}/${f}`, {
      runScripts: 'dangerously', resources: 'usable', pretendToBeVisual: true,
      virtualConsole: new (require('jsdom').VirtualConsole)().on('jsdomError', (e) => errors.push(e.message)),
      beforeParse(w) { w.matchMedia = () => ({ matches: false }); w.IntersectionObserver = class { observe() {} }; },
    });
    await sleep(150);
    check(errors.length === 0 && dom.window.document.querySelector('.sidebar a.current') !== null || f === '404.html', `${f}`);
    dom.window.close();
  }

  console.log('SEO hygiene');
  const pages = fs.readdirSync(SITE).filter((n) => n.endsWith('.html') && n !== '404.html');
  const titles = new Set(), descs = new Set();
  const meta = (html, re) => (html.match(re) || [])[1];
  for (const f of pages) {
    const html = fs.readFileSync(path.join(SITE, f), 'utf8');
    const title = meta(html, /<title>([^<]*)<\/title>/);
    const desc = meta(html, /<meta name="description" content="([^"]*)"/);
    const canon = meta(html, /<link rel="canonical" href="([^"]*)"/);
    check(title && title.length <= 72 && !titles.has(title), `${f}: unique <title> ≤72 chars (${(title || '').length})`);
    check(desc && desc.length >= 50 && desc.length <= 165 && !descs.has(desc), `${f}: unique meta description 50–165 chars (${(desc || '').length})`);
    check(canon && /^https:\/\//.test(canon) && canon.endsWith(f === 'index.html' ? '/' : f), `${f}: canonical URL`);
    check(meta(html, /<meta property="og:title" content="([^"]*)"/) === title, `${f}: og:title matches title`);
    check((html.match(/<h1[ >]/g) || []).length === 1, `${f}: exactly one <h1>`);
    titles.add(title); descs.add(desc);
  }
  const home = fs.readFileSync(path.join(SITE, 'index.html'), 'utf8');
  const ld = JSON.parse(meta(home, /<script type="application\/ld\+json">([^<]*)<\/script>/));
  check(ld['@type'] === 'SoftwareSourceCode' && ld.codeRepository && ld.programmingLanguage === 'Dart', 'index has valid JSON-LD');
  check(/flutter/i.test(meta(home, /<title>([^<]*)<\/title>/)) && /openapi/i.test(meta(home, /<title>([^<]*)<\/title>/)), 'home title carries the search terms (Flutter, OpenAPI)');
  const sitemap = fs.readFileSync(path.join(SITE, 'sitemap.xml'), 'utf8');
  check(pages.every((f) => sitemap.includes(f === 'index.html' ? '/</loc>' : `/${f}</loc>`)), 'sitemap.xml lists every page');
  check(!sitemap.includes('404'), 'sitemap excludes the 404 page');
  check(/Sitemap: https:\/\/.*\/sitemap\.xml/.test(fs.readFileSync(path.join(SITE, 'robots.txt'), 'utf8')), 'robots.txt points at the sitemap');
  check(/noindex/.test(fs.readFileSync(path.join(SITE, '404.html'), 'utf8')), '404 page is noindex');

  const w = await open(base, 'configuration.html');
  const d = w.document;
  const type = (v) => { const q = d.getElementById('q'); q.value = v; q.dispatchEvent(new w.Event('input')); };

  console.log('search');
  check((w.SEARCH_INDEX || []).length > 50, `index loaded (${(w.SEARCH_INDEX || []).length} entries)`);
  type('retry backoff');
  check(d.querySelector('#results a b')?.textContent === 'client_config', 'ranks the client_config section first for "retry backoff"');
  type('hmac');
  check(d.querySelectorAll('#results a').length > 0, 'finds "hmac"');
  type('zzzznotfound');
  check(d.querySelector('#results .none') !== null, 'empty state for no match');
  type('');
  check(!d.getElementById('results').classList.contains('open'), 'clearing the box closes results');

  console.log('theme');
  const before = d.documentElement.getAttribute('data-theme');
  d.getElementById('theme').click();
  const after = d.documentElement.getAttribute('data-theme');
  check(before && after && before !== after, `toggles (${before} → ${after})`);
  check(w.localStorage.getItem('fg-theme') === after, 'choice persisted');

  console.log('code blocks, nav, outline');
  const btns = d.querySelectorAll('.codewrap .copy');
  check(btns.length >= 3, `copy buttons injected (${btns.length})`);
  btns[0].click(); await sleep(50);
  check(btns[0].textContent === 'Copied' && typeof w.__copied === 'string' && w.__copied.length > 0, 'copy puts the code on the clipboard');
  d.getElementById('menu').click();
  check(d.body.classList.contains('nav-open'), 'mobile menu opens');
  check(d.querySelector('.sidebar a.current')?.textContent === 'Configuration', 'current page highlighted');
  check(d.querySelectorAll('.toc a').length > 8, `on-this-page outline (${d.querySelectorAll('.toc a').length} links)`);
  check(d.querySelectorAll('.pager a').length === 2, 'previous/next links present');

  server.close();
  console.log(failures ? `\n${failures} check(s) FAILED` : '\nall site checks passed');
  process.exit(failures ? 1 : 0);
})();
