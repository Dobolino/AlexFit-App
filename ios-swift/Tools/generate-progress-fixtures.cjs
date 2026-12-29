/* Lässt die echte Web-App erfundene Cardio-Einheiten, Messungen und Auswertungen verarbeiten.
 *   TZ=Europe/Zurich node ios-swift/Tools/generate-progress-fixtures.cjs */
"use strict";
const fs = require("node:fs"), path = require("node:path");
const root = path.resolve(__dirname, "../..");
const jsdom = require("jsdom"), Original = jsdom.JSDOM;
let today = "2027-01-04";
require.cache[require.resolve("jsdom")].exports = { ...jsdom, JSDOM: class extends Original {
  constructor(...a) { super(...a); require("node:vm").runInContext(`(()=>{const R=Date,t=new R("${today}T10:00:00").getTime();globalThis.Date=class extends R{constructor(...a){if(a.length)super(...a);else super(t);}static now(){return t;}};})()`, this.getInternalVMContext()); }
} };
const { boot } = require(path.join(root, "tests/helpers.cjs"));

let seed = 815;
const rnd = () => { seed = (seed + 0x6d2b79f5) | 0; let t = Math.imul(seed ^ (seed >>> 15), 1 | seed); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
const int = (a, b) => a + Math.floor(rnd() * (b - a + 1)), pick = (a) => a[int(0, a.length - 1)], chance = (p) => rnd() < p;
const many = (n, f) => Array.from({ length: n }, (_, i) => f(i));
const add = (iso, n) => new Date(Date.parse(iso + "T00:00:00Z") + n * 864e5).toISOString().slice(0, 10);
const byDate = (a, b) => a.date.localeCompare(b.date);
const names = { d1: "Oberkörper A", d4: "Unterkörper A", d2: "Oberkörper B", d3: "Unterkörper B" };
const types = ["walking", "jogging", "cycling", "rowing", "hiit"];
const lifts = [["Goblet Squat", false, "reps"], ["Dumbbell Bench Press", false, "reps"], ["Push-ups (Reebok Deck)", true, "reps"], ["Side Plank", true, "seconds"], ["Eigene Übung", false, "reps"], ["Face Pulls (Resistance Band)", false, "reps"]];

function cardio(date) {
  const type = pick(types), e = { id: "c" + int(1, 1e6), date, type, time: int(300, 6000) / 100, note: pick(["", "Locker"]) };
  if (chance(0.7) && type === "rowing") e.meters = int(10, 80) * 100; else if (chance(0.7) && type !== "hiit" && type !== "rowing") e.dist = int(10, 300) / 10;
  if (chance(0.3)) e.hr = int(100, 170);
  if (chance(0.4)) e.intensity = pick(["easy", "moderate", "hard"]);
  if (chance(0.2)) e.workoutId = "fremd";
  return e;
}
function workout(i, date) {
  const dayId = pick(Object.keys(names)), exercises = many(int(0, 4), (n) => {
    const [name, bw, unit] = lifts[(n + i) % lifts.length], e = { name, sets: many(int(0, 4), () => {
      const s = { weight: chance(0.1) ? "16,5" : bw ? 0 : pick([0, 10, 16, 18, 22.5]), reps: chance(0.08) ? null : int(5, 40) };
      if (unit === "seconds" && chance(0.8)) s.seconds = int(20, 60);
      if (chance(0.5)) s.rpe = pick([7, 8, 9, 0, 12]);
      if (chance(0.2)) s.pr = true;
      if (chance(0.08)) s.done = false;
      if (chance(0.08)) { s.leverageDrop = true; s.drop2reps = int(0, 8); s.drop3reps = "4"; }
      return s; }) };
    if (chance(0.7)) e.bw = bw; if (chance(0.7)) e.unit = unit; if (chance(0.5)) e.plannedSets = 3; if (chance(0.4)) e.muscle = "Brust";
    if (chance(0.5)) e.weightBasis = pick(["perHand", "external", "barbell", "assisted"]);
    return e; });
  const h = { id: "h" + i, date, dayId, phaseId: pick(["p1", "p2"]), name: names[dayId], duration: int(20, 80), sets: exercises.reduce((n, e) => n + e.sets.length, 0) || int(0, 12), exercises };
  if (chance(0.6)) h.prVersion = 1; if (chance(0.6)) h.status = pick(["completed", "partial"]); if (chance(0.4)) h.totalSets = int(1, 12);
  if (chance(0.4)) h.startedAt = date + "T" + pick(["07:15", "18:40"]) + ":00.000Z"; if (chance(0.3)) h.durationSeconds = int(1000, 5000); if (chance(0.3)) h.note = "Gut";
  if (chance(0.1)) h.energyType = "rowing";
  return h;
}
function data() {
  const phase = pick(["p1", "p2", "p3", "p4"]);
  return { af_history: many(int(0, 8), (i) => workout(i, add(today, -int(0, 40)))).sort(byDate), af_cardio: many(int(0, 7), () => cardio(add(today, -int(0, 40)))).sort(byDate),
    af_weights: many(int(0, 14), () => ({ date: add(today, -int(1, 14)), kg: int(700, 760) / 10, note: "", ...(chance(0.3) ? { bf: int(150, 250) / 10 } : {}) })).sort(byDate),
    af_photos: [], af_recovery: [], af_templates: [],
    af_meta: { v: 4, activePhase: phase, programStart: add(today, -10), programEnd: add(today, 12), cycleStart: add(today, -60), defaultRestTime: 120, templateSchedule: {}, streakPaused: false, graceSkipsByMonth: {}, lastBackup: today, namesMigrated: true, coachMigration: true, trainingPlanVersion: "PLAN" },
    af_coach: { version: 1, profile: { goalMode: "recomp" }, blockedExercises: [], painLog: [], weekPlans: [], dailyNutrition: [], recipes: [], cookingPlans: [], planV2Unblocked: true, weightStagesVersion: "custom-2026-10-26",
      measurements: many(int(0, 3), (i) => ({ id: add(today, -i * 5 - 1), date: add(today, -i * 5 - 1), waistCm: int(800, 900) / 10 })).reverse(), checkins: chance(0.5) ? [{ id: "alt", date: add(today, -int(5, 20)) }] : [] } };
}
const swiftVersion = /static let version = "([^"]+)"/.exec(fs.readFileSync(path.join(__dirname, "../AlexFitCore/Sources/AlexFitCore/TrainingPlan.swift"), "utf8"))[1];

const kinds = ["add", "edit", "live", "weight", "waist", "checkin", "log", "stats", "month"];
const cases = many(kinds.length * 9, (i) => {
  today = add("2027-01-04", int(0, 80));
  const kind = kinds[i % kinds.length], input = data(), out = { kind, today, input, args: {} }, args = out.args;
  input.af_meta.trainingPlanVersion = swiftVersion;
  if (["edit"].includes(kind) && !input.af_cardio.length) input.af_cardio = [cardio(add(today, -2))];
  const app = boot(input), doc = app.document;
  app.run("var MELDUNG = null; showConfirm = (m, f) => { f(); }; showToast = (m) => { MELDUNG = m; };");
  const set = (id, v) => { const e = doc.getElementById(id); if (e) e.value = v == null ? "" : String(v); };
  const submit = (sel) => doc.querySelector(sel).dispatchEvent(new app.window.Event("submit", { bubbles: true, cancelable: true }));
  const click = (action) => { const b = doc.createElement("button"); b.dataset.afAction = action; doc.body.append(b); b.dispatchEvent(new app.window.MouseEvent("click", { bubbles: true })); };
  const local = (k) => { const v = app.window.localStorage.getItem(k); return v ? JSON.parse(v) : null; };
  const fields = (p) => { set(p + "time-h", args.h); set(p + "time-m", args.m); set(p + "time-s", args.s); set(p + "dist", args.dist); set(p + "meters", args.meters); set(p + "hr", args.hr); set(p + "note", args.note); set(p + "date", args.date); };
  if (kind === "add" || kind === "edit") {
    const old = kind === "edit" ? pick(input.af_cardio) : null, twin = kind === "add" && input.af_cardio.length && chance(0.3) ? pick(input.af_cardio) : null;
    const type = (old ?? twin)?.type ?? pick(types);
    Object.assign(args, { type, h: int(0, 1), m: int(0, 59), s: int(0, 59), date: add(today, -int(0, 10)), note: pick(["", " Schön "]), hr: chance(0.4) ? int(90, 170) : null, dist: null, meters: null });
    if (chance(0.7)) { if (type === "rowing") args.meters = int(10, 90) * 100; else if (type !== "hiit") args.dist = int(5, 200) / 10; }
    if (chance(0.1)) args.h = args.m = args.s = 0;
    if (twin) { const sec = Math.round(twin.time * 60); Object.assign(args, { h: Math.floor(sec / 3600), m: Math.floor(sec / 60) % 60, s: sec % 60, date: twin.date, dist: twin.dist ?? null, meters: twin.meters ?? null }); }
    app.run("switchTab('cardio')");
    if (kind === "add") { app.run(`setCardioType("${type}")`); fields("cardio-"); args.intensity = pick(["", "easy", "hard"]); set("af-cardio-intensity", args.intensity); app.run("addCardioEntry()"); }
    else { const index = app.run("cardioLog").findIndex((e) => e.id === old.id); args.id = old.id; app.run(`openCardioDetail(${index}); startEditCardio(${index})`); fields("edit-"); app.run(`saveCardioEdit(${index})`); }
    out.after = local("af_cardio") ?? input.af_cardio;
  } else if (kind === "live") {
    const start = Date.parse(today + "T09:00:00"), mode = pick(["free", "intervals"]);
    Object.assign(args, { type: pick(types), mode, start, elapsed: int(1, 4000) * 777, intensity: pick(["", "easy", "moderate", "hard"]), note: pick(["", " Gut "]) });
    app.run(`var UHR = ${start}; AF.cardioSession.setClock(() => UHR); AF.cardioSession.start({ type: "${args.type}", mode: "${mode}", workSeconds: 45, restSeconds: 15, rounds: 12 }); UHR += ${args.elapsed}; AF.cardioSession.finish(); AF.cardioSession.save(${JSON.stringify({ intensity: args.intensity, note: args.note })});`);
    out.after = local("af_cardio").filter((e) => e.source === "live-timer");
  } else if (kind === "weight") {
    Object.assign(args, { date: chance(0.5) ? today : add(today, -20), kg: pick([20, 74.6, 81.25, 300]), bf: chance(0.5) ? int(140, 260) / 10 : null, note: pick(["", " Nüchtern "]) });
    app.run("switchTab('weight')"); set("w-kg-input", args.kg); set("w-date-input", args.date); set("w-note-input", args.note); set("w-bf-input", args.bf); set("w-muscle-input", ""); app.run("addWeightEntry()");
    out.after = local("af_weights") ?? input.af_weights;
  } else if (kind === "waist") {
    Object.assign(args, { date: pick([today, input.af_coach.measurements[0]?.date ?? today]), cm: int(800, 900) / 10 });
    click("checkin"); set("af-waist-date", args.date); set("af-waist", args.cm); submit('form[data-af-form="waist"]');
    out.after = local("af_coach").measurements;
  } else if (kind === "checkin") {
    const C = app.window.AlexFitCore; out.due = C.checkin(input.af_coach, input.af_weights, today).due;
    click("complete-checkin");
    out.after = (local("af_coach") ?? input.af_coach).checkins;
  } else if (kind === "log") {
    out.after = app.run("AFProgressHistory.list()").map(({ key, sequence, sortTime, dateLabel, timeLabel, mode, ...e }) => ({ ...e, sequence, hasTime: !timeLabel.startsWith("Uhrzeit") }));
  } else if (kind === "stats") {
    app.run("switchTab('stats'); switchStatsTab('stats')");
    out.after = { muscles: [...doc.querySelectorAll("#progress-volume p:not(.af-note)")].map((p) => p.textContent), best: [...doc.querySelectorAll("#progress-trends .af-card")].map((c) => [c.querySelector("h3").textContent, c.querySelector("p").textContent]) };
  } else if (kind === "month") {
    args.back = int(0, 1); app.run(`switchTab('calendar'); const n = new Date(); calYear = n.getFullYear(); calMonth = n.getMonth(); for (let i = 0; i < ${args.back}; i++) calNav(-1); renderCalendar()`);
    out.after = [...doc.querySelectorAll("#cal-stats > div")].map((d) => Number(d.firstElementChild.textContent));
  }
  out.message = app.run("MELDUNG");
  if (app.errors.length) throw Error(kind + "\n" + app.errors.join("\n"));
  app.close();
  return JSON.parse(JSON.stringify(out));
});
fs.writeFileSync(path.join(__dirname, "../AlexFitCore/Tests/AlexFitCoreTests/Fixtures/web-progress.json"), JSON.stringify(cases) + "\n");
for (const k of kinds) { const c = cases.filter((x) => x.kind === k); console.log(k, c.length, [...new Set(c.map((x) => String(x.message).slice(0, 50)))], JSON.stringify(c[1].after).slice(0, 330)); }
process.exit(0);
