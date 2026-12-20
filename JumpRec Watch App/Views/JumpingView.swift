//
//  JumpingView.swift
//  JumpRec Watch App
//
//  Created by kinn on 2025/10/05.
//

import SwiftUI

/// Displays the live jumping screen on Apple Watch.
struct JumpingView: View {
    /// The watch app state providing live workout values.
    let appState: JumpRecState
    /// Provides persisted goal settings.
    @Environment(JumpRecSettings.self)
    private var settings: JumpRecSettings
    /// Detects when the watch enters Always-On Display (wrist-down) dimmed state.
    @Environment(\.isLuminanceReduced)
    private var isLuminanceReduced
    /// Controls navigation to settings screen.
    @State private var showSettings: Bool = false

    /// Returns a spoken heart-rate value that distinguishes a missing sample from a real zero.
    private var heartRateAccessibilityValue: String {
        guard appState.heartrate > 0 else {
            return String(localized: "No reading")
        }
        return String(
            format: String(localized: "%lld beats per minute"),
            Int64(appState.heartrate)
        )
    }

    /// Renders the active workout metrics and stop control.
    @ScaledMetric(relativeTo: .largeTitle) private var displaySize = AppFonts.watchMetricValueBaseSize

    var body: some View {
        let isPaused = appState.jumpState == .paused
        NavigationStack {
            VStack(spacing: 4) {
                Text(isPaused ? "PAUSED" : "JUMPS")
                    .font(AppFonts.watchMetricLabel)
                    .tracking(2)
                    .foregroundStyle(isPaused ? AppColors.warning : AppColors.textMuted)

                Text("\(appState.jumpCount)")
                    .font(AppFonts.monospaced(displaySize, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    // Dim bright saturated cyan to neutral textPrimary in AOD mode to reduce OLED subpixel draw.
                    .foregroundStyle(isLuminanceReduced ? AppColors.textPrimary : (isPaused ? AppColors.warning : AppColors.accent))
                    .accessibilityLabel(Text("Jumps"))
                    .accessibilityValue(Text(appState.jumpCount.formatted()))

                WatchGoalProgressBar(
                    goalType: appState.goalType,
                    goal: appState.goal,
                    jumpCount: appState.jumpCount,
                    activeTimerStart: appState.activeTimerStart,
                    pausedElapsed: isPaused ? appState.activeElapsed() : nil,
                    isLuminanceReduced: isLuminanceReduced
                )
                .padding(.top, 2)

                Spacer()

                HStack {
                    TimerView(
                        startTime: appState.activeTimerStart ?? Date(),
                        frozenText: appState.jumpState == .jumping ? nil : appState.elapsedFormatted
                    )
                    .font(AppFonts.watchMetricDetail)
                    .foregroundStyle(AppColors.textSecondary)

                    Spacer()

                    HStack(spacing: 4) {
                        Image(systemName: "heart.fill")
                            .font(AppFonts.watchBodySmall)
                        Text(appState.heartrate == 0 ? "--" : "\(appState.heartrate)")
                            .font(AppFonts.watchMetricDetail)
                    }
                    // Mute bright red heart icon in dimmed mode to conserve display energy.
                    .foregroundStyle(isLuminanceReduced ? AppColors.textSecondary : AppColors.heartRate)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("Heart rate"))
                    .accessibilityValue(Text(heartRateAccessibilityValue))
                }

                // Pause/Resume and Stop controls
                HStack(spacing: 6) {
                    Button {
                        if isPaused {
                            appState.resume()
                        } else {
                            appState.pause()
                        }
                    } label: {
                        Image(systemName: isPaused ? "play.fill" : "pause.fill")
                            .font(AppFonts.watchMetricCompact)
                            .foregroundStyle(isLuminanceReduced ? AppColors.textMuted : (isPaused ? AppColors.accentForeground : AppColors.textPrimary))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(isLuminanceReduced ? AppColors.cardSurface : (isPaused ? AppColors.accent : AppColors.cardSurface))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .disabled(isLuminanceReduced)
                    .accessibilityLabel(Text(isPaused ? "Resume" : "Pause"))

                    Button {
                        appState.end(reason: .manualStop)
                    } label: {
                        Text("STOP")
                            .font(AppFonts.watchMetricCompact)
                            .tracking(1)
                            .foregroundStyle(isLuminanceReduced ? AppColors.textMuted : AppColors.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            // Replace large saturated red background block with dark muted surface during wrist-down state.
                            .background(isLuminanceReduced ? AppColors.cardSurface : AppColors.danger)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .disabled(isLuminanceReduced)
                }
            }
            .padding(.horizontal, 4)
            .toolbar {
                if !isLuminanceReduced {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showSettings.toggle()
                        } label: {
                            Image(systemName: "gearshape.fill")
                                .foregroundStyle(AppColors.textMuted)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Settings"))
                    }
                }
            }
            .navigationDestination(isPresented: $showSettings) {
                SettingsView()
            }
            .onChange(of: showSettings) { _, isShowing in
                if !isShowing {
                    appState.applyActiveSessionSettings(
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
        }
    }
}

/// Displays a slim goal progress bar beneath the live jump count on Apple Watch.
private struct WatchGoalProgressBar: View {
    let goalType: GoalType
    let goal: Int
    let jumpCount: Int
    let activeTimerStart: Date?
    let pausedElapsed: TimeInterval?
    let isLuminanceReduced: Bool

    var body: some View {
        if goal > 0 {
            if goalType == .time {
                if let pausedElapsed {
                    bar(progress: min(1, max(0, pausedElapsed / Double(goal))))
                } else if let activeTimerStart {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        bar(progress: min(1, max(0, context.date.timeIntervalSince(activeTimerStart) / Double(goal))))
                    }
                }
            } else {
                bar(progress: min(1, max(0, Double(jumpCount) / Double(goal))))
            }
        }
    }

    private func bar(progress: Double) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(AppColors.cardSurface)
                Capsule()
                    .fill(isLuminanceReduced ? AppColors.textSecondary : AppColors.accent)
                    .frame(width: geometry.size.width * progress)
            }
        }
        .frame(height: 4)
        .padding(.horizontal, 12)
        .animation(.easeOut(duration: 0.25), value: progress)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Goal progress"))
        .accessibilityValue(Text("\(Int((progress * 100).rounded()))%"))
    }
}

#Preview {
    JumpingView(appState: JumpRecState())
        .environment(JumpRecSettings())
}
