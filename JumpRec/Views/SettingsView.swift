//
//  SettingsView.swift
//  JumpRec
//

import SwiftData
import SwiftUI
import UIKit

/// Presents user-editable workout settings before a session starts.
struct SettingsView: View {
    /// The persisted settings being edited by the sheet.
    @Bindable var settings: JumpRecSettings
    /// Dismisses the sheet after changes are applied.
    @Environment(\.dismiss) private var dismiss
    @Environment(MyDataStore.self) private var dataStore
    @State private var purchaseManager = PurchaseManager.shared

    // MARK: - View State

    /// Controls presentation of the paywall sheet.
    @State private var showPaywall = false
    /// Controls presentation of restore feedback alerts.
    @State private var isShowingRestoreAlert = false
    /// Feedback message displayed in restore alert.
    @State private var restoreAlertMessage = ""

    /// Controls local popover presentation for detector sensitivity explanation.
    @State private var isShowingSensitivityExplanation = false
    /// Reveals the sheet controls in the same order that the user reads and interacts with them.
    @State private var hasContentAppeared = false

    // MARK: - View

    /// Renders settings sections and the confirmation button.
    var body: some View {
        VStack(spacing: 20) {
            Text("Settings")
                .font(AppFonts.primaryButtonLabel)
                .foregroundStyle(AppColors.textPrimary)
                .staggeredAppearance(isVisible: hasContentAppeared, index: 0)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    membershipSection
                        .staggeredAppearance(isVisible: hasContentAppeared, index: 1)

                    goalSettingsSection
                        .staggeredAppearance(isVisible: hasContentAppeared, index: 2)

                    audioSettingsSection
                        .staggeredAppearance(isVisible: hasContentAppeared, index: 3)

                    jumpDetectionSection
                        .staggeredAppearance(isVisible: hasContentAppeared, index: 4)

                    iPhoneSessionSection
                        .staggeredAppearance(isVisible: hasContentAppeared, index: 5)

                    AccentColorSettingsView()
                        .staggeredAppearance(isVisible: hasContentAppeared, index: 6)

                    settingsSection(title: String(localized: "Permissions")) {
                        PermissionsSettingsContent {
                            guard let url = URL(string: UIApplication.openSettingsURLString) else { return false }
                            return await UIApplication.shared.open(url)
                        }
                    }

                    #if DEBUG
                        if !dataStore.isScreenshotStore {
                            DebugMotionCSVSettingsSection()
                                .staggeredAppearance(isVisible: hasContentAppeared, index: 7)
                        }
                    #endif

                    privacyPolicyLink
                        .staggeredAppearance(isVisible: hasContentAppeared, index: 7)

                    if let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                        Text("Version \(appVersion)", comment: "Settings footer showing the installed app version.")
                            .font(AppFonts.bodySmall)
                            .foregroundStyle(AppColors.textMuted)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.bottom, 8)
            }
            .safeAreaInset(edge: .bottom) {
                // Floating confirmation button pinned to bottom edge, matching SessionCompleteView floating layout.
                Button {
                    dismiss()
                } label: {
                    Text("Done")
                        .font(AppFonts.primaryButtonLabel)
                        .foregroundStyle(AppColors.accentForeground)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                }
                .appGlassButton(prominent: true, tint: AppColors.accent)
                .staggeredAppearance(isVisible: hasContentAppeared, index: 8)
                .padding(.top, 12)
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(AppColors.cardSurface)
        .sheet(isPresented: $showPaywall) {
            PaywallView()
        }
        .alert(
            String(localized: "Restore Purchases"),
            isPresented: $isShowingRestoreAlert
        ) {
            Button(String(localized: "OK"), role: .cancel) {}
        } message: {
            Text(restoreAlertMessage)
        }
        .task {
            // Defer the reveal until the persisted values have populated the editing controls.
            await Task.yield()
            hasContentAppeared = true
        }
        .padding(.top, 20)
    }

    // MARK: - Sections

    /// Displays the one-time license unlock status and free workout quota progress.
    private var membershipSection: some View {
        settingsSection(title: String(localized: "Membership & Quota")) {
            if purchaseManager.hasUnlockedUnlimitedWorkouts {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(AppFonts.system(22))
                        .foregroundStyle(AppColors.accent)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Unlimited Workouts Active")
                            .font(AppFonts.bodyLabelStrong)
                            .foregroundStyle(AppColors.textPrimary)

                        Text("You have unlocked lifetime unlimited workout tracking.")
                            .font(AppFonts.bodySmall)
                            .foregroundStyle(AppColors.textSecondary)
                    }
                    Spacer()
                }
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Free Workouts")
                            .font(AppFonts.bodyLabelStrong)
                            .foregroundStyle(AppColors.textPrimary)
                        Spacer()
                        Text("\(dataStore.qualifiedWorkoutCount) / \(JumpRecSettings.freeWorkoutQuota)")
                            .font(AppFonts.bodyLabelStrong)
                            // Completing the free quota is a milestone, so keep the usual accent color.
                            .foregroundStyle(AppColors.accent)
                    }

                    ProgressView(
                        value: min(Double(dataStore.qualifiedWorkoutCount), Double(JumpRecSettings.freeWorkoutQuota)),
                        total: Double(JumpRecSettings.freeWorkoutQuota)
                    )
                    .tint(AppColors.accent)

                    Text("Includes workouts with 100+ jumps. When you complete 10 workouts, unlock lifetime unlimited tracking with a single purchase.")
                        .font(AppFonts.bodySmall)
                        .foregroundStyle(AppColors.textSecondary)

                    HStack(spacing: 12) {
                        Button {
                            showPaywall = true
                        } label: {
                            Text("Unlock Unlimited")
                                .font(AppFonts.primaryButtonLabel)
                                .foregroundStyle(AppColors.accentForeground)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(AppColors.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)

                        Button {
                            Task {
                                await purchaseManager.restorePurchases()
                                if purchaseManager.hasUnlockedUnlimitedWorkouts {
                                    restoreAlertMessage = String(localized: "Your previous purchase was successfully restored!")
                                    isShowingRestoreAlert = true
                                } else if purchaseManager.errorMessage != nil {
                                    restoreAlertMessage = purchaseManager.errorMessage ?? String(localized: "Could not restore purchases.")
                                    isShowingRestoreAlert = true
                                } else {
                                    restoreAlertMessage = String(localized: "No previous purchase was found for this Apple ID.")
                                    isShowingRestoreAlert = true
                                }
                            }
                        } label: {
                            Text("Restore")
                                .font(AppFonts.secondaryActionLabel)
                                .foregroundStyle(AppColors.textSecondary)
                                .frame(height: 44)
                                .padding(.horizontal, 16)
                                .background(AppColors.cardSurface)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(AppColors.textMuted.opacity(0.3), lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// Groups goal controls so this sheet can grow into a broader settings surface without mixing concerns.
    private var goalSettingsSection: some View {
        settingsSection(title: String(localized: "Goal Settings")) {
            GoalTypePickerView(selection: $settings.goalType)

            GoalStepperView(settings: settings)
                .animation(.easeInOut, value: settings.goalType)
        }
    }

    /// Lets the user opt into staying on the iPhone route when compatible headphones can provide motion data.
    private var iPhoneSessionSection: some View {
        settingsSection(title: String(localized: "iPhone Workout")) {
            settingsToggle(
                isOn: $settings.preferHeadphonesForIPhoneSessions,
                title: String(localized: "Prefer Headphones for iPhone Workouts"),
                description: String(localized: "When compatible headphones are available, start on iPhone instead of Apple Watch.")
            )
        }
    }

    /// Links out to the hosted Privacy Policy markdown in the user's preferred language.
    private var privacyPolicyLink: some View {
        Link(destination: privacyPolicyURL) {
            HStack(spacing: 4) {
                Text(String(localized: "Privacy Policy"))
                    .font(AppFonts.secondaryActionLabel)
                Image(systemName: "arrow.up.right")
                    .font(AppFonts.iconLabel)
            }
            .foregroundStyle(AppColors.textMuted)
            .underline()
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .accessibilityLabel(Text(String(localized: "Privacy Policy")))
        .accessibilityHint(Text(String(localized: "Opens the privacy policy in your browser.")))
    }

    /// Resolves the hosted privacy policy URL according to the user's current locale.
    private var privacyPolicyURL: URL {
        let filename = AppLocalization.privacyPolicyFilename()
        return URL(string: "https://github.com/jinyongnan810/JumpRec/blob/main/\(filename)")!
    }

    /// Lets the user tune jump counting sensitivity without exposing raw acceleration thresholds.
    private var jumpDetectionSection: some View {
        settingsSection(title: String(localized: "Jump Detection")) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Button {
                        isShowingSensitivityExplanation = true
                    } label: {
                        HStack(spacing: 6) {
                            Text(String(localized: "Detection Sensitivity"))
                                .font(AppFonts.cardTitle)
                                .foregroundStyle(AppColors.textPrimary)

                            Image(systemName: "info.circle.fill")
                                .font(AppFonts.smallValue)
                                .foregroundStyle(AppColors.textMuted)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text(String(localized: "Shows an explanation for detection sensitivity.")))
                    .hintPopover(isPresented: $isShowingSensitivityExplanation) {
                        Text(String(localized: "If there are false detections, try lowering the sensitivity."))
                            .font(AppFonts.bodySmall)

                        Text(String(localized: "If jumps are not detected, try increasing the sensitivity."))
                            .font(AppFonts.bodySmall)
                    }

                    Spacer(minLength: 12)

                    Text(thresholdAdjustmentDisplayValue)
                        .font(AppFonts.detailValue)
                        .foregroundStyle(AppColors.accent)
                        .contentTransition(.numericText())
                        .animation(.bouncy, value: thresholdAdjustmentDisplayValue)
                        .accessibilityHidden(true)
                }

                Slider(
                    value: sensitivitySliderBinding,
                    in: MinimumJumpDetectorThresholdAdjustmentPercentage ... MaximumJumpDetectorThresholdAdjustmentPercentage,
                    step: 5
                )
                .tint(AppColors.accent)
                .accessibilityLabel(Text(String(localized: "Detection sensitivity")))
                .accessibilityValue(Text(thresholdAdjustmentAccessibilityValue))
                .accessibilityHint(Text(String(localized: "Adjusts jump detection sensitivity.")))
            }
        }
    }

    /// Groups spoken-feedback controls so users can mute progress cues or tune their intervals.
    private var audioSettingsSection: some View {
        settingsSection(title: String(localized: "Audio Settings")) {
            VStack(spacing: 12) {
                settingsToggle(
                    isOn: $settings.shouldSpeakJumpCountAnnouncements,
                    title: String(localized: "Speak Jump Count"),
                    description: String(
                        format: String(localized: "Play speech and haptics every %lld jumps."),
                        Int64(settings.jumpCountAnnouncementInterval)
                    )
                )

                if settings.shouldSpeakJumpCountAnnouncements {
                    Picker("Jump count interval", selection: $settings.jumpCountAnnouncementInterval) {
                        ForEach(SupportedJumpCountAnnouncementIntervals, id: \.self) { interval in
                            Text("\(interval)").tag(interval)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel(Text("Jump count announcement interval"))
                }
            }

            Divider()
                .overlay(AppColors.accent.opacity(0.16))

            VStack(spacing: 12) {
                settingsToggle(
                    isOn: $settings.shouldSpeakJumpTimeAnnouncements,
                    title: String(localized: "Speak Jump Time"),
                    description: String(
                        format: String(localized: "Play speech and haptics every %lld min."),
                        Int64(settings.jumpTimeAnnouncementInterval)
                    )
                )

                if settings.shouldSpeakJumpTimeAnnouncements {
                    Picker("Jump time interval", selection: $settings.jumpTimeAnnouncementInterval) {
                        ForEach(SupportedJumpTimeAnnouncementIntervals, id: \.self) { interval in
                            Text(String(format: String(localized: "%lld min"), Int64(interval))).tag(interval)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel(Text("Jump time announcement interval"))
                }
            }
        }
    }

    /// Applies the app's section chrome consistently without forcing callers into a separate reusable type.
    private func settingsSection(title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(AppFonts.badgeLabel)
                .tracking(2)
                .foregroundStyle(AppColors.textMuted)

            VStack(spacing: 18) {
                content()
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColors.bgPrimary.opacity(0.35))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(AppColors.accent.opacity(0.18), lineWidth: 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
    }

    /// Settings toggle with an info button that presents help in a popover.
    private func settingsToggle(isOn: Binding<Bool>, title: String, description: String) -> some View {
        SettingsToggleRow(isOn: isOn, title: title, description: description)
    }

    // MARK: - Helpers

    /// Inverts the threshold adjustment so sliding right increases sensitivity.
    private var sensitivitySliderBinding: Binding<Double> {
        Binding(
            get: { -settings.jumpDetectorThresholdAdjustmentPercentage },
            set: { settings.jumpDetectorThresholdAdjustmentPercentage = -$0 }
        )
    }

    /// Labels sensitivity: negative adjustments increase it, positive reduce it, and zero is standard.
    private var thresholdAdjustmentDisplayValue: String {
        let roundedPercentage = Int(settings.jumpDetectorThresholdAdjustmentPercentage.rounded())
        switch roundedPercentage {
        case ..<(-20):
            return String(localized: "High")
        case -20 ... -5:
            return String(localized: "Slightly High")
        case 5 ... 20:
            return String(localized: "Slightly Low")
        case 21...:
            return String(localized: "Low")
        default:
            return String(localized: "Standard")
        }
    }

    /// Formats the current sensitivity tier for assistive technologies.
    private var thresholdAdjustmentAccessibilityValue: String {
        thresholdAdjustmentDisplayValue
    }
}

// MARK: - Settings Subviews

/// Renders a toggle setting row with an info mark icon that reveals explanatory copy inside a popover.
private struct SettingsToggleRow: View {
    /// Binding controlling the toggle state.
    @Binding var isOn: Bool
    /// Title text displayed next to the info icon.
    let title: String
    /// Detailed description shown in the popover when the info icon is tapped.
    let description: String

    /// Controls local popover presentation for the setting description.
    @State private var isShowingExplanation = false

    var body: some View {
        Toggle(isOn: $isOn) {
            Button {
                isShowingExplanation = true
            } label: {
                HStack(spacing: 6) {
                    Text(title)
                        .font(AppFonts.cardTitle)
                        .foregroundStyle(AppColors.textPrimary)

                    Image(systemName: "info.circle.fill")
                        .font(AppFonts.smallValue)
                        .foregroundStyle(AppColors.textMuted)
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text(description))
            .hintPopover(isPresented: $isShowingExplanation) {
                Text(description)
                    .font(AppFonts.bodySmall)
            }
        }
        .toggleStyle(.switch)
        .tint(AppColors.accent)
        .accessibilityLabel(Text(title))
        .accessibilityHint(Text(description))
    }
}

#Preview {
    let dataStore = MyDataStore.shared
    return SettingsView(settings: JumpRecSettings())
        .environment(dataStore)
        .modelContainer(dataStore.modelContainer)
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
}
