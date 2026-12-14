import SwiftUI

@main
struct LedgerApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store = LedgerStore()

    var body: some Scene {
        WindowGroup {
            RootContentView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .task {
                    store.handleAppDidBecomeActive()
                }
                .onChange(of: scenePhase) { newPhase in
                    if newPhase == .active {
                        store.handleAppDidBecomeActive()
                    } else if newPhase == .background {
                        store.handleAppDidEnterBackground()
                    }
                }
        }
    }
}
