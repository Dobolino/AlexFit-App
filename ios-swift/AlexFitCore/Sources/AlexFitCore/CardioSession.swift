/// Freies Cardio oder Intervalle. Die Zeit kommt immer von aussen, in Millisekunden.
/// Dadurch stimmt der Stand auch nach Sperre, Unterbrechung oder Neustart.
public struct CardioSession: Hashable, Codable, Sendable {
    public enum Mode: String, Codable, Sendable { case free, intervals }
    public enum Status: String, Codable, Sendable { case running, paused, finished }
    public enum Phase: String, Codable, Sendable { case free, work, rest }

    public struct Intervals: Hashable, Codable, Sendable {
        public let workSeconds: Int
        public let restSeconds: Int
        public let rounds: Int
        /// Belastung 1–3600 s, Erholung 0–3600 s, 1–100 Runden.
        public init?(workSeconds: Int, restSeconds: Int, rounds: Int) {
            guard (1...3600).contains(workSeconds), (0...3600).contains(restSeconds), (1...100).contains(rounds) else { return nil }
            self.workSeconds = workSeconds; self.restSeconds = restSeconds; self.rounds = rounds
        }
    }

    /// Ein bevorstehender Wechsel, zum Beispiel für Mitteilungen.
    public struct Event: Hashable, Sendable {
        public enum Kind: Sendable { case work, rest, finish }
        public let at: Int
        public let kind: Kind
        /// Runde, die nach dem Wechsel gilt.
        public let round: Int
    }

    public let type: CardioType
    public let mode: Mode
    public let intervals: Intervals
    /// Beginn in Millisekunden, zugleich die Kennung der Einheit.
    public let startedAt: Int
    public private(set) var status = Status.running
    public private(set) var phase: Phase
    public private(set) var round = 1
    /// Trainingszeit samt Erholung, ohne manuelle Pausen.
    public private(set) var elapsedMs = 0
    public private(set) var remainingMs: Int
    public private(set) var completedRounds = 0
    public private(set) var skippedPhases = 0
    /// Alle Intervalle vollständig absolviert.
    public private(set) var isComplete = false
    private var anchor: Int
    /// Manuelle Pausen mit echter Uhrzeit, je Beginn und Ende. Fehlt bei Einheiten aus älteren Versionen.
    public private(set) var pauses: [[Int]]?
    private var pausedAt: Int?

    /// Ohne `intervals` startet ein freies Training.
    public init(type: CardioType, intervals: Intervals? = nil, at now: Int) {
        self.type = type
        mode = intervals == nil ? .free : .intervals
        self.intervals = intervals ?? Intervals(workSeconds: 60, restSeconds: 0, rounds: 1)!
        phase = intervals == nil ? .free : .work
        remainingMs = intervals.map { $0.workSeconds * 1000 } ?? 0
        anchor = now
        startedAt = now
        pauses = []
    }

    /// Letzter gespeicherter Stand der laufenden Zeit.
    public var lastSync: Int { anchor }
    /// Ende der Trainingszeit. Eine Pause am Schluss zählt nicht dazu.
    public var endedAt: Int? { status == .finished ? pausedAt ?? anchor : nil }

    /// Ende der laufenden Phase.
    public var phaseEndsAt: Int? { status == .running && mode == .intervals ? anchor + remainingMs : nil }

    /// Rechnet die vergangene Zeit ein, auch über mehrere Phasen hinweg.
    public mutating func sync(at now: Int) {
        guard status == .running else { return }
        var delta = max(0, now - anchor)
        if mode == .intervals {
            while status == .running, delta >= remainingMs {
                delta -= remainingMs
                elapsedMs += remainingMs
                anchor += remainingMs
                advance(skipped: false)
            }
            guard status == .running else { return }
            remainingMs -= delta
        }
        elapsedMs += delta
        anchor = now
    }

    public mutating func pause(at now: Int) {
        sync(at: now)
        pauseAtLastSync()
    }

    /// Hält beim letzten gespeicherten Stand an, zum Beispiel nach einem Neustart. Die Zeit seither zählt nicht.
    public mutating func pauseAtLastSync() {
        guard status == .running else { return }
        status = .paused
        pausedAt = anchor
    }

    public mutating func resume(at now: Int) {
        guard status == .paused else { return }
        status = .running
        if let pausedAt, now > pausedAt { pauses?.append([pausedAt, now]) }
        pausedAt = nil
        anchor = now
    }

    /// Springt zur nächsten Phase. Eine übersprungene Belastung zählt nicht als absolviert.
    public mutating func skip(at now: Int) {
        sync(at: now)
        guard mode == .intervals, status != .finished else { return }
        advance(skipped: true)
        anchor = now
    }

    public mutating func finish(at now: Int) {
        sync(at: now)
        status = .finished
    }

    private mutating func advance(skipped: Bool) {
        if skipped { skippedPhases += 1 }
        if phase == .work {
            if !skipped { completedRounds += 1 }
            if round == intervals.rounds {
                remainingMs = 0
                status = .finished
                isComplete = completedRounds == intervals.rounds
                return
            }
            if intervals.restSeconds > 0 { phase = .rest } else { round += 1 }
        } else {
            round += 1
            phase = .work
        }
        remainingMs = (phase == .rest ? intervals.restSeconds : intervals.workSeconds) * 1000
    }

    /// Alle kommenden Wechsel, solange nichts angetippt wird.
    public var upcomingEvents: [Event] {
        var copy = self, events: [Event] = []
        while let end = copy.phaseEndsAt {
            copy.sync(at: end)
            let kind: Event.Kind = copy.status == .finished ? .finish : copy.phase == .rest ? .rest : .work
            events.append(Event(at: end, kind: kind, round: copy.round))
        }
        return events
    }
}
