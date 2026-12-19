//
//  WidgetSnapshot.swift
//  JumpRecShared
//

import Foundation
#if canImport(WidgetKit)
    import WidgetKit
#endif

/// Lightweight workout summary shared with widgets and Watch complications via App Group defaults.
public nonisolated struct WidgetSnapshot: Codable, Sendable {
    public let todayJumps: Int
    public let weekWorkouts: Int
    public let weekJumps: Int
    public let updatedAt: Date

    public init(todayJumps: Int, weekWorkouts: Int, weekJumps: Int, updatedAt: Date = .now) {
        self.todayJumps = max(0, todayJumps)
        self.weekWorkouts = max(0, weekWorkouts)
        self.weekJumps = max(0, weekJumps)
        self.updatedAt = updatedAt
    }

    /// Returns a copy adjusted for calendar day and week rollovers relative to `referenceDate`.
    public func normalized(for referenceDate: Date, calendar: Calendar = .current) -> WidgetSnapshot {
        let sameDay = calendar.isDate(updatedAt, inSameDayAs: referenceDate)
        let sameWeek = calendar.isDate(updatedAt, equalTo: referenceDate, toGranularity: .weekOfYear)
        return WidgetSnapshot(
            todayJumps: sameDay ? todayJumps : 0,
            weekWorkouts: sameWeek ? weekWorkouts : 0,
            weekJumps: sameWeek ? weekJumps : 0,
            updatedAt: updatedAt
        )
    }
}

/// Reads and writes `WidgetSnapshot` inside the shared App Group container.
public enum WidgetSnapshotStore {
    public static let appGroupID = "group.com.kinn.JumpRec"
    public static let storageKey = "widgetSnapshot"

    /// Persists the snapshot and refreshes all widgets and complications.
    public static func save(_ snapshot: WidgetSnapshot) {
        guard let defaults = UserDefaults(suiteName: appGroupID),
              let data = try? JSONEncoder().encode(snapshot)
        else { return }

        defaults.set(data, forKey: storageKey)
        #if canImport(WidgetKit)
            WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    /// Loads the stored snapshot, normalizing stale day/week values for `referenceDate`.
    public static func load(referenceDate: Date = .now) -> WidgetSnapshot? {
        guard let defaults = UserDefaults(suiteName: appGroupID),
              let data = defaults.data(forKey: storageKey),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
        else { return nil }

        return snapshot.normalized(for: referenceDate)
    }

    /// Increments today's and this week's totals after a standalone Watch workout finishes.
    public static func recordCompletedWorkout(jumpCount: Int, at date: Date = .now) {
        let current = load(referenceDate: date) ?? WidgetSnapshot(todayJumps: 0, weekWorkouts: 0, weekJumps: 0, updatedAt: date)
        save(
            WidgetSnapshot(
                todayJumps: current.todayJumps + max(0, jumpCount),
                weekWorkouts: current.weekWorkouts + 1,
                weekJumps: current.weekJumps + max(0, jumpCount),
                updatedAt: date
            )
        )
    }
}
