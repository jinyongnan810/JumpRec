//
//  MainView.swift
//  JumpRec Watch App
//
//  Created by kinn on 2025/10/05.
//

import SwiftUI

/// Chooses the correct watch screen based on the current session state.
struct MainView: View {
    /// Holds the shared watch app state.
    @State var appState = JumpRecState.shared
    /// Tracks foreground/background transitions to refresh stale Watch TTS XPC handles when idle.
    @Environment(\.scenePhase)
    private var scenePhase
    /// Provides persisted goal settings.
    @Environment(JumpRecSettings.self)
    private var settings: JumpRecSettings

    /// Renders the current watch screen for the session lifecycle.
    var body: some View {
        ZStack {
            switch appState.jumpState {
            case .idle:
                StartView(appState: appState)
            case .finished:
                ResultView(appState: appState)
            case .jumping, .paused:
                JumpingView(appState: appState)
            }
        }
        .onChange(of: appState.jumpState) { _, newValue in
            print("current appState: \(newValue)")
        }
        .onChange(of: scenePhase, initial: true) { _, newPhase in
            switch newPhase {
            case .active:
                if ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1" {
                    settings.loadSettings()
                    ConnectivityManager.shared.refreshEntitlementFromCompanion()
                }
                if appState.jumpState == .idle, !appState.isPreparingWorkout, !appState.isCountingDown {
                    appState.prepareSpeechForWorkout()
                }
            case .background:
                if !appState.isSessionOngoing, !appState.isCountingDown {
                    appState.markSpeechWarmupNeeded()
                }
            default:
                break
            }
        }
    }
}

#Preview {
    MainView()
        .environment(JumpRecSettings())
}
