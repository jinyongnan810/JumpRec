//
//  JumpRecHomeWidget.swift
//  JumpRecLiveActivityExtension
//

import SwiftUI
import WidgetKit

struct JumpRecHomeWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct JumpRecHomeWidgetProvider: TimelineProvider {
    func placeholder(in _: Context) -> JumpRecHomeWidgetEntry {
        JumpRecHomeWidgetEntry(
            date: .now,
            snapshot: WidgetSnapshot(todayJumps: 1200, weekWorkouts: 4, weekJumps: 4800)
        )
    }

    func getSnapshot(in _: Context, completion: @escaping (JumpRecHomeWidgetEntry) -> Void) {
        let entry = JumpRecHomeWidgetEntry(
            date: .now,
            snapshot: WidgetSnapshotStore.load() ?? WidgetSnapshot(todayJumps: 1200, weekWorkouts: 4, weekJumps: 4800)
        )
        completion(entry)
    }

    func getTimeline(in _: Context, completion: @escaping (Timeline<JumpRecHomeWidgetEntry>) -> Void) {
        let now = Date()
        let snapshot = WidgetSnapshotStore.load(referenceDate: now)
            ?? WidgetSnapshot(todayJumps: 0, weekWorkouts: 0, weekJumps: 0, updatedAt: now)
        let entry = JumpRecHomeWidgetEntry(date: now, snapshot: snapshot)

        // Reset stale daily totals cleanly after midnight.
        let nextMidnight = Calendar.current.startOfDay(for: now.addingTimeInterval(86400))
        completion(Timeline(entries: [entry], policy: .after(nextMidnight)))
    }
}

struct JumpRecHomeWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: JumpRecHomeWidgetEntry

    private static let startURL = URL(string: "jumprec://start")!

    var body: some View {
        Group {
            switch family {
            case .systemMedium:
                mediumView
            default:
                smallView
            }
        }
        .widgetURL(Self.startURL)
        .containerBackground(AppColors.bgPrimary, for: .widget)
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "figure.jumprope")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppColors.accent)
                Text("JumpRec")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppColors.textSecondary)
            }

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.snapshot.todayJumps.formatted())
                    .font(.system(size: 32, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(AppColors.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)

                Text("Jumps today")
                    .font(.caption2)
                    .foregroundStyle(AppColors.textSecondary)
            }

            Text(String(format: String(localized: "%lld this week"), Int64(entry.snapshot.weekWorkouts)))
                .font(.caption2.weight(.medium))
                .foregroundStyle(AppColors.textMuted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var mediumView: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "figure.jumprope")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppColors.accent)
                    Text("JumpRec")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppColors.textPrimary)
                }

                Spacer(minLength: 0)

                Text(entry.snapshot.todayJumps.formatted())
                    .font(.system(size: 38, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(AppColors.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)

                Text("Jumps today")
                    .font(.caption)
                    .foregroundStyle(AppColors.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 10) {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("THIS WEEK")
                        .font(.caption2.weight(.semibold))
                        .tracking(1)
                        .foregroundStyle(AppColors.textMuted)

                    Text(String(format: String(localized: "%lld workouts"), Int64(entry.snapshot.weekWorkouts)))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppColors.textPrimary)

                    Text(String(format: String(localized: "%@ jumps"), entry.snapshot.weekJumps.formatted()))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(AppColors.textSecondary)
                }

                Spacer(minLength: 0)

                HStack(spacing: 4) {
                    Image(systemName: "play.fill")
                        .font(.caption2.weight(.bold))
                    Text("START")
                        .font(.caption.weight(.bold))
                }
                .foregroundStyle(AppColors.accentForeground)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(AppColors.accent, in: Capsule())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct JumpRecHomeWidget: Widget {
    let kind = "JumpRecHomeWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: JumpRecHomeWidgetProvider()) { entry in
            JumpRecHomeWidgetView(entry: entry)
        }
        .configurationDisplayName("JumpRec Stats")
        .description("View today's jumps and weekly workouts, and tap to start.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

#Preview(as: .systemSmall) {
    JumpRecHomeWidget()
} timeline: {
    JumpRecHomeWidgetEntry(date: .now, snapshot: WidgetSnapshot(todayJumps: 1248, weekWorkouts: 4, weekJumps: 4820))
}

#Preview(as: .systemMedium) {
    JumpRecHomeWidget()
} timeline: {
    JumpRecHomeWidgetEntry(date: .now, snapshot: WidgetSnapshot(todayJumps: 1248, weekWorkouts: 4, weekJumps: 4820))
}
