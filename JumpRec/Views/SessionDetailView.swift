//
//  SessionDetailView.swift
//  JumpRec
//

import AppIntents
import SwiftData
import SwiftUI

/// Displays the details for a saved session from history.
struct SessionDetailView: View {
    /// Provides model-layer helpers such as AI comment generation.
    @Environment(MyDataStore.self) private var dataStore
    /// Dismisses the detail view after deletion.
    @Environment(\.dismiss) private var dismiss
    /// Provides write access to the SwiftData context.
    @Environment(\.modelContext) private var modelContext
    /// The saved session being displayed.
    let session: JumpSession
    /// Clears selection when this detail is hosted in a split view.
    var onDelete: (() -> Void)? = nil
    /// Indicates whether the AI comment is currently being generated.
    @State private var isGeneratingComment = false
    /// Controls the delete confirmation alert.
    @State private var showingDeleteConfirmation = false

    // MARK: - Derived Values

    /// Returns the session duration formatted as `mm:ss`.
    private var durationText: String {
        session.formattedDuration
    }

    /// Decodes saved chart samples in chronological order without sorting.
    private var rateSamples: [RateSamplePoint] {
        session.decodedRateSamples
    }

    /// Returns the shared derived metrics used across summary surfaces.
    private var derivedMetrics: JumpSession.DerivedMetrics {
        session.derivedMetrics(rateSamples: rateSamples)
    }

    // MARK: - View

    /// Renders the saved-session summary, AI comment, and delete action.
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Date Row
                HStack {
                    Text(session.startedAt, format: .dateTime.year().month(.abbreviated).day().hour().minute())
                        .font(AppFonts.bodyLabelStrong)
                        .foregroundStyle(AppColors.textSecondary)

                    Spacer()
                }

                if SessionAICommentGenerator.shouldGenerate(for: session) {
                    AICommentCardView(
                        comment: session.aiComment,
                        isLoading: isGeneratingComment
                    )
                }

                SessionMetricsSummaryView(
                    duration: durationText,
                    jumps: session.jumpCount.formatted(),
                    calories: "\(Int(session.caloriesBurned))",
                    averageRate: averageRateText,
                    peakRate: peakRateText,
                    rhythmConsistency: rhythmConsistencyText,
                    caloriesPerMinute: caloriesPerMinuteText,
                    longestJumpStrikes: longestJumpStrikesText,
                    doubleUnders: doubleUndersText,
                    shortBreaks: "\(session.smallBreaksCount)",
                    longBreaks: "\(session.longBreaksCount)",
                    averageHeartRate: averageHeartRateText,
                    peakHeartRate: peakHeartRateText,
                    rateSamples: rateSamples,
                    achievedRecordKinds: []
                )
            }
            .frame(maxWidth: 1000)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .topSoftScrollEdgeEffect()
        .navigationTitle("Workout Details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                WorkoutShareButton(
                    date: session.startedAt,
                    jumpCount: session.jumpCount,
                    durationText: durationText,
                    caloriesText: "\(Int(session.caloriesBurned.rounded()))",
                    averageRateText: averageRateText,
                    rateSamples: rateSamples,
                    detailStats: WorkoutShareDetailStat.items(for: session, derivedMetrics: derivedMetrics)
                )
            }
            ToolbarItem(placement: .primaryAction) {
                SessionFavoriteButton(session: session)
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button(role: .destructive) {
                        showingDeleteConfirmation = true
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    .foregroundStyle(.red)
                    .tint(.red)
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
            }
        }
        .deleteSessionAlert(isPresented: $showingDeleteConfirmation, onDelete: deleteSession)
        .task(id: session.id) {
            await generateCommentIfNeeded()
        }
        .userActivity("com.kinn.JumpRec.viewSession") { activity in
            activity.title = String(localized: "View Jump Rope Workout")
            if #available(iOS 18.2, *) {
                activity.appEntityIdentifier = EntityIdentifier(for: JumpSessionEntity(from: session))
            }
        }
    }

    // MARK: - Formatting

    /// Returns the formatted peak-rate text.
    private var peakRateText: String {
        session.formattedPeakRate(placeholder: "–")
    }

    /// Returns the formatted average-rate text.
    private var averageRateText: String {
        session.formattedAverageRate(placeholder: "–")
    }

    /// Returns the formatted rhythm-consistency text.
    private var rhythmConsistencyText: String {
        guard let rhythmConsistency = derivedMetrics.rhythmConsistency else { return "–" }
        return localizedPercentText(rhythmConsistency)
    }

    /// Returns the formatted calories-per-minute text.
    private var caloriesPerMinuteText: String {
        guard let caloriesPerMinute = derivedMetrics.caloriesPerMinute else { return "–" }
        return localizedCaloriesPerMinuteText(caloriesPerMinute)
    }

    // MARK: - Actions

    /// Generates an AI comment if the session qualifies and no comment exists yet.
    private func generateCommentIfNeeded() async {
        guard SessionAICommentGenerator.shouldGenerate(for: session) else { return }
        guard session.aiComment == nil else { return }
        guard SessionAICommentGenerator.isAvailable else { return }

        isGeneratingComment = true
        _ = await dataStore.generateAICommentIfNeeded(for: session)
        isGeneratingComment = false
    }

    /// Deletes the current session from persistent storage.
    private func deleteSession() {
        modelContext.delete(session)

        do {
            try modelContext.save()
            dataStore.refreshLocalSessionCount()
            if let onDelete {
                onDelete()
            } else {
                dismiss()
            }
        } catch {
            print("Failed to delete session: \(error)")
        }
    }

    /// Returns the formatted longest-streak text.
    private var longestJumpStrikesText: String {
        session.formattedLongestStreak
    }

    /// Returns the formatted double-unders text.
    private var doubleUndersText: String {
        session.formattedDoubleUndersCount(placeholder: "–")
    }

    /// Returns the formatted average heart-rate text.
    private var averageHeartRateText: String {
        session.formattedAverageHeartRate(placeholder: "–")
    }

    /// Returns the formatted peak heart-rate text.
    private var peakHeartRateText: String {
        session.formattedPeakHeartRate(placeholder: "–")
    }
}

// MARK: - Preview

#Preview {
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try! ModelContainer(
        for: JumpSession.self,
        SessionRateSeries.self,
        configurations: config
    )

    let start = Calendar.current.date(byAdding: .minute, value: -7, to: Date())!
    let end = Date()
    let session = JumpSession(
        startedAt: start,
        endedAt: end,
        jumpCount: 1024,
        peakRate: 168,
        averageRate: 142,
        caloriesBurned: 198,
        smallBreaksCount: 3,
        longBreaksCount: 1,
        longestStreak: 186,
        doubleUndersCount: 12,
        averageHeartRate: 144,
        peakHeartRate: 172,
        aiComment: "Strong mid-session pace with solid consistency. You held a high cadence and kept breaks under control."
    )
    container.mainContext.insert(session)

    let sampleData: [(Int, Double)] = [
        (0, 96), (30, 118), (60, 136), (90, 154),
        (120, 168), (150, 162), (180, 148), (210, 140),
        (240, 146), (270, 152), (300, 144), (330, 132),
        (360, 124), (390, 116), (420, 108),
    ]

    session.replaceRateSamples(
        with: sampleData.map { secondOffset, rate in
            RateSamplePoint(secondOffset: secondOffset, rate: Float(rate))
        }
    )

    return NavigationStack {
        SessionDetailView(session: session)
    }
    .modelContainer(container)
    .environment(MyDataStore.shared)
    .background(AppColors.bgPrimary)
    .preferredColorScheme(.dark)
}
