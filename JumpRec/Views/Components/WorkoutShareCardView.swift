//
//  WorkoutShareCardView.swift
//  JumpRec
//

import SwiftUI
import UIKit

/// Renders a clean dark-mode workout summary card suitable for sharing as an image.
struct WorkoutShareCardView: View {
    let date: Date
    let jumpCount: Int
    let durationText: String
    let caloriesText: String
    let averageRateText: String
    let rateSamples: [RateSamplePoint]
    let hasNewRecord: Bool
    let accentColor: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "figure.jumprope")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(accentColor)
                    Text("JumpRec")
                        .font(AppFonts.cardTitle)
                        .foregroundStyle(AppColors.textPrimary)
                }

                Spacer()

                if hasNewRecord {
                    Label("New PR", systemImage: "trophy.fill")
                        .font(AppFonts.badgeLabel)
                        .foregroundStyle(AppColors.accentForeground)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(accentColor, in: Capsule())
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(date.formatted(date: .abbreviated, time: .shortened))
                    .font(AppFonts.bodySmall)
                    .foregroundStyle(AppColors.textSecondary)

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(jumpCount.formatted())
                        .font(.system(size: 54, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(accentColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)

                    Text("JUMPS")
                        .font(AppFonts.eyebrowLabel)
                        .tracking(2)
                        .foregroundStyle(AppColors.textMuted)
                }
            }

            if rateSamples.count >= 2 {
                RateSparklineShape(samples: rateSamples)
                    .stroke(accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .frame(height: 64)
                    .padding(.vertical, 4)
                    .background(
                        RateSparklineFillShape(samples: rateSamples)
                            .fill(
                                LinearGradient(
                                    colors: [accentColor.opacity(0.22), accentColor.opacity(0.0)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                    )
            }

            HStack(spacing: 10) {
                shareStat(label: "DURATION", value: durationText)
                shareStat(label: "CALORIES", value: caloriesText)
                shareStat(label: "AVG RATE", value: averageRateText)
            }
        }
        .padding(24)
        .frame(width: 360)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(AppColors.bgPrimary)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(accentColor.opacity(0.3), lineWidth: 1.5)
        )
    }

    private func shareStat(label: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(AppFonts.eyebrowLabel)
                .tracking(1.5)
                .foregroundStyle(AppColors.textMuted)
            Text(value)
                .font(AppFonts.metricDetailMonospaced)
                .foregroundStyle(AppColors.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AppColors.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Toolbar/overlay share button that renders `WorkoutShareCardView` once and presents a `ShareLink`.
struct WorkoutShareButton: View {
    let date: Date
    let jumpCount: Int
    let durationText: String
    let caloriesText: String
    let averageRateText: String
    let rateSamples: [RateSamplePoint]
    let hasNewRecord: Bool

    @State private var renderedImage: UIImage?

    private var renderCacheKey: String {
        "\(date.timeIntervalSince1970)-\(jumpCount)-\(caloriesText)-\(averageRateText)-\(hasNewRecord)-\(AppAppearance.shared.accent.rawValue)"
    }

    var body: some View {
        Group {
            if let renderedImage {
                let shareImage = Image(uiImage: renderedImage)
                ShareLink(
                    item: shareImage,
                    preview: SharePreview(
                        String(format: String(localized: "%@ jumps"), jumpCount.formatted()),
                        image: shareImage
                    )
                ) {
                    Label("Share Workout", systemImage: "square.and.arrow.up")
                }
            } else {
                Image(systemName: "square.and.arrow.up")
                    .foregroundStyle(AppColors.textMuted)
                    .accessibilityLabel(Text("Share Workout"))
            }
        }
        .task(id: renderCacheKey) {
            renderShareImage()
        }
    }

    @MainActor
    private func renderShareImage() {
        let card = WorkoutShareCardView(
            date: date,
            jumpCount: jumpCount,
            durationText: durationText,
            caloriesText: caloriesText,
            averageRateText: averageRateText,
            rateSamples: rateSamples,
            hasNewRecord: hasNewRecord,
            accentColor: AppColors.accent
        )
        .environment(\.colorScheme, .dark)

        let renderer = ImageRenderer(content: card)
        renderer.scale = 3.0
        renderedImage = renderer.uiImage
    }
}

/// Deterministic vector line path for `ImageRenderer` snapshots.
private nonisolated struct RateSparklineShape: Shape {
    let samples: [RateSamplePoint]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard samples.count >= 2 else { return path }

        let maxX = max(Double(samples.last?.secondOffset ?? 1), 1)
        let values = samples.map { Double($0.rate) }
        let minY = values.min() ?? 0
        let maxY = values.max() ?? 1
        let spanY = max(maxY - minY, 1)

        for (index, sample) in samples.enumerated() {
            let x = (Double(sample.secondOffset) / maxX) * rect.width
            let normalizedY = (Double(sample.rate) - minY) / spanY
            let y = rect.height - (normalizedY * rect.height)
            let point = CGPoint(x: x, y: y)
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        return path
    }
}

/// Closed fill path underneath the rate sparkline.
private nonisolated struct RateSparklineFillShape: Shape {
    let samples: [RateSamplePoint]

    func path(in rect: CGRect) -> Path {
        var path = RateSparklineShape(samples: samples).path(in: rect)
        guard samples.count >= 2 else { return path }
        path.addLine(to: CGPoint(x: rect.width, y: rect.height))
        path.addLine(to: CGPoint(x: 0, y: rect.height))
        path.closeSubpath()
        return path
    }
}

#Preview {
    WorkoutShareCardView(
        date: .now,
        jumpCount: 1248,
        durationText: "08:00",
        caloriesText: "214",
        averageRateText: "156/m",
        rateSamples: [
            RateSamplePoint(secondOffset: 0, rate: 100),
            RateSamplePoint(secondOffset: 120, rate: 158),
            RateSamplePoint(secondOffset: 240, rate: 172),
            RateSamplePoint(secondOffset: 360, rate: 150),
            RateSamplePoint(secondOffset: 480, rate: 164),
        ],
        hasNewRecord: true,
        accentColor: AppColors.accent
    )
    .padding()
    .background(Color.black)
    .preferredColorScheme(.dark)
}
