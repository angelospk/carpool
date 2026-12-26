// Gallery, single-screen view and shared behaviour.
const byId = Object.fromEntries(S.map(s => [s.id, s]));
const build = s => { const p = document.createElement('div'); p.className = 'phone ' + (s.cls || ''); p.dataset.id = s.id; return p };
let runNo = 0;
function play(p) {
  const s = byId[p.dataset.id]; p.dataset.run = ++runNo; p.classList.remove('play');
  p.innerHTML = (['search', 'widen', 'options', 'seat', 'offer', 'notify'].includes(s.id) ? place(s.html) : s.html).replace(/id="(sky|gl)"/g, (m, a) => `id="${a}${runNo}"`).replace(/url\(#(sky|gl)\)/g, (m, a) => `url(#${a}${runNo})`);
  void p.offsetWidth; p.classList.add('play'); s.run?.(p);
}
const groups = [...new Set(S.map(s => s.g))], main = document.querySelector('main'), slug = g => 'g' + groups.indexOf(g);
document.querySelector('nav.jump').innerHTML = groups.map(g => `<a href="#${slug(g)}">${g}</a>`).join('');
main.innerHTML = groups.map(g => `<section class="group" id="${slug(g)}"><h2>${g}</h2><div class="shelf">${S.filter(s => s.g == g).map(s => `<figure data-f="${s.id}"><div class="fit"></div><figcaption><div><b>${s.name}</b><span>${s.note}</span></div><button data-replay="${s.id}">Ξανά</button></figcaption></figure>`).join('')}</div></section>`).join('');
const seen = new IntersectionObserver(es => es.forEach(e => { const p = e.target; p.dataset.seen = e.isIntersecting ? 1 : 0; if (e.isIntersecting && !p.dataset.run) play(p) }), { threshold: .35 });
document.querySelectorAll('figure').forEach(f => { const p = build(byId[f.dataset.f]); f.querySelector('.fit').append(p); seen.observe(p) });

const solo = document.getElementById('solo'), close = document.getElementById('close');
function open(id) {
  const on = !!byId[id]; solo.classList.toggle('on', on); close.hidden = !on; document.body.style.overflow = on ? 'hidden' : ''; solo.innerHTML = ''; if (!on) return;
  const full = innerWidth <= 600, z = full ? Math.min(innerWidth / 390, innerHeight / 844) : Math.min(1, (innerHeight - 32) / 844);
  solo.style.setProperty('--z', z); solo.style.setProperty('--r', full ? '0px' : '40px'); solo.innerHTML = '<div class="fit"></div>'; const p = build(byId[id]); p.dataset.seen = 1; solo.firstChild.append(p); play(p)
}
document.getElementById('dark').onclick = () => look(document.body.classList.contains('dark') ? 1 : 2);
const route = () => open(location.hash.slice(1)); addEventListener('hashchange', route); route();
close.onclick = () => { history.replaceState(null, '', '#' + slug(byId[location.hash.slice(1)]?.g || groups[0])); open('') };
addEventListener('keydown', e => { if (e.key == 'Escape' && !close.hidden) close.click() });

document.addEventListener('click', e => {
  const t = e.target.closest('button'); if (!t) return;
  if (t.dataset.replay) return play(document.querySelector(`[data-f="${t.dataset.replay}"] .phone`));
  if (t.dataset.own) return;
  if (t.classList.contains('tog')) { const on = t.classList.toggle('on'); t.setAttribute('aria-checked', on); return }
  const one = t.closest('[data-one]'); if (one) { [...one.children].forEach(c => c.classList.toggle('on', c == t)); return }
  if (t.closest('[data-multi]')) { t.setAttribute('aria-pressed', t.classList.toggle('on')); return }
  const st = t.closest('.step'); if (st && !st.dataset.own) { const b = st.querySelector('b'), n = Math.max(1, Math.min(4, +b.textContent + +t.dataset.n)); b.textContent = n; st.querySelector('button').disabled = n == 1; st.dispatchEvent(new CustomEvent('step', { detail: n })); return }
  const g = t.dataset.go; if (g && byId[g] && !t.onclick) location.hash = g
});
