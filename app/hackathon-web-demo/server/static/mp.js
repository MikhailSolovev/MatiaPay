// MatiaPay demo app: charge by face, transactions, people and the guided selfie enrolment.
"use strict";
const $ = (s) => document.querySelector(s);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const euro = (c) => "€" + (c / 100).toLocaleString("en-IE", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const el = (tag, cls, text) => { const e = document.createElement(tag); if (cls) e.className = cls; if (text !== undefined) e.textContent = text; return e; };
const POSE = { front: "Front", left: "Turned to one side", right: "Turned to the other side" };

async function api(path, opts = {}) {
  if (opts.json !== undefined) { opts.method = opts.method || "POST"; opts.headers = { "Content-Type": "application/json" }; opts.body = JSON.stringify(opts.json); }
  const r = await fetch(path, opts);
  if (r.status === 401) { location.href = "/login"; throw new Error("Sign in again"); }
  const d = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(d.detail || "Something went wrong (" + r.status + ")");
  return d;
}

// ---------------------------------------------------------------- icons (line icons, as in the design)
const ICON = {
  face: "M4 8V6a2 2 0 0 1 2-2h2M16 4h2a2 2 0 0 1 2 2v2M20 16v2a2 2 0 0 1-2 2h-2M8 20H6a2 2 0 0 1-2-2v-2M9 9.5V11M15 9.5V11M12 9.5V13h-1M9 15.5c1.8 1.6 4.2 1.6 6 0",
  store: "M4 9l1-5h14l1 5M4 9v1.5a2.67 2.67 0 0 0 5.33 0 2.67 2.67 0 0 0 5.34 0 2.67 2.67 0 0 0 5.33 0V9M5 13.5V20h14v-6.5M10 20v-4h4v4",
  list: "M9 7h11M9 12h11M9 17h11M4.5 7h.01M4.5 12h.01M4.5 17h.01",
  people: "M9 11a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7zM2.5 20c.6-3.4 3.2-5.5 6.5-5.5s5.9 2.1 6.5 5.5M16 4.3a3.5 3.5 0 0 1 0 6.4M18 14.9c1.9.8 3.1 2.6 3.5 5.1",
  camera: "M4 8h3l1.5-2.5h7L17 8h3a1 1 0 0 1 1 1v9a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V9a1 1 0 0 1 1-1zM12 16.6a3.2 3.2 0 1 0 0-6.4 3.2 3.2 0 0 0 0 6.4z",
  plus: "M12 5v14M5 12h14", x: "M6 6l12 12M18 6L6 18", back: "M15 5l-7 7 7 7", chev: "M9 5l7 7-7 7", check: "M5 12.5l4.5 4.5L19 7.5",
  question: "M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM9.5 9.5a2.5 2.5 0 1 1 3.6 2.2c-.7.4-1.1 1-1.1 1.8M12 16.6h.01",
  card: "M4 6h16a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1zM3 10h18M7 14.5h3",
  lock: "M7 11V8a5 5 0 0 1 10 0v3M6 11h12a1 1 0 0 1 1 1v7a1 1 0 0 1-1 1H6a1 1 0 0 1-1-1v-7a1 1 0 0 1 1-1z",
  turn: "M4 12h16M8 8l-4 4 4 4M16 8l4 4-4 4",
  turnphone: "M9.5 7h5a1 1 0 0 1 1 1v8a1 1 0 0 1-1 1h-5a1 1 0 0 1-1-1V8a1 1 0 0 1 1-1zM20 11a8 8 0 0 0-14-4.5M6 3.5v3h3M4 13a8 8 0 0 0 14 4.5M18 20.500v-3h-3",
  trash: "M5 7h14M10 7V5h4v2M7 7l1 12h8l1-12M10 11v5M14 11v5",
  del: "M9 5h10a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H9l-6-7 6-7zM12 10l4 4M16 10l-4 4",
};
function icon(name, size = 22, sw = 1.9) {
  return `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${sw}" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="${ICON[name]}"/></svg>`;
}
document.querySelectorAll("[data-icon]").forEach((e) => { e.innerHTML = icon(e.dataset.icon, +e.dataset.size || 22, +e.dataset.size > 60 ? 1.5 : 1.9); });
const SIL = '<svg class="sil" viewBox="0 0 300 400" preserveAspectRatio="xMidYMid slice" aria-hidden="true"><defs><linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#B9BCC0"/><stop offset="1" stop-color="#6E7277"/></linearGradient></defs><circle cx="150" cy="170" r="72" fill="url(#g)"/><path d="M30 420c0-90 54-150 120-150s120 60 120 150z" fill="url(#g)"/></svg>';
// a small drawn head for a stored angle: a drawing, never the person's picture
function headGlyph(pose, yaw) {
  const s = pose ? Math.max(-8, Math.min(8, (yaw || (pose === "left" ? -0.25 : pose === "right" ? 0.25 : 0)) * 24)) : 0;
  return pose
    ? `<svg class="head3" viewBox="0 0 40 40" aria-hidden="true"><circle cx="20" cy="20" r="17" fill="#FFE3D6"/><circle cx="${14 + s}" cy="17" r="2.2" fill="#121416"/><circle cx="${26 + s}" cy="17" r="2.2" fill="#121416"/><path d="M${20 + s * 1.5} 19v6" stroke="#121416" stroke-width="2" stroke-linecap="round"/></svg>`
    : `<svg class="head3" viewBox="0 0 40 40" aria-hidden="true"><circle cx="20" cy="20" r="16" fill="#ECEFF4" stroke="#62666B" stroke-width="1.5" stroke-dasharray="4 3"/></svg>`;
}

// ---------------------------------------------------------------- sound
let audioCtx = null;
function unlockSound() { try { audioCtx = audioCtx || new (window.AudioContext || window.webkitAudioContext)(); audioCtx.resume(); } catch (e) {} }
function chime(kind) {
  try {
    unlockSound();
    const notes = kind === "approved" ? [[880, 0, 0.12], [1318, 0.13, 0.26]] : kind === "tick" ? [[1175, 0, 0.09]] : [[220, 0, 0.18], [196, 0.2, 0.3]];
    notes.forEach(([f, at, len]) => {
      const o = audioCtx.createOscillator(), g = audioCtx.createGain();
      o.type = kind === "declined" ? "square" : "sine"; o.frequency.value = f;
      g.gain.setValueAtTime(0.0001, audioCtx.currentTime + at);
      g.gain.exponentialRampToValueAtTime(kind === "declined" ? 0.12 : 0.25, audioCtx.currentTime + at + 0.02);
      g.gain.exponentialRampToValueAtTime(0.0001, audioCtx.currentTime + at + len);
      o.connect(g).connect(audioCtx.destination); o.start(audioCtx.currentTime + at); o.stop(audioCtx.currentTime + at + len + 0.03);
    });
  } catch (e) {}
}

// ---------------------------------------------------------------- camera
const Cam = {
  src: "device", stream: null, wants: new Set(), seq: -1, st: null, lastFrame: 0, oval: null, error: "",
  video: Object.assign(document.createElement("video"), { muted: true, playsInline: true }),
  img: Object.assign(document.createElement("img"), { alt: "" }),
  canvas: document.createElement("canvas"),
  init() {
    try { this.src = localStorage.getItem("matiapay-src") || localStorage.getItem("facepay-src") || "device"; } catch (e) {}
    this.video.setAttribute("playsinline", ""); this.poll();
  },
  attach(oval) {
    this.oval = oval;
    if (!oval.querySelector(".sil")) oval.insertAdjacentHTML("afterbegin", SIL);
    oval.append(this.img, this.video); this.paint();
  },
  want(key, on) { on ? this.wants.add(key) : this.wants.delete(key); this.sync(); },
  async sync() {
    const need = this.wants.size > 0;
    if (need && this.src !== "device" && !this.stream) await this.start();
    if ((!need || this.src === "device") && this.stream) this.stop();
    this.paint();
  },
  async setSrc(v) {
    this.src = v; this.error = "";
    try { localStorage.setItem("matiapay-src", v); } catch (e) {}
    this.stop(); await this.sync();
  },
  async start() {
    try {
      const v = this.src;
      const video = v.startsWith("cam:") ? { deviceId: { exact: v.slice(4) }, width: { ideal: 640 } } : { facingMode: "user", width: { ideal: 640 } };
      this.stream = await navigator.mediaDevices.getUserMedia({ video, audio: false });
      this.video.srcObject = this.stream; await this.video.play(); this.error = ""; this.frames();
    } catch (e) {
      this.stream = null; this.error = "This browser did not allow the camera.";
    }
  },
  stop() { if (this.stream) { this.stream.getTracks().forEach((t) => t.stop()); this.stream = null; this.video.srcObject = null; } },
  async frames() {
    const mine = this.stream;
    while (this.stream === mine && mine) {
      const v = this.video;
      if (v.videoWidth && !document.hidden) {
        const w = Math.min(640, v.videoWidth), h = Math.round(v.videoHeight * w / v.videoWidth);
        this.canvas.width = w; this.canvas.height = h; this.canvas.getContext("2d").drawImage(v, 0, 0, w, h);
        const blob = await new Promise((res) => this.canvas.toBlob(res, "image/jpeg", 0.82));
        try { const st = await api("/api/frame", { method: "POST", body: blob }); this.lastFrame = Date.now(); this.handle(st); } catch (e) {}
      }
      await sleep(140);
    }
  },
  async poll() {
    for (;;) {
      const waiting = this.st && this.st.payment && this.st.payment.status === "waiting";
      if (!document.hidden && !(this.stream && Date.now() - this.lastFrame < 1200)) {
        try { this.handle(await api("/api/state?watch=" + (this.wants.size ? 1 : 0))); } catch (e) {}
      }
      await sleep(this.wants.size || waiting ? 350 : 1500);
    }
  },
  fresh() { return !!(this.st && this.st.frame_age !== null && this.st.frame_age < 3); },
  paint() {
    const live = !!this.stream;
    this.video.classList.toggle("hide", !live);
    const showImg = !live && this.fresh() && this.wants.size > 0;
    if (showImg && this.st.frame_seq !== this.seq) { this.seq = this.st.frame_seq; this.img.src = "/api/frame/" + this.seq + ".jpg"; }
    this.img.classList.toggle("hide", !showImg);
  },
  handle(st) { this.st = st; this.paint(); onState(st); },
  online() { return !!this.stream || !!(this.st && this.st.device_online); },
};

// ---------------------------------------------------------------- screens, tabs, overlays
const show = (id, on) => $(id).classList.toggle("on", on);
function tab(name) {
  ["charge", "tx", "people"].forEach((t) => { show("#s-" + t, t === name); document.querySelector(`.tab[data-tab="${t}"]`).classList.toggle("on", t === name); });
  if (name === "tx") loadTx();
  if (name === "people") loadPeople();
  try { history.replaceState(null, "", "#" + name); } catch (e) {}
}
$("#tabbar").addEventListener("click", (e) => { const b = e.target.closest(".tab"); if (b) tab(b.dataset.tab); });

// ---------------------------------------------------------------- charge: amount entry
let amt = "";
const cents = () => Math.round(parseFloat(amt || "0") * 100) || 0;
function paintAmount() {
  const dot = amt.indexOf("."), whole = Number(dot < 0 ? amt || "0" : amt.slice(0, dot)).toLocaleString("en-IE");
  const txt = "\u20ac" + (amt === "" ? "0.00" : dot < 0 ? whole + ".00" : whole + "." + amt.slice(dot + 1).padEnd(2, "0"));
  $("#amount").textContent = txt; $("#amount").classList.toggle("long", txt.length > 7);
  $("#charge-t").textContent = "Charge " + euro(cents()); $("#charge").disabled = cents() <= 0;
}
function press(k) {
  if (k === "del") amt = amt.slice(0, -1);
  else if (k === ".") { if (!amt.includes(".")) amt = (amt || "0") + "."; }
  else {
    if (amt.includes(".")) { if (amt.length - amt.indexOf(".") > 2) return; }
    else if (amt.replace(/^0+/, "").length >= 4) return;
    amt = amt === "0" ? k : amt + k;
  }
  paintAmount();
}
(function keys() {
  const box = $("#keys");
  ["1", "2", "3", "4", "5", "6", "7", "8", "9", ".", "0", "del"].forEach((k) => {
    const b = el("button", "key " + (k === "." || k === "del" ? "plain" : "glass"));
    if (k === "del") { b.innerHTML = icon("del", 30, 1.8); b.setAttribute("aria-label", "Delete"); } else b.textContent = k === "." ? "•" : k;
    if (k === ".") b.setAttribute("aria-label", "Decimal point");
    b.addEventListener("click", () => press(k)); box.append(b);
  });
})();
document.addEventListener("keydown", (e) => {
  if (!$("#s-charge").classList.contains("on") || document.querySelector(".over.on,.scrim.on") || e.target.tagName === "INPUT") return;
  if (/^[0-9]$/.test(e.key)) press(e.key); else if (e.key === "." || e.key === ",") press("."); else if (e.key === "Backspace") press("del"); else if (e.key === "Enter" && cents() > 0) startCharge();
});
let lastCharge = null;
async function startCharge(again) {
  unlockSound();
  const body = again && lastCharge ? lastCharge : { amount: cents() / 100, note: $("#note").value };
  lastCharge = body;
  try { pay.stage = null; pay.since = Date.now(); Cam.handle(await api("/api/charge", { json: body })); }
  catch (e) { const d = $("#demo-line"); d.textContent = e.message.replace(/^amount/, "The amount"); d.classList.add("err"); setTimeout(() => { d.textContent = "Demo: no real money moves"; d.classList.remove("err"); }, 3500); }
}
$("#charge").addEventListener("click", () => startCharge(false));

// ---------------------------------------------------------------- pay flow (popup, camera check, paid, failed)
const pay = { stage: null, handled: null, since: 0, first: true, lastEvent: null, timer: null };
function hidePay() { show("#p-turn", false); show("#o-pay", false); Cam.want("pay", false); pay.stage = null; }
async function clearPayment() { try { Cam.handle(await api("/api/clear", { method: "POST" })); } catch (e) {} }
$("#turn-cancel").addEventListener("click", async () => Cam.handle(await api("/api/cancel", { method: "POST" })));
$("#pay-x").addEventListener("click", async () => Cam.handle(await api("/api/cancel", { method: "POST" })));
$("#turn-cam").addEventListener("click", () => camSheet());
$("#fail-again").addEventListener("click", async () => { show("#o-fail", false); await startCharge(true); });
$("#fail-new").addEventListener("click", () => { show("#o-fail", false); newSale(); });
$("#o-paid").addEventListener("click", () => closePaid());
function newSale() { amt = ""; $("#note").value = ""; paintAmount(); clearPayment(); }
function closePaid() { clearTimeout(pay.timer); show("#o-paid", false); newSale(); }

function onPayState(st) {
  const p = st.payment;
  if (pay.first) {
    pay.first = false; pay.lastEvent = st.event ? st.event.id : null;
    if (p && p.status !== "waiting") { pay.handled = p.id; clearPayment(); return; }
  }
  if (st.event && st.event.id !== pay.lastEvent) { pay.lastEvent = st.event.id; chime(st.event.kind); loadTx(); }
  if (!p) { if (pay.stage) hidePay(); return; }
  if (p.status === "waiting") {
    if (!pay.stage) { pay.stage = "popup"; pay.since = pay.since || Date.now(); Cam.want("pay", true); Cam.attach($("#pay-oval")); }
    const seen = Cam.fresh() && st.view.face;
    if (pay.stage === "popup" && seen && Date.now() - pay.since > 900) pay.stage = "cam";
    show("#p-turn", pay.stage === "popup"); show("#o-pay", pay.stage === "cam");
    const off = !Cam.online();
    $("#turn-t").textContent = off ? "The camera is offline" : "Ask your customer to look at the camera";
    $("#turn-d").textContent = Cam.error || (off ? "Switch on the M5 camera, or choose the camera on this screen." : "This closes by itself when the camera sees a face.");
    $("#pay-amount").textContent = "Pay " + euro(p.amount_cents); $("#pay-to").textContent = "to " + st.merchant;
    const v = Cam.fresh() ? st.view : { face: false, close: false, known: false };
    document.querySelectorAll("#pay-check li").forEach((li) => {
      const ok = !!v[li.dataset.k]; li.classList.toggle("ok", ok);
      li.firstElementChild.innerHTML = ok ? icon("check", 22, 2.6) : "";
    });
    $("#pay-oval").className = "oval" + (v.known ? " match" : v.face ? " found" : "");
    $("#pay-title").textContent = !v.face ? "Look at the camera" : !v.close ? "Come a little closer" : v.known ? "Hold still" : "We don't know this face yet";
    $("#pay-foot").textContent = "Not paying by face? Ask the cashier for another way. " + p.seconds_left + " s left.";
    return;
  }
  if (pay.handled === p.id) return;
  pay.handled = p.id; hidePay();
  if (p.status === "approved") {
    $("#paid-t").textContent = "Paid " + euro(p.amount_cents);
    $("#paid-n").textContent = "Thank you, " + (p.name || "").split(" ")[0];
    $("#paid-b").textContent = "New balance " + euro(p.balance_cents) + ". Demo payment, no real money.";
    const bar = $("#paid-bar"); bar.classList.remove("run"); void bar.offsetWidth; bar.classList.add("run");
    show("#o-paid", true); clearTimeout(pay.timer); pay.timer = setTimeout(closePaid, 6000);
  } else if ((p.detail || "").startsWith("Cancelled")) {
    clearPayment();
  } else {
    const low = p.detail === "Insufficient funds";
    $("#fail-t").textContent = low ? "Not enough balance" : "We couldn't confirm it's you";
    $("#fail-d").textContent = low ? (p.name || "").split(" ")[0] + " has " + euro(p.balance_cents) + ". No money was taken." : "No money was taken.";
    show("#o-fail", true);
  }
}

// ---------------------------------------------------------------- transactions
async function loadTx() {
  let d; try { d = await api("/api/transactions"); } catch (e) { return; }
  $("#today").textContent = euro(d.today_cents); $("#tx-total").textContent = euro(d.today_cents);
  $("#tx-count").textContent = d.today_count + (d.today_count === 1 ? " payment" : " payments");
  const box = $("#tx-list"); box.replaceChildren();
  if (!d.rows.length) { box.append(el("div", "empty", "No payments yet.")); return; }
  d.rows.forEach((r) => {
    const row = el("div", "row"), ok = r.status === "approved";
    const mid = el("div", "grow"); const cancelled = (r.detail || "").startsWith("Cancelled"); mid.append(el("b", "", r.name || (cancelled ? "Cancelled" : "Not recognised")));
    mid.append(el("small", "", ok ? (r.item || "Purchase") : cancelled ? "At the till" : r.detail));
    const a = el("span", "amt", euro(r.amount_cents)); if (!ok) a.style.color = "var(--ink2)";
    row.append(el("span", "time", new Date(r.ts * 1000).toLocaleTimeString("en-GB", { hour: "2-digit", minute: "2-digit" })), mid, el("span", "chip " + (ok ? "paid" : cancelled ? "soft" : "declined"), ok ? "Paid" : cancelled ? "Cancelled" : "Declined"), a);
    box.append(row);
  });
}

// ---------------------------------------------------------------- people
let people = [];
async function loadPeople() {
  try { people = await api("/api/customers"); } catch (e) { return; }
  const box = $("#people-list"); box.replaceChildren();
  if (!people.length) {
    const c = el("div", "card empty"); c.append(el("p", "", "Nobody is enrolled yet."));
    const b = el("button", "btn", "Enrol the first person"); b.addEventListener("click", () => Enrol.welcome()); c.append(b); box.append(c); return;
  }
  const card = el("div", "card");
  people.forEach((p) => {
    const row = el("button", "row"); const done = 3 - p.missing.length; const full = done === 3 || p.templates >= 3;
    const tile = el("span", "tile"); tile.innerHTML = icon("face", 22);
    const mid = el("span", "grow"); mid.append(el("b", "", p.name), el("small", "", euro(p.balance_cents) + " demo balance"));
    const ch = el("span", ""); ch.style.color = "var(--ink2)"; ch.innerHTML = icon("chev", 18);
    row.append(tile, mid, el("span", "chip " + (p.templates === 0 ? "declined" : full ? "paid" : "warn"), p.templates === 0 ? "No face data" : full ? p.templates + " angles" : done + " of 3 angles"), ch);
    row.addEventListener("click", () => personSheet(p.id)); card.append(row);
  });
  box.append(card);
}
async function personSheet(id) {
  const p = people.find((x) => x.id === id); if (!p) return;
  const st = await api(`/api/customers/${id}/faces`);
  const sh = $("#person-sheet"); sh.replaceChildren(el("div", "grab"));
  sh.append(el("h3", "", p.name));
  const sub = el("p", "sub", euro(p.balance_cents) + " demo balance"); sub.style.margin = "2px 4px 0"; sh.append(sub);
  sh.append(el("div", "label", "What is stored"));
  const card = el("div", "card"); card.style.marginTop = "0";
  if (!st.templates.length) card.append(el("div", "empty", "No face data. This person cannot pay by face."));
  st.templates.forEach((t, i) => {
    const row = el("div", "row"); row.insertAdjacentHTML("beforeend", headGlyph(t.pose, t.yaw));
    const mid = el("span", "grow");
    const sideNo = t.pose && t.pose !== "front" ? st.templates.slice(0, i).filter((x) => x.pose && x.pose !== "front" && x.pose !== t.pose).length : 0;
    mid.append(el("b", "", !t.pose ? "Angle " + (i + 1) : t.pose === "front" ? "Front" : sideNo ? "Turned to the other side" : "Turned to one side"), el("small", "", "128 numbers, saved " + new Date(t.created * 1000).toLocaleString("en-GB", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }) + (t.source ? (t.source === "device" ? ", M5 camera" : ", browser camera") : "")));
    const del = el("button", "round"); del.style.cssText = "background:none;color:var(--bad)"; del.innerHTML = icon("trash", 20); del.setAttribute("aria-label", "Delete this angle");
    del.addEventListener("click", async () => { if (!confirm("Delete this angle?")) return; await api("/api/faces/" + t.id, { method: "DELETE" }); await loadPeople(); personSheet(id); });
    row.append(mid, del); card.append(row);
  });
  sh.append(card);
  const note = el("p", "foot", "Each angle is a template of 128 numbers worked out from the face. No photo is kept, so the heads here are drawings. Recommended: 3 angles (front and both sides). More than 5 adds little; 8 is the most we keep.");
  note.style.cssText = "text-align:left;margin:10px 4px 4px"; sh.append(note);
  if (st.templates.length < st.max) { const b = el("button", "btn", st.missing.length ? "Add the missing angles" : "Add another angle"); b.addEventListener("click", () => { show("#p-person", false); Enrol.begin({ id, name: p.name, balance_cents: p.balance_cents, stored: st }); }); sh.append(b); }
  const t = el("button", "btn second", "Top up €50"); t.addEventListener("click", async () => { await api(`/api/customers/${id}/topup`, { json: { amount: 50 } }); await loadPeople(); personSheet(id); }); sh.append(t);
  const d = el("button", "link red", "Delete my face data"); d.addEventListener("click", async () => { if (!confirm("Delete " + p.name + " and all their face data?")) return; await api(`/api/customers/${id}`, { method: "DELETE" }); show("#p-person", false); loadPeople(); }); sh.append(d);
  show("#p-person", true);
}
document.querySelectorAll(".scrim.bottom").forEach((s) => s.addEventListener("click", (e) => { if (e.target === s) show("#" + s.id, false); }));
$("#add-person").addEventListener("click", () => Enrol.welcome());

// ---------------------------------------------------------------- camera sheet
async function camSheet() {
  const sh = $("#cam-sheet"); sh.replaceChildren(el("div", "grab")); sh.append(el("h3", "", "Camera"));
  const card = el("div", "card");
  const opts = [["device", "M5 camera (Wi-Fi)", Cam.st && Cam.st.device_online ? "Online" : "Offline"], ["browser", "Camera on this screen", "Front camera of this phone or laptop"]];
  try { (await navigator.mediaDevices.enumerateDevices()).filter((d) => d.kind === "videoinput" && d.label).forEach((d) => opts.push(["cam:" + d.deviceId, d.label.replace(/\s*\([0-9a-f]{4}:[0-9a-f]{4}\)/i, ""), "Camera plugged into this screen"])); } catch (e) {}
  opts.forEach(([v, name, sub]) => {
    const row = el("button", "row" + (Cam.src === v ? " sel" : "")); const mid = el("span", "grow"); mid.append(el("b", "", name), el("small", "", sub));
    row.append(mid, el("span", "radio")); row.addEventListener("click", async () => { await Cam.setSrc(v); camSheet(); }); card.append(row);
  });
  sh.append(card);
  if (Cam.error) { const m = el("p", "msg", Cam.error); sh.append(m); }
  const a = el("button", "btn second", "Set up the M5 camera"); a.addEventListener("click", () => { location.href = "/device"; }); sh.append(a);
  const c = el("button", "link", "Done"); c.addEventListener("click", () => show("#p-cam", false)); sh.append(c);
  show("#p-cam", true);
}
document.querySelectorAll("[data-camsheet]").forEach((b) => b.addEventListener("click", camSheet));
$("#cam-open-2").addEventListener("click", camSheet);

// ---------------------------------------------------------------- enrolment: welcome, consent, selfie with head turns, ready
const Enrol = {
  person: null, form: null, steps: [], i: 0, have: new Set(), stable: 0, busy: false, since: 0, active: false,
  welcome() { show("#o-welcome", true); },
  begin(existing) {
    this.person = existing || null; this.have = new Set(existing ? existing.stored.templates.map((t) => t.pose).filter(Boolean) : []);
    if (existing) {
      const miss = existing.stored.missing; this.steps = [];
      if (miss.includes("front")) this.steps.push("front");
      miss.filter((m) => m !== "front").forEach(() => this.steps.push("side"));
      if (!this.steps.length) this.steps = ["any"];
    } else this.steps = ["front", "side", "side"];
    this.i = 0; this.stable = 0; this.busy = false; this.active = true; this.since = Date.now();
    $("#selfie-dots").replaceChildren(...this.steps.map(() => el("i")));
    ["#o-welcome", "#o-consent"].forEach((o) => show(o, false));
    show("#o-selfie", true); Cam.attach($("#selfie-oval")); Cam.want("selfie", true); this.paint();
  },
  text() {
    const s = this.steps[this.i], sidesDone = this.steps.slice(0, this.i).filter((x) => x === "side").length + [...this.have].filter((p) => p !== "front").length;
    if (s === "front") return "Look straight at the camera";
    if (s === "any") return "Hold a new angle and keep still";
    return sidesDone ? "Now slowly turn to the other side" : "Slowly turn your head to one side";
  },
  paint(err) {
    const ins = $("#selfie-instr"); ins.classList.toggle("err", !!err);
    ins.innerHTML = ""; if (!err && this.steps[this.i] === "side") ins.insertAdjacentHTML("beforeend", icon("turn", 20, 2.2));
    ins.append(document.createTextNode(err || this.text()));
    $("#selfie-arc").style.strokeDashoffset = String(100 - (this.i / this.steps.length) * 100);
    [...$("#selfie-dots").children].forEach((d, k) => { d.className = k < this.i ? "done" : k === this.i ? "on" : ""; });
  },
  onState(st) {
    if (!this.active) return;
    const v = Cam.fresh() ? st.view : { face: false, close: false, pose: null };
    $("#selfie-oval").className = "oval" + (v.face ? " found" : "");
    const off = !Cam.online();
    $("#selfie-hint").textContent = Cam.error || (off ? "The camera is offline. Tap the camera button to choose one." : !v.face ? "No face in view yet" : v.many ? "Only one person in the picture, please" : !v.close ? "Come a little closer" : "");
    $("#selfie-now").classList.toggle("hide", !(v.close && Date.now() - this.since > 9000) || this.busy);
    if (this.busy) return;
    const s = this.steps[this.i];
    const ok = v.pose && !v.many && (s === "any" || (s === "front" ? v.pose === "front" : v.pose !== "front" && !this.have.has(v.pose)));
    this.stable = ok ? this.stable + 1 : 0;
    if (this.stable >= 2) this.capture();
  },
  async capture() {
    this.busy = true; this.stable = 0;
    try {
      const body = this.person ? { customer_id: this.person.id } : { name: this.form.name, balance: this.form.balance, consent: true };
      const r = await api("/api/enroll", { json: body });
      this.person = { id: r.customer_id, name: r.name, balance_cents: this.person ? this.person.balance_cents : Math.round(this.form.balance * 100), stored: r.stored };
      this.have = new Set(r.stored.templates.map((t) => t.pose).filter(Boolean));
      chime("tick"); this.i += 1; this.since = Date.now(); this.paint();
      if (this.i >= this.steps.length) { await sleep(650); return this.finish(); }
      await sleep(700);
    } catch (e) { this.paint(e.message); await sleep(2600); this.paint(); }
    this.busy = false;
  },
  finish() {
    this.close(false);
    $("#ready-name").textContent = this.person.name; $("#ready-bal").textContent = euro(this.person.balance_cents);
    const n = this.person.stored.templates.length; $("#ready-n").textContent = n + (n >= 3 ? ", all recommended angles" : " of 3 recommended");
    show("#o-ready", true); chime("approved"); loadPeople();
  },
  close(goPeople = true) {
    this.active = false; this.busy = false; Cam.want("selfie", false); show("#o-selfie", false);
    if (goPeople) { tab("people"); }
  },
};
$("#welcome-go").addEventListener("click", () => { show("#o-welcome", false); show("#o-consent", true); setTimeout(() => $("#en-name").focus(), 300); });
document.querySelectorAll("[data-close]").forEach((b) => b.addEventListener("click", () => show("#" + b.closest(".over").id, false)));
$("#consent-back").addEventListener("click", () => { show("#o-consent", false); show("#o-welcome", true); });
function consentReady() { $("#consent-go").disabled = !($("#consent-t").getAttribute("aria-checked") === "true" && $("#en-name").value.trim()); }
$("#consent-t").addEventListener("click", () => { const t = $("#consent-t"); t.setAttribute("aria-checked", t.getAttribute("aria-checked") === "true" ? "false" : "true"); consentReady(); });
$("#en-name").addEventListener("input", consentReady);
$("#consent-go").addEventListener("click", () => { unlockSound(); Enrol.form = { name: $("#en-name").value.trim(), balance: parseFloat($("#en-bal").value) || 0 }; Enrol.begin(null); });
$("#selfie-x").addEventListener("click", () => Enrol.close());
$("#selfie-now").addEventListener("click", () => Enrol.capture());
$("#ready-done").addEventListener("click", () => { show("#o-ready", false); $("#en-name").value = ""; $("#consent-t").setAttribute("aria-checked", "false"); consentReady(); tab("people"); });

// ---------------------------------------------------------------- start
function onState(st) {
  $("#merchant").textContent = st.merchant;
  onPayState(st); Enrol.onState(st);
}
paintAmount(); loadTx();
const start = (location.hash || "").slice(1); if (["tx", "people"].includes(start)) tab(start);
Cam.init();
