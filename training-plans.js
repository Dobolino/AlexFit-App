(function (root, factory) {
  const api = factory();
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.AlexFitTraining = api;
})(typeof globalThis !== "undefined" ? globalThis : this, function () {
  "use strict";
  const VERSION = "upper-lower-v2-2026-12";
  // setsFor: [main, accessory] working sets for every exercise in that phase.
  const phases = [
    {
      id: "p1",
      weeks: 2,
      subtitle: "Wiedereinstieg",
      color: "#2563EB",
      rir: "ca. 3",
      setsFor: [2, 2],
      guidance:
        "Woche 1–2: alle Übungen mit zwei Arbeitssätzen. Etwa drei saubere Wiederholungen Reserve lassen; Technik und Verträglichkeit prüfen. Optional Dead Bug zur Technik.",
    },
    {
      id: "p2",
      weeks: 4,
      subtitle: "Aufbau",
      color: "#8B5CF6",
      rir: "2–3",
      setsFor: [3, 2],
      guidance:
        "Woche 3–6: Hauptübungen drei Sätze, Rest zwei. Zuerst über Wiederholungen steigern, dann den kleinsten Gewichtsschritt.",
    },
    {
      id: "p3",
      weeks: 1,
      subtitle: "Deload",
      color: "#14B8A6",
      rir: "4–5",
      setsFor: [2, 1],
      guidance:
        "Woche 7: Erholungswoche. Hauptübungen zwei Sätze, Rest einer; Gewicht gleich oder etwa 10 % leichter.",
    },
    {
      id: "p4",
      weeks: 5,
      subtitle: "Festigen",
      color: "#10B981",
      rir: "2",
      setsFor: [3, 2],
      guidance:
        "Woche 8–12: wie im Aufbau. Wenn die Erholung passt, Brust, Rücken und Beine auf 12–14 Sätze pro Woche steigern.",
    },
  ];
  // Stable English names retain the existing exercise-based training history.
  const exercise = (name, muscle, main, reps, restTimer, extra = {}) => ({
    name,
    muscle,
    main,
    reps,
    restTimer,
    ...extra,
  });
  const coreStability = (phaseIndex) =>
    phaseIndex === 0
      ? exercise("Side Plank", "Core", false, "20–30 s je Seite", 60, {
          bw: true,
          unit: "seconds",
          targetSeconds: 30,
          note: "Woche 1–2. Ab Woche 3 ersetzt durch Suitcase Carry.",
        })
      : exercise("Suitcase Carry", "Core", false, "30–40 s je Seite", 60, {
          unit: "seconds",
          targetSeconds: 40,
          weightBasis: "external",
          note: "Eine Hantel in einer Hand, aufrecht gehen; Seiten wechseln. Etwa 20–24 kg.",
        });
  function buildPlans() {
    return Object.fromEntries(
      phases.map((phase, pi) => {
        const days = [
          {
            id: "d1",
            label: "Tag 1",
            name: "Oberkörper A",
            tag: "MO",
            color: "#3B82F6",
            muscles: ["Brust", "Rücken", "Schultern", "Trizeps", "Bizeps"],
            exercises: [
              exercise("Dumbbell Bench Press", "Brust", true, "8–12", 120, {
                startKg: 16,
                note: "Flache Bank; Kopf bequem auflegen. Start ca. 15–17,5 kg pro Hantel – alte Bestwerte nur als Referenz.",
              }),
              exercise("Single-Arm Dumbbell Row", "Rücken", true, "8–12 je Seite", 120, {
                note: "Freie Hand auf der Bank abstützen. Beide Seiten ergeben einen Satz; Pause danach.",
              }),
              exercise("Push-ups (Reebok Deck)", "Brust", false, "8–15", 90, {
                bw: true,
                note: "Normale Liegestütze oder Hände auf einer stabilen Bank erhöhen.",
              }),
              exercise("Overhead Triceps Extension", "Trizeps", false, "12–15", 90, {
                note: "Aus dem 4er-Split übernommen. Rumpf stabil, Ellbogen zeigen nach oben.",
              }),
              exercise("Lateral Raises", "Schultern", false, "12–20", 90, {
                note: "Leicht und kontrolliert, ohne Schulterhochziehen.",
              }),
              exercise("Hammer Curls", "Bizeps", false, "10–15", 90),
            ],
          },
          {
            id: "d4",
            label: "Tag 2",
            name: "Unterkörper A",
            tag: "DI",
            color: "#F59E0B",
            muscles: ["Quadrizeps", "Hinterschenkel", "Gesäß", "Waden", "Core"],
            exercises: [
              exercise("Goblet Squat", "Quadrizeps", true, "8–12", 120, {
                weightBasis: "external",
                startKg: 16,
                note: "Eine Hantel vor der Brust; das Gewicht dieser einen Hantel erfassen. Start ca. 16–18 kg.",
              }),
              exercise("Romanian Deadlift", "Hinterschenkel", true, "8–12", 120, {
                note: "Hüfte zurückführen; Kopf in Verlängerung der Wirbelsäule halten.",
              }),
              exercise("Reverse Dumbbell Lunges", "Quadrizeps", false, "8–12 je Seite", 120, {
                note: "Rückwärts aussteigen. Beide Seiten ergeben einen Satz; Pause danach.",
              }),
              exercise("Standing Calf Raises", "Waden", false, "12–20", 60, {
                bw: true,
                note: "Einbeinig auf einer Stufe mit Kurzhantel möglich.",
              }),
              exercise("Hanging Leg Raises", "Core", false, "8–12", 60, {
                bw: true,
                note: "An der Klimmzugstange, Kopf neutral. Start mit Knie anziehen, später gestreckte Beine. Alternative: Reverse Crunch am Boden.",
              }),
            ],
          },
          {
            id: "d2",
            label: "Tag 3",
            name: "Oberkörper B",
            tag: "MI",
            color: "#8B5CF6",
            muscles: ["Rücken", "Brust", "Schultern", "Hintere Schulter", "Bizeps"],
            exercises: [
              exercise("Pull-ups / Negative Pull-ups", "Rücken", true, "6–8", 120, {
                bw: true,
                note: "Aus dem 4er-Split übernommen. Schulterblätter zuerst aktivieren; Negative langsam ablassen.",
              }),
              exercise("Neutral-Grip Dumbbell Bench Press", "Brust", true, "8–12", 120, {
                note: "Flache Bank, Handflächen zueinander. Variante: Schrägbankdrücken auf dem Reebok Deck.",
              }),
              exercise("Single-Arm Dumbbell Row", "Rücken", false, "10–15 je Seite", 90, {
                note: "Freie Hand auf der Bank abstützen. Beide Seiten ergeben einen Satz; Pause danach.",
              }),
              exercise("Dumbbell Shoulder Press", "Schultern", true, "8–12", 120, {
                startKg: 10,
                note: "Im Sitzen mit Rückenlehne, kein Hohlkreuz, Kinn nicht nach vorn. Start ca. 10 kg pro Hantel.",
              }),
              exercise("Reverse Flyes (Dumbbells)", "Hintere Schulter", false, "12–20", 90, {
                note: "Leicht und kontrolliert. Bei Zeitmangel auf einen Satz kürzen.",
              }),
              exercise("Dumbbell Curls", "Bizeps", false, "10–15", 90),
              exercise("Lateral Raises", "Schultern", false, "12–20", 90, {
                note: "Zweites Seitheben der Woche; leicht und ohne Schulterhochziehen.",
              }),
            ],
          },
          {
            id: "d3",
            label: "Tag 4",
            name: "Unterkörper B",
            tag: "FR",
            color: "#EC4899",
            muscles: ["Quadrizeps", "Gesäß", "Hinterschenkel", "Waden", "Core"],
            exercises: [
              exercise("Stationary Dumbbell Split Squat", "Quadrizeps", true, "8–12 je Seite", 120, {
                note: "Beide Füsse am Boden, kein Bulgarian Split Squat. Beide Seiten ergeben einen Satz; Pause danach.",
              }),
              exercise("Weighted Glute Bridge", "Gesäß", true, "10–15", 90, {
                weightBasis: "external",
                note: "Am Boden; eine gepolsterte Hantel auf der Hüfte. Gewicht dieser einen Hantel erfassen.",
              }),
              exercise("Romanian Deadlift", "Hinterschenkel", false, "10–15", 120, {
                note: "Kontrollierte Hüftbewegung; Kopf neutral halten.",
              }),
              exercise("Standing Calf Raises", "Waden", false, "12–20", 60, {
                bw: true,
                note: "Einbeinig auf einer Stufe mit Kurzhantel möglich.",
              }),
              exercise("Ab Wheel Rollouts", "Core", false, "5–8", 60, {
                bw: true,
                note: "Aus dem 4er-Split übernommen. Kurzer, kontrollierter Bewegungsweg; kein Hohlkreuz.",
              }),
              coreStability(pi),
            ],
          },
          {
            id: "d5",
            label: "Tag 5",
            name: "Cardio nach Wahl",
            tag: "SA",
            color: "#10B981",
            muscles: ["Ausdauer"],
            flexibleCardio: true,
            exercises: [],
            note: "Bike-Ausfahrt in Zone 2 oder 30–45 Minuten spazieren oder 20–30 Minuten Zone 2. Eine Bike-Ausfahrt ersetzt diesen Cardio-Slot.",
          },
        ];
        const [mainSets, accessorySets] = phase.setsFor;
        for (const day of days) {
          day.duration = day.flexibleCardio ? "flexibel" : "45–60 Min.";
          day.exercises = day.exercises.map((ex, i) => ({
            ...ex,
            id: `${phase.id}_${day.id}_${i}`,
            sets: ex.main ? mainSets : accessorySets,
          }));
        }
        const { setsFor, ...meta } = phase;
        return [
          phase.id,
          {
            ...meta,
            label: `Phase ${pi + 1}`,
            restTimer: 120,
            restLabel: "120 s Grundübungen, 60–90 s kleine Übungen",
            version: VERSION,
            schedule: { 1: "d1", 2: "d4", 3: "d2", 5: "d3", 6: "d5" },
            days,
          },
        ];
      }),
    );
  }
  return { VERSION, buildPlans };
});
