import SwiftUI

@main
struct MediaBrowserApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            ContentView().environmentObject(model)
                .onChange(of: phase) { p in
                    if p != .active { model.saveAll() }
                }
        }
    }
}
