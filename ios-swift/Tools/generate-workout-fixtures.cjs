/* Lässt die echte Web-App erfundene Tage anzeigen und laufende Trainings beenden.
 *   TZ=Europe/Zurich node ios-swift/Tools/generate-workout-fixtures.cjs */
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
const keep = (o) => Object.fromEntries(Object.entries(o).filter(([, v]) => v !== undefined));
const shift = (n) => new Date(Date.parse(today + "T00:00:00Z") + n * 864e5).toISOString().slice(0, 10);
const names = { d1: "Oberkörper A", d4: "Unterkörper A", d2: "Oberkörper B", d3: "Unterkörper B" };
const plan = [["Dumbbell Bench Press", false], ["Goblet Squat", false], ["Push-ups (Reebok Deck)", true], ["Standing Calf Raises", true], ["Side Plank", true]];

function data(running) {
  const phase = pick(["p1", "p2", "p3", "p4"]), history = many(int(0, 7), (i) => {
    const dayId = pick(Object.keys(names));
    return { id: "h" + i, date: shift(-int(0, 9)), dayId, phaseId: phase, name: names[dayId], status: pick(["completed", "completed", "partial", undefined]) ?? "completed", duration: 45,
      exercises: many(int(1, 2), () => { const [name, bw] = pick(plan); return { name, bw, unit: name === "Side Plank" ? "seconds" : "reps", targetReps: "8–12", sets: many(2, () => ({ weight: bw ? 0 : pick([16, 18, 20.5]), reps: int(6, 14) })) }; }) };
  }).sort((a, b) => a.date.localeCompare(b.date));
  const plans = many(int(0, 5), () => { const date = shift(int(-6, 3)), slot = chance(0.3) ? "bike" : "primary"; return { id: date + "-" + slot, date, slot, type: slot === "bike" ? "cycling" : pick(["d1", "d2", "d3", "d5", "rest", "walking"]), minutes: 60 }; });
  if (chance(0.4)) plans.push({ id: today + "-bike", date: today, slot: "bike", type: "cycling", minutes: 60 });
  if (chance(0.3)) { // Heute schon erledigt
    const dayId = pick(["d1", "d3", "d5"]);
    plans.unshift({ id: today + "-primary", date: today, slot: "primary", type: dayId, minutes: 60 });
    history.push({ id: "heute", date: today, dayId, phaseId: phase, name: names[dayId] ?? "Cardio nach Wahl", status: pick(["completed", "completed", "partial"]), duration: 40, exercises: [] });
  }
  const seen = new Set(), weekPlans = plans.filter((p) => !seen.has(p.id) && seen.add(p.id));
  const templated = chance(0.25);
  const d = { history, weights: [], recovery: [], photos: [], cardio: many(int(0, 3), () => ({ date: shift(-int(0, 6)), type: pick(["walking", "cycling", "hiit"]), time: 30 })),
    templates: templated ? [{ id: "t1", name: "Mein Plan", exercises: [{ name: "Goblet Squat", sets: 3, reps: "8–12" }, { name: "Push-ups (Reebok Deck)", sets: 2, reps: "8–15", bw: true }] }] : [],
    meta: keep({ v: 4, activePhase: phase, programStart: shift(-10), programEnd: shift(20), cycleStart: shift(-60), weekGoal: pick([undefined, 3, 5]), defaultRestTime: 120, templateSchedule: templated ? { d1: "t1", d2: "t1", d3: "t1", d4: "t1" } : {},
      graceSkipsByMonth: chance(0.4) ? { [shift(-2).slice(0, 7)]: [shift(-2)] } : {}, streakPaused: chance(0.15), streakFrozenAt: 7, lastBackup: today, namesMigrated: true, coachMigration: true, trainingPlanVersion: "upper-lower-v2-2026-12" }),
    coach: { version: 1, profile: {}, blockedExercises: chance(0.2) ? ["Goblet Squat"] : [], painLog: [], measurements: [], weekPlans, checkins: [], weightStagesVersion: "custom-2026-10-26", planV2Unblocked: true } };
  if (running) {
    const start = Date.parse(today + "T10:00:00") - int(1, 5400) * 1000, stopped = chance(0.3), dayId = pick(Object.keys(names));
    const all = chance(0.5);
    d.activeSession = { dayId, phaseId: phase, workoutSessionId: "h-lauf", workoutStartedAt: new Date(start).toISOString(), workoutMode: "home", workoutElapsed: stopped ? int(1, 4000) : 0, timerRunning: !stopped, timerStartTS: start, note: pick(["", "  Lief gut  "]),
      customDay: { id: dayId, name: names[dayId], phaseId: phase, color: "#8B5CF6", label: "Tag 1", muscles: [], exercises: [] },
      workoutExercises: many(int(1, 3), (i) => { const [name, bw] = plan[(i + seed % 5 + 5) % 5]; return { name, bw, sets: 2, reps: name === "Side Plank" ? "20–30 s je Seite" : "8–12", muscle: "Brust", unit: name === "Side Plank" ? "seconds" : "reps",
        setData: many(int(1, 3), () => keep({ weight: bw ? "" : pick(["16", "18", "20.5", "22.5"]), reps: String(int(7, 14)), rpe: pick([undefined, 7, 8]), done: all || chance(0.6) })) }; }) };
  }
  return d;
}
const stored = (d) => keep({ af_meta: d.meta, af_history: d.history, af_weights: d.weights, af_cardio: d.cardio, af_recovery: d.recovery, af_photos: d.photos, af_templates: d.templates, af_coach: d.coach, af_active_session: d.activeSession });
const text = (app, s) => app.document.querySelector(s)?.textContent.trim() ?? null;

const cases = many(60, (i) => {
  today = shift(int(1, 3));
  const input = data(i % 2 === 1), app = boot(stored(input));
  app.run("renderDashboard()");
  const week = [...app.document.querySelectorAll("#af-home-week strong")].map((e) => e.textContent);
  const out = { today, input, home: { title: text(app, "#af-home h2"), detail: text(app, "#af-home h2 + p"), action: app.document.querySelector("#af-home [data-af-action]")?.dataset.afAction, week: week[0], streak: week[1] } };
  if (input.activeSession) {
    const before = input.history.length;
    // Die Web-App hält die Uhr nach einem Neustart an. Hier soll sie weiterlaufen wie auf dem iPhone.
    app.run("resumeWorkout()");
    if (input.activeSession.timerRunning) app.run(`timerRunning = true; _timerStartTS = ${input.activeSession.timerStartTS}`);
    app.run("doFinishWorkout()");
    const history = JSON.parse(app.run("JSON.stringify(history)"));
    out.entry = history.length > before ? history.at(-1) : null;
  }
  if (app.errors.length) throw Error(app.errors.join("\n"));
  app.close();
  return out;
});
fs.writeFileSync(path.join(root, "ios-swift/AlexFitCore/Tests/AlexFitCoreTests/Fixtures/web-workout.json"), JSON.stringify(cases) + "\n");
console.log(`Tage: ${cases.length}, beendet: ${cases.filter((c) => c.entry).length}, abgelehnt: ${cases.filter((c) => c.entry === null).length}`, [...new Set(cases.map((c) => c.home.action))], cases[1].entry);
process.exit(0);
