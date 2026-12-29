import Testing
@testable import AlexFitCore

/// Vorschau für Widget und Erinnerungen. Alle Daten sind erfunden.
@Suite struct OutlookTests {
    let monday = day("2027-01-04")

    @Test func futureDaysIgnoreWhatRunsNow() throws {
        var data = AppData(startingOn: monday)
        let plan = data.outlook(from: monday, days: 7)
        #expect(plan.map(\.day) == (0..<7).map { monday + $0 } && plan.contains { $0.state == .planned } && plan.contains { $0.state == .rest })
        data.activeCardio = CardioSession(type: .rowing, at: 0)
        let running = data.outlook(from: monday, days: 7)
        #expect(running[0].state == .running && running[0].type == "rowing" && Array(running.dropFirst()) == Array(plan.dropFirst()))
    }

    @Test func remindersSkipDoneSkippedAndPastTimes() throws {
        var data = AppData(startingOn: monday)
        let times = Dictionary(uniqueKeysWithValues: (0..<7).map { ($0, 1080) })
        let all = data.trainingReminders(times: times, from: monday, minuteNow: 600, days: 7)
        let first = try #require(all.first)
        #expect(all.allSatisfy { $0.minute == 1080 && $0.title.hasPrefix("Heute: ") })
        // Nur gewählte Wochentage, und heute nur, solange die Zeit noch kommt.
        #expect(data.trainingReminders(times: [first.day.weekday: 1080], from: monday, minuteNow: 600, days: 7) == [first])
        #expect(!data.trainingReminders(times: times, from: first.day, minuteNow: 1080, days: 7).contains(first))
        let isSkipped = data.skip(first.day, today: monday)
        #expect(isSkipped)
        #expect(data.trainingReminders(times: times, from: monday, minuteNow: 600, days: 7) == Array(all.dropFirst()))
        data.pauseStreak(.holiday, from: monday, today: monday)
        #expect(data.trainingReminders(times: times, from: monday, minuteNow: 600).isEmpty)
    }
}
