import SwiftUI
import WidgetKit

/// Laufendes Training auf Sperrbildschirm und Dynamic Island.
struct TrainingActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TrainingActivity.self) { context in
            LockScreenActivity(activity: context.attributes, face: context.face)
                .activityBackgroundTint(Color(white: 0.06).opacity(0.75))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(context.attributes.url)
        } dynamicIsland: { context in
            let activity = context.attributes, face = context.face, color = face.color(activity.kind)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(face.label, systemImage: activity.symbol).font(.subheadline.weight(.semibold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ClockText(clock: face.clock).font(.system(.title2).weight(.heavy).width(.condensed)).frame(maxWidth: 90, alignment: .trailing).padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 10) {
                        FaceText(face: face)
                        ActionRow(face: face, color: color)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: face.isRest ? "pause.circle.fill" : activity.symbol).foregroundStyle(color).accessibilityLabel(face.label)
            } compactTrailing: {
                ClockText(clock: face.clock).font(.system(.body).weight(.bold).width(.condensed)).foregroundStyle(color).frame(maxWidth: 52)
            } minimal: {
                Image(systemName: face.isRest ? "pause.circle.fill" : activity.symbol).foregroundStyle(color).accessibilityLabel(face.label)
            }
            .widgetURL(activity.url)
            .keylineTint(color)
        }
    }
}

private extension ActivityViewContext<TrainingActivity> {
    /// Nach dem Ende der Restzeit gilt die vorbereitete zweite Anzeige.
    var face: TrainingActivity.Face { isStale ? state.later ?? state.now : state.now }
}

private extension TrainingActivity {
    var url: URL? { URL(string: "alexfit://\(kind.rawValue)") }
}

private extension TrainingActivity.Face {
    /// Feste helle Töne, denn der Hintergrund ist immer dunkel.
    func color(_ kind: TrainingActivity.Kind) -> Color {
        if isRest { return Color(hex: "#60A5FA") }
        return Color(hex: kind == .strength ? "#A78BFA" : "#2DD4BF")
    }
}

private struct LockScreenActivity: View {
    let activity: TrainingActivity
    let face: TrainingActivity.Face

    var body: some View {
        let color = face.color(activity.kind)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Label(face.label, systemImage: activity.symbol).font(.subheadline.weight(.semibold)).foregroundStyle(color)
                    FaceText(face: face)
                }
                Spacer(minLength: 0)
                ClockText(clock: face.clock).font(.system(size: 40, weight: .heavy).width(.condensed)).frame(maxWidth: 130, alignment: .trailing)
            }
            ActionRow(face: face, color: color)
        }
        .padding(16)
        .foregroundStyle(.white)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

private struct FaceText: View {
    let face: TrainingActivity.Face
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(face.title).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
            Text(face.detail).font(.subheadline).foregroundStyle(.white.opacity(0.7)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Zählt von selbst, ohne dass die App läuft.
private struct ClockText: View {
    let clock: TrainingActivity.Clock
    var body: some View {
        Group {
            switch clock {
            case .down(let range): Text(timerInterval: range, countsDown: true)
            case .up(let start): Text(timerInterval: start...start.addingTimeInterval(86_400), countsDown: false)
            case .still(let text): Text(text)
            }
        }
        .monospacedDigit().multilineTextAlignment(.trailing).lineLimit(1).minimumScaleFactor(0.5)
    }
}

private struct ActionRow: View {
    let face: TrainingActivity.Face
    let color: Color
    var body: some View {
        if !face.actions.isEmpty {
            HStack(spacing: 10) {
                ForEach(Array(face.actions.enumerated()), id: \.element) { index, action in
                    let isMain = index == face.actions.count - 1
                    Button(intent: ActivityActionIntent(action)) {
                        HStack(spacing: 6) {
                            if let symbol = action.symbol { Image(systemName: symbol) }
                            Text(action.title)
                        }
                        .font(.subheadline.weight(.bold)).frame(maxWidth: .infinity, minHeight: 36)
                        .foregroundStyle(isMain ? Color.black : .white)
                        .background(isMain ? AnyShapeStyle(color) : AnyShapeStyle(.white.opacity(0.18)), in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
