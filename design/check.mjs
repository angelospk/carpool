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
  return o;
};
// One still pass, and the animated pass split over eight tabs.
async function pass(reducedMotion, part, of) {
  const p = await b.newPage({ viewport: { width: 1000, height: 900 }, reducedMotion });
  p.on('pageerror', e => errs.push(e.message)); p.on('requestfailed', r => errs.push('missing ' + r.url()));
  await p.goto('file://' + here + '/index.html'); await p.evaluate(() => document.fonts.ready);
  for (const id of (await p.evaluate(() => S.map(s => s.id))).filter((_, k) => k % of == part)) {
    await p.evaluate(i => location.hash = i, id); await p.waitForTimeout(reducedMotion == 'reduce' ? 120 : 3300);
    const r = await p.evaluate(audit); if (r.length) { bad += r.length; console.log(reducedMotion, id, r.join(' | ')) }
    if (out && reducedMotion != 'reduce') await p.locator('#solo > .fit > .phone').screenshot({ path: `${out}/${id}.png` });
  }
  await p.close();
}
await Promise.all([pass('reduce', 0, 1), ...[0, 1, 2, 3, 4, 5, 6, 7].map(k => pass("no-preference", k, 8))]);
console.log(errs.length ? 'errors: ' + [...new Set(errs)].join('\n') : 'no script errors'); console.log(bad, 'layout findings'); await b.close(); process.exit(errs.length || bad ? 1 : 0);
