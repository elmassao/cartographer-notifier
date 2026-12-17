// The deadlines plugin's Atlas page. It runs sandboxed (opaque origin, no network): every read goes through the
// MessagePort the Atlas hands over (protocol v2) to the plugin's own read-only tools `deadlines` and `status`.
// KB text is untrusted: it reaches the DOM only as textContent, never as HTML.
"use strict";

const IT = (navigator.language || "en").toLowerCase().startsWith("it");
const T = IT ? {
  title: "Scadenze", connecting: "Connessione all'Atlas…", show: "Mostra", hideDone: "nascondi completate",
  windows: ["oggi e scadute", "prossimi 7 giorni", "prossimi 14 giorni", "prossimi 30 giorni", "prossimi 90 giorni"],
  overdue: (n) => n + (n === 1 ? " scaduta" : " scadute"), today: (n) => n + " in scadenza oggi", upcoming: (n) => n + " in arrivo",
  none: "Nessuna scadenza", secOverdue: "Scadute", secToday: "In scadenza oggi", secUpcoming: "In arrivo",
  colDue: "Scadenza", colPage: "Pagina", colStatus: "Stato", colMap: "Mappa",
  ago: (n) => n === 1 ? "ieri" : n + " giorni fa", inDays: (n) => n === 1 ? "domani" : "tra " + n + " giorni", isToday: "oggi",
  waiting: "In attesa di: ", later: (n) => n + (n === 1 ? " pagina scade più avanti." : " pagine scadono più avanti."),
  invalid: (n) => n + " valori di review_after non sono date: ", truncated: "Elenco incompleto: una mappa ha più di 1000 pagine.",
  notify: "Notifiche", notFound: "La pagina di stato services/deadlines non è in questa KB: il plugin la scrive nella KB indicata dal setting status_kb.",
  keys: { notify_state: "Stato", last_check: "Ultimo invio", last_result: "Esito", destinations: "Destinazioni", kbs: "KB controllate", schedule: "Orario", options: "Opzioni" },
  status: { "in-progress": "in corso", blocked: "bloccata", open: "da fare", done: "fatta", active: "attiva" },
  failed: "Errore: ", lang: "it-IT",
} : {
  title: "Deadlines", connecting: "Connecting to the Atlas…", show: "Show", hideDone: "hide done",
  windows: ["today and overdue", "next 7 days", "next 14 days", "next 30 days", "next 90 days"],
  overdue: (n) => n + " overdue", today: (n) => n + " due today", upcoming: (n) => n + " upcoming",
  none: "No deadlines", secOverdue: "Overdue", secToday: "Due today", secUpcoming: "Coming up",
  colDue: "Due", colPage: "Page", colStatus: "Status", colMap: "Map",
  ago: (n) => n === 1 ? "yesterday" : n + " days ago", inDays: (n) => n === 1 ? "tomorrow" : "in " + n + " days", isToday: "today",
  waiting: "Waiting on: ", later: (n) => n + (n === 1 ? " page is due later." : " pages are due later."),
  invalid: (n) => n + " review_after values are not dates: ", truncated: "Incomplete list: a map has more than 1000 pages.",
  notify: "Notifications", notFound: "The status page services/deadlines is not in this KB: the plugin writes it in the KB named by the setting status_kb.",
  keys: { notify_state: "State", last_check: "Last send day", last_result: "Last result", destinations: "Destinations", kbs: "KBs scanned", schedule: "Schedule", options: "Options" },
  status: {},
  failed: "Error: ", lang: "en-GB",
};

const $ = (id) => document.getElementById(id);
const el = (tag, cls, text) => {
  const e = document.createElement(tag);
  if (cls) e.className = cls;
  if (text !== undefined) e.textContent = text;
  return e;
};
const TZ = (() => { try { return Intl.DateTimeFormat().resolvedOptions().timeZone || "UTC"; } catch (_) { return "UTC"; } })();

// ---- the port

let port = null, nextId = 1, kb = "";
const pending = new Map();

function call(tool, args) {
  return new Promise((resolve, reject) => {
    if (!port) return reject(new Error("not connected"));
    const id = nextId++;
    pending.set(id, { resolve, reject });
    port.postMessage({ id, tool, args: args || {} });
  });
}

function parse(result) {
  if (typeof result !== "string") return result;
  try { return JSON.parse(result); } catch (_) { return null; }
}

window.addEventListener("message", (e) => {
  const d = e.data;
  if (port || !d || d.type !== "cartographer:init" || d.version !== 2 || !e.ports || !e.ports[0]) return;
  port = e.ports[0];
  kb = String(d.kb || "");
  document.documentElement.dataset.theme = d.theme === "dark" ? "dark" : "light";
  port.onmessage = (m) => {
    const x = m.data || {};
    if (x.type === "cartographer:theme") {
      document.documentElement.dataset.theme = x.theme === "dark" ? "dark" : "light";
      return;
    }
    const p = pending.get(x.id);
    if (!p) return;
    pending.delete(x.id);
    if (x.error) p.reject(new Error(String(x.error.message || "failed")));
    else p.resolve(x.result);
  };
  load();
});

// ---- drawing

function fmtDay(day) {
  const [y, m, d] = day.split("-").map(Number);
  try {
    return new Date(Date.UTC(y, m - 1, d)).toLocaleDateString(T.lang, { weekday: "short", day: "numeric", month: "short", timeZone: "UTC" });
  } catch (_) { return day; }
}
function rel(delta) {
  if (delta === 0) return T.isToday;
  return delta < 0 ? T.ago(-delta) : T.inDays(delta);
}
function section(delta) { return delta < 0 ? "overdue" : delta === 0 ? "today" : "upcoming"; }

function drawChips(items) {
  const c = $("chips");
  c.replaceChildren();
  const n = { overdue: 0, today: 0, upcoming: 0 };
  items.forEach((i) => n[section(i.delta)]++);
  if (!items.length) { c.append(el("span", "chip none", "✓ " + T.none)); return; }
  if (n.overdue) c.append(el("span", "chip overdue", "🔴 " + T.overdue(n.overdue)));
  if (n.today) c.append(el("span", "chip today", "🟠 " + T.today(n.today)));
  if (n.upcoming) c.append(el("span", "chip upcoming", "🔵 " + T.upcoming(n.upcoming)));
}

function drawSections(items) {
  const root = $("sections");
  root.replaceChildren();
  const defs = [["overdue", "🔴", T.secOverdue], ["today", "🟠", T.secToday], ["upcoming", "🔵", T.secUpcoming]];
  for (const [key, icon, label] of defs) {
    const sel = items.filter((i) => section(i.delta) === key);
    if (!sel.length) continue;
    const s = el("section", "sec " + key);
    const h = el("h2");
    h.append(el("span", "", icon), el("span", "", label + " · " + sel.length));
    s.append(h);
    const t = el("table");
    const cols = el("colgroup");
    cols.append(el("col", "c-when"), el("col", "c-page"), el("col", "c-status"), el("col", "c-map hide-sm"));
    t.append(cols);
    const head = el("tr");
    head.append(el("th", "", T.colDue), el("th", "", T.colPage), el("th", "", T.colStatus), el("th", "hide-sm", T.colMap));
    const thead = el("thead");
    thead.append(head);
    t.append(thead);
    const body = el("tbody");
    for (const i of sel) {
      const tr = el("tr");
      const when = el("td", "when");
      when.append(el("div", "", fmtDay(i.day)), el("div", "muted", rel(i.delta)));
      const page = el("td");
      page.append(el("div", "", i.title), el("div", "id", i.id));
      if (i.waiting_on) page.append(el("div", "wait", "⏳ " + T.waiting + i.waiting_on));
      const st = el("td");
      if (i.status) st.append(el("span", "status", T.status[i.status] || i.status));
      const slash = i.id.indexOf("/");
      tr.append(when, page, st, el("td", "hide-sm", slash > 0 ? i.id.slice(0, slash) : ""));
      body.append(tr);
    }
    t.append(body);
    s.append(t);
    root.append(s);
  }
}

function drawFooter(r) {
  const parts = [];
  if (r.later) parts.push(T.later(r.later));
  if (r.invalid_count) parts.push(T.invalid(r.invalid_count) + r.invalid.map((x) => x.id).join(", ") + (r.invalid_count > r.invalid.length ? " …" : ""));
  if (r.truncated) parts.push(T.truncated);
  $("later").textContent = parts.join(" ");
}

function drawStatus(r) {
  const dl = $("notify-body");
  dl.replaceChildren();
  if (!r || !r.found) { dl.append(el("dd", "muted wide", T.notFound)); return; }
  for (const [k, label] of Object.entries(T.keys)) {
    const v = r.fields[k] || "";
    if (!v) continue;
    dl.append(el("dt", "", label));
    const dd = el("dd");
    if (k === "notify_state") dd.append(el("span", "badge " + (["ok", "warn", "info", "error"].includes(v) ? v : "info"), v));
    else if (k === "destinations") v.split("; ").forEach((x) => dd.append(el("div", "", x)));
    else dd.textContent = v;
    dl.append(dd);
  }
}

function showError(where, err) {
  const e = $("error");
  e.hidden = false;
  e.textContent = T.failed + where + ": " + err.message;
}

async function load() {
  $("error").hidden = true;
  const upcoming = Number($("window").value);
  const exclude = $("hide-done").checked ? "done,archived,superseded" : "";
  const [dl, st] = await Promise.allSettled([
    call("due", { timezone: TZ, upcoming_days: upcoming, exclude_statuses: exclude }),
    call("status", {}),
  ]);
  if (dl.status === "fulfilled") {
    const r = parse(dl.value);
    if (r && Array.isArray(r.items)) {
      $("sub").textContent = kb + " · " + fmtDay(r.today) + " · " + r.timezone;
      drawChips(r.items);
      drawSections(r.items);
      drawFooter(r);
    } else showError("deadlines", new Error("unexpected answer"));
  } else showError("deadlines", dl.reason);
  if (st.status === "fulfilled") drawStatus(parse(st.value));
  else drawStatus(null);
}

// ---- static text and controls

document.documentElement.lang = IT ? "it" : "en";
$("h-title").textContent = T.title;
$("sub").textContent = T.connecting;
$("l-window").textContent = T.show;
$("l-hide").textContent = T.hideDone;
$("h-notify").textContent = T.notify;
Array.from($("window").options).forEach((o, i) => { o.textContent = T.windows[i]; });
$("window").addEventListener("change", load);
$("hide-done").addEventListener("change", load);
$("refresh").addEventListener("click", load);

// Protocol v2: the listener is installed, so start the handshake.
window.parent.postMessage({ type: "cartographer:ready", version: 2 }, "*");
