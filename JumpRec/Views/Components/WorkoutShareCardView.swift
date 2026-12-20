//
//  WorkoutShareCardView.swift
//  JumpRec
//

import SwiftUI
import UIKit

/// Single breakdown metric displayed on `WorkoutShareCardView`.
struct WorkoutShareDetailStat: Identifiable {
    let id: String
    let label: LocalizedStringKey
    let value: String

    /// Builds ordered breakdown rows, omitting optional metrics that are unavailable for this workout.
    static func items(
        for session: JumpSession,
        derivedMetrics: JumpSession.DerivedMetrics
    ) -> [WorkoutShareDetailStat] {
        var stats: [WorkoutShareDetailStat] = []

        if session.peakRate != nil {
            stats.append(WorkoutShareDetailStat(id: "peak-rate", label: "Peak Rate", value: session.formattedPeakRate()))
        }
        if let caloriesPerMinute = derivedMetrics.caloriesPerMinute {
            stats.append(
                WorkoutShareDetailStat(
                    id: "calories-per-minute",
                    label: "Calories Per Minute",
                    value: localizedCaloriesPerMinuteText(caloriesPerMinute)
                )
            )
        }
        if let rhythmConsistency = derivedMetrics.rhythmConsistency {
            stats.append(
                WorkoutShareDetailStat(
                    id: "rhythm-consistency",
                    label: "Rhythm Consistency",
                    value: localizedPercentText(rhythmConsistency)
                )
            )
        }
        stats.append(
            WorkoutShareDetailStat(
                id: "longest-streak",
                label: "Longest Jump Strikes",
                value: session.formattedLongestStreak
            )
        )
        if session.doubleUndersCount != nil {
            stats.append(
                WorkoutShareDetailStat(
                    id: "double-unders",
                    label: "Double Unders",
                    value: session.formattedDoubleUndersCount()
                )
            )
        }
        stats.append(
            WorkoutShareDetailStat(
                id: "short-breaks",
                label: "Short Breaks",
                value: session.formattedSmallBreaksCount
            )
        )
        stats.append(
            WorkoutShareDetailStat(
                id: "long-breaks",
                label: "Long Breaks",
                value: session.formattedLongBreaksCount
            )
        )
        if session.averageHeartRate != nil {
            stats.append(
                WorkoutShareDetailStat(
                    id: "average-heart-rate",
                    label: "Average Heart Rate",
                    value: session.formattedAverageHeartRate()
                )
            )
        }
        if session.peakHeartRate != nil {
            stats.append(
                WorkoutShareDetailStat(
                    id: "peak-heart-rate",
                    label: "Peak Heart Rate",
                    value: session.formattedPeakHeartRate()
                )
            )
        }

        return stats
    }
}

/// Renders a clean dark-mode workout summary card suitable for sharing as an image.
struct WorkoutShareCardView: View {
    let date: Date
    let jumpCount: Int
    let durationText: String
    let caloriesText: String
    let averageRateText: String
    let rateSamples: [RateSamplePoint]
    let detailStats: [WorkoutShareDetailStat]
    let accentColor: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header

            heroSummary

            HStack(spacing: 10) {
                shareStat(label: "DURATION", value: durationText)
                shareStat(label: "CALORIES", value: caloriesText)
                shareStat(label: "AVG RATE", value: averageRateText)
            }

            if rateSamples.count >= 2 {
                rateChartCard
            }

            if !detailStats.isEmpty {
                breakdownCard
            }
        }
        .padding(24)
        .frame(width: 360)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(AppColors.bgPrimary)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(accentColor.opacity(0.3), lineWidth: 1.5)
        )
    }

    // MARK: - Private Subviews

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "figure.jumprope")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(accentColor)
            Text("JumpRec")
                .font(AppFonts.cardTitle)
                .foregroundStyle(AppColors.textPrimary)
            Spacer()
        }
    }

    private var heroSummary: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(date.formatted(date: .abbreviated, time: .shortened))
                .font(AppFonts.bodySmall)
                .foregroundStyle(AppColors.textSecondary)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(jumpCount.formatted())
                    .font(.system(size: 54, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(accentColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)

                Text("JUMPS")
                    .font(AppFonts.eyebrowLabel)
                    .tracking(2)
                    .foregroundStyle(AppColors.textMuted)
            }
        }
    }

    private var rateChartCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("JUMPING RATE")
                .font(AppFonts.eyebrowLabel)
                .tracking(2)
                .foregroundStyle(AppColors.textMuted)

            JumpingRateGraphView(samples: rateSamples, accentColor: accentColor)
                .frame(height: 130)
        }
        .padding(14)
        .background(AppColors.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var breakdownCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("WORKOUT BREAKDOWN")
                .font(AppFonts.eyebrowLabel)
                .tracking(2)
                .foregroundStyle(AppColors.textMuted)

            VStack(spacing: 0) {
                ForEach(Array(detailStats.enumerated()), id: \.element.id) { index, stat in
                    HStack(spacing: 12) {
                        Text(stat.label)
                            .font(AppFonts.badgeLabel)
                            .foregroundStyle(AppColors.textSecondary)
                            .lineLimit(1)

                        Spacer(minLength: 8)

                        Text(stat.value)
                            .font(AppFonts.metricDetailMonospaced)
                            .foregroundStyle(AppColors.textPrimary)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 8)

                    if index < detailStats.count - 1 {
                        Rectangle()
                            .fill(AppColors.tabInactive.opacity(0.25))
                            .frame(height: 0.5)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .background(AppColors.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func shareStat(label: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(AppFonts.eyebrowLabel)
                .tracking(1.5)
                .foregroundStyle(AppColors.textMuted)
            Text(value)
                .font(AppFonts.metricDetailMonospaced)
                .foregroundStyle(AppColors.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AppColors.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Toolbar/overlay share button that renders `WorkoutShareCardView` once and presents a `ShareLink`.
struct WorkoutShareButton: View {
    let date: Date
    let jumpCount: Int
    let durationText: String
    let caloriesText: String
    let averageRateText: String
    let rateSamples: [RateSamplePoint]
    let detailStats: [WorkoutShareDetailStat]

    @State private var renderedImage: UIImage?

    private var renderCacheKey: String {
        let statsKey = detailStats.map { "\($0.id)=\($0.value)" }.joined(separator: ",")
        return "\(date.timeIntervalSince1970)-\(jumpCount)-\(durationText)-\(caloriesText)-\(averageRateText)-\(rateSamples.count)-\(statsKey)-\(AppAppearance.shared.accent.rawValue)"
    }

    var body: some View {
        Group {
            if let renderedImage {
                let shareImage = Image(uiImage: renderedImage)
                ShareLink(
                    item: shareImage,
                    preview: SharePreview(
                        String(format: String(localized: "%@ jumps"), jumpCount.formatted()),
                        image: shareImage
                    )
                ) {
                    Label("Share Workout", systemImage: "square.and.arrow.up")
                }
            } else {
                Image(systemName: "square.and.arrow.up")
                    .foregroundStyle(AppColors.textMuted)
                    .accessibilityLabel(Text("Share Workout"))
            }
        }
        .task(id: renderCacheKey) {
            renderShareImage()
        }
    }

    @MainActor
    private func renderShareImage() {
        let card = WorkoutShareCardView(
            date: date,
            jumpCount: jumpCount,
            durationText: durationText,
            caloriesText: caloriesText,
            averageRateText: averageRateText,
            rateSamples: rateSamples,
            detailStats: detailStats,
            accentColor: AppColors.accent
        )
        .environment(\.colorScheme, .dark)

        let renderer = ImageRenderer(content: card)
        renderer.scale = 3.0
        renderedImage = renderer.uiImage
    }
}

#Preview("Full Stats") {
    WorkoutShareCardView(
        date: .now,
        jumpCount: 1248,
        durationText: "08:00",
        caloriesText: "214",
        averageRateText: "156/m",
        rateSamples: [
            RateSamplePoint(secondOffset: 0, rate: 92),
            RateSamplePoint(secondOffset: 60, rate: 136),
            RateSamplePoint(secondOffset: 120, rate: 164),
            RateSamplePoint(secondOffset: 180, rate: 176),
            RateSamplePoint(secondOffset: 240, rate: 160),
            RateSamplePoint(secondOffset: 300, rate: 150),
            RateSamplePoint(secondOffset: 360, rate: 158),
            RateSamplePoint(secondOffset: 420, rate: 146),
            RateSamplePoint(secondOffset: 480, rate: 152),
        ],
        detailStats: [
            WorkoutShareDetailStat(id: "peak-rate", label: "Peak Rate", value: "176/m"),
            WorkoutShareDetailStat(id: "calories-per-minute", label: "Calories Per Minute", value: "26.8 kcal/min"),
            WorkoutShareDetailStat(id: "rhythm-consistency", label: "Rhythm Consistency", value: "88%"),
            WorkoutShareDetailStat(id: "longest-streak", label: "Longest Jump Strikes", value: "286"),
            WorkoutShareDetailStat(id: "double-unders", label: "Double Unders", value: "18"),
            WorkoutShareDetailStat(id: "short-breaks", label: "Short Breaks", value: "4"),
            WorkoutShareDetailStat(id: "long-breaks", label: "Long Breaks", value: "1"),
            WorkoutShareDetailStat(id: "average-heart-rate", label: "Average Heart Rate", value: "148 bpm"),
            WorkoutShareDetailStat(id: "peak-heart-rate", label: "Peak Heart Rate", value: "176 bpm"),
        ],
        accentColor: AppColors.accent
    )
    .padding()
    .background(Color.black)
    .preferredColorScheme(.dark)
}

#Preview("Minimal Stats") {
    WorkoutShareCardView(
        date: .now,
        jumpCount: 540,
        durationText: "04:00",
        caloriesText: "72",
        averageRateText: "135/m",
        rateSamples: [
            RateSamplePoint(secondOffset: 0, rate: 110),
            RateSamplePoint(secondOffset: 80, rate: 142),
            RateSamplePoint(secondOffset: 160, rate: 138),
            RateSamplePoint(secondOffset: 240, rate: 148),
        ],
        detailStats: [
            WorkoutShareDetailStat(id: "peak-rate", label: "Peak Rate", value: "148/m"),
            WorkoutShareDetailStat(id: "calories-per-minute", label: "Calories Per Minute", value: "18.0 kcal/min"),
            WorkoutShareDetailStat(id: "rhythm-consistency", label: "Rhythm Consistency", value: "82%"),
            WorkoutShareDetailStat(id: "longest-streak", label: "Longest Jump Strikes", value: "140"),
            WorkoutShareDetailStat(id: "short-breaks", label: "Short Breaks", value: "2"),
            WorkoutShareDetailStat(id: "long-breaks", label: "Long Breaks", value: "0"),
        ],
        accentColor: AppColors.accent
    )
    .padding()
    .background(Color.black)
    .preferredColorScheme(.dark)
}
