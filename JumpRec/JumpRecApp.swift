//
//  JumpRecApp.swift
//  JumpRec
//
//  Created by kinn on 2025/09/13.
//

import SwiftData
import SwiftUI

@main
struct JumpRecApp: App {
    @State private var dataStore = MyDataStore.shared

    init() {
        WorkoutMirrorManager.shared.activate()
        _ = ConnectivityManager.shared
        _ = PurchaseManager.shared
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .modelContainer(dataStore.modelContainer)
                .environment(dataStore)
                .onOpenURL { url in
                    guard url.scheme == "jumprec", url.host == "start" else { return }
                    let settings = JumpRecSettings()
                    let request = JumpRecState.WorkoutStartRequest(type: settings.goalType, value: settings.goalCount)
                    if let current = JumpRecState.current, current.sessionState == .idle {
                        current.requestedStartGoal = request
                    } else {
                        JumpRecState.pendingStartGoal = (type: request.type, value: request.value)
                    }
                }
        }
    }
}
