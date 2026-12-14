import SwiftUI

@main
struct LedgerApp: App {
    @Environment(\.scenePhase) private var scenePhase
    private let appBackground = Color(red: 16.0 / 255.0, green: 17.0 / 255.0, blue: 20.0 / 255.0)

    var body: some Scene {
        WindowGroup {
            ZStack {
                appBackground
                    .ignoresSafeArea()
                LedgerWebView()
                    .ignoresSafeArea(.container, edges: .bottom)
            }
            .preferredColorScheme(.dark)
            .onChange(of: scenePhase) { newPhase in
                if newPhase == .active {
                    OTAUpdateManager.shared.checkForUpdates(manual: false)
                }
            }
        }
    }
}
