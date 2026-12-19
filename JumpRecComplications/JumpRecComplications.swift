import SwiftUI
import WidgetKit

/// Matches `WidgetSnapshot` encoded by `JumpRecShared` in the shared App Group container.
struct ComplicationSnapshot: Codable {
    let todayJumps: Int
    let weekWorkouts: Int
    let weekJumps: Int
    let updatedAt: Date

    static let empty = ComplicationSnapshot(todayJumps: 0, weekWorkouts: 0, weekJumps: 0, updatedAt: .now)

    func normalized(for referenceDate: Date, calendar: Calendar = .current) -> ComplicationSnapshot {
        let sameDay = calendar.isDate(updatedAt, inSameDayAs: referenceDate)
        let sameWeek = calendar.isDate(updatedAt, equalTo: referenceDate, toGranularity: .weekOfYear)
        return ComplicationSnapshot(
            todayJumps: sameDay ? todayJumps : 0,
            weekWorkouts: sameWeek ? weekWorkouts : 0,
            weekJumps: sameWeek ? weekJumps : 0,
            updatedAt: updatedAt
        )
    }

    static func load(referenceDate: Date = .now) -> ComplicationSnapshot {
        guard let defaults = UserDefaults(suiteName: "group.com.kinn.JumpRec"),
              let data = defaults.data(forKey: "widgetSnapshot"),
              let decoded = try? JSONDecoder().decode(ComplicationSnapshot.self, from: data)
        else {
            return .empty
        }
        return decoded.normalized(for: referenceDate)
    }
}

struct JumpRecComplicationEntry: TimelineEntry {
    let date: Date
    let snapshot: ComplicationSnapshot
}

struct JumpRecComplicationProvider: TimelineProvider {
    func placeholder(in _: Context) -> JumpRecComplicationEntry {
        JumpRecComplicationEntry(
            date: .now,
            snapshot: ComplicationSnapshot(todayJumps: 1200, weekWorkouts: 4, weekJumps: 4800, updatedAt: .now)
        )
    }

    func getSnapshot(in _: Context, completion: @escaping (JumpRecComplicationEntry) -> Void) {
        completion(JumpRecComplicationEntry(date: .now, snapshot: ComplicationSnapshot.load()))
    }

    func getTimeline(in _: Context, completion: @escaping (Timeline<JumpRecComplicationEntry>) -> Void) {
        let now = Date()
        let entry = JumpRecComplicationEntry(date: now, snapshot: ComplicationSnapshot.load(referenceDate: now))
        // Refresh at midnight so stale daily totals reset to zero automatically.
        let nextMidnight = Calendar.current.startOfDay(for: now.addingTimeInterval(86400))
        completion(Timeline(entries: [entry], policy: .after(nextMidnight)))
    }
}

struct JumpRecComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: JumpRecComplicationEntry

    private var compactJumpCount: String {
        let count = entry.snapshot.todayJumps
        if count >= 10000 {
            return String(format: "%.0fK", Double(count) / 1000.0)
        }
        if count >= 1000 {
            return String(format: "%.1fK", Double(count) / 1000.0)
        }
        return "\(count)"
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Label {
                    if entry.snapshot.todayJumps > 0 {
                        Text(String(format: String(localized: "%@ jumps"), entry.snapshot.todayJumps.formatted()))
                    } else {
                        Text("JumpRec")
                    }
                } icon: {
                    Image("JumpRecComplicationIcon")
                        .renderingMode(.template)
                }
            case .accessoryRectangular:
                HStack(spacing: 8) {
                    appIcon
                    VStack(alignment: .leading, spacing: 2) {
                        if entry.snapshot.todayJumps > 0 {
                            Text(String(format: String(localized: "%@ jumps"), entry.snapshot.todayJumps.formatted()))
                                .font(.headline)
                                .widgetAccentable()
                            Text(String(format: String(localized: "%lld this week"), Int64(entry.snapshot.weekWorkouts)))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("JumpRec")
                                .font(.headline)
                            Text(
                                entry.snapshot.weekWorkouts > 0
                                    ? String(format: String(localized: "%lld this week"), Int64(entry.snapshot.weekWorkouts))
                                    : String(localized: "Open JumpRec")
                            )
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            case .accessoryCorner:
                appIcon
                    .widgetLabel {
                        if entry.snapshot.todayJumps > 0 {
                            Text(compactJumpCount)
                        } else {
                            Text("JumpRec")
                        }
                    }
            default:
                ZStack {
                    AccessoryWidgetBackground()
                    if entry.snapshot.todayJumps > 0 {
                        VStack(spacing: 0) {
                            Image("JumpRecComplicationIcon")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 16, height: 16)
                                .widgetAccentable()
                            Text(compactJumpCount)
                                .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    } else {
                        appIcon
                    }
                }
            }
        }
        .accessibilityLabel(accessibilityText)
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private var accessibilityText: Text {
        if entry.snapshot.todayJumps > 0 {
            return Text(String(format: String(localized: "JumpRec: %@ jumps today"), entry.snapshot.todayJumps.formatted()))
        }
        return Text("Open JumpRec")
    }

    private var appIcon: some View {
        Image("JumpRecComplicationIcon")
            .resizable()
            .scaledToFit()
            .frame(width: 28, height: 28)
            .widgetAccentable()
    }
}

struct JumpRecComplications: Widget {
    let kind = "JumpRecComplications"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: JumpRecComplicationProvider()) { entry in
            JumpRecComplicationView(entry: entry)
        }
        .configurationDisplayName("JumpRec")
        .description("See today's jumps and weekly workouts, or open JumpRec.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline, .accessoryRectangular])
    }
}

#Preview(as: .accessoryCircular) {
    JumpRecComplications()
} timeline: {
    JumpRecComplicationEntry(date: .now, snapshot: ComplicationSnapshot(todayJumps: 1248, weekWorkouts: 4, weekJumps: 4820, updatedAt: .now))
}

#Preview(as: .accessoryRectangular) {
    JumpRecComplications()
} timeline: {
    JumpRecComplicationEntry(date: .now, snapshot: ComplicationSnapshot(todayJumps: 1248, weekWorkouts: 4, weekJumps: 4820, updatedAt: .now))
}

#Preview(as: .accessoryInline) {
    JumpRecComplications()
} timeline: {
    JumpRecComplicationEntry(date: .now, snapshot: ComplicationSnapshot(todayJumps: 1248, weekWorkouts: 4, weekJumps: 4820, updatedAt: .now))
}

#Preview(as: .accessoryCorner) {
    JumpRecComplications()
} timeline: {
    JumpRecComplicationEntry(date: .now, snapshot: ComplicationSnapshot(todayJumps: 1248, weekWorkouts: 4, weekJumps: 4820, updatedAt: .now))
}
