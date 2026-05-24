import Network
import Foundation

struct DiscoveredMac: Identifiable {
    let id = UUID()
    let name: String
    let endpoint: NWEndpoint
}

@MainActor
class BonjourDiscovery: ObservableObject {
    @Published var discovered: [DiscoveredMac] = []
    @Published var isSearching = false

    private var browser: NWBrowser?

    func startBrowsing() {
        guard browser == nil else { return }
        isSearching = true
        discovered.removeAll()

        let params = NWParameters()
        params.includePeerToPeer = true

        let b = NWBrowser(
            for: .bonjourWithTXTRecord(type: "_screenrearrange._tcp", domain: nil),
            using: params
        )
        b.browseResultsChangedHandler = { [weak self] results, _ in
            let macs: [DiscoveredMac] = results.compactMap { result in
                guard case .service(let name, _, _, _) = result.endpoint else { return nil }
                return DiscoveredMac(name: name, endpoint: result.endpoint)
            }
            DispatchQueue.main.async { self?.discovered = macs }
        }
        b.stateUpdateHandler = { [weak self] state in
            DispatchQueue.main.async {
                self?.isSearching = (state == .ready)
            }
        }
        b.start(queue: .global(qos: .userInitiated))
        browser = b
    }

    func stopBrowsing() {
        browser?.cancel()
        browser = nil
        isSearching = false
    }
}
