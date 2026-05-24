import Foundation
import SwiftUI

@MainActor
class ServerManager: ObservableObject {
    @Published var isRunning = false
    @Published var isShowingColors = false
    @Published var activeDisplayCount = 0
    @Published var listenPort: UInt16 = 0

    private let server = HTTPServer()

    init() {
        server.onPortAssigned = { [weak self] port in
            DispatchQueue.main.async { self?.listenPort = port }
        }
        server.onColorWindowsShown = { [weak self] count in
            DispatchQueue.main.async {
                self?.isShowingColors = true
                self?.activeDisplayCount = count
            }
        }
        server.onColorWindowsDismissed = { [weak self] in
            DispatchQueue.main.async {
                self?.isShowingColors = false
                self?.activeDisplayCount = 0
            }
        }
        startServer()
    }

    private func startServer() {
        do {
            try server.start()
            // isRunning is updated via the listener's stateUpdateHandler
        } catch {
            print("Failed to start server: \(error)")
            isRunning = false
        }
    }

    func cancelRearrange() {
        ColorWindowManager.shared.dismiss()
        isShowingColors = false
        activeDisplayCount = 0
    }
}
