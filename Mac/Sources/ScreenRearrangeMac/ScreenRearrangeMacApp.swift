import SwiftUI

@main
struct ScreenRearrangeMacApp: App {
    @StateObject private var server = ServerManager()

    var body: some Scene {
        MenuBarExtra("Screen Rearrange", systemImage: "display.2") {
            MenuBarView()
                .environmentObject(server)
        }
        .menuBarExtraStyle(.window)
    }
}
