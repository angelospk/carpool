// Opens every screen, reports script errors, text or controls outside their box, small targets and dead links.
// Usage: PW=/path/to/playwright-core CHROME=/path/to/chrome node check.mjs [outDir]
import { pathToFileURL } from 'url'; import path from 'path';
const { chromium } = await import(pathToFileURL(process.env.PW + '/index.mjs')); const out = process.argv[2], here = path.dirname(new URL(import.meta.url).pathname);
const b = await chromium.launch({ executablePath: process.env.CHROME }), errs = []; let bad = 0;
const audit = () => {
  const P = document.querySelector('#solo .phone'), R = P.getBoundingClientRect(), o = [], z = R.width / 390;
  for (const x of P.querySelectorAll('.body,.sheet')) if (x.scrollHeight > x.clientHeight + 1) o.push(`overflow ${x.className} ${x.scrollHeight - x.clientHeight}px`);
  for (const e of P.querySelectorAll('button')) {
    if (!e.offsetParent || e.closest('[inert]')) continue; // closed on purpose, or a miniature
    const q = e.getBoundingClientRect(), n = e.textContent.trim().slice(0, 24);
    if (q.height / z < 43.5 && !e.matches('.tog,.tk,.must')) o.push(`small ${n} ${Math.round(q.height / z)}`);
    if (e.scrollWidth > e.clientWidth + 1) o.push(`clipped ${n}`);
    if (q.right > R.right + 1) o.push(`off-right ${n}`);
  }
  for (const e of P.querySelectorAll('[data-go]')) if (e.dataset.go && !byId[e.dataset.go]) o.push('dead ' + e.dataset.go);
  // Contrast of HTML text against the nearest solid background. Text over a drawing is judged by eye.
  const rgb = c => c.match(/[\d.]+/g).map(Number), lum = c => { const [r, g, b] = c.slice(0, 3).map(v => (v /= 255) <= .04045 ? v / 12.92 : ((v + .055) / 1.055) ** 2.4); return .2126 * r + .7152 * g + .0722 * b };
  for (const e of P.querySelectorAll('*')) {
    if (e.closest('svg,[inert],:disabled') || !e.offsetParent || ![...e.childNodes].some(n => n.nodeType == 3 && n.data.trim())) continue;
    let a = e, bg; while (a) { const c = getComputedStyle(a).backgroundColor; if (rgb(c)[3] !== 0) { bg = c; break } a = a.parentElement }
    if (!a || a == P && P.querySelector('.scene,:scope>[style*="inset:0 0 auto"]')) continue;
    const s = getComputedStyle(e), x = lum(rgb(s.color)), y = lum(rgb(bg)), k = (Math.max(x, y) + .05) / (Math.min(x, y) + .05), z = parseFloat(s.fontSize), big = z >= 24 || z >= 18.66 && s.fontWeight >= 700;
    if (k < (big ? 3 : 4.5)) o.push(`contrast ${k.toFixed(1)} ${e.textContent.trim().slice(0, 24)}`);
  }
  return o;
};
// One still pass, and the animated pass split over eight tabs.
async function pass(reducedMotion, part, of, dark) {
  const p = await b.newPage({ viewport: { width: 1000, height: 900 }, reducedMotion });
  p.on('pageerror', e => errs.push(e.message)); p.on('requestfailed', r => errs.push('missing ' + r.url()));
  await p.goto('file://' + here + '/index.html'); await p.evaluate(d => { if (d) look(2); return document.fonts.ready.then(() => 1) }, dark);
  for (const id of (await p.evaluate(() => S.map(s => s.id))).filter((_, k) => k % of == part)) {
    await p.evaluate(i => location.hash = i, id); await p.waitForTimeout(reducedMotion == 'reduce' ? 120 : 3300);
    const r = await p.evaluate(audit); if (r.length) { bad += r.length; console.log(dark ? 'dark' : reducedMotion, id, r.join(' | ')) }
    if (out && dark) await p.locator('#solo > .fit > .phone').screenshot({ path: `${out}/dark-${id}.png` });
    if (out && reducedMotion != 'reduce') await p.locator('#solo > .fit > .phone').screenshot({ path: `${out}/${id}.png` });
  }
  await p.close();
}
await Promise.all([pass('reduce', 0, 1), pass('reduce', 0, 2, true), pass('reduce', 1, 2, true), ...[0, 1, 2, 3, 4, 5, 6, 7].map(k => pass("no-preference", k, 8))]);
console.log(errs.length ? 'errors: ' + [...new Set(errs)].join('\n') : 'no script errors'); console.log(bad, 'layout findings'); await b.close(); process.exit(errs.length || bad ? 1 : 0);
