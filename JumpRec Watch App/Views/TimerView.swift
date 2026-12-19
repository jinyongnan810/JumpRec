//
//  TimerView.swift
//  JumpRec Watch App
//
//  Created by kinn on 2025/10/05.
//

import SwiftUI

/// Displays an elapsed workout timer for the active watch workout using system low-power rendering.
struct TimerView: View {
    /// The time when the current session started.
    let startTime: Date
    /// Frozen formatted duration shown while the workout is paused.
    var frozenText: String?

    /// Creates a timer view anchored to a specific start time.
    init(startTime: Date, frozenText: String? = nil) {
        self.startTime = startTime
        self.frozenText = frozenText
    }

    /// Renders elapsed time with system timer text when running, or a static string when paused.
    var body: some View {
        Group {
            if let frozenText {
                Text(frozenText)
            } else {
                Text(startTime, style: .timer)
            }
        }
        .font(AppFonts.watchTimer)
        .foregroundStyle(AppColors.textSecondary)
        .accessibilityLabel(Text("Elapsed time"))
    }
}

#Preview {
    TimerView(startTime: Date())
}
