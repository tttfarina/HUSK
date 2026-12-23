// Interactive mock-up of the zen interface. Demo data and a fixed clock (10:20): nothing is saved or sent.
const P = {
  menu: "M4 7h16M4 12h16M4 17h10", search: "M11 18a7 7 0 1 0 0-14 7 7 0 0 0 0 14zM20 20l-4-4", check: "M5 12.5l4.5 4.5L19 7.5",
  todo: "M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM8.5 12.2l2.5 2.5 4.5-5", calendar: "M4 6h16v14H4zM4 10.5h16M8.5 3.5V7M15.500 3.500V7",
  timer: "M12 21a8 8 0 1 0 0-16 8 8 0 0 0 0 16zM12 9v4l2.500 1.500M10 2.500h4", leaf: "M5 19C4 10 9 5 20 4c0 11-5 16-13 14M5 21c1-5 4-8 8-10",
  shopping: "M4 5h2l2 10h9l2-7H7M9.500 19.500h.01M16 19.500h.01", housework: "M4 11.500L12 4.500l8 7M6.500 10v9.500h11V10", work: "M4 8h16v11H4zM9 8V5h6v3M4 13h16", other: "M12 4.500l7.500 7.500-7.500 7.500L4.500 12z",
  chev: "M7 10l5 5 5-5", close: "M6.500 6.500l11 11M17.500 6.500l-11 11", plus: "M12 5v14M5 12h14", minus: "M5 12h14", play: "M8 5.500l10 6.500-10 6.500z",
  low: "M20 14.500A8 8 0 1 1 10 4a6.500 6.500 0 0 0 10 10.500z", gentle: "M4 17h16M7 17a5 5 0 0 1 10 0M12 5.500V8M4.500 10l1.800 1.300M19.500 10l-1.800 1.300", full: "M12 16.500a4.500 4.500 0 1 0 0-9 4.500 4.500 0 0 0 0 9zM12 2.500v2M12 19.500v2M2.500 12h2M19.500 12h2M5.300 5.300l1.400 1.400M17.300 17.300l1.400 1.400M5.300 18.700l1.400-1.400M17.300 6.700l1.400-1.400",
  note: "M6 4h12v16H6zM9 9h6M9 13h6", inbox: "M4 13l2.500-8h11L20 13v6H4zM4 13h5l1 2.500h4l1-2.500h5", mind: "M5 19l1-4L16 5l3 3L9 18zM14 7l3 3", archive: "M4 5h16v4H4zM5.500 9v10h13V9M10 13h4", rail: "M4 5h16v14H4zM9.500 5v14", theme: "M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 3v18M12 8l6-1M12 13h9M12 17.500h6",
};
const icon = (n) => `<svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="${P[n]}"/></svg>`;
const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);
const q = new URLSearchParams(location.search);
const root = document.documentElement;
if (q.get("theme")) root.dataset.theme = q.get("theme");
if (q.get("text")) root.style.fontSize = `${q.get("text")}%`;

const NOW = 10 * 60 + 20;
const hm = (m) => `${Math.floor(m / 60)} h ${String(m % 60).padStart(2, "0")}`;
const CATS = { shopping: "Courses", housework: "Maison", work: "Travail", other: "Autre" };
const LEVELS = [["low", "Basse"], ["gentle", "Douce"], ["full", "Complète"]];
const PRIO = { high: "Haute", medium: "Moyenne", low: "Basse" };
const VIEWS = { todo: "À faire", calendar: "Calendrier", timer: "Minuteur", progress: "Progression" };

const s = {
  view: q.get("view") ?? "todo", energy: q.get("energy") ?? "gentle", slim: q.has("slim"), minutes: 25, open: new Set(q.has("adjust") ? ["adjust"] : []),
  tasks: [
    { id: 1, t: "Ranger le courrier de la semaine", c: "housework", start: 540, d: 20, done: true },
    { id: 2, t: "Préparer le dossier de l’assurance habitation", c: "work", start: 600, d: 45, steps: [["Sortir le contrat", true], ["Photographier les deux factures", false], ["Envoyer le tout par e-mail", false]] },
    { id: 3, t: "Marcher un peu dehors", c: "other", start: 660, d: 20 },
    { id: 4, t: "Courses pour ce soir", c: "shopping", start: 720, d: 40 },
    { id: 5, t: "Lancer une machine", c: "housework", d: 10, today: true, p: "low" },
    { id: 6, t: "Répondre à Camille", c: "other", d: 5, today: true, p: "medium" },
    { id: 7, t: "Prendre rendez-vous chez le dentiste", c: "other", d: 10, p: "high" },
    { id: 8, t: "Relire le compte rendu de réunion", c: "work", d: 25, p: "medium" },
    { id: 9, t: "Trier les vêtements d’hiver", c: "housework", d: 30, p: "low" },
  ],
  presets: [
    { t: "Matin tout doux", c: "other", d: 20, steps: ["Ouvrir les rideaux", "Boire un verre d’eau", "S’habiller"] },
    { t: "Cuisine en ordre", c: "housework", d: 15, steps: ["Vider l’évier", "Essuyer le plan de travail", "Sortir la poubelle"] },
    { t: "Fin de journée", c: "other", d: 15, steps: ["Ranger le bureau", "Noter demain en trois lignes", "Éteindre l’écran"] },
  ],
};
const blocks = () => s.tasks.filter((t) => t.start != null && !t.skip).sort((a, b) => a.start - b.start);
const current = () => blocks().find((t) => !t.done && t.start <= NOW && NOW < t.start + t.d) ?? s.tasks.find((t) => t.today && !t.done && !t.skip);
// Free minutes between a block and the one before it, shown when they are few enough to be a transition.
const gap = (t) => { const l = blocks(), p = l[l.indexOf(t) - 1], n = p ? t.start - p.start - p.d : 0; return n > 0 && n <= 30 ? `<p class="gap">${n} min pour changer d’activité</p>` : ""; };
const upcoming = () => blocks().filter((t) => !t.done && t.start > NOW && t !== current());

const cat = (t) => `<span class="cat" style="--c:var(--${t.c})">${icon(t.c)}${CATS[t.c]}</span>`;
const task = (t, _i, _l, grouped = false) => `<li class="task ${t.done ? "done" : ""}">
  <button class="icon-btn" role="checkbox" aria-checked="${!!t.done}" aria-label="${esc(t.t)}" data-do="done" data-id="${t.id}"><span class="tick">${icon("check")}</span></button>
  <div class="body"><p>${esc(t.t)}</p><div class="meta">${cat(t)}<span class="num">${t.start != null ? `${hm(t.start)} · ` : ""}${t.d} min</span>${t.p && !grouped ? `<span class="prio ${t.p}">${PRIO[t.p]}<span class="sr"> priorité</span></span>` : ""}</div></div></li>`;

function nowCard() {
  const t = current();
  if (!t) return `<section class="now"><h2 class="small muted">Maintenant</h2><h3>Rien à faire tout de suite</h3><p class="muted">Tu peux souffler, ou ajouter quelque chose quand tu en as envie.</p></section>`;
  const timed = t.start != null, left = timed ? t.start + t.d - NOW : t.d;
  const steps = t.steps ?? [], first = steps.findIndex((x) => !x[1]);
  const shown = steps.map((x, i) => [x, i]).filter(([, i]) => s.energy !== "low" || i === first);
  return `<section class="now" aria-label="Maintenant">
    <div class="kicker"><h2>Maintenant</h2><span class="num">${timed ? `encore ${left} min` : `${left} min environ`}</span></div>
    ${cat(t)}<h3>${esc(t.t)}</h3>
    ${timed ? `<div class="bar" role="img" aria-label="Encore ${left} minutes"><i style="width:${100 * (1 - left / t.d)}%"></i></div>` : `<div style="height:1rem"></div>`}
    ${shown.length ? `<ul class="steps">${shown.map(([x, i]) => `<li><button class="step" role="checkbox" aria-checked="${x[1]}" data-do="step" data-id="${t.id}" data-i="${i}"><span class="tick">${icon("check")}</span><span>${esc(x[0])}</span></button></li>`).join("")}</ul>` : ""}
    <div class="row"><button class="btn primary" data-do="focus" data-id="${t.id}">${icon("play")}Démarrer</button><button class="btn" data-do="done" data-id="${t.id}">${icon("check")}Terminé</button></div>
    <details class="adjust" data-key="adjust" ${s.open.has("adjust") ? "open" : ""}><summary>Ajuster<span class="chev">${icon("chev")}</span></summary>
      <div class="row"><button class="btn" data-do="len" data-id="${t.id}" data-n="-5">− 5 min</button><button class="btn" data-do="len" data-id="${t.id}" data-n="5">+ 5 min</button><button class="btn" data-do="breathe">Décaler la suite</button><button class="btn" data-do="skip" data-id="${t.id}">Pas aujourd’hui</button></div></details>
  </section>`;
}
function nextList(limit) {
  const list = upcoming().slice(0, limit);
  if (!list.length) return "";
  return `<section class="next"><div class="kicker"><h2>Ensuite</h2><span class="num">dans ${list[0].start - NOW} min</span></div>
    ${gap(list[0])}<ul class="list">${list.map((t) => task(t)).join("")}</ul></section>`;
}
function todo() {
  const now = current(), low = s.energy === "low", full = s.energy === "full";
  const today = s.tasks.filter((t) => t.today && !t.skip && t !== now);
  const later = ["high", "medium", "low"].map((p) => [p, s.tasks.filter((t) => !t.today && t.start == null && t.p === p && !t.skip)]).filter(([, l]) => l.length);
  const energy = `<fieldset class="energy"><legend class="small muted" style="padding:0 0 .5rem">Mon énergie</legend><div class="seg">${LEVELS.map(([k, n]) => `<label style="--level:var(--energy-${k})"><input type="radio" name="energy" value="${k}" ${s.energy === k ? "checked" : ""}>${icon(k)}<span>${n}</span></label>`).join("")}</div></fieldset>`;
  const rest = low ? `<p class="note">Le reste est rangé et t’attend. Une seule étape suffit.</p>` : `
    ${today.length ? `<section class="block"><div class="kicker"><h2>Aujourd’hui, sans heure</h2></div><ul class="list">${today.slice(0, full ? 99 : 3).map((t) => task(t)).join("")}</ul></section>` : ""}
    ${full ? `<section class="block"><div class="kicker"><h2>Plus tard</h2></div>${later.map(([p, l], i) => `<details class="fold" data-key="p-${p}" ${i === 0 || s.open.has(`p-${p}`) ? "open" : ""}><summary><span><span class="prio ${p}">Priorité ${PRIO[p].toLowerCase()}</span><span class="muted num">${l.length}</span></span><span class="chev">${icon("chev")}</span></summary><ul class="list">${l.map((t) => task(t, 0, 0, true)).join("")}</ul></details>`).join("")}</section>` : ""}`;
  return `${energy}<div class="cols ${low ? "one" : ""}"><div>${nowCard()}${low ? nextList(1) + rest : ""}</div>${low ? "" : `<div>${nextList(full ? 3 : 1)}${rest}</div>`}</div>`;
}
function calendar() {
  let marked = false;
  return `<div class="cols one"><div class="times">${blocks().map((t) => {
    const cur = t === current() && t.start <= NOW, before = !marked && !cur && t.start > NOW; if (before || cur) marked = true;
    return `${before ? `<p class="marker num">${hm(NOW)}</p>` : ""}<div class="slot">${gap(t)}<time class="num">${hm(t.start)}</time>
    <div class="event ${cur ? "current" : ""} ${t.done ? "past" : ""}" style="--c:var(--${t.c});--wash:var(--${t.c}-wash);--len:${t.d / 8}"><p>${esc(t.t)}</p><div class="meta">${cat(t)}<span class="num">${t.d} min</span>${t.done ? "<span>Fait</span>" : cur ? `<span>En cours</span>` : ""}</div>${cur ? `<div class="bar"><i style="width:${100 * (NOW - t.start) / t.d}%"></i></div><p class="small num">Il est ${hm(NOW)}, encore ${t.start + t.d - NOW} min</p>` : ""}</div></div>`;
  }).join("")}</div></div>`;
}
function timer() {
  const t = current(), len = 2 * Math.PI * 47;
  return `<div class="timer"><p class="muted">${t ? esc(t.t) : "Minuteur libre"}</p>
    <div class="dial" style="container-type:inline-size"><svg viewBox="0 0 100 100" aria-hidden="true"><circle cx="50" cy="50" r="47"/><circle cx="50" cy="50" r="47" stroke-dasharray="${len}" stroke-dashoffset="${len * (1 - Math.min(s.minutes, 60) / 60)}"/></svg><div><b class="num">${s.minutes}</b><span class="muted">minutes</span></div></div>
    <div class="presets">${[5, 10, 15, 25, 45, 60].map((n) => `<button class="btn num" aria-pressed="${s.minutes === n}" aria-label="${n} minutes" data-do="min" data-n="${n}">${n}</button>`).join("")}</div>
    <button class="btn primary" style="width:100%" data-do="start">${icon("play")}Démarrer</button></div>`;
}
const progress = () => `<div class="stats"><div class="stat"><b class="num">12</b>tâches faites cette semaine</div><div class="stat"><b class="num">3 h 40</b>de concentration</div><div class="stat"><b class="num">5</b>jours avec une visite ici</div></div>
  <section class="block" style="max-width:40rem"><div class="kicker"><h2>Ta semaine</h2></div><ul class="week">${[["L", 2], ["M", 3], ["M", 1], ["J", 4], ["V", 2], ["S", 0], ["D", 0]].map(([d, n]) => `<li style="--n:${n}"><span class="num">${n || ""}</span><i></i>${d}</li>`).join("")}</ul></section>
  <p class="muted">Rien ne se perd les jours de repos.</p>`;

function render() {
  const f = document.activeElement?.dataset ?? {}, key = f.do && `[data-do="${f.do}"]${f.id ? `[data-id="${f.id}"]` : ""}${f.i ? `[data-i="${f.i}"]` : ""}${f.n ? `[data-n="${f.n}"]` : ""}`;
  const radio = document.activeElement?.name === "energy";
  const app = document.getElementById("app"), title = { todo: '<span class="long">Mercredi 23 décembre</span><span class="short">Mer. 23 déc.</span>', calendar: "Ma journée", timer: "Minuteur", progress: "Progression" }[s.view];
  app.className = `app ${s.slim ? "slim" : ""}`;
  app.innerHTML = `<main class="main"><header class="top"><button class="icon-btn" data-do="drawer" aria-label="Outils">${icon("menu")}</button><h1>${title}</h1><div class="tools"><button class="icon-btn" data-do="palette" aria-label="Capturer ou chercher">${icon("search")}</button></div></header>${{ todo, calendar, timer, progress }[s.view]()}</main>
  <div class="dock"><button class="icon-btn rail-toggle" data-do="rail" aria-label="Replier ou déplier la barre" aria-expanded="${!s.slim}">${icon("rail")}</button><button class="capture" data-do="palette">${icon("plus")}<span>Noter ou chercher</span><kbd>Ctrl K</kbd></button>
  <nav class="nav" aria-label="Écrans">${Object.entries(VIEWS).map(([k, n]) => `<a href="#${k}" title="${n}" ${s.view === k ? 'aria-current="page"' : ""}>${icon(k === "progress" ? "leaf" : k)}<span>${n}</span></a>`).join("")}</nav></div>`;
  if (radio) app.querySelector("input:checked")?.focus(); else if (key) app.querySelector(key)?.focus();
}
const $ = (id) => document.getElementById(id);
let toastTimer;
function toast(m) { const e = $("toast"); e.textContent = m; e.classList.add("on"); clearTimeout(toastTimer); toastTimer = setTimeout(() => e.classList.remove("on"), 2600); }

const TOOLS = [["Capturer", [["plus", "Nouvelle tâche", "palette"], ["mind", "Vider ma tête", "soon"]]], ["Ranger", [["inbox", "À trier", "soon", 4], ["shopping", "Courses", "soon", 6], ["note", "Mes notes", "soon"], ["archive", "Archives", "soon"]]]];
function drawer() {
  const open = [...document.querySelectorAll("#drawer details")].map((d) => d.open);
  const fold = (n, title, body, on) => `<details class="fold" ${(open[n] ?? on) ? "open" : ""}><summary>${title}<span class="chev">${icon("chev")}</span></summary><div class="in">${body}</div></details>`;
  const pre = s.presets.map((p, i) => `<div class="preset"><p>${esc(p.t)}<br><span class="small muted">${p.steps.length} petites étapes</span></p><div class="row"><span class="stepper"><button class="icon-btn" data-do="pre-len" data-i="${i}" data-n="-5" aria-label="Moins 5 minutes">${icon("minus")}</button><span class="num">${p.d} min</span><button class="icon-btn" data-do="pre-len" data-i="${i}" data-n="5" aria-label="Plus 5 minutes">${icon("plus")}</button></span><button class="btn" data-do="pre-add" data-i="${i}">Ajouter</button></div></div>`).join("");
  $("drawer").innerHTML = `<div class="head"><h2>Outils</h2><button class="icon-btn" data-do="close" aria-label="Fermer">${icon("close")}</button></div>
    ${TOOLS.map(([g, l], n) => fold(n, g, l.map(([i, t, a, c]) => `<button class="tool" data-do="${a}">${icon(i)}<span>${t}</span>${c ? `<span class="muted num">${c}</span>` : ""}</button>`).join(""), true)).join("")}
    ${fold(2, "Routines prêtes", pre, true)}
    ${fold(3, "Affichage", `<button class="tool" data-do="theme">${icon("theme")}<span>Changer clair / sombre</span></button>`, false)}`;
}
let sel = 0, results = [];
const norm = (t) => t.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();
function search(text) {
  const w = text.trim();
  const hit = (t) => norm(t).includes(norm(w));
  results = [];
  if (w) results.push(["Ajouter", "plus", `Ajouter « ${w} » à aujourd’hui`, () => { s.tasks.push({ id: Date.now(), t: w, c: "other", d: 15, today: true }); toast("C’est noté."); }]);
  s.tasks.filter((t) => !t.done && (!w || hit(t.t))).slice(0, w ? 6 : 3).forEach((t) => results.push(["Tâches", t.c, t.t, () => { s.view = t.start != null ? "calendar" : "todo"; if (t.start == null) s.energy = "full"; }]));
  Object.entries(VIEWS).filter(([, n]) => !w || hit(n)).forEach(([k, n]) => results.push(["Aller à", k === "progress" ? "leaf" : k, n, () => { s.view = k; }]));
  sel = Math.min(sel, results.length - 1);
  let g = "";
  $("results").innerHTML = results.map(([group, i, t], n) => `${group !== g ? `<div class="group" role="presentation">${(g = group)}</div>` : ""}<button class="tool" role="option" id="o${n}" aria-selected="${n === sel}" tabindex="-1" data-do="pick" data-n="${n}">${icon(i)}<span>${esc(t)}</span></button>`).join("");
  $("q").setAttribute("aria-activedescendant", `o${sel}`);
}
function palette() {
  $("drawer").close();
  $("palette").innerHTML = `<div class="field">${icon("search")}<input id="q" type="text" role="combobox" aria-expanded="true" aria-controls="results" aria-label="Noter ou chercher" placeholder="Noter ou chercher" autocomplete="off"><button class="icon-btn" data-do="close" aria-label="Fermer">${icon("close")}</button></div><div class="results" id="results" role="listbox" aria-label="Résultats"></div>`;
  sel = 0; if (!$("palette").open) $("palette").showModal();
  $("q").value = q.get("q") ?? ""; search($("q").value); $("q").focus();
}
const pick = (n) => { results[n]?.[3](); $("palette").close(); render(); };

document.addEventListener("click", (e) => {
  if (e.target instanceof HTMLDialogElement) return e.target.close();
  const b = e.target.closest("[data-do]"); if (!b) return;
  const { id, i, n } = b.dataset, t = s.tasks.find((x) => x.id === +id);
  const act = {
    done: () => { t.done = !t.done; if (t.done) toast("Fait."); }, step: () => { t.steps[i][1] = !t.steps[i][1]; },
    len: () => { t.d = Math.max(5, t.d + +n, t.start != null ? NOW - t.start + 5 : 5); },
    breathe: () => { const x = upcoming()[0]; if (x) { x.start += 5; toast("La suite est décalée de 5 minutes."); } },
    skip: () => { t.skip = true; toast("Mis de côté. Tu le retrouveras plus tard."); }, focus: () => { s.minutes = t.start != null ? t.start + t.d - NOW : t.d; s.view = "timer"; },
    min: () => { s.minutes = +n; }, start: () => toast(`C’est parti pour ${s.minutes} minutes.`), rail: () => { s.slim = !s.slim; },
  }[b.dataset.do];
  if (act) { act(); return render(); }
  ({
    drawer: () => { drawer(); $("drawer").showModal(); }, palette, close: () => b.closest("dialog").close(), pick: () => pick(+n),
    soon: () => { $("drawer").close(); toast("Cet écran n’est pas dans la maquette."); },
    theme: () => { const dark = root.dataset.theme ? root.dataset.theme === "dark" : matchMedia("(prefers-color-scheme: dark)").matches; root.dataset.theme = dark ? "light" : "dark"; },
    "pre-len": () => { const p = s.presets[i]; p.d = Math.min(120, Math.max(5, p.d + +n)); drawer(); document.querySelector(`#drawer [data-do="pre-len"][data-i="${i}"][data-n="${n}"]`).focus(); },
    "pre-add": () => { const p = s.presets[i]; s.tasks.push({ id: Date.now(), t: p.t, c: p.c, d: p.d, today: true, steps: p.steps.map((x) => [x, false]) }); $("drawer").close(); toast("Ajouté à aujourd’hui."); render(); },
  })[b.dataset.do]?.();
});
document.addEventListener("change", (e) => { if (e.target.name === "energy") { s.energy = e.target.value; render(); } });
document.addEventListener("input", (e) => { if (e.target.id === "q") { sel = 0; search(e.target.value); } });
document.addEventListener("toggle", (e) => { const k = e.target.dataset?.key; if (k) s.open[e.target.open ? "add" : "delete"](k); }, true);
document.addEventListener("keydown", (e) => {
  if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "k") { e.preventDefault(); return palette(); }
  if (e.target.id !== "q") return;
  if (e.key === "Enter") { e.preventDefault(); pick(sel); }
  const d = { ArrowDown: 1, ArrowUp: -1 }[e.key];
  if (d) { e.preventDefault(); sel = (sel + d + results.length) % results.length; search(e.target.value); $(`o${sel}`).scrollIntoView({ block: "nearest" }); }
});
addEventListener("hashchange", () => { s.view = VIEWS[location.hash.slice(1)] ? location.hash.slice(1) : "todo"; render(); scrollTo(0, 0); });
if (VIEWS[location.hash.slice(1)]) s.view = location.hash.slice(1);
render();
if (q.has("drawer")) { drawer(); $("drawer").showModal(); }
if (q.has("palette")) palette();
