/* Spielt die echte Web-App mit erfundenen Daten durch und speichert ihre Ergebnisse.
 * Aufruf im Repository, mit den Abhängigkeiten der Web-App (npm ci):
 *   TZ=Europe/Zurich node ios-swift/Tools/generate-fixtures.cjs
 * Alle Daten entstehen aus einem festen Zufallswert. Keine echten Trainings- oder Körperdaten. */
"use strict";
const fs = require("node:fs"), path = require("node:path"), crypto = require("node:crypto"), vm = require("node:vm");
const root = path.resolve(__dirname, "../..");
const { boot } = require(path.join(root, "tests/helpers.cjs"));
const pkg = path.join(root, "ios-swift/AlexFitCore");
const WEB_FILES = ["index.html", "coach-core.js", "training-plans.js", "training-plans-gym.js", "exercise-videos.js", "coach.js", "coach-tools.js", "strength-ui.js", "cardio-ui.js"];
const read = (f) => fs.readFileSync(path.join(root, f), "utf8");

let seed = 20261229;
const rnd = () => { seed = (seed + 0x6d2b79f5) | 0; let t = Math.imul(seed ^ (seed >>> 15), 1 | seed); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
const int = (a, b) => a + Math.floor(rnd() * (b - a + 1));
const pick = (a) => a[int(0, a.length - 1)];
const chance = (p) => rnd() < p;

const app = boot({});
const { run, window: w } = app, A = w.AF, C = A.C;
run(`(()=>{const R=Date;globalThis.__now=R.now();globalThis.Date=class extends R{constructor(...a){if(a.length)super(...a);else super(globalThis.__now);}static now(){return globalThis.__now;}};})()`);
const js = (value) => JSON.stringify(value);
const get = (code) => JSON.parse(run("JSON.stringify(" + code + ")") ?? "null");
const setToday = (iso, ms = 0) => run(`globalThis.__now=new Date(${js(iso + "T10:00:00")}).getTime()+${ms}`);

const plans = get("WORKOUT_PLANS"), gym = get("WORKOUT_PLANS_GYM");
const weights = [...C.DEFAULT_DUMBBELL_WEIGHTS];
const cardioTypes = get("Object.keys(CARDIO_TYPES)");
const TODAYS = ["2026-12-29", "2027-01-01", "2027-03-28", "2027-03-29", "2026-10-25", "2028-02-29", "2027-02-28", "2026-11-04", "2027-05-01", "2026-12-31"];

function reset({ today, phase = "p1", history = [], cardio = [], weekPlans = [], settings = {}, painLog = [], blocked = C.DEFAULT_BLOCKED }) {
  setToday(today);
  run(`cancelWorkoutTimers();workoutExercises=[];activeWorkoutDay=null;workoutSessionId='';timerRunning=false;clearSession();closeConfirm(false);`);
  run(`history=${js(history)};cardioLog=${js(cardio)};`);
  run(`Object.assign(settings,${js({ activePhase: phase, programStart: today, programEnd: C.addDays(today, 14), cycleStart: "2020-01-01", graceSkipsByMonth: {}, streakPaused: false, streakFrozenAt: 0, templateSchedule: {}, weekGoal: 5 })},${js(settings)});applyActivePlan();`);
  A.setState({ ...C.defaults(), weekPlans: structuredClone(weekPlans), painLog, blockedExercises: [...blocked] });
}
const cleanPlans = (list) => list.map(({ id, date, slot, type, minutes, intensity }) => ({ id, date, slot, type, minutes, ...(intensity ? { intensity } : {}) })).sort((a, b) => (a.date + a.slot).localeCompare(b.date + b.slot));

function makeSets(ex, n) {
  const range = C.repRange(ex.reps) || { min: 8, max: 12 };
  const seconds = C.definition(ex.name, ex).unit === "seconds";
  const load = chance(0.9) ? pick(weights) : pick([7, 12.5, 30]);
  return Array.from({ length: n }, () => {
    const reps = seconds ? int(20, 60) : chance(0.7) ? range.max : int(Math.max(1, range.min - 3), range.max + 3);
    return { weight: ex.bw ? 0 : chance(0.93) ? load : pick(weights), reps, ...(seconds && chance(0.7) ? { seconds: reps } : {}), ...(chance(0.8) ? { rpe: pick([6, 7, 8, 8, 9]) } : {}) };
  });
}
function makeWorkout(date, i, forced) {
  const phase = pick(["p1", "p2", "p3", "p4"]);
  const useGym = !forced && chance(0.08);
  const homeDay = forced || pick(["d1", "d2", "d3", "d4"]);
  const day = useGym ? pick(gym.p1.days) : plans[phase].days.find((d) => d.id === homeDay);
  const legacy = chance(0.25), partial = chance(0.12);
  const exercises = day.exercises.filter(() => chance(0.9)).map((raw) => {
    const ex = C.definition(raw.name, raw), planned = raw.sets;
    const sets = makeSets(ex, partial ? int(1, planned) : planned);
    return { name: ex.name, ...(legacy ? {} : { plannedSets: planned, targetReps: ex.reps, unit: ex.unit, bw: !!ex.bw, muscle: ex.muscle, weightBasis: ex.weightBasis }), sets };
  });
  const duration = int(20, 80);
  return { id: "h" + i, date, dayId: day.id, phaseId: phase, name: chance(0.06) ? "Alter Name" : day.name, ...(legacy ? {} : { status: partial ? "partial" : "completed" }), duration, sets: exercises.reduce((n, e) => n + e.sets.length, 0), exercises };
}
function makeHistory(today, n, span, forced) {
  const dates = Array.from({ length: n }, () => C.addDays(today, -int(0, span))).sort();
  return dates.map((d, i) => makeWorkout(d, i, forced && chance(0.6) ? forced : undefined));
}
const makeCardio = (today, n, span) => Array.from({ length: n }, () => ({ date: C.addDays(today, -int(0, span)), type: pick(cardioTypes), time: int(10, 90) })).sort((a, b) => a.date.localeCompare(b.date));
function makeWeekPlans(from, days, density = 0.7) {
  const list = [];
  for (let i = 0; i < days; i++) {
    const date = C.addDays(from, i);
    if (chance(density)) { const type = pick(["rest", "rest", "d1", "d2", "d3", "d4", "d5", "cycling", "gd1"]); list.push({ id: date + "-primary", date, slot: "primary", type, minutes: type === "rest" ? 0 : 60 }); }
    if (chance(0.15)) list.push({ id: date + "-bike", date, slot: "bike", type: "cycling", minutes: int(30, 120), intensity: pick(["easy", "moderate", "hard"]) });
  }
  return list;
}

// Zeichnen kostet in der Testumgebung viel Zeit und ändert keine Regel. Nur wo Werte vom
// Bildschirm gelesen werden (Heute, Rückblick, +/- Tasten), bleibt die echte Oberfläche aktiv.
run("globalThis.__ui={renderDashboard,renderExerciseList,renderWorkoutActive,showScreen,updateProgress}");
const drawing = (on) => run(Object.keys(w.__ui).map((n) => `${n}=${on ? `__ui.${n}` : "()=>{}"};`).join(""));
const out = {}, times = [];
const section = (name, ui, fn) => { const start = process.hrtime.bigint(); drawing(ui); out[name] = fn(); times.push(name + " " + Number((process.hrtime.bigint() - start) / 1000000n) + " ms"); };

section("shift", false, () => Array.from({ length: 220 }, (_, i) => {
  const today = pick(TODAYS), phase = pick(["p1", "p2", "p3", "p4"]);
  const weekPlans = i % 3 === 0 ? [] : makeWeekPlans(C.addDays(today, -3), int(5, 20), i % 3 === 1 ? 0.4 : 0.8);
  const history = makeHistory(C.addDays(today, int(0, 4)), int(0, 3), 6).map(({ date, dayId }) => ({ date, dayId, exercises: [] }));
  const from = C.addDays(today, int(-1, 7)), to = C.addDays(from, int(0, 9)), all = chance(0.5);
  if (chance(0.6)) { const type = pick(["d1", "d2", "d3", "d4"]); for (let k = weekPlans.length - 1; k >= 0; k--) if (weekPlans[k].date === from && weekPlans[k].slot === "primary") weekPlans.splice(k, 1); weekPlans.push({ id: from + "-primary", date: from, slot: "primary", type, minutes: 60 }); if (chance(0.12)) history.push({ date: from, dayId: type, exercises: [] }); }
  if (chance(0.12)) history.push({ date: to, dayId: "d9", exercises: [] });
  if (all && chance(0.12)) { const p = weekPlans.find((x) => x.slot === "primary" && /^d[1-5]$/.test(x.type) && x.date >= from); if (p) weekPlans.push({ ...p, id: "doppelt" }); }
  reset({ today, phase, history, weekPlans });
  const result = JSON.parse(js(A.tools.shift(from, to, all)));
  return { today, phase, history, weekPlans, from, to, all, result, after: cleanPlans(A.state.weekPlans), changes: JSON.parse(js(A.state.scheduleChanges || [])) };
}));

section("consistency", true, () => Array.from({ length: 160 }, () => {
  const today = pick(TODAYS), phase = pick(["p1", "p3"]), monday = C.monday(today);
  let history = makeHistory(today, int(0, 14), int(5, 24)).map(({ date, dayId, status, duration }) => ({ date, dayId, status, duration, exercises: [] }));
  if (chance(0.5)) for (let i = 0; i < 28; i++) { const d = C.addDays(today, -i); if (plans.p1.schedule[new Date(d + "T12:00:00Z").getUTCDay()] && chance(0.93)) history.push({ date: d, dayId: "d1", exercises: [] }); }
  history.sort((a, b) => a.date.localeCompare(b.date));
  const cardio = makeCardio(today, int(0, 5), 14), weekPlans = chance(0.5) ? makeWeekPlans(C.addDays(monday, -14), 21, 0.5) : [];
  const skips = {};
  for (let i = 0; i < int(0, 3); i++) { const d = C.addDays(today, -int(0, 20)); if (!(skips[d.slice(0, 7)] ||= []).includes(d)) skips[d.slice(0, 7)].push(d); }
  const paused = chance(0.1), frozen = int(0, 20), weekGoal = pick([1, 4, 5, 7]);
  reset({ today, phase, history, cardio, weekPlans, settings: { graceSkipsByMonth: skips, streakPaused: paused, streakFrozenAt: frozen, weekGoal } });
  run("renderDashboard()");
  const dates = Array.from({ length: 24 }, (_, i) => C.addDays(today, 3 - i));
  return { today, phase, history: history.map(({ exercises, ...h }) => h), cardio, weekPlans, skips, paused, frozen, weekGoal,
    streak: get("computeStreak()"), week: app.document.querySelector(".af-home-week strong").textContent,
    days: dates.map((d) => ({ date: d, type: get(`homePlanType(${js(d)})`), canSkip: get(`canUseGraceSkip(${js(d)})`), left: get(`getGraceSkipsRemaining(${js(d.slice(0, 7))})`) })) };
}));

section("records", false, () => Array.from({ length: 30 }, () => {
  const today = pick(TODAYS), phase = pick(["p1", "p2", "p3", "p4"]), history = makeHistory(today, int(1, 14), 60);
  reset({ today, phase, history });
  const names = [...new Set(history.flatMap((h) => h.exercises.map((e) => e.name)))];
  return { today, phase, history, records: get("Object.entries(computePRs()).map(([name,r])=>({name,...r}))"), top: get("getTopPRs(computePRs()).map(([name])=>name)"),
    progression: names.map((name) => ({ name, result: JSON.parse(js(A.progression(name))) })) };
}));

const draft = () => get("workoutExercises").map((e) => ({ name: e.name, unit: e.unit, bw: !!e.bw, reps: e.reps ?? null, restTimer: e.restTimer ?? null, weightBasis: e.weightBasis, perSide: !!e.perSide, targetSeconds: e.targetSeconds ?? null, added: !!e._added,
  sets: e.setData.map((s) => ({ weight: Number(s.weight) || null, reps: Number(s.reps) || null, done: !!s.done, rpe: Number(s.rpe) || null })) }));
const library = get("EXERCISE_LIBRARY");

section("workouts", false, () => Array.from({ length: 60 }, () => {
  const today = pick(TODAYS), phase = pick(["p1", "p2", "p3", "p4"]), dayId = pick(["d1", "d2", "d3", "d4"]);
  const history = makeHistory(today, int(0, 10), 40, dayId), cycleStart = C.addDays(today, -int(5, 45));
  const blocked = chance(0.3) ? [pick(plans[phase].days.find((d) => d.id === dayId).exercises).name] : [];
  reset({ today, phase, history, settings: { cycleStart }, blocked });
  run(`doStartWorkout(${js(dayId)})`);
  const started = draft(), steps = [];
  for (let n = int(6, 22); n > 0; n--) {
    const count = get("workoutExercises.length"), ei = int(0, count - 1), sets = get(`workoutExercises[${ei}].setData.length`), si = int(0, sets - 1);
    const op = pick(["enter", "enter", "enter", "enter", "toggle", "toggle", "add", "remove", "copy", "swap", "addExercise"]);
    const step = { op, ei, si };
    if (op === "enter") {
      Object.assign(step, { weight: pick(weights), reps: int(6, 13), rpe: pick([null, 7, 8, 9]) });
      run(`(()=>{const s=workoutExercises[${ei}].setData[${si}],e=workoutExercises[${ei}];if(!e.bw)s.weight=${js(String(step.weight))};s.reps=${js(String(step.reps))};s.rpe=${step.rpe ?? "undefined"};})()`);
      if (chance(0.7)) { step.op = "enterAndToggle"; run(`toggleSet(${ei},${si})`); }
    } else if (op === "toggle") run(`toggleSet(${ei},${si})`);
    else if (op === "add") run(`addSet(${ei})`);
    else if (op === "remove") { run(`removeSet(${ei})`); run("closeConfirm(true)"); }
    else if (op === "copy") A.tools.copySet(ei);
    else if (op === "swap") { step.name = pick(library).name; run(`swapExercise(${ei},${js(step.name)})`); run("closeConfirm(true)"); }
    else { const lib = pick(library); step.name = lib.name; run(`addExerciseFromLib(${js(lib.id)})`); }
    { const now = draft(), at = op === "addExercise" ? now.length - 1 : ei; step.count = now.length; step.after = now[at]; }
    steps.push(step);
  }
  const exercises = get("workoutHistoryExercises()");
  return { today, phase, dayId, history, cycleStart, blocked, prefillDate: A.lastSessionDate, started, steps, completion: get("workoutCompletion()"), exercises, volume: get(`workoutVolume(${js(exercises)})`) };
}));

const painNames = ["Dumbbell Bench Press", "Lateral Raises", "Romanian Deadlift"];
section("safety", false, () => Array.from({ length: 80 }, () => {
  const today = pick(TODAYS);
  const painLog = Array.from({ length: int(0, 6) }, (_, i) => {
    const date = C.addDays(today, -int(0, 20));
    return { id: "p" + i, date, exercise: pick(["", "", ...painNames]), score: pick([0, 0, 2, 5]), neurological: chance(0.2), ...(chance(0.8) ? { createdAt: date + "T" + String(int(6, 21)).padStart(2, "0") + ":00:00.000Z" } : {}) };
  });
  reset({ today, painLog });
  run("doStartWorkout('d1')");
  return { today, painLog, hold: get("!activeWorkoutDay"), pain: painNames.map((n) => A.hasPain(n)) };
}));

section("review", false, () => Array.from({ length: 40 }, () => {
  const today = pick(TODAYS), history = makeHistory(today, int(2, 12), 13), cardio = makeCardio(today, int(0, 5), 13);
  reset({ today, history, cardio });
  const changes = Array.from({ length: int(0, 3) }, () => ({ date: C.addDays(today, -int(0, 10)), from: today, to: today, count: 1 }));
  A.state.scheduleChanges = changes; A.weekStart = null;
  A.tools.review();
  const cards = app.document.querySelectorAll("#screen-weekly-review .af-card"), nums = cards[0].textContent.match(/(\d+) Krafteinheiten · (\d+) protokollierte Minuten(\d+) Cardio-Einträge · (\d+) Plan/);
  const gains = [...cards[1].querySelectorAll("p:not(.af-note)")].map((p) => { const m = p.textContent.match(/^(.*): ([\d.]+) → ([\d.]+) kg$/); return { name: m[1], before: Number(m[2]), after: Number(m[3]) }; });
  return { today, history, cardio, changes, workouts: +nums[1], minutes: +nums[2], cardioCount: +nums[3], moved: +nums[4], gains };
}));

const S = A.cardioSession;
const snap = (s) => s && ({ mode: s.mode, status: s.status, phase: s.phase, round: s.round, rounds: s.rounds, elapsedMs: s.elapsedMs, remainingMs: s.remainingMs, completedRounds: s.completedRounds, skippedPhases: s.skippedPhases, complete: s.complete });
section("cardio", false, () => Array.from({ length: 90 }, () => {
  setToday("2027-01-04");
  if (S.getState()) { S.finish(); S.reset(); }
  const options = { type: pick(cardioTypes), mode: chance(0.8) ? "intervals" : "free", workSeconds: int(1, 90), restSeconds: pick([0, 15, 30, 60]), rounds: int(1, 8) };
  const steps = [{ op: "start", at: 0, state: snap(S.start(options)) }];
  let at = 0;
  for (let n = int(4, 25); n > 0; n--) {
    const op = pick(["tick", "tick", "tick", "tick", "pause", "resume", "resume", "skip", ...(chance(0.2) ? ["finish"] : [])]);
    at += pick([0, int(1, 999), int(1000, 60000), int(1000, 200000)]);
    setToday("2027-01-04", at);
    steps.push({ op, at, state: snap(op === "tick" ? S.getState() : S[op]()) });
  }
  return { options, steps };
}));

drawing(true);
out.steppers = [];
for (const [name, bw] of [["Dumbbell Bench Press", false]]) {
  reset({ today: "2027-01-04" }); run("doStartWorkout('d1')");
  for (const field of ["weight", "reps"]) for (const value of [null, ...(field === "weight" ? [1, 2.5, 7, 9, 16, 23, 24, 30] : [1, 2, 12, 50, 51])]) for (const direction of [-1, 1]) {
    run(`(()=>{const s=workoutExercises[0].setData[0];s.weight='';s.reps='';s.${field}=${js(value === null ? "" : String(value))};renderExerciseList();})()`);
    const b = app.document.querySelector(`.af-strength-focus [data-af-strength="step"][data-field="${field}"][data-direction="${direction}"]`);
    const disabled = b.disabled; if (!disabled) b.click();
    out.steppers.push({ field, value, direction, result: disabled ? null : Number(get(`workoutExercises[0].setData[0].${field}`)) });
  }
}
drawing(false);
out.phases = TODAYS.flatMap((today) => ["p1", "p2", "p3", "p4"].flatMap((phase) => [-1, 0, 5].map((offset) => {
  const programEnd = C.addDays(today, offset); reset({ today, phase, settings: { programEnd } });
  return { today, phase, programEnd, next: get("checkPhaseAdvance().nextPhaseId") };
})));
out.sick = TODAYS.map((today, i) => {
  const start = C.addDays(today, -i), existing = i % 2 ? [C.addDays(start, 1)] : [], programEnd = C.addDays(today, 5);
  reset({ today, settings: { streakPaused: true, streakPauseReason: "krank", sickStart: start, sickDays: existing, programEnd } });
  run("checkSickDayExtension()");
  const r = { today, start, existing, programEnd, sickDays: get("settings.sickDays"), newEnd: get("settings.programEnd") };
  run("delete settings.streakPauseReason;delete settings.sickDays;delete settings.sickStart;"); return r;
});
out.recovery = []; for (let s = 1; s <= 5; s++) for (let e = 1; e <= 5; e++) for (let t = 1; t <= 5; t++) out.recovery.push({ sleep: s, energy: e, stress: t, score: get(`calcRecoveryScore({sleep:${s},energy:${e},stress:${t}})`) });
out.oneRepMax = [[16, 1], [16, 8], [22.5, 12], [24, 10], [2.5, 20]].map(([weight, reps]) => ({ weight, reps, value: get(`calc1RM(${weight},${reps})`) }));

if (app.errors.length) throw Error(app.errors.join("\n"));

// Übungskatalog: Namen, Hinweise, Muskeln und Videos unverändert aus der Web-App.
const slice = (file, start, end) => { const t = read(file), a = t.indexOf(start); if (a < 0) throw Error(start); const b = t.indexOf(end, a); return vm.runInNewContext("(" + t.slice(a + start.length, b + end.length - 1) + ")"); };
const alternatives = slice("coach.js", "const equipmentAlternatives = ", "];");
const displayNames = slice("strength-ui.js", "const names = ", "};");
const compact = (e) => ({ name: e.name, muscle: e.muscle, sets: e.sets, reps: e.reps, bw: e.bw, restTimer: e.restTimer, unit: e.unit, targetSeconds: e.targetSeconds, weightBasis: e.weightBasis, note: e.note, main: e.main, startKg: e.startKg });
const archived = new Map(); for (const p of Object.values(gym)) for (const d of p.days) for (const e of d.exercises) if (!archived.has(e.name)) archived.set(e.name, compact(e));
const catalog = {
  legacyNames: slice("index.html", "const LEGACY_NAME_MAP=", "};"),
  library: library.map((e) => ({ id: e.id, ...compact(e) })), archived: [...archived.values()], alternatives, displayNames,
  muscles: get("EXERCISE_MUSCLES"), muscleLabels: get("MUSCLE_LABELS"), info: get("EXERCISE_INFO"), videos: get("EXERCISE_VIDEOS"), videoNotes: get("Object.fromEntries(Object.entries(EXERCISE_VIDEO_META).map(([k,v])=>[k,{publisher:v.publisher,note:v.variantNote}]))"),
  warmup: get("WARMUP"), cooldown: get("COOLDOWN"),
};
const hashes = Object.fromEntries(WEB_FILES.map((f) => [f, crypto.createHash("sha256").update(read(f)).digest("hex")]));
const release = JSON.parse(read("release.json")).version;
fs.writeFileSync(path.join(pkg, "Sources/AlexFitCore/Resources/catalog.json"), JSON.stringify(catalog, null, 1) + "\n");
fs.writeFileSync(path.join(pkg, "Tests/AlexFitCoreTests/Fixtures/web-rules.json"), JSON.stringify({ release, hashes, ...out }) + "\n");
console.log(times.join(", "));
console.log(Object.entries(out).map(([k, v]) => k + ": " + v.length).join(", "));
app.close(); process.exit(0);
