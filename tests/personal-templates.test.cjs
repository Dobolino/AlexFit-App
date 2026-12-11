const test = require("node:test");
const assert = require("node:assert/strict");
const { boot, ready } = require("./helpers.cjs");

const split = {
  d1: "Brust / Trizeps",
  d4: "Beine / Core",
  d2: "Rücken / Bizeps",
  d3: "Schulter / Core",
};
const templates = Object.entries(split).map(([id, name]) => ({
  id: "test-" + id,
  dayId: id,
  dayName: name,
  name,
  exercises: [
    { name: "Dead Bug", muscle: "Core", sets: 3, reps: "8 je Seite", bw: true },
  ],
}));

test("the June–July split is archived and no longer overrides the upper/lower days", () => {
  const a = boot({
    af_meta: {
      v: 4,
      namesMigrated: true,
      coachMigration: true,
      programStart: "2026-10-26",
      programEnd: "2026-11-09",
      trainingPlanVersion: "upper-lower-2026-10",
      personalTemplatesRestored: true,
      gymMode: true,
      templateSchedule: Object.fromEntries(
        Object.keys(split).map((id) => [id, "test-" + id]),
      ),
    },
    af_templates: templates,
  });
  try {
    ready(a);
    assert.equal(a.run("Object.keys(settings.templateSchedule).length"), 0);
    assert.equal(a.run("settings.personalTemplatesRestored"), undefined);
    assert.equal(a.run("settings.gymMode"), false);
    assert.ok(a.document.getElementById("gym-toggle-btn").hidden);
    assert.equal(a.run("getTemplates().length"), 4);
    assert.ok(
      a.run("getTemplates().every(t=>t.name.startsWith('Archiv 4er-Split Juni–Juli · '))"),
    );
    assert.equal(a.run("getTemplates()[0].exercises[0].sets"), 3);
    assert.equal(a.run("WORKOUT_DAYS.find(d=>d.id==='d3').name"), "Unterkörper B");
    a.run("renderWorkoutSelect();doStartWorkout('d1')");
    assert.equal(a.run("workoutExercises[0].name"), "Dumbbell Bench Press");
    assert.equal(a.run("workoutExercises[0].setData.length"), 2);
    assert.equal(a.run("Object.keys(settings.templateSchedule).length"), 0);
    assert.deepEqual(a.errors, []);
  } finally {
    a.close();
  }
});

test("weights logged before the plan start are references, not start weights", () => {
  const a = boot({
    af_history: [
      {
        id: "h-old",
        date: "2026-07-27",
        dayId: "d1",
        name: "Brust / Trizeps",
        exercises: [
          { name: "Dumbbell Bench Press", sets: [{ weight: 20.5, reps: 15 }, { weight: 20.5, reps: 15 }] },
          { name: "Single-Arm Dumbbell Row", sets: [{ weight: 10, reps: 15 }] },
        ],
      },
    ],
  });
  try {
    ready(a);
    a.run("doStartWorkout('d1')");
    assert.equal(a.run("workoutExercises[0].setData[0].weight"), "16");
    assert.equal(a.run("workoutExercises[0].setData[0].reps"), "");
    assert.equal(a.run("workoutExercises[1].setData[0].weight"), "");
    assert.deepEqual(a.errors, []);
  } finally {
    a.close();
  }
});

test("plan v2 unblocks shoulder press and overhead extension once; a later block sticks", () => {
  const a = boot({
    af_coach: {
      blockedExercises: ["Dumbbell Shoulder Press", "Overhead Triceps Extension", "Pike Push-ups"],
    },
  });
  let stored;
  try {
    assert.deepEqual(JSON.parse(a.run("JSON.stringify(AF.state.blockedExercises)")), ["Pike Push-ups"]);
    a.run("AF.state.blockedExercises.push('Dumbbell Shoulder Press');localStorage.setItem('af_coach',JSON.stringify(AF.state))");
    stored = { af_coach: JSON.parse(a.window.localStorage.getItem("af_coach")) };
  } finally {
    a.close();
  }
  const b = boot(stored);
  try {
    assert.ok(b.run("AF.state.blockedExercises.includes('Dumbbell Shoulder Press')"));
  } finally {
    b.close();
  }
});
