/* Lässt die echte Web-App erfundene Sicherungen prüfen, hinzufügen und ersetzen.
 * Danach startet sie neu, damit auch ihre Anpassungen beim Start enthalten sind.
 *   TZ=Europe/Zurich node ios-swift/Tools/generate-backup-fixtures.cjs */
"use strict";
const fs = require("node:fs"), path = require("node:path");
const root = path.resolve(__dirname, "../..");
const jsdom = require("jsdom"), Original = jsdom.JSDOM, TODAY = "2027-01-04";
// Fester Tag schon beim Start der Web-App.
require.cache[require.resolve("jsdom")].exports = { ...jsdom, JSDOM: class extends Original {
  constructor(...a) { super(...a); require("node:vm").runInContext(`(()=>{const R=Date,t=new R("${TODAY}T10:00:00").getTime();globalThis.Date=class extends R{constructor(...a){if(a.length)super(...a);else super(t);}static now(){return t;}};})()`, this.getInternalVMContext()); }
} };
const { boot } = require(path.join(root, "tests/helpers.cjs"));

let seed = 4711;
const rnd = () => { seed = (seed + 0x6d2b79f5) | 0; let t = Math.imul(seed ^ (seed >>> 15), 1 | seed); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
const int = (a, b) => a + Math.floor(rnd() * (b - a + 1)), pick = (a) => a[int(0, a.length - 1)], chance = (p) => rnd() < p;
const many = (n, f) => Array.from({ length: n }, (_, i) => f(i));
const date = () => new Date(Date.UTC(2027, 0, 4 - int(-3, 25))).toISOString().slice(0, 10);
const keep = (o) => Object.fromEntries(Object.entries(o).filter(([, v]) => v !== undefined));

function data(kind) {
  const old = kind === "old", names = old ? ["Kurzhantel Bankdrücken", "Seitheben", "Face Pulls (Widerstandsband)", "Goblet Squat"] : ["Dumbbell Bench Press", "Lateral Raises", "Goblet Squat"];
  const history = many(int(0, 8), () => keep({ id: chance(0.85) ? "h" + int(1, 14) : undefined, date: date(), dayId: chance(0.7) ? pick(["d1", "d2", "gd1"]) : undefined, phaseId: pick([undefined, "p1", "p2", "p9"]), name: pick(["Oberkörper A", "Unterkörper B", "Brust / Trizeps"]), duration: int(20, 70), zusatz: { a: [1, null, "x"] },
    exercises: many(int(0, 2), () => ({ name: pick(names), sets: many(int(0, 3), () => ({ weight: pick([16, 22.5, "18"]), reps: pick([8, 12, "10"]), pr: chance(0.2) })) })) }));
  const d = { history,
    weights: many(int(0, 7), () => keep({ date: date(), kg: pick([80.1, 81, "79.5"]), bf: pick([undefined, 18.5]), muscle: pick([undefined, 38]) })),
    cardio: many(int(0, 7), () => ({ date: date(), type: pick(["walking", "cycling", "hiit"]), time: pick([30, 30.456, 31, 45.005, "20"]), kcal: 200 })),
    recovery: many(int(0, 5), () => ({ date: date(), sleep: pick([0, 3, 4]), energy: int(1, 5), stress: int(1, 5) })),
    photos: many(int(0, 3), () => keep({ id: pick([undefined, "p1", "p2", "p3"]), date: date(), data: "data:image/jpeg;base64,AA/" + int(1, 9) })),
    templates: many(int(0, 4), () => keep({ id: pick([undefined, "t1", "t2", "t3"]), name: pick(["Mein Plan", "", "Archiv 4er-Split Juni–Juli · X"]), dayName: pick([undefined, "Beine / Core", "Oberkörper A"]), exercises: [{ name: "Goblet Squat", sets: 3 }] })),
    theme: pick(["dark", "light"]) };
  const start = date();
  d.meta = keep({ v: old ? pick([2, 3]) : 4, activePhase: pick(["p1", "p2", "p4"]), programStart: start, programEnd: "2027-02-10", cycleStart: chance(0.5) ? "2026-12-01" : undefined, weekGoal: int(1, 7), defaultRestTime: 120, goalKg: 78, startKg: 82, reminderTime: pick([undefined, "18:30"]), lastBackup: pick([undefined, "2026-12-01", "2026-12-20"]),
    templateSchedule: pick([undefined, {}, { d1: "t1" }]), graceSkipsByMonth: chance(0.6) ? { "2026-12": many(int(0, 2), (i) => "2026-12-1" + i) } : undefined, personalTemplatesRestored: chance(0.3) ? true : undefined, eigenesFeld: "bleibt",
    ...(old ? {} : { namesMigrated: true, coachMigration: true, trainingPlanVersion: "upper-lower-v2-2026-12" }) });
  const list = (f) => many(int(0, 4), f);
  d.coach = keep({ version: 1, profile: keep({ age: 30 + int(0, 9), configured: chance(0.5) || undefined, restrictionsConfirmed: chance(0.3), dumbbellWeights: pick([[10, 5, 5, 0, 101], [2.5, 24, 12], undefined]) }),
    blockedExercises: pick([undefined, ["Pike Push-ups"], ["Dumbbell Shoulder Press", "Goblet Squat"]]),
    painLog: list(() => ({ id: "b" + int(1, 6), date: date(), exercise: "", score: int(0, 4) })), measurements: list(() => keep({ id: chance(0.7) ? date() : undefined, date: date(), waistCm: int(80, 95) })),
    weekPlans: list(() => { const x = date(), slot = pick(["primary", "bike"]); return { id: x + "-" + slot, date: x, slot, type: slot === "bike" ? "cycling" : pick(["d1", "d4", "rest"]), minutes: 60 }; }), checkins: list(() => ({ id: date(), date: date() })),
    dailyNutrition: list(() => ({ id: "n" + int(1, 5), date: date(), kcal: 2300 })), recipes: chance(0.5) ? undefined : [{ id: "r1", name: "Suppe" }], scheduleChanges: chance(0.4) ? [{ date: "2026-12-20", from: "2026-12-21", to: "2026-12-22", count: 1 }] : undefined,
    ...(old ? {} : { weightStagesVersion: "custom-2026-10-26", planV2Unblocked: true }) });
  return d;
}
const session = (id) => ({ dayId: "d1", phaseId: "p2", workoutSessionId: id, workoutStartedAt: "2027-01-04T08:00:00.000Z", workoutMode: "home", workoutElapsed: 65, timerRunning: true, timerStartTS: 1, note: "läuft",
  workoutExercises: [{ name: "Dumbbell Bench Press", sets: 2, reps: "8–12", muscle: "Brust", setData: [{ weight: "16", reps: "10", done: true, rpe: 8 }, { weight: "", reps: "", done: false }] }] });
const stored = (d) => keep({ af_meta: d.meta, af_history: d.history, af_weights: d.weights, af_cardio: d.cardio, af_recovery: d.recovery, af_photos: d.photos, af_templates: d.templates, af_coach: d.coach, af_theme: d.theme, af_active_session: d.activeSession });
const collect = (app) => JSON.parse(app.run("JSON.stringify(collectBackupPayload())"));
const dump = (app) => Object.fromEntries(many(app.window.localStorage.length, (i) => app.window.localStorage.key(i)).map((k) => [k, app.window.localStorage.getItem(k)]));
const check = (app, p) => { try { return app.run(`validateBackupPayload(${JSON.stringify(p)})`); } catch { return false; } };

const cases = many(48, (i) => {
  const mode = i % 2 ? "replace" : "merge", mine = data("new"), theirs = data(i % 5 === 0 || i % 5 === 3 ? "old" : "new");
  if (chance(0.25)) mine.activeSession = session("eigene");
  theirs.activeSession = chance(0.3) ? session("datei") : null;
  if (chance(0.3)) for (const k of Object.keys(theirs)) if (chance(0.3)) delete theirs[k];
  const first = boot(stored(mine)), current = collect(first).data;
  const incoming = { backupVersion: 2, schemaVersion: 4, exportedAt: "2027-01-02T08:00:00.000Z", app: "AlexFit", data: theirs };
  if (!check(first, incoming)) throw Error("Fall " + i + " ungültig");
  first.run(`${mode === "merge" ? "applyJSONMerge" : "restoreJSONBackup"}(${js(incoming)})`);
  const second = boot(dump(first)), after = collect(second).data;
  for (const a of [first, second]) { if (a.errors.length) throw Error(a.errors.join("\n")); a.close(); }
  // Zufällige Kennungen der Web-App neutral schreiben.
  after.history.forEach((h) => { if (/^h\d{12,}/.test(h.id)) h.id = "NEU"; });
  return { mode, current, incoming, after };
});
function js(v) { return JSON.stringify(v); }

const ok = { app: "AlexFit", data: { history: [{ date: "2026-12-01", exercises: [] }] } };
const wrap = (d) => ({ app: "AlexFit", data: d });
const validation = [ok, null, [], "x", 5, {}, { data: null }, { data: "x" }, { app: "Andere", data: {} }, { app: "", data: {} }, { data: {} },
  ...["history", "weights", "cardio", "recovery", "photos", "templates"].flatMap((k) => [wrap({ [k]: {} }), wrap({ [k]: null }), wrap({ [k]: [] })]),
  ...[null, {}, { date: "2026-02-30", exercises: [] }, { date: "2026-12-01" }, { date: "2026-12-01", exercises: [null] }, { date: "2026-12-01", exercises: [{ name: 5, sets: [] }] }, { date: "2026-12-01", exercises: [{ name: "x", sets: null }] }, { date: "2026-12-01", exercises: [{ name: "x", sets: [] }] }].map((h) => wrap({ history: [h] })),
  ...[null, { date: "2026-12-01", kg: 29.9 }, { date: "2026-12-01", kg: 30 }, { date: "2026-12-01", kg: 300.1 }, { date: "2026-12-01", kg: "80" }, { date: "2026-12-01", kg: "" }, { date: "2026-12-01", kg: null }, { date: "1.12.2026", kg: 80 }].map((x) => wrap({ weights: [x] })),
  ...[null, { date: "2026-12-01", type: "walking", time: 0 }, { date: "2026-12-01", type: "walking", time: "30" }, { date: "2026-12-01", type: "fliegen", time: 5 }, { date: "2026-12-01", type: "hiit", time: 5 }].map((x) => wrap({ cardio: [x] })),
  ...[null, { name: "a" }, { exercises: [] }, { name: "a", exercises: [null] }, { name: "a", exercises: [{ name: "b" }] }].map((x) => wrap({ templates: [x] })),
  ...[null, [], {}, "x", { painLog: {} }, { blockedExercises: "x" }, { weekPlans: [] }, { recipes: null }].map((x) => wrap({ coach: x })),
  ...[null, [], "x", { activePhase: "p9" }, { activePhase: "" }, { activePhase: "p3" }, { programStart: "x" }, { cycleStart: null }, { programEnd: "2027-01-01" }].map((x) => wrap({ meta: x })),
];
const app = boot({}), checks = validation.map((payload) => ({ payload, valid: check(app, payload) })); app.close();
fs.writeFileSync(path.join(root, "ios-swift/AlexFitCore/Tests/AlexFitCoreTests/Fixtures/web-import.json"), JSON.stringify({ today: TODAY, cases, validation: checks }) + "\n");
console.log(`Importe: ${cases.length}, Prüfungen: ${checks.length}, davon gültig ${checks.filter((c) => c.valid).length}`);
process.exit(0);
