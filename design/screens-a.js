// Entry, home, passenger. Each screen: id, group, name, motion note, html, optional run(root) for motion that needs code.
const S = [];
const add = (id, g, name, note, o) => S.push({ id, g, name, note, ...o });

add('welcome', 'Είσοδος', 'Πρώτη γνωριμία', 'Το αμάξι και ο άνθρωπος ανεβαίνουν και γίνονται ένα', {
  cls: 'blue', html: `<div style="position:absolute;inset:10px;border:4px solid #fff;border-radius:31px;z-index:1"></div>${status('17:20', 1)}
  <div class="body" style="padding:12px 34px 34px">
    <div class="c" style="font:700 54px/56px 'Sofia Sans Condensed';color:var(--yellow)">Κομοτηνή</div><div class="c" style="font:600 26px/28px 'Sofia Sans Condensed'">Komotini</div>
    <svg width="322" height="326" viewBox="-11 4 322 326" style="margin-top:12px"><path d="M150 4l56 70h-34v76c0 56 90 64 90 146v34h-44v-34c0-46-46-58-68-88-22 30-68 42-68 88v34H38v-34c0-82 90-90 90-146V74H94z" fill="#fff"/>
      <path class="pa" d="M60 300C60 225 150 215 150 150V96" fill="none"/><path class="pb" d="M240 300C240 225 150 215 150 150V96" fill="none"/>
      <g class="who"><circle cy="-8" r="8" fill="#0e1726"/><path d="M-13 16V8Q-13-1 0-1T13 8v8z" fill="#0e1726"/></g>
      <g class="car"><rect x="-16" y="-27" width="32" height="54" rx="10" fill="#0e1726"/><rect x="-11" y="-14" width="22" height="11" rx="3" fill="#9fb8dd"/><rect x="-11" y="11" width="22" height="7" rx="3" fill="#9fb8dd"/><rect x="-13" y="-26" width="8" height="6" rx="3" fill="#ffcf24"/><rect x="5" y="-26" width="8" height="6" rx="3" fill="#ffcf24"/><circle class="in" r="4.500" cy="4" fill="#ffcf24"/></g></svg>
    <div class="big" style="margin-top:20px">Κάποιος πάει ήδη εκεί που πας</div>
    <div class="push">${btn('Ξεκίνα', 'phone', 'w')}<button data-go="phone" class="c b" style="width:100%;min-height:48px;font-size:17px">Έχω λογαριασμό</button></div>
  </div>`,
  run(r) { const q = s => r.querySelector(s); tween(r, 1200, 300, t => { along(q('.pa'), q('.car'), .02 + t * .5, 1); along(q('.pb'), q('.who'), .02 + t * .5); const m = Math.max(0, (t - .82) / .18); q('.who').style.opacity = 1 - m; q('.in').style.opacity = m; if (t == 1) tween(r, 700, 80, u => along(q('.pa'), q('.car'), .52 + u * .42, 1)) }, t => t < .5 ? 2 * t * t : 1 - (2 - 2 * t) ** 2 / 2) }
});

add('phone', 'Είσοδος', 'Αριθμός', 'Χωρίς κίνηση', {
  html: `${status('17:20')}<div class="body">${head('Ποιο είναι το κινητό σου;', 'welcome')}
  <p class="s" style="margin-top:8px;font-size:17px;line-height:22px">Θα σου στείλουμε κωδικό με SMS. Ο αριθμός δεν φαίνεται σε κανέναν πριν συμφωνήσετε.</p>
  <div class="field act num" style="margin-top:24px;font-size:30px;min-height:72px"><span style="color:var(--text2)">+30</span><span>690 000 0000</span></div>
  <div class="push">${btn('Στείλε κωδικό', 'code')}<div class="pair">${btn('Google', 'code', 'q')}${btn('Apple', 'code', 'q')}</div><p class="s c" style="margin-top:12px">Και με αυτά, το κινητό το ζητάμε μία φορά</p></div></div>`
});

add('code', 'Είσοδος', 'Κωδικός', 'Σωστός κωδικός: τα έξι κουτιά γίνονται δρόμος', {
  html: `${status('17:21')}<div class="body">${head('Γράψε τον κωδικό', 'phone')}
  <p class="s" style="margin-top:8px;font-size:17px">Στάλθηκε στο 690 000 0000. Ισχύει έως 17:31.</p>
  <div class="cells num" style="display:flex;gap:8px;margin-top:28px;font-size:34px">${'482159'.split('').map((d, k) => `<div class="pop" style="--d:${k * 90}ms;flex:1;height:68px;border-radius:12px;background:var(--fill);display:grid;place-items:center">${d}</div>`).join('')}</div>
  <svg width="350" height="64" style="margin-top:12px"><rect class="fade" style="--d:700ms" y="12" width="350" height="36" rx="8" fill="#0e1726"/><path class="lane" d="M14 30H336" stroke="#fff" stroke-width="4" stroke-dasharray="26 18"/><g class="cr"></g></svg>
  <p class="b fade" style="--d:1500ms;color:var(--link);margin-top:4px">Σωστός. Πάμε.</p>
  <div class="push">${btn('Συνέχεια', 'about')}<div class="pair">${btn('Στείλε νέο', '', 'q')}${btn('Άλλος αριθμός', 'phone', 'q')}</div></div></div>`,
  run(r) { const c = r.querySelector('.cr'); c.innerHTML = carSide(60); tween(r, 1000, 750, t => c.setAttribute('transform', `translate(${-70 + t * 340} 6)`)) }
});

add('about', 'Είσοδος', 'Λίγα για σένα', 'Χωρίς κίνηση', {
  html: `${status('17:22')}<div class="body">${head('Πώς σε λένε;', 'code')}
  <div class="col" style="gap:10px;margin-top:20px"><div class="field act"><span class="t"><span>Όνομα</span><b>Μαρία</b></span></div><div class="field"><span class="t"><span>Πόλη ή χωριό</span><b>Κομοτηνή</b></span></div><div class="field"><span class="t"><span>Ημερομηνία γέννησης, δεν φαίνεται πουθενά</span><b>14 Μαΐου 1998</b></span></div><div class="field"><span class="t"><span>Κωδικός πρόσκλησης, αν έχεις</span><b style="color:var(--text2)">Προαιρετικό</b></span></div></div>
  <div class="b" style="margin-top:16px;font-size:17px">Φύλο, αν θες</div><div class="chips" data-one style="margin-top:8px"><button class="chip on">Γυναίκα</button><button class="chip">Άντρας</button><button class="chip">Non-binary</button><button class="chip">Άλλο</button><button class="chip">Δεν λέω</button></div><p class="s" style="margin-top:8px">Δεν φαίνεται στο προφίλ. Το χρειάζεται μόνο το φίλτρο «Μόνο γυναίκες».</p>
  <div class="push">${btn('Έτοιμο', 'tour')}</div></div>${say('Με λένε Μαρία', 'Είμαι από Κομοτηνή')}`
});

const roadScene = h => `<svg class="scene" height="${h}" viewBox="0 0 390 400" preserveAspectRatio="xMidYMin slice"><defs><linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#14305f"/><stop offset=".45" stop-color="#4a6aa6"/><stop offset=".8" stop-color="#f0b48a"/><stop offset="1" stop-color="#ffd9a0"/></linearGradient></defs><rect width="390" height="290" fill="url(#sky)"/><path d="M0 238l52-24 46 16 62-34 54 32 58-24 58 28 60-24v92H0z" fill="#5a6c97"/><path d="M0 262c70-22 130-6 200-8s120-16 190-2v148H0z" fill="#2c4470"/><path d="M0 286c90-18 170-20 236-22 64 2 114 8 154 16v120H0z" fill="#1c3057"/><path d="M262 262h10l148 138H110z" fill="#0f1c36"/><g class="lanes" fill="#fff" opacity=".85"></g><g class="hc"><path d="M6 14l6-12q1-2 4-2h22q3 0 4 2l6 12z" fill="#cfdcf0"/><rect x="1" y="13" width="52" height="21" rx="6" fill="#fff"/><rect x="4" y="18" width="10" height="6" rx="2" fill="#e5352b"/><rect x="40" y="18" width="10" height="6" rx="2" fill="#e5352b"/><rect x="19" y="21" width="16" height="6" rx="1" fill="#b9c6da"/><rect x="5" y="32" width="9" height="7" rx="2" fill="#070d1a"/><rect x="40" y="32" width="9" height="7" rx="2" fill="#070d1a"/></g></svg>`;
const runRoad = r => { const L = r.querySelector('.lanes'), c = r.querySelector('.hc'); const lane = o => { let s = ''; for (let k = 0; k < 6; k++) { const z = ((k + o) / 6) ** 2.2, z2 = ((k + o + .45) / 6) ** 2.2, y = 264 + z * 140, y2 = 264 + z2 * 140, w = .6 + z * 9, w2 = .6 + z2 * 9; s += `<path d="M${267 - w} ${y}h${2 * w}L${267 + w2} ${y2}h${-2 * w2}z"/>` } L.innerHTML = s }; tween(r, 2400, 0, t => { lane((t * 4) % 1); const s = 1.25 - t * .25; c.setAttribute('transform', `translate(${292 + (1 - t) * 26} ${312 + (1 - t) * 34}) scale(${s})`) }) };

// Kilometres and how many rides ran in the last month. No number under three different people.
const NEAR = { 'Αλεξανδρούπολη': [['Κομοτηνή', 65, 12], ['Ξάνθη', 115, 5], ['Θεσσαλονίκη', 340, 0]], 'Κομοτηνή': [['Ξάνθη', 56, 9], ['Αλεξανδρούπολη', 65, 12], ['Καβάλα', 110, 4]], 'Ξάνθη': [['Καβάλα', 55, 7], ['Κομοτηνή', 56, 9], ['Αλεξανδρούπολη', 115, 5]] };
add('home', 'Αρχική', 'Χωρίς ταξίδι', 'Πάτα την αφετηρία: οι πινακίδες γυρίζουν στις διαδρομές της. Πάτα πινακίδα και κανονίζεις', {
  html: `${roadScene(400)}${status('17:20', 1)}
  <div style="position:absolute;left:52px;top:236px;width:7px;height:140px;background:#c6d0de"></div><div style="position:absolute;left:222px;top:236px;width:7px;height:140px;background:#c6d0de"></div>
  <div class="col signs" style="position:absolute;z-index:3;left:20px;top:64px;width:296px;background:var(--blue);border:3px solid #fff;border-radius:12px;overflow:hidden"></div>
  <button class="ib r" data-go="news" aria-label="Ειδοποιήσεις" style="position:absolute;right:20px;top:64px;z-index:3">${i('Bell')}</button>
  <div class="sheet" style="height:384px">
    <div class="role">${seg([i('Hand', 20) + 'Θέλω θέση', i('Car', 20) + 'Έχω θέση'])}</div>
    <button data-go="search" class="f wh" style="justify-content:space-between;margin-top:12px;height:80px;border-radius:14px;border:2px solid var(--blue);padding:0 18px;width:100%;flex:none"><span><span style="display:block;font-size:30px;line-height:34px;font-weight:700">Πού πας;</span><span class="s">Γράψε ή πες το</span></span><span style="color:var(--link)">${i('ArrowRight', 26)}</span></button>
    <div style="margin-top:12px">${row('Repeat', 'Κομοτηνή, αύριο στις 08:00', 'Όπως την περασμένη Παρασκευή', chev, 'options')}${row('Radar', 'Βρέθηκε θέση για Θεσσαλονίκη', 'Παρασκευή 16:30, έως 12 €', chev, 'radar')}</div>
  </div><button class="f here" aria-label="Άλλαξε αφετηρία" style="position:absolute;z-index:3;left:20px;top:296px;min-height:44px;gap:6px;padding:0 14px;border-radius:12px;background:var(--raise);font-weight:600"></button><div style="flex:1"></div>${tabs('home')}`,
  run(r) {
    runRoad(r); const q = s => r.querySelector(s), C = Object.keys(NEAR); let role = 0;
    const show = move => { q('.here').innerHTML = i('MapPin', 18) + 'Από ' + TRIP.from; q('.signs').innerHTML = NEAR[TRIP.from].map(([p, k, m], n) => `<button class="sign" data-go="${role ? 'offer' : 'search'}" data-p="${p}" style="border:0;border-radius:0;min-height:72px;padding:4px 14px;${n ? 'border-top:2px solid #ffffff40' : ''}"><span><span class="gr" style="display:block;font-size:25px;line-height:26px">${p}</span><span class="la">${LATIN[p]}</span></span><span class="rt" style="font-size:22px;line-height:24px">${k}${m ? `<span class="la" style="display:block">${m} ταξίδια/μήνα</span>` : ''}</span></button>`).join('');
      q('.signs').onclick = e => { const b = e.target.closest('[data-p]'); if (b) TRIP.to = b.dataset.p };
      if (move && !still) r.querySelectorAll('.signs .sign').forEach((b, n) => b.animate([{ transform: 'rotateX(-80deg)', opacity: 0 }, { transform: 'none', opacity: 1 }], { duration: 360, delay: n * 70, fill: 'backwards', easing: 'cubic-bezier(.2,.8,.2,1)' })) };
    q('.here').onclick = () => { TRIP.from = C[(C.indexOf(TRIP.from) + 1) % C.length]; TRIP.to = NEAR[TRIP.from][0][0]; show(1) };
    r.querySelectorAll('.role button').forEach((b, k) => b.addEventListener('click', () => { role = k; q('.wh').dataset.go = k ? 'offer' : 'search'; show() })); show()
  }
});

add('home-trip', 'Αρχική', 'Με ταξίδι', 'Αλλάζει μόνο το ψηφίο που άλλαξε. Η παλιά ώρα μένει σβησμένη', {
  cls: '', html: `${roadScene(400)}${status('07:41', 1)}<button class="ib r" data-go="news" aria-label="Ειδοποιήσεις" style="position:absolute;right:20px;top:64px;z-index:3">${i('Bell')}</button>
  <div style="position:absolute;left:20px;top:72px;z-index:3;color:#fff"><div style="font-size:18px">Ξεκινάς σε</div><div class="num" style="font-size:72px;line-height:70px">32′</div></div>
  <div class="sheet" style="height:492px;padding-top:16px">
    <button data-go="trip" class="card" style="padding:0;box-shadow:none;border:2px solid var(--blue);overflow:hidden;flex:none">
      <div class="sign flat" style="border-radius:0"><span><span class="gr" style="display:block">Κομοτηνή</span><span class="la">Komotini</span></span><span class="rt">08:55</span></div>
      <div style="padding:14px 16px"><div class="f" style="align-items:flex-end"><div style="flex:1"><div class="s">Παραλαβή</div><div class="num" style="font-size:52px;line-height:50px">08:1<span class="flip" style="--d:600ms">7</span></div></div><div style="text-align:right"><s class="num fade" style="--d:900ms;font-size:24px;color:var(--text2)">08:14</s><div class="s fade" style="--d:900ms">Ο Νίκος αργεί 3′</div></div></div>
      <svg width="314" height="20" style="margin:8px 0 6px"><path d="M4 10H310" stroke="#0e1726" stroke-width="14" stroke-linecap="round"/><path d="M12 10H304" stroke="#fff" stroke-width="2.500" stroke-dasharray="14 10"/></svg>
      <div class="f"><span class="av" style="width:44px;height:44px">Ν</span><div style="flex:1"><div class="b" style="font-size:17px">Νίκος</div><div class="s">Κόκκινο Yaris</div></div>${plate}</div></div></button>
    <div class="pair">${btn(i('MapPin', 20) + 'Σημείο', 'point', 'q')}${btn(i('MessageCircle', 20) + 'Μήνυμα', 'chat', 'q')}</div>
    <button data-go="net" class="c b" style="min-height:44px;color:var(--bad);margin-top:4px">Ακύρωση θέσης</button>
  </div><div style="flex:1"></div>${tabs('home')}`, run: runRoad
});

add('news', 'Αρχική', 'Ειδοποιήσεις', 'Χωρίς κίνηση. Ό,τι έληξε δεν ανοίγει', {
  html: `${status('21:15')}<div class="body">${head('Ειδοποιήσεις', 'home')}<div class="s b" style="margin-top:16px">Σήμερα</div>
  ${row('Hand', 'Η Μαρία ζητά θέση', 'Αύριο 08:14, απάντησε έως 21:25', chev, 'request')}${row('QrCode', 'Επισκέπτης ζητά θέση', 'Σήμερα 17:40 από το ΚΤΕΛ', chev, 'guest-req')}${row('Radar', 'Θέση για Θεσσαλονίκη', 'Παρασκευή 16:30, έως 12 €', chev, 'radar')}
  <div class="s b" style="margin-top:24px">Χθες</div>${row('Check', 'Φτάσατε στην Κομοτηνή', 'Πες πώς πήγε', chev, 'after')}<div style="color:var(--text2)">${row('Clock', 'Αίτημα από Γιώργο', 'Έληξε στις 19:40')}</div>${row('Star', 'Νέα κριτική', '«Στην ώρα του, ήρεμη οδήγηση»', chev, 'me')}</div>${tabs('home')}`
});

add('search', 'Επιβάτης', 'Αναζήτηση', 'Η γραμμή χαράζεται από το ένα σημείο στο άλλο', {
  html: `${status('17:20')}<div class="body">${head('Πού πας;', 'home')}
  <div class="map" style="height:86px;margin-top:0"><svg width="350" height="92" viewBox="0 26 350 92">${streets}<path class="draw" pathLength="1" d="M34 100C90 92 120 66 180 72S270 60 316 44" stroke="#0b4fb3" stroke-width="7" stroke-linecap="round" fill="none"/>${pin(34, 100)}<g class="pop" style="--d:800ms">${pin(316, 44, 1)}</g></svg></div>
  <div style="position:relative;margin-top:8px" class="col gap8"><div class="field">${i('MapPin')}<span class="t"><span>Από</span><b>Αλεξανδρούπολη</b></span></div><div class="field act">${i('Flag')}<span class="t"><span>Προς</span><b>Κομοτηνή</b></span></div><button class="ib" aria-label="Αλλαγή κατεύθυνσης" style="position:absolute;right:12px;top:42px;margin:0;background:var(--bg);box-shadow:0 0 0 1px var(--line)">${i('ArrowUpDown', 20)}</button></div>
  <div class="chips" data-one style="margin-top:10px"><button class="chip">Σήμερα</button><button class="chip on">Αύριο</button><button class="chip">Σάβ 9</button><button class="chip">Κι άλλες</button></div>
  <div style="margin-top:4px">${row('Clock', 'Φεύγω 08:00 έως 08:30', '', chev)}${row('Briefcase', 'Μία βαλίτσα, μία γάτα', '', chev, 'items')}${row('Users', 'Άτομα', '', stepper('p', 1, 'άτομα'))}${row('Coins', '<em class="pay" style="font-style:normal"></em>', '', chev, 'budget')}${row('Eye', 'Ψάχνω σε αγαπημένους και ομάδες', '', chev, 'onion')}</div>
  <div class="push">${btn('Δες επιλογές', 'widen')}</div></div>${say('Αύριο στις οκτώ', 'Να είμαι εκεί εννιά', '', '')}`,
  run(r) { r.querySelector('.pay').textContent = payText() }
});

const things = [['pack', 'Σακίδιο', 0], ['carry', 'Χειραποσκευή', 0], ['suit', 'Βαλίτσα', 1], ['box', 'Ογκώδες', 0], ['cage', 'Κατοικίδιο', 1]];
add('items', 'Επιβάτης', 'Τι κουβαλάς', 'Πάτα για ένα ακόμα: πέφτει στη θέση του. Κράτα για αφαίρεση', {
  html: `${status('17:21')}<div class="body">${head('Τι κουβαλάς;', 'search')}
  <div style="display:grid;grid-template-columns:repeat(3,1fr);gap:8px;margin-top:12px">${things.map(([k, n, c]) => `<button class="thing ${c ? 'on' : ''}" data-c="${c}" aria-label="${n}, ${c}" style="${k == 'cage' ? 'grid-column:span 2;' : ''}position:relative;height:148px;border-radius:14px;display:flex;flex-direction:column;align-items:center;justify-content:flex-end;gap:8px;padding-bottom:10px;font-size:16px;font-weight:600"><span class="pic">${bag[k]}</span>${n}<span class="cnt num"></span></button>`).join('')}</div>
  <div style="margin-top:8px">${row('PawPrint', 'Λούνα, γάτα σε κλουβί', '', chev, 'pet')}${row('Accessibility', 'Αναπηρικό αμαξίδιο', '', i('Plus'))}${row('Camera', 'Κάτι άλλο, με φωτογραφία', '', i('Plus'))}</div>
  <div class="push"><div class="s c" style="margin-bottom:10px">Ρωτάμε μόνο οδηγούς που τα χωράνε και δέχονται ζώα</div>${btn('Δες επιλογές', 'options')}</div></div>${say('Κι ένα σακίδιο', 'Χωρίς τη Λούνα')}`,
  run(r) {
    const draw = b => { const n = +b.dataset.c; b.classList.toggle('on', n > 0); b.style.cssText += n ? ';background:var(--bg);box-shadow:inset 0 0 0 2.5px var(--blue)' : ';background:var(--fill);box-shadow:none'; b.querySelector('.cnt').style.cssText = `display:${n ? 'grid' : 'none'};place-items:center;position:absolute;right:8px;top:8px;width:28px;height:28px;border-radius:14px;background:var(--blue);color:#fff;font-size:18px`; b.querySelector('.cnt').textContent = n; b.setAttribute('aria-label', b.textContent.replace(/\d+$/, '') + ', ' + n) };
    const T = [...r.querySelectorAll('.thing')], bump = (b, d) => { b.dataset.c = Math.max(0, Math.min(4, +b.dataset.c + d)); draw(b); if (d > 0 && !still) b.querySelector('.pic').animate([{ transform: 'translateY(-44px)', opacity: 0 }, { transform: 'none', opacity: 1, offset: .75 }, { transform: 'translateY(-4px)', offset: .87 }, { transform: 'none' }], { duration: 380, easing: 'cubic-bezier(.3,0,.4,1)' }) };
    T.forEach(b => { draw(b); let h, long; b.onpointerdown = () => { long = 0; h = setTimeout(() => { long = 1; bump(b, -1) }, 450) }; b.onpointerup = b.onpointerleave = () => clearTimeout(h); b.onclick = () => { if (!long) bump(b, 1) }; b.oncontextmenu = e => e.preventDefault() });
    const s = r.querySelectorAll('.say'); s[0].onclick = () => bump(T[0], 1); s[1].onclick = () => bump(T[4], -1)
  }
});

// One time axis for everything, 08:00 to 09:30. Dots are walking.
const X = m => m / 90 * 314;
const race = (w, a, b, veh, c, d) => `<svg width="322" height="34" style="overflow:visible"><path d="M0 27H314" stroke="var(--line)" stroke-width="6" stroke-linecap="round"/><path d="M${X(a - w)} 27H${X(a) - 4}" stroke="${c}" stroke-width="5" stroke-dasharray=".1 7" stroke-linecap="round"/><path class="draw" style="--d:${d}ms;--t:1000ms" pathLength="1" d="M${X(a)} 27H${X(b)}" stroke="${c}" stroke-width="6" stroke-linecap="round"/><g class="rv" data-a="${X(a)}" data-b="${X(b)}" data-d="${d}">${veh}</g></svg>`;
const opt = (on, time, tag, price, svg, l1, l2, dim) => `<button class="card pick ${on ? 'on' : ''}" ${dim ? 'style="background:var(--fill)"' : ''}><span class="f" style="gap:8px;align-items:baseline"><span class="num" style="font-size:30px;line-height:30px">${time}</span><span class="s" style="flex:1">${tag}</span><span class="num" style="font-size:26px;line-height:30px">${price}</span></span>${svg}<span class="s" style="display:block;margin-top:6px">${l1}</span><span class="${dim ? 'b' : 's'}" style="display:block;font-size:15px;${dim ? 'color:var(--bad)' : ''}">${l2}</span></button>`;
add('options', 'Επιβάτης', 'Επιλογές', 'Αμάξι και λεωφορείο τρέχουν στον ίδιο άξονα ώρας', {
  html: `${status('17:22')}<div class="body" style="padding-top:8px">${sign('Κομοτηνή', '<span style="font:600 17px/20px Sofia Sans">Αύριο το πρωί</span>', { c: 'flat', go: 'search', pre: i('ArrowLeft', 24) })}
  <div class="num" style="display:flex;justify-content:space-between;padding:10px 14px 6px;font-size:16px;color:var(--text2)"><span>08:00</span><span>08:30</span><span>09:00</span><span>09:30</span></div>
  <div class="col gap8">${opt(1, '08:55', 'φτάνει πρώτο', 'έως 7 €', race(4, 14, 55, carSide(38), 'var(--link)', 100), 'Φεύγει 08:14, περπατάς 4′', '4,9 από 23 κριτικές. Χωράνε όλα')}${opt(0, '09:20', 'ΚΤΕΛ', '7,20 €', race(9, 10, 80, busSide(40), '#1f8a78', 250), 'Φεύγει 08:10, περπατάς 9′', 'Σίγουρη θέση. Ελέγχθηκε 20 Δεκ')}${opt(0, '09:10', '', 'Δωρεάν', race(12, 29, 70, carSide(38, '#7a889d'), '#7a889d', 400), 'Φεύγει 08:29, περπατάς 12′', 'Δεν χωράει η βαλίτσα', 1)}</div>
  <button class="lnk" data-go="radar">${i('Radar')}Ειδοποίησέ με αν βγει καλύτερη${i('ChevronRight', 20)}</button>
  <div class="push">${btn('Ζήτησε θέση για 08:55', 'waiting', 'ask')}</div></div>${say('Ποιο φτάνει πρώτο;', 'Το δεύτερο')}`,
  run(r) { r.querySelectorAll('.rv').forEach(g => tween(r, 1000, +g.dataset.d, t => g.setAttribute('transform', `translate(${+g.dataset.a + (g.dataset.b - g.dataset.a) * t - 36} 2)`))); const P = [...r.querySelectorAll('.pick')], a = r.querySelector('.ask'), txt = ['Ζήτησε θέση για 08:55', 'Δείξε μου το ΚΤΕΛ', 'Ζήτησε, χωρίς τη βαλίτσα'], pick = k => { P.forEach((p, n) => p.classList.toggle('on', n == k)); a.textContent = txt[k] }; P.forEach((p, k) => p.onclick = () => pick(k)); const s = r.querySelectorAll('.say'); s[0].onclick = () => pick(0); s[1].onclick = () => pick(1) }
});

add('waiting', 'Επιβάτης', 'Αναμονή', 'Κάθε φως είναι οδηγός που ρωτήθηκε. Στο «όχι» σβήνει', {
  cls: 'night', html: `${status('17:24', 1)}<div class="body" style="padding-bottom:20px"><div class="head"><h3>Ρωτάμε δύο οδηγούς</h3></div>
  <svg width="350" height="330" viewBox="0 0 350 330" style="margin-top:4px">${[52, 98, 144].map((q, k) => `<circle class="ring" style="--d:${k * 350}ms" cx="175" cy="165" r="${q}" fill="none" stroke="#5e7397" stroke-width="2"/>`).join('')}<circle cx="175" cy="165" r="17" fill="#fff"/><circle cx="175" cy="160" r="5" fill="#0e1726"/><path d="M166 173q0-7 9-7t9 7z" fill="#0e1726"/>
    <g class="pop" style="--d:600ms"><circle cx="112" cy="126" r="11" fill="none" stroke="#7f93b5" stroke-width="3"/></g><g class="pop" style="--d:1000ms"><circle cx="258" cy="116" r="12" fill="#ffcf24"/></g><g class="pop" style="--d:1300ms"><circle cx="222" cy="286" r="12" fill="#ffcf24"/></g>
    <g font-family="Sofia Sans" font-size="15" font-weight="600"><text x="112" y="104" text-anchor="middle" fill="#b8c4d8">Δεν μπορεί</text><text x="258" y="92" text-anchor="middle" fill="#fff">08:14</text><text x="222" y="316" text-anchor="middle" fill="#fff">08:22</text></g></svg>
  <div class="mid">Απαντούν έως 17:39</div><p style="font-size:17px;line-height:23px;margin-top:4px;color:#d5deec">Κλείσε την εφαρμογή αν θες, θα σε ειδοποιήσουμε. Αν δεν πει κανείς ναι, το ΚΤΕΛ φεύγει 08:10.</p>
  <div class="push">${btn('Εντάξει', 'home', 'w')}<button data-go="options" class="c b" style="width:100%;min-height:48px">Ακύρωσε το αίτημα</button></div></div>`
});

const half = (l, c) => `<div class="${l ? 'joinL' : 'joinR'}" style="flex:1;background:#fff;color:var(--ink);height:196px;padding:18px;display:flex;flex-direction:column;border-radius:${l ? '16px 0 0 16px' : '0 16px 16px 0'};${l ? 'border-right:2px dashed #b9c6da' : ''}">${c}</div>`;
add('seat', 'Επιβάτης', 'Έχεις θέση', 'Δύο μισά εισιτήρια κουμπώνουν, μία δόνηση', {
  cls: 'blue', html: `${status('17:31', 1)}<div class="body" style="padding-bottom:28px"><div class="big" style="margin-top:36px">Έχεις θέση με τον Νίκο</div>
  <div style="display:flex;margin-top:32px">${half(1, `<span class="s">Παραλαβή</span><span class="num" style="font-size:50px;line-height:52px">08:14</span><span class="b push">ΚΤΕΛ Αλεξ/πολης</span><span class="s">Αύριο, Παρασκευή</span>`)}${half(0, `<span class="s">Άφιξη</span><span class="num" style="font-size:50px;line-height:52px">08:55</span><span class="b push">Κομοτηνή</span><span class="s">Έως 7 €</span>`)}</div>
  <svg width="350" height="90" class="fade" style="--d:520ms;margin-top:32px" viewBox="0 0 350 90">${[0, 1, 2, 3].map(k => `<g transform="translate(${44 + k * 70} 6)"><rect x="8" width="36" height="20" rx="8" fill="${k == 0 ? '#0e1726' : k == 1 ? '#ffcf24' : 'none'}" stroke="${k > 1 ? '#8fb0e4' : 'none'}" stroke-width="2.500"/><rect y="26" width="52" height="46" rx="12" fill="${k == 0 ? '#0e1726' : k == 1 ? '#ffcf24' : 'none'}" stroke="${k > 1 ? '#8fb0e4' : 'none'}" stroke-width="2.500"/></g>`).join('')}</svg><div class="c b" style="font-size:17px">Η κίτρινη είναι δική σου</div>
  <div class="push"><p class="c" style="margin-bottom:12px">Όσο μπαίνουν άλλοι, το ποσό πέφτει</p>${btn('Δες το ταξίδι', 'trip', 'w')}<button class="c b" style="width:100%;min-height:48px" data-go="contact">Πες το σε κάποιον δικό σου</button></div></div>`
});
