//
//  GoalEditorView.swift
//  JumpRec
//

import SwiftUI

/// Lets the user choose between count and time goals while keeping labels readable across accents.
struct GoalTypePickerView: View {
    @Binding var selection: GoalType

    var body: some View {
        HStack(spacing: 4) {
            goalButton("Jump Count", goalType: .count)
            goalButton("Jump Time", goalType: .time)
        }
        .padding(4)
        .background(AppColors.cardSurface, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Goal Type"))
    }

    private func goalButton(_ title: LocalizedStringKey, goalType: GoalType) -> some View {
        Button {
            selection = goalType
        } label: {
            Text(title)
                .font(AppFonts.bodyLabelStrong)
                .foregroundStyle(selection == goalType ? AppColors.accentForeground : AppColors.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(selection == goalType ? AppColors.accent : .clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selection == goalType ? .isSelected : [])
    }
}

/// Shared stepper control that updates the persisted goal immediately.
struct GoalStepperView: View {
    @Bindable var settings: JumpRecSettings

    var body: some View {
        HStack(spacing: 32) {
            Button {
                adjustValue(by: -stepAmount)
            } label: {
                Image(systemName: "minus")
                    .font(AppFonts.largeControlIcon)
                    .foregroundStyle(AppColors.accent)
                    .frame(width: 48, height: 48)
            }
            .appGlassButton(tint: AppColors.accent)
            .buttonBorderShape(.circle)
            .accessibilityLabel(decrementButtonAccessibilityLabel)
            .accessibilityHint(stepperAccessibilityHint)

            VStack(spacing: 4) {
                Text(displayValue)
                    .font(AppFonts.metricValueXLMonospaced)
                    .foregroundStyle(AppColors.textPrimary)
                    .contentTransition(.numericText())

                Text(unitLabel)
                    .font(AppFonts.bodySmall)
                    .foregroundStyle(AppColors.textSecondary)
            }
            .frame(minWidth: 100)

            Button {
                adjustValue(by: stepAmount)
            } label: {
                Image(systemName: "plus")
                    .font(AppFonts.largeControlIcon)
                    .foregroundStyle(AppColors.accent)
                    .frame(width: 48, height: 48)
            }
            .appGlassButton(tint: AppColors.accent)
            .buttonBorderShape(.circle)
            .accessibilityLabel(incrementButtonAccessibilityLabel)
            .accessibilityHint(stepperAccessibilityHint)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(goalValueAccessibilityLabel)
        .accessibilityValue(goalValueAccessibilityValue)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                adjustValue(by: stepAmount)
            case .decrement:
                adjustValue(by: -stepAmount)
            @unknown default:
                break
            }
        }
    }

    // MARK: - Helpers

    private var displayValue: String {
        settings.goalType == .count ? settings.jumpCount.formatted() : "\(settings.jumpTime)"
    }

    private var unitLabel: String {
        if settings.goalType == .time, settings.jumpTime == 1 {
            return String(localized: "minute")
        }
        return settings.goalType == .count ? String(localized: "jumps") : String(localized: "minutes")
    }

    private var stepAmount: Int64 {
        settings.goalType == .count ? 100 : 1
    }

    private var goalValueAccessibilityLabel: String {
        settings.goalType == .count ? String(localized: "Jump count goal") : String(localized: "Jump time goal")
    }

    private var goalValueAccessibilityValue: String {
        if settings.goalType == .count {
            return String(format: String(localized: "%@ jumps"), settings.jumpCount.formatted())
        }
        return String(format: String(localized: "%lld minutes"), settings.jumpTime)
    }

    private var stepperAccessibilityHint: Text {
        Text("Adjusts the goal value.")
    }

    private var decrementButtonAccessibilityLabel: Text {
        Text(settings.goalType == .count ? "Decrease jump count goal" : "Decrease jump time goal")
    }

    private var incrementButtonAccessibilityLabel: Text {
        Text(settings.goalType == .count ? "Increase jump count goal" : "Increase jump time goal")
    }

    private func adjustValue(by amount: Int64) {
        withAnimation {
            if settings.goalType == .count {
                settings.jumpCount = max(100, settings.jumpCount + amount)
            } else {
                settings.jumpTime = max(1, settings.jumpTime + amount)
            }
        }
    }
}

/// Compact sheet presented when tapping the idle goal ring on Home.
struct GoalEditorSheet: View {
    @Bindable var settings: JumpRecSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 24) {
            Text("Edit Goal")
                .font(AppFonts.primaryButtonLabel)
                .foregroundStyle(AppColors.textPrimary)

            GoalTypePickerView(selection: $settings.goalType)

            GoalStepperView(settings: settings)
                .animation(.easeInOut, value: settings.goalType)
                .padding(.vertical, 8)

            Button {
                dismiss()
            } label: {
                Text("Done")
                    .font(AppFonts.primaryButtonLabel)
                    .foregroundStyle(AppColors.accentForeground)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
            }
            .appGlassButton(prominent: true, tint: AppColors.accent)
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(AppColors.cardSurface)
        .presentationDetents([.height(340), .medium])
        .presentationDragIndicator(.visible)
        .presentationBackground(AppColors.cardSurface)
    }
}

#Preview {
    GoalEditorSheet(settings: JumpRecSettings())
        .preferredColorScheme(.dark)
}
