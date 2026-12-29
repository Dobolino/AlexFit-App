/* Lässt die echte Web-App erfundene Wochen planen, Beschwerden erfassen und Vorlagen speichern.
 *   TZ=Europe/Zurich node ios-swift/Tools/generate-planning-fixtures.cjs */
"use strict";
const fs = require("node:fs"), path = require("node:path");
const root = path.resolve(__dirname, "../..");
const jsdom = require("jsdom"), Original = jsdom.JSDOM;
let today = "2027-01-04";
require.cache[require.resolve("jsdom")].exports = { ...jsdom, JSDOM: class extends Original {
  constructor(...a) { super(...a); require("node:vm").runInContext(`(()=>{const R=Date,t=new R("${today}T10:00:00").getTime();globalThis.Date=class extends R{constructor(...a){if(a.length)super(...a);else super(t);}static now(){return t;}};})()`, this.getInternalVMContext()); }
} };
const { boot } = require(path.join(root, "tests/helpers.cjs"));


let seed = 4711;
const rnd = () => { seed = (seed + 0x6d2b79f5) | 0; let t = Math.imul(seed ^ (seed >>> 15), 1 | seed); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
const int = (a, b) => a + Math.floor(rnd() * (b - a + 1)), pick = (a) => a[int(0, a.length - 1)], chance = (p) => rnd() < p;
const many = (n, f) => Array.from({ length: n }, (_, i) => f(i));
const add = (iso, n) => new Date(Date.parse(iso + "T00:00:00Z") + n * 864e5).toISOString().slice(0, 10);
const monday = (iso) => add(iso, -((new Date(iso + "T00:00:00Z").getUTCDay() + 6) % 7));
const names = { d1: "Oberkörper A", d4: "Unterkörper A", d2: "Oberkörper B", d3: "Unterkörper B" };
const types = ["rest", "d1", "d2", "d3", "d4", "d5", "cycling", "walking", "jogging", "rowing"];

function data() {
  const phase = pick(["p1", "p2", "p3", "p4"]);
  const history = many(int(0, 6), (i) => { const dayId = pick(Object.keys(names)); return { id: "h" + i, date: add(today, -int(0, 8)), dayId, phaseId: phase, name: names[dayId], status: "completed", duration: 45,
    exercises: [{ name: "Goblet Squat", bw: false, unit: "reps", targetReps: "8–12", sets: many(2, () => ({ weight: pick([16, 18]), reps: int(8, 12) })) }] }; }).sort((a, b) => a.date.localeCompare(b.date));
  const seen = new Set();
  const weekPlans = many(int(0, 6), () => { const date = add(today, int(-3, 9)), slot = chance(0.3) ? "bike" : "primary"; return { id: date + "-" + slot, date, slot, type: slot === "bike" ? "cycling" : pick(types), minutes: int(2, 9) * 10, ...(slot === "bike" ? { intensity: pick(["easy", "hard"]) } : {}), extra: "bleibt" }; }).filter((p) => !seen.has(p.id) && seen.add(p.id));
  const exercises = [{ name: "Goblet Squat", sets: 3, reps: "8–12" }, { name: "Push-ups (Reebok Deck)", sets: 2, reps: "8–15", bw: true }];
  return { af_history: history, af_weights: [], af_photos: [], af_cardio: many(int(0, 2), () => ({ date: add(today, -int(0, 6)), type: "walking", time: 30 })),
    af_recovery: many(int(0, 2), (i) => ({ date: add(today, -i), sleep: 3, energy: 3, stress: 3, note: "" })).reverse(),
    af_templates: chance(0.6) ? [{ id: "t1", name: "Vorlage eins", dayName: "Oberkörper A", createdAt: "2026-12-01", exercises }, { id: "t2", name: "Vorlage zwei", createdAt: "2026-12-02", exercises: exercises.slice(0, 1) }] : [],
    af_meta: { v: 4, activePhase: phase, programStart: add(today, -10), programEnd: add(today, 12), cycleStart: add(today, -60), defaultRestTime: 120, templateSchedule: chance(0.5) ? { d1: "t1" } : {}, streakPaused: false,
      graceSkipsByMonth: chance(0.4) ? { [today.slice(0, 7)]: [add(today, -1)].filter((d) => d.slice(0, 7) === today.slice(0, 7)) } : {}, sickDays: chance(0.3) ? [add(today, -2)] : undefined, lastBackup: today, namesMigrated: true, coachMigration: true, trainingPlanVersion: "upper-lower-v2-2026-12" },
    af_coach: { version: 1, profile: { bikePerWeek: chance(0.4) ? int(0, 2) : null, sessionMinutes: chance(0.3) ? 55 : null }, blockedExercises: chance(0.4) ? ["Hammer Curls"] : [], painLog: [], measurements: [], weekPlans, checkins: [], weightStagesVersion: "custom-2026-10-26", planV2Unblocked: true } };
}

const kinds = ["week", "move", "reserve", "pain", "skip", "undoSkip", "phase", "sick", "holiday", "resume", "savePlan", "saveTemplate", "schedule", "delete", "load", "recovery"];
const cases = many(kinds.length * 8, (i) => {
  today = add("2027-01-04", int(0, 20));
  const kind = kinds[i % kinds.length], input = data(), out = { kind, today, input, args: {} }, args = out.args;
  if (["schedule", "delete", "load"].includes(kind) && !input.af_templates.length) input.af_templates = [{ id: "t1", name: "Vorlage eins", dayName: "Oberkörper A", createdAt: "2026-12-01", exercises: [{ name: "Goblet Squat", sets: 3, reps: "8–12" }] }];
  if (kind === "resume") Object.assign(input.af_meta, { streakPaused: true, streakFrozenAt: 3, streakPauseReason: "krank", sickStart: add(today, -int(0, 5)) });
  if (kind === "savePlan" || kind === "saveTemplate" || (kind === "pain" && chance(0.5))) {
    const start = Date.parse(today + "T09:00:00");
    input.af_active_session = { dayId: "d1", phaseId: input.af_meta.activePhase, workoutSessionId: "h-lauf", workoutStartedAt: new Date(start).toISOString(), workoutMode: "home", workoutElapsed: 0, timerRunning: true, timerStartTS: start, note: "",
      customDay: { id: "d1", name: names.d1, phaseId: input.af_meta.activePhase, color: "#3B82F6", label: "Tag 1", muscles: [], exercises: [] },
      workoutExercises: [["Dumbbell Bench Press", false], ["Push-ups (Reebok Deck)", true]].map(([name, bw]) => ({ name, bw, sets: 2, reps: "8–12", muscle: "Brust", unit: "reps", weightBasis: bw ? "external" : "perHand", restTimer: 90, note: "Ruhig", setData: many(2, () => ({ weight: "", reps: "", done: false })) })) };
  }
  const app = boot(input), doc = app.document;
  app.run("var MELDUNG = null; showConfirm = (m, f) => { MELDUNG = m; f(); }; showToast = (m) => { MELDUNG = m; }; prompt = () => 'Meine Vorlage';");
  const set = (id, v) => { const e = doc.getElementById(id); if (!e) throw Error(kind + ": " + id); if (e.type === "checkbox") e.checked = v; else e.value = String(v); };
  const submit = (form) => doc.querySelector(`form[data-af-form="${form}"]`).dispatchEvent(new app.window.Event("submit", { bubbles: true, cancelable: true }));
  const act = (a) => app.run(`window.AF.handleAction(${JSON.stringify(a)}, document.createElement("button"))`);
  if (kind === "week") {
    const start = add(monday(today), 7 * int(0, 1));
    app.run(`window.AF.weekStart = "${start}"; window.AF.renderWeek ? window.AF.renderWeek() : renderWeek()`);
    const read = (id) => doc.getElementById(id).value;
    out.form = many(7, (n) => { const d = add(start, n); return { date: d, type: read("af-day-" + d), minutes: Number(read("af-min-" + d)), bike: Number(read("af-bike-" + d)), level: read("af-bikelevel-" + d) }; });
    args.days = out.form.map((d) => chance(0.5) ? d : { ...d, type: pick(types), minutes: int(1, 9) * 10, bike: chance(0.5) ? int(2, 8) * 10 : 0, level: pick(["easy", "moderate", "hard"]) });
    for (const d of args.days) { set("af-day-" + d.date, d.type); set("af-min-" + d.date, d.minutes); set("af-bike-" + d.date, d.bike); set("af-bikelevel-" + d.date, d.level); }
    submit("week");
    const cards = [...doc.querySelectorAll("#screen-coach-week .af-card")]; out.load = cards.at(-1).textContent;
  } else if (kind === "move") {
    Object.assign(args, { from: add(today, int(0, 4)), to: "", all: chance(0.6) }); args.to = add(args.from, int(0, 3));
    act("tools-move"); set("tools-from", args.from); set("tools-to", args.to); set("tools-mode", args.all ? "all" : "one"); submit("move-training");
  } else if (kind === "reserve") {
    Object.assign(args, { date: add(today, int(-1, 8)), type: pick(["rest", "d5", "d1", "d2", "d3", "d4"]) });
    app.run(`window.AF.tools.ensureWeek(window.AlexFitCore.monday("${args.date}"))`); // Der Wochenplan ist in der Web-App vorher immer gefüllt.
    act("tools-saturday"); set("reserve-date", args.date); set("reserve-type", args.type); submit("reserve");
  } else if (kind === "pain") {
    Object.assign(args, { date: add(today, -int(0, 2)), stage: pick(["before", "during", "after", "nextDay"]), exercise: pick(["", "Goblet Squat", "Hammer Curls"]), score: pick([0, 0, 3, 7]), neurological: chance(0.3), note: pick(["", "Zieht links"]) });
    if (input.af_active_session) { app.run("resumeWorkout(); timerRunning = true;"); }
    app.run("document.body.insertAdjacentHTML(\"beforeend\", '<button data-af-action=pain id=zum-check></button>')"); doc.getElementById("zum-check").dispatchEvent(new app.window.MouseEvent("click", { bubbles: true })); set("af-pain-date", args.date); set("af-pain-stage", args.stage); set("af-pain-ex", args.exercise); set("af-pain-score", args.score); set("af-neuro", args.neurological); set("af-pain-note", args.note); submit("pain");
    out.clock = input.af_active_session ? app.run("timerRunning") : null;
  } else if (kind === "skip") { args.date = add(today, int(-3, 1)); app.run(`useGraceSkip("${args.date}")`); }
  else if (kind === "undoSkip") { args.date = add(today, -1); app.run(`undoGraceSkip("${args.date}")`); }
  else if (kind === "phase") { args.phase = pick(["p1", "p2", "p3", "p4"]); app.run(`switchPhase("${args.phase}")`); }
  else if (kind === "sick") { args.date = add(today, -int(0, 4)); out.streak = app.run("computeStreak()"); app.run("showSickStartDialog()"); set("sick-start-date", args.date); app.run("confirmSickStart()"); }
  else if (kind === "holiday") { out.streak = app.run("computeStreak()"); app.run("toggleStreakPause('urlaub')"); }
  else if (kind === "resume") app.run("toggleStreakPause()");
  else if (kind === "savePlan") app.run("persistWorkoutPlanForDay('d1', workoutExercises.map(ex => ({ ...ex, sets: ex.setData.length })), 'Oberkörper A')");
  else if (kind === "saveTemplate") app.run("saveCurrentAsTemplate()");
  else if (kind === "schedule") { args.day = pick(["none", "d1", "d3"]); app.run(`scheduleTemplate("t1", "${args.day}", false)`); }
  else if (kind === "delete") app.run("deleteTemplate('t1')");
  else if (kind === "load") { app.run("loadTemplate('t1')"); }
  else if (kind === "recovery") { Object.assign(args, { sleep: int(1, 5), energy: int(1, 5), stress: int(1, 5), note: pick(["", "Unruhig"]) }); app.run(`saveRecoveryEntry(${args.sleep}, ${args.energy}, ${args.stress}, ${JSON.stringify(args.note)})`); }
  const local = (k) => { const v = app.window.localStorage.getItem(k); return v ? JSON.parse(v) : null; };
  const coach = local("af_coach") ?? input.af_coach, meta = local("af_meta") ?? input.af_meta;
  out.message = app.run("MELDUNG");
  out.after = { meta: Object.fromEntries(["activePhase", "programStart", "programEnd", "templateSchedule", "graceSkipsByMonth", "streakPaused", "streakPauseReason", "streakFrozenAt", "sickStart", "sickDays"].filter((k) => meta[k] !== undefined).map((k) => [k, meta[k]])),
    weekPlans: coach.weekPlans, painLog: coach.painLog, blocked: coach.blockedExercises, changes: coach.scheduleChanges ?? [], templates: local("af_templates") ?? [], recovery: local("af_recovery") ?? [] };
  if (kind === "load") out.after.session = local("af_active_session");
  if (app.errors.length) throw Error(kind + "\n" + app.errors.join("\n"));
  app.close();
  return out;
});
fs.writeFileSync(path.join(root, "ios-swift/AlexFitCore/Tests/AlexFitCoreTests/Fixtures/web-planning.json"), JSON.stringify(cases) + "\n");
for (const k of kinds) { const c = cases.filter((x) => x.kind === k); console.log(k, c.length, [...new Set(c.map((x) => String(x.message).slice(0, 50)))]); }
console.log(cases.find((c) => c.kind === "sick").streak, cases.find((c) => c.kind === "sick").after.meta, cases.find((c) => c.kind === "load").after.session?.customDay, cases[0].load);
process.exit(0);
