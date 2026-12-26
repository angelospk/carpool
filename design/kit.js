// Shared pieces. Every screen is made of these.
document.body.insertAdjacentHTML('afterbegin', `<svg width="0" height="0" style="position:absolute" aria-hidden="true">${ICONS}</svg>`);
const i = (n, s = 22) => `<svg class="i" width="${s}" height="${s}" aria-hidden="true"><use href="#i-${n}"/></svg>`;
const go = id => id ? ` data-go="${id}"` : '';
const btn = (t, to, c = '', x = '') => `<button class="btn ${c}"${go(to)} ${x}>${t}</button>`;
const head = (t, back, right = '') => `<div class="head">${back ? `<button class="ib"${go(back)} aria-label="Πίσω">${i('ArrowLeft', 26)}</button>` : ''}<h3>${t}</h3>${right}</div>`;
const LATIN = { 'Κομοτηνή': 'Komotini', 'Ξάνθη': 'Xanthi', 'Θεσσαλονίκη': 'Thessaloniki', 'Αλεξανδρούπολη': 'Alexandroupoli', 'Σαμοθράκη': 'Samothraki', 'Καβάλα': 'Kavala' };
// The sample trip is Αλεξανδρούπολη to Κομοτηνή. Picking a sign on the home screen swaps the names.
const TRIP = { from: 'Αλεξανδρούπολη', to: 'Κομοτηνή' };
const place = s => s.replace(/(?<!, )(?:Κομοτηνή(?!ς)|Αλεξανδρούπολη(?!ς)|Komotini|Alexandroupoli)/g, m => ({ 'Κομοτηνή': TRIP.to, 'Αλεξανδρούπολη': TRIP.from, Komotini: LATIN[TRIP.to], Alexandroupoli: LATIN[TRIP.from] })[m]);
const sign = (p, right = '', o = {}) => `<${o.go ? 'button' : 'div'} class="sign ${o.c || ''}"${go(o.go)} style="${o.st || ''}">${o.pre || ''}<span><span class="gr" style="display:block">${p}</span><span class="la" style="display:block">${LATIN[p] || ''}</span></span><span class="rt">${right}</span></${o.go ? 'button' : 'div'}>`;
const row = (ic, t, sub, right = '', to) => `<${to ? 'button' : 'div'} class="row"${go(to)}>${ic ? i(ic) : ''}<span class="t"><b>${t}</b>${sub ? `<span>${sub}</span>` : ''}</span>${right}</${to ? 'button' : 'div'}>`;
const chev = `<svg class="i" width="20" height="20" style="color:var(--text2)"><use href="#i-ChevronRight"/></svg>`;
const tog = (on, l) => `<button class="tog ${on ? 'on' : ''}" role="switch" aria-checked="${!!on}" aria-label="${l}"><i></i></button>`;
const stepper = (k, n, l) => `<div class="step" data-k="${k}"><button data-n="-1" aria-label="Λιγότερα: ${l}" ${n ? '' : 'disabled'}>${i('Minus', 20)}</button><b class="num">${n}</b><button data-n="1" aria-label="Περισσότερα: ${l}">${i('Plus', 20)}</button></div>`;
const chips = (a, on = []) => `<div class="chips" data-multi>${a.map((t, k) => `<button class="chip ${on.includes(k) ? 'on' : ''}" aria-pressed="${on.includes(k)}">${t}</button>`).join('')}</div>`;
const seg = (a, on = 0) => `<div class="seg" data-one>${a.map((t, k) => `<button class="${k == on ? 'on' : ''}">${t}</button>`).join('')}</div>`;
const plate = `<span class="plate"><i>GR</i><span>ΕΒΚ 4821</span></span>`;
const mic = `<button class="mic" data-go="voice" aria-label="Μίλα">${i('Mic', 30)}</button>`;
const tabs = a => `<div class="bar">${[['home', 'House', 'Αρχική'], ['trips', 'Route', 'Διαδρομές'], ['radar', 'Radar', 'Ραντάρ'], ['me', 'UserRound', 'Εγώ']].map(([id, ic, t]) => `<button class="tab ${a == id ? 'on' : ''}"${go(id)}>${i(ic, 24)}${t}</button>`).join('')}${mic}</div>`;
// Two example phrases. A tap does the same thing as saying them.
const say = (a, b, ga, gb) => `<div class="bar"><button class="say"${go(ga)}>«${a}»</button>${mic}<button class="say"${go(gb)}>«${b}»</button></div>`;
const status = (t, w) => `<div class="stat ${w ? 'w' : ''}"><span>${t}</span><div><svg width="18" height="13" fill="currentColor"><rect y="8" width="3" height="5" rx="1"/><rect x="5" y="5" width="3" height="8" rx="1"/><rect x="10" y="2" width="3" height="11" rx="1"/><rect x="15" width="3" height="13" rx="1"/></svg><svg width="27" height="13"><rect x=".75" y=".75" width="22" height="11.500" rx="3.500" fill="none" stroke="currentColor" stroke-width="1.500"/><rect x="3" y="3" width="15" height="7" rx="1.500" fill="currentColor"/><rect x="24.500" y="4" width="2" height="5" rx="1" fill="currentColor"/></svg></div></div>`;

// Drawings
const bag = {
  pack: `<svg width="44" height="52" viewBox="0 0 44 52"><path d="M15 9V6q0-5 7-5t7 5v3" stroke="#0e1726" stroke-width="3" fill="none"/><rect x="4" y="7" width="36" height="44" rx="13" fill="#4a7fd0"/><rect x="9" y="28" width="26" height="17" rx="5" fill="#0b4fb3"/><rect x="14" y="17" width="16" height="3" rx="1.500" fill="#fff"/></svg>`,
  carry: `<svg width="46" height="68" viewBox="0 0 46 68"><path d="M14 16V2h18v14" stroke="#0e1726" stroke-width="3" fill="none"/><rect x="2" y="14" width="42" height="48" rx="7" fill="#e79a4c"/><path d="M13 21v34M23 21v34M33 21v34" stroke="#c27a30" stroke-width="3"/><circle cx="10" cy="64" r="4" fill="#0e1726"/><circle cx="36" cy="64" r="4" fill="#0e1726"/></svg>`,
  suit: `<svg width="60" height="92" viewBox="0 0 60 92"><path d="M19 18V2h22v16" stroke="#0e1726" stroke-width="3.500" fill="none"/><rect x="2" y="16" width="56" height="69" rx="8" fill="#1f8a78"/><path d="M15 25v51M30 25v51M45 25v51" stroke="#166b5d" stroke-width="3.500"/><circle cx="12" cy="87" r="5" fill="#0e1726"/><circle cx="48" cy="87" r="5" fill="#0e1726"/></svg>`,
  box: `<svg width="84" height="80" viewBox="0 0 84 80"><rect x="2" y="2" width="80" height="78" rx="3" fill="#c99b68"/><path d="M2 24h80" stroke="#a87c4b" stroke-width="3"/><rect x="33" y="2" width="18" height="34" fill="#e6c79f"/></svg>`,
  cage: `<svg width="66" height="50" viewBox="0 0 66 50"><path d="M24 9V3h18v6" stroke="#0e1726" stroke-width="3" fill="none"/><rect x="2" y="8" width="62" height="40" rx="9" fill="#8a97ab"/><rect x="11" y="16" width="44" height="25" rx="5" fill="#0e1726"/><path d="M23 41V26l4-6 4 5h5l4-5 4 6v15z" fill="#e79a4c"/><circle cx="30" cy="31" r="1.800" fill="#0e1726"/><circle cx="38" cy="31" r="1.800" fill="#0e1726"/><path d="M19 16v25M48 16v25" stroke="#c9d2df" stroke-width="2"/></svg>`,
  dog: `<svg width="84" height="68" viewBox="0 0 84 68"><path d="M10 30q-8-6-5-16" stroke="#8a5a34" stroke-width="6" stroke-linecap="round" fill="none"/><path d="M8 30q0-6 8-6h34l6-16q2-5 8-4l10 5q8 2 7 8-1 5-11 5l-4 16v28h-9V46H24v20h-9V46q-7-6-7-16z" fill="#8a5a34"/><path d="M58 5q-8 2-6 15l7-3z" fill="#5f3b1f"/><circle cx="68" cy="12" r="2" fill="#0e1726"/><circle cx="80" cy="14" r="2.500" fill="#0e1726"/></svg>`,
};
const carRear = (w, plateText = 'ΕΒΚ 4821') => `<svg width="${w}" viewBox="0 0 260 194"><ellipse cx="130" cy="184" rx="122" ry="9" fill="#b9c8dc"/><rect x="28" y="150" width="38" height="36" rx="8" fill="#0e1726"/><rect x="194" y="150" width="38" height="36" rx="8" fill="#0e1726"/><path d="M52 76 72 20Q76 8 90 7q40-5 80 0 14 1 18 13l20 56z" fill="#c8342c"/><path d="M66 70 82 26q2-6 10-7 38-4 76 0 8 1 10 7l16 44z" fill="#25344f"/><path d="M34 74q96-12 192 0 14 4 14 22v54q0 14-14 14H34q-14 0-14-14V96q0-18 14-22z" fill="#dc4238"/><path d="M24 88h36q4 11-4 22H22zM236 88h-36q-4 11 4 22h34z" fill="#8f1d16"/><path d="M28 93h22v7H27zM232 93h-22v7h23z" fill="#ff8a7a"/><rect x="20" y="140" width="220" height="14" rx="6" fill="#a8281f"/><rect x="72" y="103" width="116" height="30" rx="5" fill="#fff" stroke="#0e1726" stroke-width="2"/><path d="M73 107q0-3 4-3h9v28h-9q-4 0-4-3z" fill="#0b4fb3"/><text x="137" y="126" text-anchor="middle" font-family="Sofia Sans Condensed" font-weight="700" font-size="23" fill="#0e1726">${plateText}</text></svg>`;
const carSide = (w, c = '#dc4238') => `<svg width="${w}" viewBox="0 0 60 28"><path d="M3 20q0-8 9-9l8-8q2-2 5-2h13q3 0 5 2l7 8q8 1 8 6v3q0 2-2 2H5q-2 0-2-2z" fill="${c}"/><path d="M17 11l5-6h8v6zM33 5h5l6 6H33z" fill="#25344f"/><circle cx="15" cy="22" r="5" fill="#0e1726"/><circle cx="46" cy="22" r="5" fill="#0e1726"/><circle cx="15" cy="22" r="2" fill="#c9d2df"/><circle cx="46" cy="22" r="2" fill="#c9d2df"/></svg>`;
const busSide = w => `<svg width="${w}" viewBox="0 0 66 30"><rect x="1" y="2" width="64" height="21" rx="5" fill="#1f8a78"/><path d="M6 6h10v7H6zM19 6h10v7H19zM32 6h10v7H32zM45 6h14q3 0 3 3v4H45z" fill="#d6ebe7"/><circle cx="16" cy="24" r="5" fill="#0e1726"/><circle cx="50" cy="24" r="5" fill="#0e1726"/></svg>`;
const streets = `<path d="M-10 34q90-30 180-10t230-14M-10 150q120-40 220-10t200-20M70-10 104 240M260-10 226 240" stroke="#fff" stroke-width="8" fill="none"/>`;
const pin = (x, y, f) => `<circle cx="${x}" cy="${y}" r="7" fill="${f ? '#0e1726' : '#fff'}" stroke="#0e1726" stroke-width="4"/>`;

// Theme: automatic, light, dark. Only phones change, the gallery stays as it is.
let LOOK = 1;
const night = matchMedia('(prefers-color-scheme:dark)');
const look = k => { LOOK = k; const on = k == 2 || k == 0 && night.matches; document.body.classList.toggle('dark', on); const b = document.getElementById('dark'); if (b) { b.classList.toggle('on', on); b.setAttribute('aria-pressed', on) } };
night.onchange = () => look(LOOK);

// Motion helpers
const still = matchMedia('(prefers-reduced-motion:reduce)').matches;
function tween(root, ms, delay, fn, ease = t => 1 - (1 - t) ** 3) {
  if (still) return fn(1);
  const run = root.dataset.run, t0 = performance.now() + delay; fn(0);
  const f = n => { if (root.dataset.run !== run || !root.isConnected) return; const t = Math.min(1, Math.max(0, (n - t0) / ms)); fn(ease(t)); if (t < 1) requestAnimationFrame(f) };
  requestAnimationFrame(f);
}
const along = (path, el, t, turn) => { const L = path.getTotalLength(), p = path.getPointAtLength(L * t); let r = ''; if (turn) { const a = path.getPointAtLength(Math.max(0, L * t - 2)), b = path.getPointAtLength(Math.min(L, L * t + 2)); r = ` rotate(${Math.atan2(b.y - a.y, b.x - a.x) * 180 / Math.PI + 90})` } el.setAttribute('transform', `translate(${p.x} ${p.y})${r}`) };
