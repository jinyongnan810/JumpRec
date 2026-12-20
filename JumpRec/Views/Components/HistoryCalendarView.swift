//
//  HistoryCalendarView.swift
//  JumpRec
//

import SwiftUI

/// Displays the month grid used on the history screen.
struct HistoryCalendarView: View {
    @Environment(\.locale) private var locale

    /// The month currently being displayed.
    let displayedMonth: Date
    /// The set of day numbers that contain sessions.
    let sessionDays: Set<Int>
    /// Maps day numbers to total jump counts.
    let jumpsByDay: [Int: Int]
    /// The currently selected day number for filtering, if any.
    var selectedDay: Int?
    /// Called when a day with sessions is tapped or deselected.
    var onSelectDay: ((Int?) -> Void)?
    /// Moves the calendar to the previous month.
    let onPreviousMonth: () -> Void
    /// Moves the calendar to the next month.
    let onNextMonth: () -> Void
    /// Jumps back to the current month when browsing a different month.
    var onJumpToToday: (() -> Void)?

    /// Provides the calendar used for date calculations.
    private var calendar: Calendar { Calendar.current }

    /// Returns the displayed year component.
    private var year: Int { calendar.component(.year, from: displayedMonth) }
    /// Returns the displayed month component.
    private var month: Int { calendar.component(.month, from: displayedMonth) }

    /// Day of week the month starts on (1 = Sunday)
    private var firstWeekday: Int {
        let comps = DateComponents(year: year, month: month, day: 1)
        guard let date = calendar.date(from: comps) else { return 1 }
        return calendar.component(.weekday, from: date)
    }

    /// Number of days in the month
    private var daysInMonth: Int {
        let comps = DateComponents(year: year, month: month)
        guard let date = calendar.date(from: comps),
              let range = calendar.range(of: .day, in: .month, for: date) else { return 30 }
        return range.count
    }

    /// Today's day number if we're viewing the current month, otherwise nil
    private var todayDay: Int? {
        let now = Date()
        let nowComps = calendar.dateComponents([.year, .month, .day], from: now)
        if nowComps.year == year, nowComps.month == month {
            return nowComps.day
        }
        return nil
    }

    /// Signed number of months between the current month and the displayed month.
    private var monthOffsetFromCurrent: Int {
        let nowComps = calendar.dateComponents([.year, .month], from: Date())
        guard let nowYear = nowComps.year, let nowMonth = nowComps.month else { return 0 }
        return (year - nowYear) * 12 + (month - nowMonth)
    }

    /// Whether the calendar is showing a month other than the current month.
    private var isViewingOtherMonth: Bool {
        monthOffsetFromCurrent != 0
    }

    /// Whether a given day is in the future
    private func isFutureDay(_ day: Int) -> Bool {
        guard let todayDay else { return false }
        return day > todayDay
    }

    /// Sunday-first compact weekday headers matching the active locale.
    private var dayHeaders: [String] {
        AppLocalization.calendarDayHeaders(for: locale)
    }

    /// The minimum horizontal drag distance used to change months.
    private let swipeThreshold: CGFloat = 50

    // MARK: - View

    /// Renders the month header and day grid.
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button(action: onPreviousMonth) {
                    Image(systemName: "chevron.left")
                        .font(AppFonts.sectionIcon)
                        .foregroundStyle(AppColors.textSecondary)
                        .frame(width: 32, height: 32)
                }
                .appGlassButton()
                .buttonBorderShape(.circle)
                .accessibilityLabel(Text("Previous month"))
                .accessibilityHint(Text("Shows the previous month of workouts."))

                Spacer()

                Text(monthTitle)
                    .font(AppFonts.cardTitle)
                    .foregroundStyle(AppColors.textPrimary)

                Spacer()

                Button(action: onNextMonth) {
                    Image(systemName: "chevron.right")
                        .font(AppFonts.sectionIcon)
                        .foregroundStyle(AppColors.textSecondary)
                        .frame(width: 32, height: 32)
                }
                .appGlassButton()
                .buttonBorderShape(.circle)
                .accessibilityLabel(Text("Next month"))
                .accessibilityHint(Text("Shows the next month of workouts."))
            }

            HStack(spacing: 0) {
                ForEach(Array(dayHeaders.enumerated()), id: \.offset) { index, header in
                    Text(header)
                        .font(AppFonts.graphLabelMonospaced)
                        .tracking(1)
                        .foregroundStyle(AppColors.tabInactive)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(weekdayAccessibilityLabel(at: index, fallback: header))
                }
            }

            let offset = firstWeekday - 1
            let totalCells = offset + daysInMonth
            let rows = (totalCells + 6) / 7

            VStack(spacing: 4) {
                ForEach(0 ..< rows, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0 ..< 7, id: \.self) { col in
                            let cellIndex = row * 7 + col
                            let day = cellIndex - offset + 1

                            if day >= 1, day <= daysInMonth {
                                let hasSession = sessionDays.contains(day)
                                HistoryCalendarDayCellView(
                                    day: day,
                                    hasSession: hasSession,
                                    jumpCount: jumpsByDay[day],
                                    isToday: todayDay == day,
                                    isFuture: isFutureDay(day),
                                    isSelected: selectedDay == day,
                                    onTap: hasSession && onSelectDay != nil ? {
                                        onSelectDay?(selectedDay == day ? nil : day)
                                    } : nil
                                )
                                .frame(maxWidth: .infinity)
                            } else {
                                Color.clear
                                    .frame(width: 36, height: 48)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
            }
            if isViewingOtherMonth, let onJumpToToday {
                Button(action: onJumpToToday) {
                    HStack(spacing: 6) {
                        if monthOffsetFromCurrent > 0 {
                            Image(systemName: "arrow.uturn.backward")
                                .font(AppFonts.badgeIconLabel)
                        }

                        Text("This Month")
                            .font(AppFonts.smallActionLabel)

                        if monthOffsetFromCurrent < 0 {
                            Image(systemName: "arrow.uturn.forward")
                                .font(AppFonts.badgeIconLabel)
                        }
                    }
                    .foregroundStyle(AppColors.accent)
                }
                .appGlassButton(tint: AppColors.accent)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .accessibilityHint(Text("Returns to the current month."))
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
                        onNextMonth()
                    } else {
                        onPreviousMonth()
                    }
                }
        )
    }

    // MARK: - Formatting

    /// Returns the localized month title shown in the header.
    private var monthTitle: String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("yMMMM")
        return formatter.string(from: displayedMonth)
    }

    /// Full weekday name for VoiceOver instead of an ambiguous abbreviation.
    private func weekdayAccessibilityLabel(at index: Int, fallback: String) -> String {
        var localizedCalendar = calendar
        localizedCalendar.locale = locale
        let symbols = localizedCalendar.standaloneWeekdaySymbols
        guard symbols.indices.contains(index) else {
            return fallback
        }
        return symbols[index]
    }
}

/// Displays one day cell inside the history calendar grid.
private struct HistoryCalendarDayCellView: View {
    /// The day number shown in the cell.
    let day: Int
    /// Indicates whether the day contains at least one session.
    let hasSession: Bool
    /// The total jumps recorded for the day, if any.
    let jumpCount: Int?
    /// Indicates whether the day is today.
    let isToday: Bool
    /// Indicates whether the day is in the future.
    let isFuture: Bool
    /// Indicates whether the day is currently filtering the session list.
    var isSelected = false
    /// Invoked when the user taps a day with recorded sessions.
    var onTap: (() -> Void)?

    // MARK: - View

    /// Renders the calendar day cell.
    var body: some View {
        let content = VStack(spacing: 2) {
            ZStack {
                if hasSession, !isToday {
                    Circle()
                        .fill(AppColors.accent)
                        .frame(width: 36, height: 36)
                } else if isToday {
                    Circle()
                        .fill(Color(hex: 0x0F172A))
                        .frame(width: 36, height: 36)
                        .overlay(
                            Circle()
                                .stroke(AppColors.accent, lineWidth: 2)
                        )
                }

                if isSelected {
                    Circle()
                        .stroke(AppColors.textPrimary, lineWidth: 2.5)
                        .frame(width: 42, height: 42)
                }

                Text("\(day)")
                    .font(AppFonts.calendarDay(weight: dayFontWeight))
                    .foregroundStyle(dayColor)
            }
            .frame(width: 36, height: 36)

            if let jumpCount {
                Text(formatJumpCount(jumpCount))
                    .font(AppFonts.calendarBadgeMonospaced)
                    .foregroundStyle(AppColors.accent)
            }
        }
        .frame(height: 48)
        .contentShape(Rectangle())

        if let onTap {
            Button(action: onTap) {
                content
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityValue(accessibilityValue)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityHint(Text(isSelected ? "Shows all workouts this month." : "Filters workouts to this day."))
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityLabel)
                .accessibilityValue(accessibilityValue)
        }
    }

    // MARK: - Formatting

    /// Describes the day number and status for VoiceOver without requiring the visual color treatment.
    private var accessibilityLabel: String {
        if isToday {
            return String(
                format: String(localized: "Day %lld, today"),
                Int64(day)
            )
        }
        if isFuture {
            return String(
                format: String(localized: "Day %lld, future day"),
                Int64(day)
            )
        }
        return String(
            format: String(localized: "Day %lld"),
            Int64(day)
        )
    }

    /// Describes the recorded activity for the day, including the absence of sessions.
    private var accessibilityValue: String {
        guard let jumpCount else {
            return String(localized: "No workouts")
        }
        return String(
            format: String(localized: "%@ jumps"),
            jumpCount.formatted()
        )
    }

    /// Shortens large jump counts for the compact calendar layout.
    private func formatJumpCount(_ count: Int) -> String {
        if count >= 1000 {
            return String(format: "%.1fK", Double(count) / 1000.0)
        }
        return "\(count)"
    }

    /// Returns the text color for the day number.
    private var dayColor: Color {
        if hasSession, !isToday {
            AppColors.accentForeground
        } else if isToday {
            AppColors.accent
        } else if isFuture {
            AppColors.tabInactive
        } else {
            AppColors.textSecondary
        }
    }

    /// Returns the font weight for the day number.
    private var dayFontWeight: Font.Weight {
        if hasSession || isToday {
            return .semibold
        }
        return .medium
    }
}

// MARK: - Preview

/// Interactive calendar preview with month navigation and sample jump counts.
private struct HistoryCalendarInteractivePreview: View {
    @State private var displayedMonth: Date
    @State private var selectedDay: Int?

    init(initialMonthOffset: Int = 0) {
        let initialDate = Calendar.current.date(byAdding: .month, value: initialMonthOffset, to: Date()) ?? Date()
        _displayedMonth = State(initialValue: initialDate)
    }

    /// The calendar used for date calculations.
    private var calendar: Calendar { Calendar.current }

    /// Sample days with empty, below-1K, and 1K-or-higher counts.
    private var sampleJumpsByDay: [Int: Int] {
        let now = Date()
        let isCurrentMonth = calendar.isDate(displayedMonth, equalTo: now, toGranularity: .month)
        let today = calendar.component(.day, from: now)

        if isCurrentMonth {
            var jumps: [Int: Int] = [:]
            // Spread workouts across the month prior to today
            let candidateDays = [1, 3, 5, 8, 12, 15, 20]
            for day in candidateDays where day < today {
                // Alternate between counts below 1000 and counts >= 1000 to demonstrate formatting
                jumps[day] = (day % 2 == 0) ? 650 : (1000 + day * 100)
            }
            // Always showcase today with a completed workout badge
            jumps[today] = 1850
            return jumps
        } else {
            // For other months, provide fixed sample days showcasing varied jump counts
            return [
                3: 450,
                8: 1200,
                14: 2850,
                19: 720,
                25: 1650,
            ]
        }
    }

    /// Set of day numbers that have recorded sessions.
    private var sampleSessionDays: Set<Int> {
        Set(sampleJumpsByDay.keys)
    }

    var body: some View {
        HistoryCalendarView(
            displayedMonth: displayedMonth,
            sessionDays: sampleSessionDays,
            jumpsByDay: sampleJumpsByDay,
            selectedDay: selectedDay,
            onSelectDay: { selectedDay = $0 },
            onPreviousMonth: {
                selectedDay = nil
                changeMonth(by: -1)
            },
            onNextMonth: {
                selectedDay = nil
                changeMonth(by: 1)
            },
            onJumpToToday: {
                selectedDay = nil
                displayedMonth = Date()
            }
        )
        .padding()
        .background(AppColors.bgPrimary)
    }

    /// Moves the displayed month forward or backward by the specified number of months.
    private func changeMonth(by value: Int) {
        if let newMonth = calendar.date(byAdding: .month, value: value, to: displayedMonth) {
            displayedMonth = newMonth
        }
    }
}

#Preview("Interactive") {
    HistoryCalendarInteractivePreview()
        .preferredColorScheme(.dark)
}

#Preview("Previous Month") {
    HistoryCalendarInteractivePreview(initialMonthOffset: -1)
        .preferredColorScheme(.dark)
}

#Preview("Next Month") {
    HistoryCalendarInteractivePreview(initialMonthOffset: 1)
        .preferredColorScheme(.dark)
}

#Preview("Japanese Locale") {
    HistoryCalendarInteractivePreview(initialMonthOffset: -1)
        .environment(\.locale, Locale(identifier: "ja"))
        .preferredColorScheme(.dark)
}

#Preview("Empty Month") {
    HistoryCalendarView(
        displayedMonth: Date(),
        sessionDays: [],
        jumpsByDay: [:],
        onPreviousMonth: {},
        onNextMonth: {}
    )
    .padding()
    .background(AppColors.bgPrimary)
    .preferredColorScheme(.dark)
}
