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
    /// Monthly workout counts ordered January through December.
    var monthlyWorkoutCounts: [Int] = Array(repeating: 0, count: 12)
    /// The currently selected month number (1 = January, 12 = December), if any.
    var selectedMonth: Int?
    /// Called when a month bar with jumps is tapped or the selection is cleared.
    var onSelectMonth: ((Int?) -> Void)?
    /// Action triggered when navigating to the previous year.
    let onPreviousYear: () -> Void
    /// Action triggered when navigating to the next year.
    let onNextYear: () -> Void
    /// Jumps back to the current year when browsing a different year.
    var onJumpToCurrentYear: (() -> Void)?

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
                    Text(displayedJumpsText)
                        .font(AppFonts.metricValueXLMonospaced)
                        .foregroundStyle(AppColors.accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .contentTransition(.numericText())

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

            if isViewingOtherYear, let onJumpToCurrentYear {
                Button(action: onJumpToCurrentYear) {
                    HStack(spacing: 6) {
                        if yearOffsetFromCurrent > 0 {
                            Image(systemName: "arrow.uturn.backward")
                                .font(AppFonts.badgeIconLabel)
                        }

                        Text("This Year")
                            .font(AppFonts.smallActionLabel)

                        if yearOffsetFromCurrent < 0 {
                            Image(systemName: "arrow.uturn.forward")
                                .font(AppFonts.badgeIconLabel)
                        }
                    }
                    .foregroundStyle(AppColors.accent)
                }
                .appGlassButton(tint: AppColors.accent)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .accessibilityHint(Text("Returns to the current year."))
                .padding(.top, 2)
            }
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

    /// Renders a 12-month bar chart with a compact Y-axis and tappable month columns.
    private var monthlyBarChart: some View {
        let monthLabels = localizedMonthLabels
        let entries = (0 ..< 12).map { index in
            MonthlyJumpBar(
                monthIndex: index,
                label: monthLabels[index],
                jumps: index < monthlyJumps.count ? monthlyJumps[index] : 0
            )
        }
        let rawMax = entries.map(\.jumps).max() ?? 0
        let axisStep = niceYAxisStep(for: rawMax)
        let yMax = axisStep > 0 ? axisStep * 2 : 1
        let yAxisValues = axisStep > 0 ? [0, axisStep, axisStep * 2] : []

        return Chart(entries) { entry in
            BarMark(
                x: .value("Month", entry.monthIndex),
                y: .value("Jumps", entry.jumps)
            )
            .cornerRadius(4)
            .foregroundStyle(barColor(for: entry))
        }
        .chartLegend(.hidden)
        .chartXScale(domain: -0.5 ... 11.5)
        .chartYScale(domain: 0 ... yMax)
        .chartYAxis {
            if !yAxisValues.isEmpty {
                AxisMarks(position: .leading, values: yAxisValues) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75))
                        .foregroundStyle(AppColors.tabInactive.opacity(0.28))
                    AxisTick(stroke: StrokeStyle(lineWidth: 0))
                    AxisValueLabel(anchor: .trailing) {
                        if let intValue = value.as(Int.self) {
                            Text(formattedAxisValue(intValue))
                                .font(AppFonts.graphAxisMonospaced)
                                .foregroundStyle(AppColors.tabInactive)
                        }
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: Array(0 ..< 12)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0))
                AxisTick(stroke: StrokeStyle(lineWidth: 0))
                AxisValueLabel {
                    Text(verbatim: " ")
                        .font(AppFonts.graphAxisMonospaced)
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let plotFrame = proxy.plotFrame {
                    let frame = geometry[plotFrame]
                    HStack(spacing: 0) {
                        ForEach(entries) { entry in
                            monthOverlayCell(for: entry)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)

                    // Draw month labels from the same plot-frame grid so labels stay centered under every bar.
                    HStack(spacing: 0) {
                        ForEach(entries) { entry in
                            let isSelected = selectedMonth == entry.monthIndex + 1
                            Text(entry.label)
                                .font(isSelected ? AppFonts.graphLabelMonospaced : AppFonts.graphAxisMonospaced)
                                .foregroundStyle(axisLabelColor(for: entry, isSelected: isSelected))
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(width: frame.width)
                    .position(x: frame.midX, y: frame.maxY + 10)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
        }
        .frame(height: 108)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Monthly jumps chart"))
    }

    /// Overlay target aligned to one month column for taps and VoiceOver navigation.
    @ViewBuilder
    private func monthOverlayCell(for entry: MonthlyJumpBar) -> some View {
        let monthNumber = entry.monthIndex + 1
        let isSelected = selectedMonth == monthNumber
        let monthName = localizedMonthName(for: monthNumber)
        let valueText = entry.jumps > 0
            ? String(format: String(localized: "%@ jumps"), entry.jumps.formatted())
            : String(localized: "No workouts")

        if let onSelectMonth, entry.jumps > 0 {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    onSelectMonth(isSelected ? nil : monthNumber)
                }
            } label: {
                Color.clear
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(monthName)
            .accessibilityValue(valueText)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityHint(Text(isSelected ? "Shows all workouts this year." : "Filters workouts to this month."))
        } else if let onSelectMonth, selectedMonth != nil {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        onSelectMonth(nil)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(monthName)
                .accessibilityValue(valueText)
        } else {
            Color.clear
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(monthName)
                .accessibilityValue(valueText)
        }
    }

    /// Highlights the active bar and dims other bars when a month is selected.
    private func barColor(for entry: MonthlyJumpBar) -> Color {
        guard entry.jumps > 0 else {
            return AppColors.tabInactive.opacity(selectedMonth == nil ? 0.2 : 0.16)
        }
        guard let selectedMonth else {
            return AppColors.accent
        }
        return selectedMonth == entry.monthIndex + 1 ? AppColors.accent : AppColors.accent.opacity(0.28)
    }

    /// Emphasizes the active month label and softens inactive labels during filtering.
    private func axisLabelColor(for entry: MonthlyJumpBar, isSelected: Bool) -> Color {
        if isSelected {
            return AppColors.accent
        }
        return entry.jumps > 0 ? AppColors.textSecondary : AppColors.tabInactive
    }

    /// Returns a round step so the Y-axis displays evenly spaced `0`, `step`, and `2 * step` ticks.
    private func niceYAxisStep(for rawMax: Int) -> Int {
        guard rawMax > 0 else { return 0 }
        let half = Double(rawMax) / 2.0
        let magnitude = pow(10.0, floor(log10(max(half, 1.0))))
        let normalized = half / magnitude
        let factor = if normalized <= 1.0 {
            1.0
        } else if normalized <= 2.0 {
            2.0
        } else if normalized <= 4.0 {
            4.0
        } else if normalized <= 5.0 {
            5.0
        } else if normalized <= 8.0 {
            8.0
        } else {
            10.0
        }
        return max(1, Int((factor * magnitude).rounded()))
    }

    /// Formats compact Y-axis labels such as `0`, `500`, `10K`, or `2.5K`.
    private func formattedAxisValue(_ value: Int) -> String {
        if value == 0 {
            return "0"
        }
        if value >= 1000 {
            if value % 1000 == 0 {
                return "\(value / 1000)K"
            }
            return String(format: "%.1fK", Double(value) / 1000.0)
        }
        return "\(value)"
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

    /// Full standalone month name for headers and VoiceOver.
    private func localizedMonthName(for month: Int) -> String {
        var calendar = Calendar.current
        calendar.locale = locale
        let index = month - 1
        guard calendar.standaloneMonthSymbols.indices.contains(index) else {
            return String(month)
        }
        return calendar.standaloneMonthSymbols[index]
    }

    /// Signed number of years between the current year and the displayed year.
    private var yearOffsetFromCurrent: Int {
        year - Calendar.current.component(.year, from: Date())
    }

    /// Whether the card is showing a year other than the current year.
    private var isViewingOtherYear: Bool {
        yearOffsetFromCurrent != 0
    }

    /// Selected month index (0-based) when valid.
    private var validSelectedMonthIndex: Int? {
        guard let selectedMonth, (1 ... 12).contains(selectedMonth) else { return nil }
        return selectedMonth - 1
    }

    /// Exact count when inspecting a single month, or compact total for the whole year.
    private var displayedJumpsText: String {
        if let index = validSelectedMonthIndex, monthlyJumps.indices.contains(index) {
            return monthlyJumps[index].formatted()
        }
        return formattedJumps
    }

    /// Formats the jump count for the large card display (e.g. "142.8K" or "840").
    private var formattedJumps: String {
        if totalJumps >= 10000 {
            return String(format: "%.1fK", Double(totalJumps) / 1000.0)
        }
        return totalJumps.formatted()
    }

    /// Formats the workout subtitle for either the selected month or the full year.
    private var subtitleText: String {
        if let index = validSelectedMonthIndex {
            let count = monthlyWorkoutCounts.indices.contains(index) ? monthlyWorkoutCounts[index] : 0
            return String(
                format: String(localized: "%lld workouts in %@"),
                Int64(count),
                localizedMonthName(for: index + 1)
            )
        }
        return String(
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

private struct HistoryYearSummaryInteractivePreview: View {
    @State private var selectedMonth: Int?

    init(initialSelectedMonth: Int? = nil) {
        _selectedMonth = State(initialValue: initialSelectedMonth)
    }

    var body: some View {
        HistoryYearSummaryCard(
            year: 2026,
            totalJumps: 142_800,
            workoutCount: 186,
            monthlyJumps: [8200, 9400, 12100, 11400, 14800, 16200, 13900, 15100, 12400, 10800, 9600, 8900],
            monthlyWorkoutCounts: [11, 13, 16, 15, 19, 22, 18, 20, 16, 14, 12, 10],
            selectedMonth: selectedMonth,
            onSelectMonth: { selectedMonth = $0 },
            onPreviousYear: {},
            onNextYear: {}
        )
        .padding()
        .background(AppColors.bgPrimary)
        .preferredColorScheme(.dark)
    }
}

#Preview("Populated Year") {
    HistoryYearSummaryInteractivePreview()
}

#Preview("Selected Month") {
    HistoryYearSummaryInteractivePreview(initialSelectedMonth: 6)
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

#Preview("Previous Year") {
    HistoryYearSummaryCard(
        year: Calendar.current.component(.year, from: Date()) - 1,
        totalJumps: 98420,
        workoutCount: 142,
        monthlyJumps: [6200, 7100, 8400, 7900, 9600, 10200, 8800, 9100, 8300, 7800, 7520, 7500],
        monthlyWorkoutCounts: [9, 10, 12, 11, 14, 15, 13, 13, 12, 11, 11, 11],
        onPreviousYear: {},
        onNextYear: {},
        onJumpToCurrentYear: {}
    )
    .padding()
    .background(AppColors.bgPrimary)
    .preferredColorScheme(.dark)
}
