//
//  AppState+MirroredWorkout.swift
//  JumpRec
//

import Foundation

extension JumpRecState {
    // MARK: - Mirrored Workout Handling

    /// Routes an incoming mirrored payload to the correct handler.
    func handleMirroredWorkoutPayload(_ payload: MirroredWorkoutPayload) {
        switch payload.kind {
        case .started:
            beginMirroredSession(payload)
        case .jump:
            applyMirroredJump(payload)
        case .metrics:
            applyMirroredMetrics(payload)
        case .paused:
            applyMirroredPaused(payload)
        case .resumed:
            applyMirroredResumed(payload)
        case .ended:
            applyMirroredEnding(payload)
        @unknown default:
            break
        }
    }

    /// Handles the mirrored session ending without a final payload.
    func handleMirroredSessionEnded(startedAt: Date?) {
        guard isMirroredWatchSession, isSessionOngoing,
              let startedAt, let startTime,
              abs(startTime.timeIntervalSince(startedAt)) < 0.001
        else { return }
        cancelMinuteAnnouncements()
        if let pauseStartedAt {
            accumulatedPausedDuration += max(0, Date().timeIntervalSince(pauseStartedAt))
            self.pauseStartedAt = nil
        }
        if endTime == nil {
            endTime = startTime.addingTimeInterval(activeElapsed())
            // `endTime` already excludes pause time, so clear the accumulator to avoid double subtraction.
            accumulatedPausedDuration = 0
        }
        sessionState = .complete
        syncIdleTimer()
        syncLiveActivity()
    }

    /// Applies a fully completed session received from the watch app.
    func applyCompletedWatchSession(
        startedAt: Date,
        endedAt: Date,
        jumpCount: Int,
        caloriesBurned: Double,
        jumpOffsets: [TimeInterval],
        averageHeartRate: Int?,
        peakHeartRate: Int?,
        session: JumpSession,
        achievedRecordKinds: [PersonalRecordKind]
    ) {
        // Epoch timestamps can lose precision during WatchConnectivity serialization.
        guard isMirroredWatchSession, let currentStartTime = startTime,
              abs(currentStartTime.timeIntervalSince(startedAt)) < 0.001
        else { return }

        cancelMinuteAnnouncements()
        startTime = startedAt
        endTime = endedAt
        pauseStartedAt = nil
        accumulatedPausedDuration = 0
        self.jumpCount = jumpCount
        jumps = jumpOffsets
        self.caloriesBurned = caloriesBurned
        self.averageHeartRate = averageHeartRate
        self.peakHeartRate = peakHeartRate
        doubleUndersCount = session.doubleUndersCount
        completedSession = session
        completedSessionAchievedRecordKinds = achievedRecordKinds
        sessionState = .complete
        syncIdleTimer()
        syncLiveActivity()
    }

    /// Initializes local mirrored-session state from a watch payload.
    private func beginMirroredSession(_ payload: MirroredWorkoutPayload) {
        // Direct and mirrored confirmations describe the same workout.
        guard let incomingStartTime = payload.startTime else { return }
        if isMirroredWatchSession, let startTime,
           incomingStartTime.timeIntervalSince(startTime) < 0.001
        { return }

        // Stop pending and local startup before adopting a late Watch confirmation.
        companionWorkoutStartTask?.cancel()
        companionWorkoutStartTask = nil
        phoneWorkoutLifecycleTask?.cancel()
        phoneWorkoutLifecycleTask = nil
        motionManager?.stopTracking()
        motionManager?.cancelPreparation()
        phoneWorkoutManager.discardWorkout()

        cancelMinuteAnnouncements()
        pendingMirroredStart = false
        resetLiveMetrics()
        #if DEBUG
            motionCSVShareURL = nil
        #endif
        caloriesBurned = payload.energyBurned ?? 0
        heartRate = payload.heartRate
        averageHeartRate = payload.averageHeartRate
        peakHeartRate = payload.peakHeartRate
        doubleUndersCount = 0
        completedSession = nil
        completedSessionAchievedRecordKinds = []
        startTime = incomingStartTime
        endTime = nil
        jumpCount = payload.jumpCount ?? 0
        sessionGoalType = payload.goalType
        sessionGoalValue = normalizedGoalValue(payload.goalValue, for: payload.goalType)
        sessionState = .active
        isMirroredWatchSession = true
        activeMotionSource = .watch
        syncIdleTimer()
        syncLiveActivity()
    }

    /// Applies mirrored jump updates from Apple Watch.
    private func applyMirroredJump(_ payload: MirroredWorkoutPayload) {
        guard isMirroredWatchSession else { return }

        activeMotionSource = .watch
        if let jumpCount = payload.jumpCount {
            self.jumpCount = max(self.jumpCount, jumpCount)
        }
        if let jumpOffset = payload.jumpOffset {
            let shouldAppend = jumps.last.map { jumpOffset > $0 } ?? true
            if shouldAppend {
                jumps.append(jumpOffset)
            }
        }
        if let energyBurned = payload.energyBurned {
            caloriesBurned = energyBurned
        }
        if let heartRate = payload.heartRate {
            self.heartRate = heartRate
        }
        if let averageHeartRate = payload.averageHeartRate {
            self.averageHeartRate = averageHeartRate
        }
        if let peakHeartRate = payload.peakHeartRate {
            self.peakHeartRate = peakHeartRate
        }
        syncLiveActivity()
    }

    /// Applies mirrored heart-rate and calorie updates from Apple Watch.
    private func applyMirroredMetrics(_ payload: MirroredWorkoutPayload) {
        guard isMirroredWatchSession else { return }

        if let energyBurned = payload.energyBurned {
            caloriesBurned = energyBurned
        }
        if let heartRate = payload.heartRate {
            self.heartRate = heartRate
        }
        if let averageHeartRate = payload.averageHeartRate {
            self.averageHeartRate = averageHeartRate
        }
        if let peakHeartRate = payload.peakHeartRate {
            self.peakHeartRate = peakHeartRate
        }
        syncLiveActivity()
    }

    /// Applies a mirrored pause event from Apple Watch.
    private func applyMirroredPaused(_ payload: MirroredWorkoutPayload) {
        guard isMirroredWatchSession, sessionState == .active else { return }
        if let pausedDuration = payload.pausedDuration {
            accumulatedPausedDuration = pausedDuration
        }
        pauseStartedAt = payload.pauseStartedAt ?? Date()
        sessionState = .paused
        syncIdleTimer()
        syncLiveActivity()
    }

    /// Applies a mirrored resume event from Apple Watch.
    private func applyMirroredResumed(_ payload: MirroredWorkoutPayload) {
        guard isMirroredWatchSession, sessionState == .paused else { return }
        if let pausedDuration = payload.pausedDuration {
            accumulatedPausedDuration = pausedDuration
        } else if let pauseStartedAt {
            accumulatedPausedDuration += max(0, Date().timeIntervalSince(pauseStartedAt))
        }
        pauseStartedAt = nil
        sessionState = .active
        syncIdleTimer()
        syncLiveActivity()
    }

    /// Applies the mirrored workout end state from Apple Watch.
    private func applyMirroredEnding(_ payload: MirroredWorkoutPayload) {
        guard isMirroredWatchSession else { return }
        if let incomingStartTime = payload.startTime, let startTime,
           abs(incomingStartTime.timeIntervalSince(startTime)) >= 0.001
        { return }

        cancelMinuteAnnouncements()
        let fallbackEndTime = payload.endTime ?? Date()
        if let pausedDuration = payload.pausedDuration {
            if let incomingEndTime = payload.endTime {
                endTime = incomingEndTime
                // Watch's app-level `.ended` payload sends a pause-adjusted `endTime`; clear the accumulator.
                accumulatedPausedDuration = 0
            } else {
                accumulatedPausedDuration = pausedDuration
                endTime = endTime ?? fallbackEndTime
            }
        } else if sessionState != .complete {
            // Fold any in-progress pause into the accumulator before accepting a raw wall-clock `endTime`.
            if let pauseStartedAt {
                accumulatedPausedDuration += max(0, fallbackEndTime.timeIntervalSince(pauseStartedAt))
            }
            endTime = fallbackEndTime
        }
        pauseStartedAt = nil
        if let doubleUndersCount = payload.doubleUndersCount {
            self.doubleUndersCount = doubleUndersCount
        }
        if let energyBurned = payload.energyBurned {
            caloriesBurned = energyBurned
        }
        if let heartRate = payload.heartRate {
            self.heartRate = heartRate
        }
        if let averageHeartRate = payload.averageHeartRate {
            self.averageHeartRate = averageHeartRate
        }
        if let peakHeartRate = payload.peakHeartRate {
            self.peakHeartRate = peakHeartRate
        }
        sessionState = .complete
        syncIdleTimer()
        syncLiveActivity()
    }

    /// Converts mirrored goal values into the units expected by the iPhone UI.
    private func normalizedGoalValue(_ goalValue: Int?, for goalType: GoalType?) -> Int? {
        guard let goalValue, let goalType else { return goalValue }

        switch goalType {
        case .count:
            return goalValue
        case .time:
            return goalValue / 60
        @unknown default:
            return goalValue
        }
    }

    #if DEBUG
        /// Attaches a received Watch motion CSV to the active or completed mirrored session summary.
        func attachWatchMotionCSV(fileURL: URL, startedAt: Date?) {
            guard isMotionCSVExportEnabled,
                  isMirroredWatchSession,
                  sessionState == .active || sessionState == .complete
            else {
                return
            }

            if let startedAt, let currentStartTime = startTime,
               abs(currentStartTime.timeIntervalSince(startedAt)) >= 1.0
            {
                return
            }

            motionCSVShareURL = fileURL
        }
    #endif
}
