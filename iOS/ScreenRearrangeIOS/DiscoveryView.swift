import SwiftUI
import Network

struct DiscoveryView: View {
    @ObservedObject var discovery: BonjourDiscovery
    let onConnect: (NWEndpoint) -> Void

    var body: some View {
        Group {
            if discovery.discovered.isEmpty {
                VStack(spacing: 16) {
                    ProgressView()
                        .scaleEffect(1.4)
                    Text("Searching for Screen Rearrange\non your Mac…")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    Text("Make sure the Mac app is running\nand on the same Wi-Fi network.")
                        .font(.caption)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.tertiary)
                }
                .padding()
            } else {
                List(discovery.discovered) { mac in
                    Button {
                        onConnect(mac.endpoint)
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "display")
                                .font(.title2)
                                .foregroundStyle(.blue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(mac.name)
                                    .fontWeight(.medium)
                                    .foregroundStyle(.primary)
                                Text("Screen Rearrange Server")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(.quaternary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .navigationTitle("Select Mac")
        .onAppear { discovery.startBrowsing() }
    }
}
