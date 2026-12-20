//
//  AppState+SessionLifecycle.swift
//  JumpRec
//

import CoreMotion
import Foundation
import UIKit

extension JumpRecState {
    // MARK: - Session Lifecycle

    /// Delay before falling back to a direct WatchConnectivity start command if HealthKit skips launch delivery.
    private static let companionStartFallbackDelay: Duration = .milliseconds(1500)
    /// Maximum wait for Watch confirmation before releasing the iPhone starting state.
    private static let companionStartTimeout: Duration = .seconds(15)

    /// Returns whether an Apple Watch with the JumpRec app installed is available.
    var isWatchAvailable: Bool {
        connectivityManager.isPaired && connectivityManager.isWatchAppInstalled
    }

    /// Allows starting with connected headphones before Motion permission is resolved, while verifying support once authorized.
    var canAttemptHeadphoneStart: Bool {
        if CMHeadphoneMotionManager.authorizationStatus() == .authorized {
            return isHeadphoneMotionAvailable
        }
        return motionManager?.hasConnectedAudioHeadphoneRoute ?? false
    }

    /// Returns whether Apple Watch or supported headphones are connected and usable.
    var hasUsableTrackingDevice: Bool {
        isWatchAvailable || canAttemptHeadphoneStart
    }

    /// Refreshes Watch and headphone availability before checking whether a workout can start.
    func refreshTrackingDeviceAvailability() {
        connectivityManager.refreshStateIfActivated()
        guard let motionManager else { return }
        motionManager.refreshAvailability()
        isHeadphoneMotionAvailable = motionManager.isHeadphoneMotionAvailable
        connectedHeadphoneName = motionManager.currentHeadphoneName
    }

    /// Uses the same device selection for permission preparation and workout startup.
    func shouldStartOnWatch(preferLocalHeadphonesOverWatch: Bool) -> Bool {
        isWatchAvailable && !(preferLocalHeadphonesOverWatch && canAttemptHeadphoneStart)
    }

    /// Pre-warms local motion sensors, HealthKit session, speech, and haptics during the countdown.
    func prepareLocalSession(
        thresholdAdjustmentPercentage: Double = DefaultJumpDetectorThresholdAdjustmentPercentage
    ) {
        guard sessionState == .idle else { return }
        prepareHaptics()
        warmUpSpeechSynthesizerIfNeeded()
        motionManager?.prepareForWorkout(thresholdAdjustmentPercentage: thresholdAdjustmentPercentage)
        let precedingWorkoutTask = phoneWorkoutLifecycleTask
        phoneWorkoutLifecycleTask = Task { [weak self, phoneWorkoutManager] in
            // Wait for any previous workout save to complete before preparing a new session.
            await precedingWorkoutTask?.value
            guard !Task.isCancelled else { return }
            do {
                try await phoneWorkoutManager.prepareWorkout()
            } catch {
                guard let self, !Task.isCancelled, sessionState == .idle else { return }
                print("[JumpRecState] Failed to prepare iPhone workout session: \(error)")
            }
        }
    }

    /// Releases pre-warmed local workout resources when the countdown is cancelled.
    func cancelPreparedLocalSession() {
        guard sessionState == .idle else { return }
        phoneWorkoutLifecycleTask?.cancel()
        phoneWorkoutLifecycleTask = nil
        motionManager?.cancelPreparation()
        phoneWorkoutManager.discardWorkout()
    }

    /// Starts locally or on Watch; the caller resolves headphone availability and preference.
    func start(
        goalType: GoalType,
        goalValue: Int,
        preferLocalHeadphonesOverWatch: Bool = false,
        shouldSpeakJumpCountAnnouncements: Bool = true,
        shouldSpeakJumpTimeAnnouncements: Bool = true,
        jumpCountAnnouncementInterval: Int = DefaultJumpCountAnnouncementInterval,
        jumpTimeAnnouncementInterval: Int = DefaultJumpTimeAnnouncementInterval,
        jumpDetectorThresholdAdjustmentPercentage: Double = DefaultJumpDetectorThresholdAdjustmentPercentage
    ) {
        refreshTrackingDeviceAvailability()
        let startsOnWatch = shouldStartOnWatch(preferLocalHeadphonesOverWatch: preferLocalHeadphonesOverWatch)
        guard startsOnWatch || isHeadphoneMotionAvailable else {
            reset()
            showNoTrackingDeviceAlert = true
            return
        }
        let generation = beginSessionAttempt(preservePreparedLocalWorkout: !startsOnWatch)

        // Enter the starting state to block duplicate requests during the Watch handshake.
        sessionGoalType = goalType
        sessionGoalValue = goalValue
        sessionShouldSpeakJumpCountAnnouncements = shouldSpeakJumpCountAnnouncements
        sessionShouldSpeakJumpTimeAnnouncements = shouldSpeakJumpTimeAnnouncements
        sessionJumpCountAnnouncementInterval = JumpRecSettings.normalizedJumpCountAnnouncementInterval(jumpCountAnnouncementInterval)
        sessionJumpTimeAnnouncementInterval = JumpRecSettings.normalizedJumpTimeAnnouncementInterval(jumpTimeAnnouncementInterval)
        sessionState = .starting

        if startsOnWatch {
            pendingMirroredStart = true
            connectivityManager.syncSettings(
                goalType: goalType,
                jumpCount: Int64(goalType == .count ? goalValue : 0),
                jumpTime: Int64(goalType == .time ? goalValue : 0),
                shouldSpeakJumpCountAnnouncements: shouldSpeakJumpCountAnnouncements,
                shouldSpeakJumpTimeAnnouncements: shouldSpeakJumpTimeAnnouncements,
                jumpCountAnnouncementInterval: sessionJumpCountAnnouncementInterval,
                jumpTimeAnnouncementInterval: sessionJumpTimeAnnouncementInterval,
                jumpDetectorThresholdAdjustmentPercentage: jumpDetectorThresholdAdjustmentPercentage
            )

            companionWorkoutStartTask = Task { [weak self, workoutMirrorManager] in
                do {
                    try await workoutMirrorManager.startCompanionWorkout()
                } catch {
                    guard let self,
                          !Task.isCancelled,
                          sessionGeneration == generation,
                          sessionState == .starting,
                          pendingMirroredStart
                    else {
                        return
                    }

                    pendingMirroredStart = false
                    refreshTrackingDeviceAvailability()
                    guard isHeadphoneMotionAvailable else {
                        reset()
                        showNoTrackingDeviceAlert = true
                        return
                    }
                    startLocalSession(
                        goalType: goalType,
                        goalValue: goalValue,
                        thresholdAdjustmentPercentage: jumpDetectorThresholdAdjustmentPercentage,
                        generation: generation
                    )
                    return
                }

                do {
                    try await Task.sleep(for: Self.companionStartFallbackDelay)
                } catch {
                    return
                }

                guard let self,
                      !Task.isCancelled,
                      sessionGeneration == generation,
                      sessionState == .starting,
                      pendingMirroredStart
                else {
                    return
                }
                connectivityManager.sendStartSessionCommand()

                do {
                    try await Task.sleep(for: Self.companionStartTimeout - Self.companionStartFallbackDelay)
                } catch {
                    return
                }

                guard !Task.isCancelled,
                      sessionGeneration == generation,
                      sessionState == .starting,
                      pendingMirroredStart
                else {
                    return
                }
                print("[JumpRecState] Timed out waiting for Apple Watch workout start confirmation")
                reset()
            }
            return
        }

        startLocalSession(
            goalType: goalType,
            goalValue: goalValue,
            thresholdAdjustmentPercentage: jumpDetectorThresholdAdjustmentPercentage,
            generation: generation
        )
    }

    /// Cancels an in-flight companion Watch start request and returns the iPhone UI to idle.
    func cancelPendingCompanionStart() {
        guard sessionState == .starting, pendingMirroredStart else { return }
        connectivityManager.sendCancelStartCommand()
        reset()
    }

    /// Applies live settings; Watch remains responsible for ending mirrored workouts.
    func applyActiveSessionSettings(
        goalType: GoalType,
        goalValue: Int,
        shouldSpeakJumpCountAnnouncements: Bool,
        shouldSpeakJumpTimeAnnouncements: Bool,
        jumpCountAnnouncementInterval: Int = DefaultJumpCountAnnouncementInterval,
        jumpTimeAnnouncementInterval: Int = DefaultJumpTimeAnnouncementInterval,
        jumpDetectorThresholdAdjustmentPercentage: Double
    ) {
        guard isSessionOngoing else { return }

        sessionGoalType = goalType
        sessionGoalValue = goalValue
        sessionShouldSpeakJumpCountAnnouncements = shouldSpeakJumpCountAnnouncements
        sessionShouldSpeakJumpTimeAnnouncements = shouldSpeakJumpTimeAnnouncements
        sessionJumpCountAnnouncementInterval = JumpRecSettings.normalizedJumpCountAnnouncementInterval(jumpCountAnnouncementInterval)
        sessionJumpTimeAnnouncementInterval = JumpRecSettings.normalizedJumpTimeAnnouncementInterval(jumpTimeAnnouncementInterval)

        if !isMirroredWatchSession {
            motionManager?.updateThresholdAdjustmentPercentage(jumpDetectorThresholdAdjustmentPercentage)
            finishIfGoalReached()
        }

        syncLiveActivity()
    }

    /// Pauses the active session, excluding paused time from duration, pace, and break counts.
    func pause() {
        guard sessionState == .active, let startTime else { return }

        if isMirroredWatchSession {
            connectivityManager.sendPauseSessionCommand { [weak self] in
                guard let self, self.startTime == startTime, sessionState == .active else { return }
                workoutMirrorManager.sendPauseSessionCommand()
            }
            return
        }

        cancelMinuteAnnouncements()
        pauseStartedAt = Date()
        sessionState = .paused
        phoneWorkoutManager.pauseWorkout()
        notificationFeedbackGenerator.notificationOccurred(.warning)
        syncIdleTimer()
        syncLiveActivity()
    }

    /// Resumes a paused session without counting paused time toward workout metrics.
    func resume() {
        guard sessionState == .paused, let startTime else { return }

        if isMirroredWatchSession {
            connectivityManager.sendResumeSessionCommand { [weak self] in
                guard let self, self.startTime == startTime, sessionState == .paused else { return }
                workoutMirrorManager.sendResumeSessionCommand()
            }
            return
        }

        if let pauseStartedAt {
            accumulatedPausedDuration += max(0, Date().timeIntervalSince(pauseStartedAt))
            self.pauseStartedAt = nil
        }
        sessionState = .active
        phoneWorkoutManager.resumeWorkout()
        startMinuteAnnouncements()
        notificationFeedbackGenerator.notificationOccurred(.success)
        syncIdleTimer()
        syncLiveActivity()
    }

    /// Saves local results, or requests Watch to finish and return mirrored results.
    func finish(reason: SessionEndReason) {
        guard isSessionOngoing, let startTime else { return }

        if isMirroredWatchSession {
            cancelMinuteAnnouncements()
            connectivityManager.sendStopSessionCommand { [weak self] in
                // A delayed delivery failure must not stop a subsequent workout.
                guard let self, self.startTime == startTime, isSessionOngoing else { return }
                workoutMirrorManager.sendStopSessionCommand()
            }
            return
        }

        let now = Date()
        if let pauseStartedAt {
            accumulatedPausedDuration += max(0, now.timeIntervalSince(pauseStartedAt))
            self.pauseStartedAt = nil
        }
        let activeDuration = max(0, now.timeIntervalSince(startTime) - accumulatedPausedDuration)
        let effectiveEndTime = startTime.addingTimeInterval(activeDuration)

        cancelMinuteAnnouncements()
        motionManager?.stopTracking()
        let motionSamples = motionManager?.consumeRecordedSamples() ?? []
        endTime = effectiveEndTime
        // `endTime` already excludes pause time, so clear the accumulator to avoid double subtraction.
        accumulatedPausedDuration = 0
        sessionState = .complete

        syncIdleTimer()
        notificationFeedbackGenerator.notificationOccurred(.success)
        if let announcement = localizedSessionEndedAnnouncement(for: reason) {
            speak(text: announcement, interruptsCurrentSpeech: true)
        } else {
            stopSpeechAndDeactivateAudio()
        }
        syncLiveActivity()

        let precedingWorkoutTask = phoneWorkoutLifecycleTask
        phoneWorkoutLifecycleTask = Task { [phoneWorkoutManager] in
            // Wait for HealthKit startup before ending so a late start cannot leave a workout running.
            await precedingWorkoutTask?.value

            // Finish saving even if Done resets the completion screen first.
            await phoneWorkoutManager.endWorkout(at: now)
        }

        let savedSession = dataStore.saveCompletedSession(
            startedAt: startTime,
            endedAt: effectiveEndTime,
            jumpCount: jumpCount,
            caloriesBurned: caloriesBurned,
            jumpOffsets: jumps,
            averageHeartRate: averageHeartRate,
            peakHeartRate: peakHeartRate,
            goalType: sessionGoalType
        )
        completedSession = savedSession.session
        completedSessionAchievedRecordKinds = savedSession.achievedRecordKinds
        #if DEBUG
            exportMotionCSVIfNeeded(samples: motionSamples, startedAt: startTime, endedAt: effectiveEndTime)
        #endif
    }

    /// Updates scene activity to keep the idle timer in sync.
    func updateSceneActive(_ isActive: Bool) {
        isSceneActive = isActive
        syncIdleTimer()
    }

    /// Resets the app back to its idle state and clears active session data.
    func reset() {
        let shouldFinishSavingCompletedWorkout = sessionState == .complete && !isMirroredWatchSession
        invalidateWorkoutOperations(cancelPhoneWorkoutTask: !shouldFinishSavingCompletedWorkout)
        cancelMinuteAnnouncements()
        motionManager?.stopTracking()
        motionManager?.cancelPreparation()

        // Preserve completed-workout finalization when Done resets the UI.
        if !shouldFinishSavingCompletedWorkout {
            phoneWorkoutManager.discardWorkout()
        }
        sessionState = .idle
        resetLiveMetrics()
        activeMotionSource = nil
        #if DEBUG
            motionCSVShareURL = nil
        #endif
        heartRate = nil
        averageHeartRate = nil
        peakHeartRate = nil
        doubleUndersCount = nil
        sessionGoalType = nil
        sessionGoalValue = nil
        sessionShouldSpeakJumpCountAnnouncements = true
        sessionShouldSpeakJumpTimeAnnouncements = true
        sessionJumpCountAnnouncementInterval = DefaultJumpCountAnnouncementInterval
        sessionJumpTimeAnnouncementInterval = DefaultJumpTimeAnnouncementInterval
        isMirroredWatchSession = false
        completedSession = nil
        completedSessionAchievedRecordKinds = []
        pendingMirroredStart = false
        syncIdleTimer()
        syncLiveActivity()
    }

    // MARK: - Live Metrics

    /// Applies a newly detected jump from the local motion manager.
    func addJump(from source: MotionManager.Source) {
        guard sessionState == .active, startTime != nil else { return }

        activeMotionSource = Self.deviceSource(from: source)
        jumpCount += 1
        jumps.append(activeElapsed())
        finishIfGoalReached()
        guard sessionState == .active else { return }
        checkFeedbackLandmarks()
        syncLiveActivity()
    }

    /// Starts a session that is tracked directly on the iPhone.
    private func startLocalSession(
        goalType: GoalType,
        goalValue: Int,
        thresholdAdjustmentPercentage: Double,
        generation: UUID
    ) {
        guard sessionGeneration == generation else { return }

        companionWorkoutStartTask?.cancel()
        companionWorkoutStartTask = nil

        let sessionStartDate = Date()
        cancelMinuteAnnouncements()
        resetLiveMetrics()
        #if DEBUG
            motionCSVShareURL = nil
        #endif
        completedSession = nil
        completedSessionAchievedRecordKinds = []
        startTime = sessionStartDate
        endTime = nil
        heartRate = nil
        averageHeartRate = nil
        peakHeartRate = nil
        doubleUndersCount = nil
        sessionGoalType = goalType
        sessionGoalValue = goalValue
        isMirroredWatchSession = false
        pendingMirroredStart = false
        activeMotionSource = .airpods
        sessionState = .active
        motionManager?.startTracking(thresholdAdjustmentPercentage: thresholdAdjustmentPercentage)
        // Announce elapsed minutes for both goal types; goal completion is checked separately.
        startMinuteAnnouncements()
        syncIdleTimer()
        notificationFeedbackGenerator.notificationOccurred(.success)
        speak(text: localizedSessionStartedAnnouncement)
        syncLiveActivity()
        let precedingWorkoutTask = phoneWorkoutLifecycleTask
        phoneWorkoutLifecycleTask = Task { [weak self, phoneWorkoutManager] in
            // Wait for any in-flight countdown preparation before transitioning the session to active.
            await precedingWorkoutTask?.value
            do {
                try await phoneWorkoutManager.startWorkout(at: sessionStartDate)
            } catch {
                guard let self else { return }
                if Task.isCancelled || sessionGeneration != generation {
                    // Discard partial HealthKit state when this operation no longer owns the session.
                    phoneWorkoutManager.discardWorkout()
                    return
                }

                print("[JumpRecState] Failed to start iPhone workout session: \(error)")
                return
            }

            guard let self,
                  !Task.isCancelled,
                  sessionGeneration == generation,
                  sessionState == .active,
                  !isMirroredWatchSession
            else {
                // Discard workouts from stale starts; cancellation cannot stop an in-flight HealthKit call.
                phoneWorkoutManager.discardWorkout()
                return
            }
        }
    }

    /// Creates a fresh identity for a new session and cancels work owned by the previous one.
    private func beginSessionAttempt(preservePreparedLocalWorkout: Bool = false) -> UUID {
        invalidateWorkoutOperations(cancelPhoneWorkoutTask: !preservePreparedLocalWorkout)
        if !preservePreparedLocalWorkout {
            motionManager?.cancelPreparation()
            phoneWorkoutManager.discardWorkout()
        }
        return sessionGeneration
    }

    /// Invalidates asynchronous workout operations without relying on cooperative cancellation alone.
    private func invalidateWorkoutOperations(cancelPhoneWorkoutTask: Bool = true) {
        sessionGeneration = UUID()
        companionWorkoutStartTask?.cancel()
        companionWorkoutStartTask = nil
        if cancelPhoneWorkoutTask {
            phoneWorkoutLifecycleTask?.cancel()
            phoneWorkoutLifecycleTask = nil
        }
    }

    /// Clears the live metrics used by the active session UI.
    func resetLiveMetrics() {
        jumpCount = 0
        jumps.removeAll(keepingCapacity: true)
        caloriesBurned = 0
        startTime = nil
        endTime = nil
        pauseStartedAt = nil
        accumulatedPausedDuration = 0
    }

    // MARK: - Goal Tracking

    /// Announces major jump milestones for local sessions.
    func checkFeedbackLandmarks() {
        guard !isMirroredWatchSession else { return }

        // Announce count milestones for both goal types; disabling cues also skips haptics.
        guard sessionShouldSpeakJumpCountAnnouncements else { return }

        if jumpCount > 0, jumpCount.isMultiple(of: sessionJumpCountAnnouncementInterval) {
            notificationFeedbackGenerator.notificationOccurred(.success)
            notificationFeedbackGenerator.prepare()
            speak(text: localizedJumpAnnouncement(for: jumpCount))
        }
    }

    /// Starts cancellable structured-concurrency work aligned to active elapsed minute boundaries.
    func startMinuteAnnouncements() {
        cancelMinuteAnnouncements()
        minuteAnnouncementTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let delay = nextMinuteAnnouncementDelay() else { return }
                do {
                    // Sleep until the next whole-minute active boundary without blocking the main actor.
                    try await Task.sleep(for: .seconds(delay))
                } catch is CancellationError {
                    return
                } catch {
                    // Exit on sleep errors to avoid a rapid retry loop.
                    return
                }

                guard !Task.isCancelled else { return }
                handleMinuteLandmark()
            }
        }
    }

    /// Returns the delay until the next whole-minute active boundary, or `nil` when tracking is inactive.
    private func nextMinuteAnnouncementDelay() -> TimeInterval? {
        guard sessionState == .active, !isMirroredWatchSession, startTime != nil else {
            return nil
        }
        let elapsed = activeElapsed()
        let nextMinute = Int(elapsed / 60) + 1
        // Clamp slightly above zero so early wake jitter retries cleanly without spinning.
        return max(0.05, Double(nextMinute * 60) - elapsed)
    }

    /// Cancels pending minute-announcement work for the current session.
    func cancelMinuteAnnouncements() {
        minuteAnnouncementTask?.cancel()
        minuteAnnouncementTask = nil
    }

    /// Announces elapsed minutes and finishes time-goal sessions when their duration is reached.
    private func handleMinuteLandmark() {
        guard sessionState == .active, !isMirroredWatchSession, startTime != nil else {
            return
        }

        let minutesElapsed = Int(activeElapsed()) / 60
        guard minutesElapsed > 0 else { return }

        if sessionGoalType == .time, isGoalReached(referenceDate: Date()) {
            finish(reason: .goalReached)
            return
        }

        // Skip speech and haptics when minute cues are disabled; goal completion still runs.
        guard sessionShouldSpeakJumpTimeAnnouncements,
              minutesElapsed.isMultiple(of: sessionJumpTimeAnnouncementInterval)
        else { return }

        notificationFeedbackGenerator.notificationOccurred(.success)
        notificationFeedbackGenerator.prepare()
        speak(text: localizedMinuteAnnouncement(for: minutesElapsed))
    }

    /// Finishes the session immediately when the goal is satisfied.
    func finishIfGoalReached() {
        guard isGoalReached(referenceDate: Date()) else { return }
        finish(reason: .goalReached)
    }

    /// Returns whether the active goal has been reached at the given time.
    private func isGoalReached(referenceDate: Date) -> Bool {
        guard sessionState == .active,
              !isMirroredWatchSession,
              let goalType = sessionGoalType,
              let goalValue = sessionGoalValue
        else {
            return false
        }

        switch goalType {
        case .count:
            return jumpCount >= goalValue
        case .time:
            guard startTime != nil else { return false }
            return Int(activeElapsed(at: referenceDate)) >= goalValue * 60
        @unknown default:
            return false
        }
    }
}
