import SwiftUI
import Network

struct ContentView: View {
    @StateObject private var discovery = BonjourDiscovery()
    @State private var client: MacClient?

    var body: some View {
        NavigationStack {
            if let client {
                SessionView(client: client) {
                    self.client = nil
                }
            } else {
                DiscoveryView(discovery: discovery) { endpoint in
                    discovery.stopBrowsing()
                    client = MacClient(endpoint: endpoint)
                }
            }
        }
    }
}
