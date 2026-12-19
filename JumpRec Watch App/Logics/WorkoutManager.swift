//
//  WorkoutManager.swift
//  JumpRec
//
//  Created by kinn on 2026/03/01.
//

import Foundation
import HealthKit
import OSLog

/// Manages HealthKit workout sessions, heart rate, and energy burned tracking.
@MainActor
final class WorkoutManager: NSObject {
    /// Errors produced when HealthKit reports an unsuccessful callback without an error object.
    private enum WorkoutFinalizationError: LocalizedError {
        case endCollectionFailed

        var errorDescription: String? {
            String(localized: "HealthKit could not end workout data collection.")
        }
    }

    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "JumpRec.watch", category: "WorkoutLifecycle")

    // MARK: - Callbacks

    /// Delivers heart-rate updates back to app state.
    var updateHeartRate: (Int) -> Void
    /// Delivers energy-burned updates back to app state.
    var updateEnergyBurned: (Double) -> Void

    // MARK: - HealthKit State

    /// Provides HealthKit authorization and workout access.
    private let healthStore = HKHealthStore()
    /// Tracks the active HealthKit workout session.
    private var session: HKWorkoutSession?
    /// Tracks the active live workout builder.
    private var builder: HKLiveWorkoutBuilder?
    /// Encodes mirrored payloads sent to the iPhone app.
    private let encoder = JSONEncoder()
    /// Enables remote updates only after mirroring succeeds; local collection stays independent.
    private var isMirroringActive = false
    /// Indicates whether the current HealthKit session has transitioned from prepared to active.
    private var isActivityStarted = false
    /// Stores the current (latest) heart rate for mirrored updates.
    private var currentHeartRate: Int?
    /// Stores the current average heart rate for mirrored updates.
    private var averageHeartRate: Int?
    /// Stores the current peak heart rate for mirrored updates.
    private var peakHeartRate: Int?
    /// Deduplicates an in-flight HealthKit authorization request.
    private var authorizationTask: Task<Void, Error>?
    /// Retains stopped workouts until HealthKit confirms they are ready to save.
    private var pendingFinalizations: [ObjectIdentifier: (session: HKWorkoutSession, builder: HKLiveWorkoutBuilder)] = [:]
    /// Tracks a saved workout session waiting for post-workout speech to finish before ending.
    private var sessionPendingSpeechEnd: HKWorkoutSession?
    /// Owns asynchronous startup work for the current workout.
    private var workoutLifecycleTask: Task<Void, Never>?
    /// Owns companion mirroring setup so it can begin during the pre-workout countdown.
    private var mirroringTask: Task<Void, Never>?
    /// Buffers the started event while companion mirroring finishes connecting.
    private var pendingStartedPayload: MirroredWorkoutPayload?
    /// Identifies the workout that owns asynchronous HealthKit completions.
    private var workoutGeneration = UUID()
    /// Minimum time interval between mirrored jump updates to prevent continuous radio transmission.
    private let minMirroredJumpInterval: TimeInterval = 1.0
    /// Timestamp of the last mirrored jump update transmitted to the companion device.
    private var lastMirroredJumpSentAt: Date = .distantPast
    /// Stores the latest pending jump payload when updates are throttled.
    private var pendingMirroredJumpPayload: MirroredWorkoutPayload?
    /// Owns the timer task that delivers the latest pending jump update after the throttle window elapses.
    private var throttledJumpTask: Task<Void, Never>?

    // MARK: - Initialization

    /// Stores callbacks for workout metrics.
    init(updateHeartRate: @escaping (Int) -> Void, updateEnergyBurned: @escaping (Double) -> Void) {
        self.updateHeartRate = updateHeartRate
        self.updateEnergyBurned = updateEnergyBurned
        super.init()
    }

    // MARK: - Authorization

    /// Waits for the current authorization request or starts one when needed.
    private func ensureAuthorization() async throws {
        if let authorizationTask {
            try await authorizationTask.value
            return
        }

        let task = Task { [healthStore] in
            try await WorkoutPermissions.requestAuthorization(using: healthStore)
        }
        authorizationTask = task

        do {
            try await task.value
        } catch {
            authorizationTask = nil
            throw error
        }
    }

    // MARK: - Workout Session

    /// Creates and prepares a HealthKit workout session and companion mirroring during the countdown.
    func prepareWorkout() {
        guard !isActivityStarted else { return }

        endSessionPendingSpeechIfNeeded()
        cancelPreparedWorkout()

        workoutGeneration = UUID()
        let generation = workoutGeneration

        let configuration = makeWorkoutConfiguration()
        do {
            let (session, builder) = try makeSessionAndBuilder(configuration: configuration)
            self.session = session
            self.builder = builder
            session.prepare()
            startMirroring(for: session, builder: builder, generation: generation)
        } catch {
            print("[WorkoutManager] Failed to prepare workout: \(error.localizedDescription)")
        }
    }

    /// Starts a jump-rope workout locally and attempts to mirror it to the iPhone app.
    func startWorkout(startDate: Date, goalType: GoalType, goalValue: Int) {
        endSessionPendingSpeechIfNeeded()
        workoutLifecycleTask?.cancel()
        throttledJumpTask?.cancel()
        throttledJumpTask = nil
        pendingMirroredJumpPayload = nil
        lastMirroredJumpSentAt = .distantPast
        currentHeartRate = nil
        averageHeartRate = nil
        peakHeartRate = nil

        let startedPayload = MirroredWorkoutPayload(
            kind: .started,
            startTime: startDate,
            goalType: goalType,
            goalValue: goalValue
        )

        // Reuse the session prepared during the countdown when available.
        if let session, let builder, !isActivityStarted {
            let generation = workoutGeneration
            isActivityStarted = true
            session.startActivity(with: startDate)

            if isMirroringActive {
                pendingStartedPayload = nil
                sendPayload(startedPayload)
            } else {
                pendingStartedPayload = startedPayload
                if mirroringTask == nil {
                    startMirroring(for: session, builder: builder, generation: generation)
                }
            }

            workoutLifecycleTask = Task { [weak self] in
                guard let self else { return }
                await beginCollection(for: builder, session: session, at: startDate, generation: generation)
            }
            return
        }

        // Fall back to full creation when starting without a prior countdown preparation.
        mirroringTask?.cancel()
        mirroringTask = nil
        workoutGeneration = UUID()
        let generation = workoutGeneration
        isMirroringActive = false
        isActivityStarted = true
        pendingStartedPayload = startedPayload

        let configuration = makeWorkoutConfiguration()
        workoutLifecycleTask = Task { [weak self] in
            guard let self else { return }

            do {
                try await ensureAuthorization()
                try Task.checkCancellation()
                guard workoutGeneration == generation else { return }

                let (session, builder) = try makeSessionAndBuilder(configuration: configuration)
                self.session = session
                self.builder = builder
                session.startActivity(with: startDate)
                startMirroring(for: session, builder: builder, generation: generation)
                await beginCollection(for: builder, session: session, at: startDate, generation: generation)
            } catch {
                print("[WorkoutManager] Failed to start workout: \(error.localizedDescription)")
            }
        }
    }

    /// Re-sends the start payload or re-establishes mirroring when the companion attaches late.
    func resendStartedPayload(_ payload: MirroredWorkoutPayload) {
        guard isActivityStarted, let session, let builder else { return }

        if isMirroringActive {
            sendPayload(payload)
        } else {
            pendingStartedPayload = payload
            if mirroringTask == nil {
                startMirroring(for: session, builder: builder, generation: workoutGeneration)
            }
        }
    }

    /// Ends a prepared workout session that was cancelled before starting.
    func cancelPreparedWorkout() {
        guard !isActivityStarted else { return }
        workoutGeneration = UUID()
        workoutLifecycleTask?.cancel()
        workoutLifecycleTask = nil
        mirroringTask?.cancel()
        mirroringTask = nil
        throttledJumpTask?.cancel()
        throttledJumpTask = nil
        pendingMirroredJumpPayload = nil
        pendingStartedPayload = nil
        isMirroringActive = false
        currentHeartRate = nil
        averageHeartRate = nil
        peakHeartRate = nil

        if let session {
            self.session = nil
            builder = nil
            session.end()
        }
    }

    /// Pauses the active HealthKit workout session when running.
    func pauseWorkout() {
        if let session, session.state == .running {
            session.pause()
        }
    }

    /// Resumes the paused HealthKit workout session.
    func resumeWorkout() {
        if let session, session.state == .paused {
            session.resume()
        }
    }

    /// Ends the workout, sends final mirrored metrics, and saves it to HealthKit.
    func stopWorkout() {
        workoutGeneration = UUID()
        workoutLifecycleTask?.cancel()
        workoutLifecycleTask = nil
        mirroringTask?.cancel()
        mirroringTask = nil
        pendingStartedPayload = nil

        guard let session, let builder else {
            isActivityStarted = false
            return
        }
        throttledJumpTask?.cancel()
        throttledJumpTask = nil
        pendingMirroredJumpPayload = nil

        guard isActivityStarted else {
            self.session = nil
            self.builder = nil
            isMirroringActive = false
            session.end()
            return
        }

        isActivityStarted = false
        let endDate = Date()
        sendPayload(
            MirroredWorkoutPayload(
                kind: .ended,
                startTime: session.startDate,
                endTime: endDate,
                energyBurned: currentEnergyBurned,
                heartRate: currentHeartRate,
                averageHeartRate: averageHeartRate,
                peakHeartRate: peakHeartRate
            )
        )
        isMirroringActive = false
        currentHeartRate = nil
        averageHeartRate = nil
        peakHeartRate = nil

        pendingFinalizations[ObjectIdentifier(session)] = (session, builder)
        self.session = nil
        self.builder = nil
        Self.logger.info("Stopping workout activity; waiting for HealthKit's stopped state")
        session.stopActivity(with: endDate)
    }

    /// Creates the jump-rope workout configuration used on Apple Watch.
    private func makeWorkoutConfiguration() -> HKWorkoutConfiguration {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .jumpRope
        configuration.locationType = .outdoor
        return configuration
    }

    /// Creates a configured workout session and live builder for the given configuration.
    private func makeSessionAndBuilder(
        configuration: HKWorkoutConfiguration
    ) throws -> (HKWorkoutSession, HKLiveWorkoutBuilder) {
        let session = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(
            healthStore: healthStore,
            workoutConfiguration: configuration
        )
        session.delegate = self
        builder.delegate = self
        return (session, builder)
    }

    /// Starts HealthKit sample collection for the active workout builder.
    private func beginCollection(
        for builder: HKLiveWorkoutBuilder,
        session: HKWorkoutSession,
        at startDate: Date,
        generation: UUID
    ) async {
        do {
            try Task.checkCancellation()
            guard workoutGeneration == generation,
                  self.session === session,
                  self.builder === builder
            else {
                return
            }
            try await builder.beginCollection(at: startDate)
        } catch is CancellationError {
            return
        } catch {
            print("[WorkoutManager] Failed to start workout collection: \(error.localizedDescription)")
        }
    }

    /// Establishes companion mirroring and flushes any buffered start payload once connected.
    private func startMirroring(
        for session: HKWorkoutSession,
        builder: HKLiveWorkoutBuilder,
        generation: UUID
    ) {
        mirroringTask?.cancel()
        mirroringTask = Task { [weak self] in
            guard let self else { return }

            do {
                try await session.startMirroringToCompanionDevice()
                try Task.checkCancellation()
            } catch is CancellationError {
                return
            } catch {
                // Keep local collection running if mirroring fails; skip remote payloads for this workout.
                if workoutGeneration == generation, self.session === session {
                    mirroringTask = nil
                    isMirroringActive = false
                }
                print("[WorkoutManager] Companion mirroring unavailable: \(error.localizedDescription)")
                return
            }

            guard workoutGeneration == generation,
                  self.session === session,
                  self.builder === builder
            else {
                return
            }

            mirroringTask = nil
            isMirroringActive = true
            if let pendingStartedPayload {
                self.pendingStartedPayload = nil
                sendPayload(pendingStartedPayload)
            }
        }
    }

    /// Keeps background execution available until the workout saves and finish speech completes.
    private func finalizeWorkout(_ session: HKWorkoutSession, at endDate: Date) {
        guard let pending = pendingFinalizations.removeValue(forKey: ObjectIdentifier(session)) else { return }

        // Saving belongs to this session and must survive resets or another workout starting.
        Task {
            defer {
                if sessionPendingSpeechEnd === session {
                    sessionPendingSpeechEnd = nil
                }
                if session.state != .ended {
                    session.end()
                }
                Self.logger.info("Workout finalization completed; ending HealthKit session")
            }
            do {
                try await endCollection(pending.builder, at: endDate)
                let workout = try await finishWorkout(pending.builder)
                if workout != nil {
                    Self.logger.info("Workout saved to HealthKit")
                } else {
                    Self.logger.error("HealthKit finished without returning a saved workout")
                }
            } catch {
                Self.logger.error("Failed to finish workout: \(error.localizedDescription, privacy: .public)")
            }

            if session.state != .ended {
                sessionPendingSpeechEnd = session
                await JumpRecState.shared.waitForCurrentSpeech()
            }
        }
    }

    /// Ends any finished session still holding background runtime for post-workout speech.
    private func endSessionPendingSpeechIfNeeded() {
        guard let pendingSession = sessionPendingSpeechEnd else { return }
        sessionPendingSpeechEnd = nil
        if pendingSession.state != .ended {
            pendingSession.end()
        }
    }

    /// Sends cumulative jump metrics at most once per second, including the final pending update.
    func sendJumpUpdate(jumpCount: Int, jumpOffset: TimeInterval) {
        let totalEnergyBurned = currentEnergyBurned
        let payload = MirroredWorkoutPayload(
            kind: .jump,
            jumpCount: jumpCount,
            jumpOffset: jumpOffset,
            energyBurned: totalEnergyBurned,
            heartRate: currentHeartRate,
            averageHeartRate: averageHeartRate,
            peakHeartRate: peakHeartRate
        )

        pendingMirroredJumpPayload = payload

        let elapsed = Date().timeIntervalSince(lastMirroredJumpSentAt)
        if elapsed >= minMirroredJumpInterval, throttledJumpTask == nil {
            lastMirroredJumpSentAt = Date()
            pendingMirroredJumpPayload = nil
            sendPayload(payload)
        } else if throttledJumpTask == nil {
            let remainingDelay = max(0.1, minMirroredJumpInterval - elapsed)
            throttledJumpTask = Task { [weak self] in
                do {
                    try await Task.sleep(for: .seconds(remainingDelay))
                } catch {
                    return
                }

                guard let self, !Task.isCancelled else { return }
                throttledJumpTask = nil
                if let pending = pendingMirroredJumpPayload {
                    pendingMirroredJumpPayload = nil
                    lastMirroredJumpSentAt = Date()
                    sendPayload(pending)
                }
            }
        }
    }

    // MARK: - HealthKit Metrics Processing

    /// Returns the total active energy burned so far in the workout.
    private var currentEnergyBurned: Double {
        guard let energyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned) else {
            return 0
        }

        return builder?
            .statistics(for: energyType)?
            .sumQuantity()?
            .doubleValue(for: .kilocalorie()) ?? 0
    }

    /// Reads live HealthKit builder statistics for newly collected samples.
    func processCollectedData(from workoutBuilder: HKLiveWorkoutBuilder, types: Set<HKSampleType>) {
        guard isActivityStarted, builder === workoutBuilder else { return }

        var metricsChanged = false

        if let heartRateType = HKQuantityType.quantityType(forIdentifier: .heartRate),
           types.contains(heartRateType),
           let statistics = workoutBuilder.statistics(for: heartRateType)
        {
            let heartRateUnit = HKUnit.count().unitDivided(by: .minute())
            if let mostRecent = statistics.mostRecentQuantity() {
                let latestHR = Int(mostRecent.doubleValue(for: heartRateUnit))
                currentHeartRate = latestHR
                updateHeartRate(latestHR)
            }
            if let average = statistics.averageQuantity() {
                averageHeartRate = Int(average.doubleValue(for: heartRateUnit))
            }
            if let maximum = statistics.maximumQuantity() {
                peakHeartRate = Int(maximum.doubleValue(for: heartRateUnit))
            }
            metricsChanged = true
        }

        if let energyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned),
           types.contains(energyType),
           let statistics = workoutBuilder.statistics(for: energyType),
           let sum = statistics.sumQuantity()
        {
            let totalEnergy = sum.doubleValue(for: .kilocalorie())
            updateEnergyBurned(totalEnergy)
            metricsChanged = true
        }

        if metricsChanged {
            sendPayload(
                MirroredWorkoutPayload(
                    kind: .metrics,
                    energyBurned: currentEnergyBurned,
                    heartRate: currentHeartRate,
                    averageHeartRate: averageHeartRate,
                    peakHeartRate: peakHeartRate
                )
            )
        }
    }

    /// Bridges callback-only collection ending into the structured stop task.
    private func endCollection(_ builder: HKLiveWorkoutBuilder, at endDate: Date) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            builder.endCollection(withEnd: endDate) { success, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: WorkoutFinalizationError.endCollectionFailed)
                }
            }
        }
    }

    /// Bridges callback-only workout saving into the structured stop task.
    private func finishWorkout(_ builder: HKLiveWorkoutBuilder) async throws -> HKWorkout? {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<HKWorkout?, Error>) in
            builder.finishWorkout { workout, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: workout)
                }
            }
        }
    }

    /// Encodes and sends a mirrored workout payload to the iPhone app.
    func sendPayload(_ payload: MirroredWorkoutPayload) {
        guard isMirroringActive, let session else { return }

        do {
            let data = try encoder.encode(payload)
            session.sendToRemoteWorkoutSession(data: data) { success, error in
                if let error {
                    print("Failed to send mirrored workout payload: \(error)")
                } else if !success {
                    print("Mirrored workout payload was not delivered")
                }
            }
        } catch {
            print("Failed to encode mirrored workout payload: \(error)")
        }
    }
}

// MARK: - HKWorkoutSessionDelegate

extension WorkoutManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession,
                                    didReceiveDataFromRemoteWorkoutSession data: [Data])
    {
        let shouldStop = data.contains(Data("stopWorkout".utf8))
        let shouldPause = data.contains(Data("pauseWorkout".utf8))
        let shouldResume = data.contains(Data("resumeWorkout".utf8))
        guard shouldStop || shouldPause || shouldResume else { return }
        Task { @MainActor [weak self] in
            guard self?.session === workoutSession else { return }
            if shouldStop {
                JumpRecState.shared.end(reason: .manualStop)
            } else if shouldPause {
                JumpRecState.shared.pause()
            } else if shouldResume {
                JumpRecState.shared.resume()
            }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession,
                                    didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState,
                                    date: Date)
    {
        Task { @MainActor [weak self] in
            Self.logger.info("HealthKit state \(fromState.rawValue) -> \(toState.rawValue) at \(date.timeIntervalSince1970)")
            if toState == .stopped {
                self?.finalizeWorkout(workoutSession, at: date)
            } else if toState == .ended {
                self?.pendingFinalizations.removeValue(forKey: ObjectIdentifier(workoutSession))
            }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession,
                                    didFailWithError error: Error)
    {
        Task { @MainActor [weak self] in
            Self.logger.error("Workout session failed: \(error.localizedDescription, privacy: .public)")
            if self?.sessionPendingSpeechEnd === workoutSession {
                self?.endSessionPendingSpeechIfNeeded()
            }
            if self?.pendingFinalizations.removeValue(forKey: ObjectIdentifier(workoutSession)) != nil {
                workoutSession.end()
            }
        }
    }
}

// MARK: - HKLiveWorkoutBuilderDelegate

extension WorkoutManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilder(
        _ workoutBuilder: HKLiveWorkoutBuilder,
        didCollectDataOf collectedTypes: Set<HKSampleType>
    ) {
        Task { @MainActor [weak self] in
            self?.processCollectedData(from: workoutBuilder, types: collectedTypes)
        }
    }

    nonisolated func workoutBuilderDidCollectEvent(_: HKLiveWorkoutBuilder) {}
}
