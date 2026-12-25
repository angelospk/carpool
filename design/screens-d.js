// Who finds whom, who hears first, the car check, support.
const LAYER = ['Αγαπημένοι', 'Οι ομάδες μου', 'Όλοι στην εφαρμογή', 'Και εκτός εφαρμογής'];
const ONION = 'M0-112C6-84 36-80 66-54 108-16 96 58 52 82Q0 104-52 82C-96 58-108-16-66-54-36-80-6-84 0-112z', SKIN = ['#0b4fb3', '#4a7fd0', '#a9c4ec', '#e7effb'], SIZE = [.4, .6, .8, 1];
const onion = (h, open) => `<svg width="${h * 1.06}" height="${h}" viewBox="-108 -118 216 212" style="margin:0 auto" aria-hidden="true">${[3, 2, 1, 0].map(k => `<g class="ly" data-l="${k}"><path d="${ONION}" transform="scale(${SIZE[k]})" vector-effect="non-scaling-stroke" fill="${k <= open ? SKIN[k] : '#fff'}" stroke="${k <= open ? '#fff' : '#a9b5c6'}" stroke-width="2.500"${k <= open ? '' : ' stroke-dasharray="5 6"'} style="transition:fill 400ms"/></g>`).join('')}<circle cy="-2" r="7" fill="#fff"/><path d="M-12 18q0-13 12-13t12 13z" fill="#fff"/></svg>`;
const dot = on => `<span class="dot" style="width:24px;height:24px;border-radius:12px;flex:none;border:${on ? 8 : 2}px solid ${on ? 'var(--blue)' : '#7a889d'}"></span>`;

add('onion', 'Κρεμμύδι', 'Το κρεμμύδι μου', 'Διάλεξε στρώμα και γεμίζει ως εκεί. Μία ρύθμιση για όλα, χωρίζει μόνο αν το ζητήσεις', {
  html: `${status('17:34')}<div class="body">${head('Με ποιους ταξιδεύω;', 'me', `<button class="ib fl" style="margin:0;font-weight:700;font-size:20px;text-align:center" data-go="chapter" data-ch="0" aria-label="Πώς δουλεύει">?</button>`)}<div style="flex:1;min-height:0;overflow-y:auto"><div class="side" style="margin-top:8px" hidden>${seg(['Με βρίσκουν', 'Βρίσκω'])}</div><div class="oz" style="margin-top:8px;height:140px"></div><div class="ls" role="radiogroup" aria-label="Στρώμα" style="margin-top:4px"></div>
  <div class="s b" style="margin-top:16px">Μόνο με</div>${row('BadgeCheck', 'Ελεγμένη ταυτότητα', 'Οι δικοί σου περνούν πάντα', tog(1, 'Ελεγμένη ταυτότητα'))}${row('Shield', 'Γυναίκες', 'Όλοι στο αμάξι, όπως το δηλώνουν', tog(0, 'Γυναίκες'))}<div class="nb" hidden style="padding:8px 0">${seg(['Μόνο γυναίκες', 'Και non-binary'])}</div>${row('Heart', 'Συμμάχους ΛΟΑΤΚΙ+', 'Κανείς δεν μαθαίνει ότι το άναψες', tog(0, 'Συμμάχους ΛΟΑΤΚΙ+'))}
  <div style="border-top:1px solid var(--line)">${row('', 'Άλλο για όσους βρίσκω εγώ', 'Χωρίζει το ποιος με βρίσκει', tog(0, 'Άλλο για όσους βρίσκω εγώ'))}</div></div>
  <div style="padding-top:12px">${btn('Έτοιμο', 'me')}</div></div>`,
  run(r) {
    const v = [1, 1], q = s => r.querySelector(s), T = [...r.querySelectorAll('.tog')]; let side = 0, split = false;
    const sub = [['Όσους κράτησες μετά από ταξίδι', 'Μαζί με τους αγαπημένους', 'Όποιος έχει επαληθευμένο κινητό', 'Και όποιος ανοίγει τον σύνδεσμό σου'], ['Όσους κράτησες μετά από ταξίδι', 'Μαζί με τους αγαπημένους', 'Όποιος έχει επαληθευμένο κινητό', 'Οδηγοί επισκέπτες, χωρίς έλεγχο']];
    const show = grow => { q('.oz').innerHTML = onion(140, v[side]); q('.ls').innerHTML = LAYER.map((t, k) => `<button class="row" role="radio" aria-checked="${k == v[side]}">${dot(k == v[side])}<span class="t"><b>${t}</b><span>${sub[side][k]}</span></span></button>`).join(''); r.querySelectorAll('.ls .row').forEach((b, k) => b.onclick = () => { const d = k > v[side]; v[side] = k; if (!split) v[1 - side] = k; show(d) }); if (grow && !still) q(`[data-l="${v[side]}"]`).animate([{ transform: 'scale(.8)', opacity: .3 }, { transform: 'none', opacity: 1 }], { duration: 400, easing: 'cubic-bezier(.2,.8,.2,1)' }) };
    const flip = t => { const on = t.classList.toggle('on'); t.setAttribute('aria-checked', on); return on };
    T[1].dataset.own = T[3].dataset.own = 1; T[1].onclick = () => q('.nb').hidden = !flip(T[1]);
    T[3].onclick = () => { split = flip(T[3]); q('.side').hidden = !split; if (!split) { v[1] = v[0]; side = 0; q('.side button').click() } show(); q('.side').parentNode.scrollTop = 0 };
    r.querySelectorAll('.side button').forEach((b, k) => b.addEventListener('click', () => { side = k; show(1) })); show(1)
  }
});

add('widen', 'Κρεμμύδι', 'Άνοιξέ το λίγο', 'Ένα στρώμα ανοίγει γύρω από τα δικά σου', {
  html: `${status('17:23')}<div class="body">${head('Στους δικούς σου δεν βρήκα', 'search')}<div class="oz" style="margin-top:20px;height:236px">${onion(236, 1)}</div>
  <p style="font-size:19px;line-height:26px;margin-top:20px">Αν ανοίξεις ένα στρώμα ακόμα, υπάρχουν διαδρομές για αύριο το πρωί.</p>
  <div style="margin-top:8px">${row('Users', 'Όλοι στην εφαρμογή', 'Μόνο με ελεγμένη ταυτότητα')}${row('Clock', 'Για αυτή την αναζήτηση', 'Μετά κλείνει μόνο του')}</div>
  <div class="push">${btn('Άνοιξέ το για τώρα', 'options')}<div class="pair">${btn('Μείνε στους δικούς μου', 'notify', 'q')}</div></div></div>${say('Άνοιξέ το', 'Δείξε μου το ΚΤΕΛ', 'options', 'options')}`,
  run(r) { const g = r.querySelector('[data-l="2"]'), p = g.firstChild; p.setAttribute('fill', SKIN[2]); p.setAttribute('stroke', '#fff'); p.removeAttribute('stroke-dasharray'); if (!still) g.animate([{ transform: 'scale(.75)', opacity: 0 }, { transform: 'none', opacity: 1 }], { duration: 900, delay: 500, fill: 'backwards', easing: 'cubic-bezier(.2,.8,.2,1)' }) }
});

add('notify', 'Κρεμμύδι', 'Ποιοι να το μάθουν πρώτοι', 'Το μήνυμα αλλάζει με τον ρόλο σου', {
  html: `${status('21:00')}<div class="body">${head('Ποιοι να το μάθουν;', 'offer')}<div class="side" style="margin-top:12px">${seg([i('Car', 20) + 'Έχω θέση', i('Hand', 20) + 'Θέλω θέση'])}</div>
  <div class="s" style="margin-top:20px">Θα λάβουν</div><div class="bubble msg" style="margin-top:6px;max-width:330px" aria-live="polite"></div>
  <div style="margin-top:16px">${row('Heart', 'Αγαπημένοι', '6 άτομα', tog(1, 'Αγαπημένοι'))}${row('Users', 'Νοσοκομείο Κομοτηνής', '18 άτομα', tog(1, 'Νοσοκομείο Κομοτηνής'))}${row('Users', 'Δημοκρίτειο, Αλεξανδρούπολη', '42 άτομα', tog(0, 'Δημοκρίτειο'))}</div>
  <button class="row fb" style="margin-top:12px;border:0">${i('Share2')}<span class="t"><b>Βάλ’ το και στο Share the Ride</b><span class="fs" role="status">Αντιγράφουμε το κείμενο, το επικολλάς εσύ</span></span>${chev}</button>
  <div class="push">${btn('Πες το τους', 'offers', 'ok')}<button class="c b skip" data-go="offers" style="width:100%;min-height:48px">Όχι τώρα</button></div></div>${say('Μόνο στους αγαπημένους', 'Σε όλες τις ομάδες')}`,
  run(r) {
    const q = s => r.querySelector(s), T = [...r.querySelectorAll('.tog')], M = ['Ο Νίκος πάει Κομοτηνή αύριο στις 08:10 και έχει 3 θέσεις. Θες μία;', 'Η Μαρία ψάχνει θέση για Κομοτηνή αύριο στις 08:00. Μήπως πας;'];
    const role = k => { q('.msg').textContent = place(M[k]); r.querySelectorAll('.ok,.skip').forEach(b => b.dataset.go = k ? 'waiting' : 'offers') }; role(0); r.querySelectorAll('.side button').forEach((b, k) => b.addEventListener('click', () => role(k)));
    const set = a => T.forEach((t, k) => { t.classList.toggle('on', a[k]); t.setAttribute('aria-checked', a[k]) }), s = r.querySelectorAll('.say'); s[0].onclick = () => set([true, false, false]); s[1].onclick = () => set([false, true, true]);
    q('.fb').onclick = () => q('.fs').textContent = 'Το κείμενο αντιγράφηκε. Άνοιξε την ομάδα'
  }
});

add('car-add', 'Οδηγός', 'Βάλε την πινακίδα', 'Τα στοιχεία συμπληρώνονται ένα ένα από το μητρώο', {
  html: `${status('21:03')}<div class="body">${head('Ποιο είναι το αμάξι;', 'me')}<div class="c" style="margin-top:20px"><span class="plate" style="font-size:52px;line-height:72px;border-width:3px;border-radius:12px"><i style="font-size:18px;padding:44px 7px 6px;line-height:18px">GR</i><span style="padding:0 20px">ΕΒΚ 4821</span></span></div>
  <p class="s c" style="margin-top:12px">Τα βρήκαμε στο opencar.data.gov.gr</p>
  <div style="margin-top:12px">${[['Car', 'Toyota Yaris', '998 κυβικά, από το 2019'], ['Eye', 'Κόκκινο', ''], ['Shield', 'Ασφαλισμένο', 'Έλεγχος σήμερα'], ['Check', 'ΚΤΕΟ έως 15 Ιουνίου 2027', '']].map((a, k) => `<div class="rise" style="--d:${300 + k * 220}ms;border-bottom:1px solid var(--line)">${row(a[0], a[1], a[2], `<span style="color:var(--blue)">${i('Check')}</span>`)}</div>`).join('')}</div>
  <div class="b" style="margin-top:20px;font-size:17px">Τι καύσιμο καίει;</div><div style="margin-top:8px">${seg(['Βενζίνη', 'Ντίζελ', 'Υβριδικό'])}</div>
  <div class="push">${btn('Αυτό είναι', 'car')}<button class="c b" data-go="car" style="width:100%;min-height:48px">Κάτι δεν ταιριάζει</button></div></div>`
});

add('support', 'Εγώ', 'Στήριξε το έργο', 'Χωρίς κίνηση. Τα ποσά είναι δείγμα', {
  html: `${status('17:35')}<div class="body">${head('Τι κοστίζει η εφαρμογή', 'me')}<div style="margin-top:8px">${[['Server', '12 €'], ['Μηνύματα SMS', '9 €'], ['Φωνή και AI', '14 €'], ['Καταστήματα εφαρμογών', '8 €']].map(a => row('', a[0], '', `<b class="num" style="font-size:20px">${a[1]}</b>`)).join('')}</div><div class="f" style="padding-top:10px"><span class="mid" style="flex:1">Τον μήνα</span><span class="num" style="font-size:32px">43 €</span></div>
  <div class="card" style="padding:16px;margin-top:20px"><div class="mid">Δώρο</div><p style="font-size:17px;line-height:23px;margin:4px 0 12px">Όσα θες, όποτε θες, χωρίς αντάλλαγμα.</p>${btn('Κάνε δωρεά', '', 'q')}</div>
  <div class="card on" style="padding:16px;margin-top:10px"><div class="mid">Υποστηρικτής, 2 € τον μήνα</div><p style="font-size:17px;line-height:23px;margin:4px 0 12px">Ελεύθερη συζήτηση με το AI και βοηθός ταξιδιού.</p>${btn('Γίνε υποστηρικτής')}</div>
  <p class="s push">Όλα τα άλλα μένουν δωρεάν για όλους.</p><button class="lnk">${i('Link')}Ο κώδικας είναι ανοιχτός στο GitHub${i('ChevronRight', 20)}</button></div>`
});
