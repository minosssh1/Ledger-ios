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
                .onAppear {
                    store.checkForUpdates(manual: false)
                }
                .onChange(of: scenePhase) { newPhase in
                    if newPhase == .active {
                        store.checkForUpdates(manual: false)
                        Task { await store.syncWithCloud(manual: false, mergeOnConflict: false) }
                    }
                }
        }
    }
}
