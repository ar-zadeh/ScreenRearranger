import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject var server: ServerManager

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Status row
            HStack(spacing: 6) {
                Circle()
                    .fill(server.isRunning ? Color.green : Color.red)
                    .frame(width: 8, height: 8)
                Text(server.isRunning
                     ? "Listening on port \(server.listenPort)"
                     : "Server not running")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            // Active rearrange state
            if server.isShowingColors {
                Label(
                    "Showing colors on \(server.activeDisplayCount) display\(server.activeDisplayCount == 1 ? "" : "s")",
                    systemImage: "display.2"
                )
                .font(.callout)

                Text("Take a photo with your Meta glasses,\nthen use the iPhone app to confirm.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button("Cancel", role: .destructive) {
                    server.cancelRearrange()
                }
                .frame(maxWidth: .infinity)
            } else {
                Text("Waiting for the iPhone app\nto start a rearrange session.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(14)
        .frame(width: 240)
    }
}
