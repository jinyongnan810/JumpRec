//
//  AppState.swift
//  JumpRec
//
//  Created by kinn on 2025/10/05.
//

import Foundation
import Observation

enum JumpState {
    /// No workout is running.
    case idle, jumping, paused, finished
}

/// Owns Watch workout state; main-actor isolation protects unchecked Sendable delegate state.
@Observable
@MainActor
class JumpRecState: NSObject, @unchecked Sendable {
    // MARK: - Shared Instance

    /// Provides the single shared app state used across watch views.
    static let shared = JumpRecState()

    // MARK: - Types

    /// Snapshot of persisted workout settings read directly for background and synced starts.
    struct StoredWorkoutSettings {
        let goalType: GoalType
        let goalCount: Int
        let shouldSpeakJumpCountAnnouncements: Bool
        let shouldSpeakJumpTimeAnnouncements: Bool
        let jumpCountAnnouncementInterval: Int
        let jumpTimeAnnouncementInterval: Int
        let jumpDetectorThresholdAdjustmentPercentage: Double
        let isQuotaExceeded: Bool
    }

    // MARK: - Session State

    /// Tracks the current watch-side session state.
    var jumpState: JumpState = .idle
    /// Indicates whether permissions and workout startup are currently being prepared.
    var isPreparingWorkout = false
    /// Indicates whether the pre-workout countdown is currently running.
    var isCountingDown = false
    /// Tracks the current countdown second displayed on the start screen.
    var countdown = 3
    /// Controls presentation of the workout-permission alert.
    var showPermissionError = false
    /// Describes the permission error shown to the user.
    var permissionErrorMessage = ""
    /// Controls presentation of the inline free-tier quota explanation.
    var showQuotaExplanation = false
    /// Owns the asynchronous permission preparation and countdown task.
    @ObservationIgnored
    var startCountdownTask: Task<Void, Never>?
    /// Tracks whether the active preparation or countdown originated from the iPhone companion.
    @ObservationIgnored
    var isCompanionStartAttempt = false
    /// Prevents repeating the automatic launch permission prompt within the same app session.
    @ObservationIgnored
    var hasRequestedInitialHealthPermissions = false
    /// Stores when the current or last session started.
    var startTime: Date?
    /// Stores when the current or last session ended.
    var endTime: Date?
    /// Timestamp when the current pause began, if paused.
    var pauseStartedAt: Date?
    /// Total accumulated paused duration in seconds for the current session.
    var accumulatedPausedDuration: TimeInterval = 0
    /// Stores the total jump count for the session.
    var jumpCount: Int = 0
    /// Stores jump offsets relative to `startTime`.
    var jumps: [TimeInterval] = []
    /// Stores the latest heart-rate sample.
    var heartrate: Int = 0
    /// Accumulates heart-rate samples for average calculation.
    @ObservationIgnored
    var heartRateSum: Int = 0
    /// Counts heart-rate samples used for averaging.
    @ObservationIgnored
    var heartRateSampleCount: Int = 0
    /// Stores the highest observed heart rate.
    @ObservationIgnored
    var peakHeartRate: Int = 0
    /// Stores the latest calorie estimate from HealthKit.
    var energyBurned: Double = 0
    /// Stores the active goal type for the session.
    var goalType: GoalType = .count
    /// Active goal in jumps for count goals or seconds for time goals.
    var goal: Int = 0
    /// Enables Watch jump announcements; refreshed from synced settings.
    var sessionShouldSpeakJumpCountAnnouncements = true
    /// Enables spoken minute cues without affecting time-goal completion.
    var sessionShouldSpeakJumpTimeAnnouncements = true
    /// Number of jumps between spoken count announcements for the active session.
    var sessionJumpCountAnnouncementInterval = DefaultJumpCountAnnouncementInterval
    /// Number of minutes between spoken time announcements for the active session.
    var sessionJumpTimeAnnouncementInterval = DefaultJumpTimeAnnouncementInterval
    /// Indicates whether a Watch workout is currently running or paused.
    var isSessionOngoing: Bool {
        jumpState == .jumping || jumpState == .paused
    }

    /// Timer anchor shifted forward by accumulated pause time.
    var activeTimerStart: Date? {
        guard let startTime else { return nil }
        return startTime.addingTimeInterval(accumulatedPausedDuration)
    }

    /// Returns active elapsed seconds excluding paused time.
    func activeElapsed(at date: Date = Date()) -> TimeInterval {
        guard let startTime else { return 0 }
        let effectiveEnd = pauseStartedAt ?? endTime ?? date
        return max(0, effectiveEnd.timeIntervalSince(startTime) - accumulatedPausedDuration)
    }

    /// Returns the finished session duration formatted as `mm:ss`, excluding paused time.
    var totalTime: String {
        guard startTime != nil else { return "00:00" }
        let timeInterval = activeElapsed()
        let minutes = Int(timeInterval) / 60
        let seconds = Int(timeInterval).remainderReportingOverflow(dividingBy: 60).partialValue
        return String(format: "%02d:%02d", minutes, seconds)
    }

    /// Returns the live formatted active duration for paused display.
    var elapsedFormatted: String {
        let total = Int(activeElapsed())
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    /// Coordinates background speech synthesis and audio session ducking off the main actor.
    @ObservationIgnored
    let speechCoordinator = WatchSpeechCoordinator()
    /// Tracks the latest speech request so obsolete workout cues can be cancelled.
    @ObservationIgnored
    var pendingSpeechTask: Task<Void, Never>?
    /// Requests a fresh speech synthesizer rebuild and warmup before the next workout.
    @ObservationIgnored
    var needsSpeechWarmup = true

    /// Detects watch motion and jump events.
    @ObservationIgnored
    var motionManager: MotionManager?
    /// Cancellable minute-announcement task owned by the current workout.
    @ObservationIgnored
    var minuteAnnouncementTask: Task<Void, Never>?

    // MARK: - Initialization

    /// Configures motion tracking and speech for the watch app.
    override init() {
        super.init()
        motionManager = MotionManager(addJump: { by, jumpOffset in
            Task { @MainActor in
                self.addJump(by: by, jumpOffset: jumpOffset)
            }
        }, updateHeartRate: { heartRate in
            Task { @MainActor in
                self.recordHeartRate(heartRate)
            }
        }, updateEnergyBurned: { energyBurned in
            Task { @MainActor in
                // Assign cumulative total active energy burned received from HealthKit
                self.energyBurned = energyBurned
            }
        })
        NotificationCenter.default.addObserver(
            forName: .jumpRecSettingsDidUpdate,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // Read the synced snapshot after WatchConnectivity persists it and posts the notification.
            Task { @MainActor [weak self] in
                self?.applySyncedSettingsFromStore()
            }
        }
    }

    #if DEBUG && targetEnvironment(simulator)
        /// Loads a screenshot state without starting sensors or a HealthKit workout.
        func loadScreenshotState() {
            guard let state = ScreenshotFixtures.state, ["active", "complete"].contains(state) else { return }
            let session = ScreenshotFixtures.makeCompletedSession()
            startTime = state == "active" ? Date().addingTimeInterval(-81) : session.startedAt
            endTime = state == "active" ? nil : session.endedAt
            jumpCount = session.jumpCount
            energyBurned = session.caloriesBurned
            heartrate = 111
            heartRateSum = 111
            heartRateSampleCount = 1
            peakHeartRate = 128
            goalType = .count
            goal = 1000
            jumpState = state == "active" ? .jumping : .finished
        }
    #endif

    /// Reads the latest persisted workout settings and quota status directly from the shared store.
    func readStoredWorkoutSettings() -> StoredWorkoutSettings {
        let store = NSUbiquitousKeyValueStore.default
        store.synchronize()

        let goalType: GoalType = store.string(forKey: "goalType") == GoalType.time.rawValue ? .time : .count
        let storedJumpCount = store.longLong(forKey: "jumpCount")
        let storedJumpTime = store.longLong(forKey: "jumpTime")
        let jumpCount = storedJumpCount == 0 ? DefaultJumpCount : storedJumpCount
        let jumpTime = storedJumpTime == 0 ? DefaultJumpTime : storedJumpTime
        let shouldSpeakJumpCountAnnouncements = store.object(forKey: "shouldSpeakJumpCountAnnouncements") as? Bool ?? true
        let shouldSpeakJumpTimeAnnouncements = store.object(forKey: "shouldSpeakJumpTimeAnnouncements") as? Bool ?? true
        let jumpCountAnnouncementInterval = (store.object(forKey: "jumpCountAnnouncementInterval") as? NSNumber)?.intValue
            ?? DefaultJumpCountAnnouncementInterval
        let jumpTimeAnnouncementInterval = (store.object(forKey: "jumpTimeAnnouncementInterval") as? NSNumber)?.intValue
            ?? DefaultJumpTimeAnnouncementInterval
        let thresholdAdjustmentPercentage = (store.object(forKey: "jumpDetectorThresholdAdjustmentPercentage") as? NSNumber)?.doubleValue
            ?? DefaultJumpDetectorThresholdAdjustmentPercentage
        let hasUnlockedUnlimitedWorkouts = store.bool(forKey: "hasUnlockedUnlimitedWorkouts")
        let qualifiedWorkoutCount = Int(store.longLong(forKey: "qualifiedWorkoutCount"))
        let isQuotaExceeded = !hasUnlockedUnlimitedWorkouts && qualifiedWorkoutCount >= JumpRecSettings.freeWorkoutQuota

        return StoredWorkoutSettings(
            goalType: goalType,
            goalCount: Int(goalType == .count ? jumpCount : jumpTime),
            shouldSpeakJumpCountAnnouncements: shouldSpeakJumpCountAnnouncements,
            shouldSpeakJumpTimeAnnouncements: shouldSpeakJumpTimeAnnouncements,
            jumpCountAnnouncementInterval: JumpRecSettings.normalizedJumpCountAnnouncementInterval(jumpCountAnnouncementInterval),
            jumpTimeAnnouncementInterval: JumpRecSettings.normalizedJumpTimeAnnouncementInterval(jumpTimeAnnouncementInterval),
            jumpDetectorThresholdAdjustmentPercentage: JumpRecSettings.clampedJumpDetectorThresholdAdjustmentPercentage(
                thresholdAdjustmentPercentage
            ),
            isQuotaExceeded: isQuotaExceeded
        )
    }

    /// Applies a synced settings snapshot to the active workout without creating an observer.
    private func applySyncedSettingsFromStore() {
        let settings = readStoredWorkoutSettings()
        applyActiveSessionSettings(
            goalType: settings.goalType,
            goalCount: settings.goalCount,
            shouldSpeakJumpCountAnnouncements: settings.shouldSpeakJumpCountAnnouncements,
            shouldSpeakJumpTimeAnnouncements: settings.shouldSpeakJumpTimeAnnouncements,
            jumpCountAnnouncementInterval: settings.jumpCountAnnouncementInterval,
            jumpTimeAnnouncementInterval: settings.jumpTimeAnnouncementInterval,
            jumpDetectorThresholdAdjustmentPercentage: settings.jumpDetectorThresholdAdjustmentPercentage
        )
    }
}
