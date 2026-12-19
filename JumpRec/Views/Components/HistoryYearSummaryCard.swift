//
//  HistoryYearSummaryCard.swift
//  JumpRec
//

import Charts
import SwiftUI

/// Displays the year header card used in the annual history tab.
/// Matches the visual styling, padding, and chevron controls of `HistoryCalendarView`.
struct HistoryYearSummaryCard: View {
    @Environment(\.locale) private var locale

    /// The numeric year being displayed (e.g. 2026).
    let year: Int
    /// Total jump count for the year.
    let totalJumps: Int
    /// Total number of workouts recorded in the year.
    let workoutCount: Int
    /// Monthly jump totals ordered January through December.
    var monthlyJumps: [Int] = Array(repeating: 0, count: 12)
    /// Action triggered when navigating to the previous year.
    let onPreviousYear: () -> Void
    /// Action triggered when navigating to the next year.
    let onNextYear: () -> Void

    /// Minimum horizontal translation required to trigger a swipe navigation between years.
    private let swipeThreshold: CGFloat = 50

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Button(action: onPreviousYear) {
                    Image(systemName: "chevron.left")
                        .font(AppFonts.sectionIcon)
                        .foregroundStyle(AppColors.textSecondary)
                        .frame(width: 32, height: 32)
                }
                .appGlassButton()
                .buttonBorderShape(.circle)
                .accessibilityLabel(Text(String(localized: "Previous year")))
                .accessibilityHint(Text(String(localized: "Shows the previous year of workouts.")))

                Spacer()

                // Render verbatim unformatted string so "2026" is never displayed with grouping commas (e.g. "2,026").
                Text(verbatim: String(year))
                    .font(AppFonts.cardTitle)
                    .foregroundStyle(AppColors.textPrimary)

                Spacer()

                Button(action: onNextYear) {
                    Image(systemName: "chevron.right")
                        .font(AppFonts.sectionIcon)
                        .foregroundStyle(AppColors.textSecondary)
                        .frame(width: 32, height: 32)
                }
                .appGlassButton()
                .buttonBorderShape(.circle)
                .accessibilityLabel(Text(String(localized: "Next year")))
                .accessibilityHint(Text(String(localized: "Shows the next year of workouts.")))
            }

            VStack(spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(formattedJumps)
                        .font(AppFonts.metricValueXLMonospaced)
                        .foregroundStyle(AppColors.accent)

                    Text(String(localized: "JUMPS"))
                        .font(AppFonts.eyebrowLabel)
                        .tracking(2)
                        .foregroundStyle(AppColors.textMuted)
                }

                Text(subtitleText)
                    .font(AppFonts.bodySmall)
                    .foregroundStyle(AppColors.textSecondary)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)

            monthlyBarChart
        }
        .padding(16)
        .background(AppColors.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .gesture(
            DragGesture(minimumDistance: 20)
                .onEnded { value in
                    let horizontal = value.translation.width
                    let vertical = value.translation.height

                    guard abs(horizontal) > abs(vertical), abs(horizontal) > swipeThreshold else { return }

                    if horizontal < 0 {
                        onNextYear()
                    } else {
                        onPreviousYear()
                    }
                }
        )
    }

    /// Renders a compact 12-month bar chart of jump totals inside the year card.
    private var monthlyBarChart: some View {
        let monthLabels = localizedMonthLabels
        let entries = (0 ..< 12).map { index in
            MonthlyJumpBar(
                monthIndex: index,
                label: monthLabels[index],
                jumps: index < monthlyJumps.count ? monthlyJumps[index] : 0
            )
        }
        let maxJumps = max(entries.map(\.jumps).max() ?? 0, 1)

        return Chart(entries) { entry in
            BarMark(
                x: .value("Month", entry.monthIndex),
                y: .value("Jumps", entry.jumps)
            )
            .cornerRadius(4)
            .foregroundStyle(entry.jumps > 0 ? AppColors.accent : AppColors.tabInactive.opacity(0.2))
        }
        .chartLegend(.hidden)
        .chartXScale(domain: -0.5 ... 11.5)
        .chartYScale(domain: 0 ... maxJumps)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: Array(0 ..< 12)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0))
                AxisTick(stroke: StrokeStyle(lineWidth: 0))
                AxisValueLabel {
                    if let index = value.as(Int.self), entries.indices.contains(index) {
                        Text(entries[index].label)
                            .font(AppFonts.graphAxisMonospaced)
                            .foregroundStyle(entries[index].jumps > 0 ? AppColors.textSecondary : AppColors.tabInactive)
                    }
                }
            }
        }
        .frame(height: 84)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Monthly jumps chart"))
        .accessibilityValue(Text(accessibilityChartSummary))
    }

    /// Short month labels aligned to the active locale.
    private var localizedMonthLabels: [String] {
        var calendar = Calendar.current
        calendar.locale = locale
        let symbols = calendar.veryShortStandaloneMonthSymbols
        guard symbols.count == 12 else {
            return (1 ... 12).map(String.init)
        }
        return symbols
    }

    /// Summarizes the most active month for VoiceOver.
    private var accessibilityChartSummary: String {
        guard let peak = monthlyJumps.enumerated().max(by: { $0.element < $1.element }), peak.element > 0 else {
            return String(localized: "No jumps recorded")
        }
        var calendar = Calendar.current
        calendar.locale = locale
        let monthName = calendar.standaloneMonthSymbols.indices.contains(peak.offset)
            ? calendar.standaloneMonthSymbols[peak.offset]
            : "\(peak.offset + 1)"
        return String(format: String(localized: "Highest month: %@, %@ jumps"), monthName, peak.element.formatted())
    }

    /// Formats the jump count for the large card display (e.g. "142.8K" or "840").
    private var formattedJumps: String {
        if totalJumps >= 10000 {
            return String(format: "%.1fK", Double(totalJumps) / 1000.0)
        }
        return totalJumps.formatted()
    }

    /// Formats the workout subtitle with an ungrouped integer year, such as 2026.
    private var subtitleText: String {
        String(
            format: String(localized: "%lld workouts in %d"),
            Int64(workoutCount),
            year
        )
    }
}

/// Represents one month bar in the annual jump chart.
private struct MonthlyJumpBar: Identifiable {
    let monthIndex: Int
    let label: String
    let jumps: Int

    var id: Int { monthIndex }
}

// MARK: - Preview

#Preview("Populated Year") {
    HistoryYearSummaryCard(
        year: 2026,
        totalJumps: 142_800,
        workoutCount: 186,
        monthlyJumps: [8200, 9400, 12100, 11400, 14800, 16200, 13900, 15100, 12400, 10800, 9600, 8900],
        onPreviousYear: {},
        onNextYear: {}
    )
    .padding()
    .background(AppColors.bgPrimary)
    .preferredColorScheme(.dark)
}

#Preview("Empty Year") {
    HistoryYearSummaryCard(
        year: 2026,
        totalJumps: 0,
        workoutCount: 0,
        onPreviousYear: {},
        onNextYear: {}
    )
    .padding()
    .background(AppColors.bgPrimary)
    .preferredColorScheme(.dark)
}
