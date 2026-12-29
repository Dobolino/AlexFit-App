import ActivityKit
import AlarmKit
import HealthKit
import SwiftUI
import UserNotifications

/// Gruppen von Mitteilungen. Jede wird immer als Ganzes ersetzt.
enum SignalGroup: String, CaseIterable, Sendable { case reminder, rest, interval }

struct SignalNote: Hashable, Sendable {
    let at: Date
    let title: String
    let body: String
}

/// Verbindung zu den Diensten von iOS. In den Tests ersetzt durch eine Attrappe.
@MainActor
protocol SignalGateway: AnyObject {
    /// `nil`, solange noch nie gefragt wurde.
    func mayNotify() async -> Bool?
    func askToNotify() async -> Bool
    func replace(_ group: SignalGroup, with notes: [SignalNote]) async
    /// Räumt schon angezeigte Mitteilungen weg.
    func clearShown(_ group: SignalGroup)

    var mayAlarm: Bool? { get }
    func askToAlarm() async -> Bool
    /// Höchstens ein Wecker. `nil` löscht ihn. Liefert, ob er gestellt ist.
    func setAlarm(_ note: SignalNote?) async -> Bool

    /// Zeigt oder ändert die Live-Aktivität. `nil` beendet alle. Neu starten geht nur im Vordergrund.
    func show(_ activity: TrainingActivity?, _ state: TrainingActivity.ContentState?, mayStart: Bool) async
    /// Hält die App bei gesperrtem Bildschirm aktiv.
    func keepAwake(_ type: HKWorkoutActivityType?) -> Bool
}

struct RestAlarm: AlarmMetadata {}

@MainActor
final class SystemSignals: NSObject, SignalGateway {
    private let center = UNUserNotificationCenter.current()
    private var session: HKWorkoutSession?
    private var started: String?

    // MARK: Mitteilungen

    func mayNotify() async -> Bool? {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: nil
        case .denied: false
        default: true
        }
    }
    func askToNotify() async -> Bool { (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false }

    func replace(_ group: SignalGroup, with notes: [SignalNote]) async {
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(group.rawValue) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        for (index, note) in notes.enumerated() {
            let seconds = note.at.timeIntervalSinceNow
            guard seconds > 0 else { continue }
            let content = UNMutableNotificationContent()
            content.title = note.title
            content.body = note.body
            content.sound = .default
            content.threadIdentifier = group.rawValue
            // Erinnerungen folgen der Uhr des iPhones, Pausen und Intervalle der vergangenen Zeit.
            let trigger: UNNotificationTrigger = group == .reminder
                ? UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: note.at), repeats: false)
                : UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: "\(group.rawValue)-\(index)", content: content, trigger: trigger))
        }
    }
    func clearShown(_ group: SignalGroup) {
        // Die Kennungen sind fortlaufend, siehe oben.
        center.removeDeliveredNotifications(withIdentifiers: (0..<64).map { "\(group.rawValue)-\($0)" })
    }

    // MARK: Wecker

    private static let alarmID = UUID(uuidString: "A1EF0000-0000-4000-8000-000000000001")!

    var mayAlarm: Bool? {
        switch AlarmManager.shared.authorizationState {
        case .notDetermined: nil
        case .authorized: true
        default: false
        }
    }
    func askToAlarm() async -> Bool { (try? await AlarmManager.shared.requestAuthorization()) == .authorized }

    func setAlarm(_ note: SignalNote?) async -> Bool {
        let manager = AlarmManager.shared
        if (try? manager.alarms.contains { $0.id == Self.alarmID }) != false { try? manager.cancel(id: Self.alarmID) }
        guard let note, note.at > .now else { return false }
        let title = LocalizedStringResource(stringLiteral: note.title)
        let alert = if #available(iOS 26.1, *) {
            AlarmPresentation.Alert(title: title)
        } else {
            AlarmPresentation.Alert(title: title, stopButton: AlarmButton(text: "Stopp", textColor: .white, systemImageName: "stop.fill"))
        }
        let attributes = AlarmAttributes<RestAlarm>(presentation: AlarmPresentation(alert: alert), tintColor: .violet)
        do {
            _ = try await manager.schedule(id: Self.alarmID, configuration: .alarm(schedule: .fixed(note.at), attributes: attributes))
            return true
        } catch { return false }
    }

    // MARK: Live-Aktivität

    func show(_ activity: TrainingActivity?, _ state: TrainingActivity.ContentState?, mayStart: Bool) async {
        await Self.end(except: state == nil ? nil : activity?.id)
        guard let activity, let state else { started = nil; return }
        let content = ActivityContent(state: state, staleDate: state.changesAt)
        if await Self.update(activity.id, content) { return }
        if mayStart, started != activity.id, ActivityAuthorizationInfo().areActivitiesEnabled {
            // Nur einmal pro Einheit. Wer die Anzeige wegwischt, will sie nicht gleich wieder.
            if (try? Activity.request(attributes: activity, content: content)) != nil { started = activity.id }
        }
    }

    nonisolated private static func end(except id: String?) async {
        for activity in Activity<TrainingActivity>.activities where activity.attributes.id != id { await activity.end(nil, dismissalPolicy: .immediate) }
    }
    nonisolated private static func update(_ id: String, _ content: ActivityContent<TrainingActivity.ContentState>) async -> Bool {
        guard let activity = Activity<TrainingActivity>.activities.first(where: { $0.attributes.id == id }) else { return false }
        await activity.update(content)
        return true
    }

    // MARK: Aktiv bleiben

    func keepAwake(_ type: HKWorkoutActivityType?) -> Bool {
        if let session, type == nil || session.workoutConfiguration.activityType != type || session.state == .ended {
            session.end()
            self.session = nil
        }
        guard let type, session == nil else { return session != nil }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = type
        guard let new = try? HKWorkoutSession(healthStore: HealthKitGateway.store, configuration: configuration) else { return false }
        new.startActivity(with: .now)
        session = new
        return true
    }
}
