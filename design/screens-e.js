// Tour, guide, coming to you, pet card.
let CH = 0;
document.addEventListener('click', e => { const c = e.target.closest('[data-ch]'); if (c) CH = +c.dataset.ch }, true);

const talk = `<svg width="300" height="190" viewBox="0 0 300 190" style="margin:0 auto" aria-hidden="true"><g class="rise" style="--d:150ms"><path d="M14 22h140q14 0 14 14v38q0 14-14 14H62l-18 18V88H14Q0 88 0 74V36q0-14 14-14z" fill="#0b4fb3"/><text x="84" y="65" text-anchor="middle" font-family="Sofia Sans" font-weight="700" font-size="28" fill="#fff">γαλάζιο</text></g><g class="rise" style="--d:700ms"><path d="M146 96h140q14 0 14 14v38q0 14-14 14h-30v18l-18-18h-92q-14 0-14-14v-38q0-14 14-14z" fill="#e7effb"/><text x="216" y="139" text-anchor="middle" font-family="Sofia Sans" font-weight="700" font-size="28" fill="#0b4fb3">καράβι</text></g></svg>`;
const STEPS = [
  ['Πες πού πας', 'Κάποιος πάει ήδη εκεί. Αν δεν βρεθεί, σου δείχνουμε το ΚΤΕΛ.', () => `<div style="padding:24px 24px 0">${sign('Κομοτηνή', '65', { c: 'flat' })}<div class="rise" style="--d:300ms;margin-top:10px">${sign('Ξάνθη', '115', { c: 'flat' })}</div></div>`],
  ['Εσύ ορίζεις ποιος σε βρίσκει', 'Αγαπημένοι, ομάδες ή όλοι. Το αλλάζεις σε κάθε ταξίδι.', () => onion(190, 2)],
  ['Ξέρεις ότι μπήκες στο σωστό αμάξι', 'Λες μία λέξη, απαντά με τη δική του. Βλέπεις και την πινακίδα.', () => talk],
  ['Τι μας επιτρέπεις;', 'Αλλάζουν όποτε θες. Μικρόφωνο ζητάμε μόνο όταν το πατήσεις.', () => `<div style="padding-top:20px">${row('Bell', 'Ειδοποιήσεις', 'Όταν βρεθεί θέση ή αλλάξει η ώρα', tog(1, 'Ειδοποιήσεις'))}${row('MapPin', 'Τοποθεσία', 'Για κοντινές διαδρομές και το σημείο', tog(1, 'Τοποθεσία'))}</div>`]
];
add('tour', 'Είσοδος', 'Ξενάγηση', 'Τέσσερα βήματα. Το αμάξι προχωρά μία στάση κάθε φορά', {
  html: `${status('17:23')}<div class="body"><div class="f" style="min-height:44px"><svg class="tr" width="238" height="40" style="overflow:visible"><path d="M6 30H232" stroke="#25344f" stroke-width="12" stroke-linecap="round"/><path d="M12 30H228" stroke="#fff" stroke-width="2" stroke-dasharray="12 9"/><g class="cr"></g></svg><button class="b" data-go="home" style="margin-left:auto;min-height:44px;color:var(--text2)">Παράλειψη</button></div>
  <div class="pic" style="height:250px;margin-top:32px"></div><h3 class="t1" style="font-size:32px;line-height:36px;margin-top:24px"></h3><p class="t2" style="font-size:19px;line-height:26px;margin-top:8px"></p>
  <div class="push">${btn('Επόμενο', '', 'nx')}<button class="c b bk" style="width:100%;min-height:48px">Πίσω</button></div></div>`,
  run(r) {
    const q = s => r.querySelector(s), X = k => 4 + k * 60, c = q('.cr'); let n = 0, at = X(0); c.innerHTML = carSide(46);
    const show = () => { const s = STEPS[n], a = at, b = X(n); q('.pic').innerHTML = s[2](); q('.t1').textContent = s[0]; q('.t2').textContent = s[1]; q('.nx').textContent = n == 3 ? 'Πάμε' : 'Επόμενο'; q('.bk').style.visibility = n ? 'visible' : 'hidden'; q('.tr').setAttribute('aria-label', `Βήμα ${n + 1} από 4`); tween(r, 500, 0, t => c.setAttribute('transform', `translate(${at = a + (b - a) * t} 6)`)); if (n == 1 && !still) r.querySelectorAll('.ly').forEach(g => g.animate([{ transform: 'scale(.6)', opacity: 0 }, { transform: 'none', opacity: 1 }], { duration: 420, delay: g.dataset.l * 160, fill: 'backwards', easing: 'cubic-bezier(.2,.8,.2,1)' })) };
    q('.nx').onclick = () => { if (n < 3) { n++; show() } else location.hash = 'home' }; q('.bk').onclick = () => { if (n) { n--; show() } }; show()
  }
});

// Each chapter: icon, title, two sentences, the real screen it is about.
const GUIDE = [
  ['Eye', 'Ποιος σε βρίσκει', 'Διάλεξε πόσο ανοιχτό είναι το κρεμμύδι σου. Αν δεν βρεθεί κανείς, σε ρωτάμε πριν το ανοίξεις.', 'onion'],
  ['Shield', 'Ασφάλεια', 'Δύο λέξεις και η πινακίδα πριν μπεις. Μέσα στο ταξίδι, η ασπίδα έχει 112 και αποστολή θέσης.', 'board'],
  ['Clock', 'Πριν φύγεις', 'Βλέπεις πότε ξεκινάς, πού στέκεσαι και αν αργεί. Δουλεύει και χωρίς σήμα.', 'home-trip'],
  ['Radar', 'Ραντάρ', 'Πες μία φορά τι ψάχνεις και πότε μπορείς. Σε ειδοποιούμε όταν βγει.', 'radar'],
  ['Heart', 'Με φίλους', 'Κράτα όσους σου άρεσαν στους αγαπημένους. Σε κάθε ταξίδι το μαθαίνουν πρώτοι.', 'notify'],
  ['Users', 'Με συναδέλφους', 'Φτιάξε ομάδα και στείλε σύνδεσμο ή QR. Βλέπετε ποιος οδηγεί κάθε μέρα.', 'groups'],
  ['Briefcase', 'Τι χωράει', 'Βάλε μία φορά τι παίρνει το αμάξι. Μετά λες μόνο τι κουβαλάς σήμερα.', 'trunk'],
  ['Mic', 'Μίλα της', 'Πες το όπως θα το έλεγες σε φίλο. Πριν κλείσει κάτι, σε ρωτάει.', 'voice']
];
add('guide', 'Εγώ', 'Τι μπορώ να κάνω', 'Χωρίς κίνηση. Κάθε κεφάλαιο ανοίγει την αληθινή οθόνη', {
  html: `${status('17:36')}<div class="body">${head('Τι μπορώ να κάνω', 'me')}<div style="margin-top:8px">${GUIDE.map((g, k) => row(g[0], g[1], '', chev, 'chapter').replace('class="row"', `class="row" data-ch="${k}" style="min-height:64px"`)).join('')}</div><button class="lnk push" data-go="tour">${i('Repeat')}Ξαναδές την ξενάγηση${i('ChevronRight', 20)}</button></div>`
});
add('chapter', 'Εγώ', 'Κεφάλαιο του οδηγού', 'Η μικρή οθόνη είναι η αληθινή και παίζει την κίνησή της', {
  html: `${status('17:36')}<div class="body">${head('', 'guide')}<p class="tx" style="font-size:19px;line-height:26px;margin-top:4px;min-height:78px"></p><div class="mini" inert style="width:226px;height:488px;margin:16px auto 0;border-radius:24px;overflow:hidden;box-shadow:0 0 0 1px #c9d2df"></div><div class="push">${btn('Πήγαινέ με εκεί', '', 'to')}<button class="c b nx" style="width:100%;min-height:48px"></button></div></div>`,
  run(r) {
    const q = s => r.querySelector(s), show = () => { const g = GUIDE[CH], nx = (CH + 1) % GUIDE.length; q('h3').textContent = g[1]; q('.tx').textContent = g[2]; q('.to').dataset.go = g[3]; q('.nx').textContent = 'Μετά: ' + GUIDE[nx][1]; const m = q('.mini'), p = build(byId[g[3]]); m.innerHTML = ''; p.style.cssText = 'transform:scale(.5795);transform-origin:0 0;border-radius:0'; m.append(p); play(p); q('.nx').onclick = () => { CH = nx; show() } }; show()
  }
});

add('fetch', 'Ταξίδι', 'Έρχομαι εγώ σε σένα', 'Πάτα «Πάω εγώ»: η διαδρομή στρίβει προς τη Μαρία', {
  html: `<svg class="scene" height="452" viewBox="0 0 390 452"><rect width="390" height="452" fill="#e6ecf4"/><path d="M-10 330H400M-10 150q200-40 410 0M96-10l24 470M292-10l-16 470" stroke="#fff" stroke-width="22" fill="none"/><path class="p1" d="M111 392L108 330H284" stroke="#0b4fb3" stroke-width="8" stroke-linecap="round" stroke-linejoin="round" fill="none"/><path class="wk" d="M284 330L288 142" stroke="#0e1726" stroke-width="5" stroke-dasharray=".1 11" stroke-linecap="round" fill="none"/><path class="p2" d="M111 392L108 330H284L288 142" stroke="#0b4fb3" stroke-width="8" stroke-linecap="round" stroke-linejoin="round" fill="none" visibility="hidden"/>${pin(284, 330)}<text x="270" y="366" text-anchor="end" font-family="Sofia Sans" font-weight="600" font-size="16" fill="#0e1726">Το σημείο</text><g transform="translate(288 142)"><circle r="19" fill="#0b4fb3" stroke="#fff" stroke-width="4"/><text y="7" text-anchor="middle" font-family="Sofia Sans" font-weight="700" font-size="20" fill="#fff">Μ</text></g><g class="cr" transform="translate(111 392)"><rect x="-13" y="-22" width="26" height="44" rx="8" fill="#dc4238"/><rect x="-9" y="-12" width="18" height="10" rx="3" fill="#25344f"/><rect x="-9" y="10" width="18" height="6" rx="2" fill="#25344f"/></g></svg>
  ${status('08:12')}<button class="ib r" style="position:absolute;z-index:3;left:20px;top:60px;margin:0" data-go="drive" aria-label="Πίσω">${i('ArrowLeft', 24)}</button><div class="sheet" style="height:308px" aria-live="polite"></div><div style="flex:1"></div>${say('Πάω εγώ', 'Την περιμένω')}`,
  run(r) {
    const q = s => r.querySelector(s), sh = q('.sheet');
    const ask = () => { q('.p2').setAttribute('visibility', 'hidden'); q('.p1').style.opacity = q('.wk').style.opacity = 1; sh.innerHTML = `<h3 style="font-size:30px;line-height:34px">Η Μαρία είναι 350 μέτρα από το σημείο</h3><p style="font-size:18px;line-height:24px;margin-top:6px">Θέλει 5′ με τα πόδια. Με το αμάξι είναι 1′.</p><div class="push">${btn('Πάω εγώ σε αυτήν', '', 'ok')}<div class="pair">${btn('Την περιμένω', 'drive', 'q')}</div></div>`; q('.ok').onclick = yes };
    const yes = () => { const p = q('.p2'), L = p.getTotalLength(); p.setAttribute('visibility', 'visible'); p.style.strokeDasharray = L; q('.p1').style.opacity = q('.wk').style.opacity = 0; tween(r, 900, 0, t => p.style.strokeDashoffset = L * (1 - t)); sh.innerHTML = `<h3 style="font-size:30px;line-height:34px">Η Μαρία σε περιμένει εκεί</h3><div class="s" style="margin-top:12px">Της γράψαμε</div><div class="bubble" style="margin-top:6px;max-width:330px">Ο Νίκος έρχεται σε σένα, μείνε εκεί. Κόκκινο Yaris, σε 1′.</div><div class="push">${btn(i('Navigation', 20) + 'Οδήγησέ με')}<button class="c b un" style="width:100%;min-height:48px">Άκυρο, πάω στο σημείο</button></div>`; q('.un').onclick = ask };
    ask(); const s = r.querySelectorAll('.say'); s[0].onclick = yes; s[1].onclick = ask
  }
});

const cat = `<svg width="60" height="68" viewBox="0 0 60 68"><path d="M46 60q14-4 10-22" stroke="#e79a4c" stroke-width="6" stroke-linecap="round" fill="none"/><path d="M12 6l9 7q7-2 14 0l9-7v18q0 7-6 11 10 9 10 29H8q0-20 10-29-6-4-6-11z" fill="#e79a4c"/><circle cx="22" cy="22" r="2" fill="#0e1726"/><circle cx="34" cy="22" r="2" fill="#0e1726"/><path d="M26 28h4" stroke="#0e1726" stroke-width="2" stroke-linecap="round"/></svg>`;
add('pet', 'Επιβάτης', 'Το κατοικίδιό μου', 'Το ζώο αλλάζει με το είδος. Τη συμπληρώνεις μία φορά', {
  html: `${status('17:22')}<div class="body">${head('Ποιος έρχεται μαζί;', 'items')}<div class="kind" style="margin-top:8px">${seg(['Σκύλος', 'Γάτα', 'Άλλο'], 1)}</div>
  <div class="sz" role="radiogroup" aria-label="Μέγεθος" style="display:flex;gap:8px;margin-top:12px">${[['Μικρό', 'έως 8 κιλά', .5], ['Μεσαίο', '8 με 20', .72], ['Μεγάλο', 'πάνω από 20', .95]].map((a, k) => `<button role="radio" aria-checked="${!k}" data-z="${a[2]}" style="flex:1;height:142px;border-radius:14px;display:flex;flex-direction:column;align-items:center;justify-content:flex-end;padding-bottom:10px;font-weight:600"><span class="pc" style="margin-bottom:8px;transform-origin:50% 100%;transform:scale(${a[2]})"></span>${a[0]}<span class="s" style="font-weight:500">${a[1]}</span></button>`).join('')}</div>
  <div class="field" style="margin-top:12px"><span class="t"><span>Όνομα</span><b>Λούνα</b></span></div><div style="margin-top:4px">${row('Lock', 'Ταξιδεύει σε κλουβί', '', tog(1, 'Ταξιδεύει σε κλουβί'))}${row('Camera', 'Βάλε φωτογραφία', '', i('Plus'))}</div>
  <div class="field" style="margin-top:12px"><span class="t"><span>Δύο λόγια</span><b>Κοιμάται σε όλο τον δρόμο</b></span></div>
  <p class="s" style="margin-top:12px;font-size:16px;line-height:21px">Γράψε πώς φέρεται στο αμάξι. Ο οδηγός αποφασίζει πιο εύκολα όταν ξέρει τι θα έχει δίπλα του.</p><div class="push">${btn('Αποθήκευση', 'items')}</div></div>`,
  run(r) {
    const K = [bag.dog, cat, bag.cage], Z = [...r.querySelectorAll('.sz button')];
    const kind = k => Z.forEach(b => { b.querySelector('.pc').innerHTML = K[k]; if (!still) b.querySelector('.pc').firstChild.animate([{ opacity: 0, transform: 'translateY(10px)' }, { opacity: 1, transform: 'none' }], { duration: 260, easing: 'ease-out' }) });
    const size = k => Z.forEach((b, n) => { b.setAttribute('aria-checked', n == k); b.style.background = n == k ? 'var(--bg)' : 'var(--fill)'; b.style.boxShadow = n == k ? 'inset 0 0 0 2.5px var(--blue)' : 'none' });
    kind(1); size(0); Z.forEach((b, k) => b.onclick = () => size(k)); r.querySelectorAll('.kind button').forEach((b, k) => b.addEventListener('click', () => kind(k)))
  }
});
