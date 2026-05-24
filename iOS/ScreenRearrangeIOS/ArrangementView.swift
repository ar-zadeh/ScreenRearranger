import SwiftUI

// Draggable canvas where the user finalizes screen positions before sending to Mac.
struct ArrangementView: View {
    let detected: [DetectedDisplay]
    let displays: [DisplayInfo]
    let client: MacClient

    @State private var positions: [UInt32: CGPoint] = [:]   // displayID → canvas center
    @State private var canvasSize: CGSize = .zero
    @State private var isSending = false
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss

    private let canvasHeight: CGFloat = 280
    private let tileH: CGFloat = 70   // tile height in canvas points

    var body: some View {
        VStack(spacing: 0) {
            // ── Canvas ──────────────────────────────────────────────────
            GeometryReader { geo in
                ZStack {
                    Color(.systemGray6)

                    // Subtle grid
                    Path { path in
                        let step: CGFloat = 40
                        var x: CGFloat = 0
                        while x <= geo.size.width { path.move(to: .init(x: x, y: 0)); path.addLine(to: .init(x: x, y: geo.size.height)); x += step }
                        var y: CGFloat = 0
                        while y <= geo.size.height { path.move(to: .init(x: 0, y: y)); path.addLine(to: .init(x: geo.size.width, y: y)); y += step }
                    }
                    .stroke(Color(.systemGray4), lineWidth: 0.5)

                    // Tiles
                    ForEach(displays) { info in
                        let pos = positions[info.displayID] ?? CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                        let tw = tileWidth(for: info)
                        ScreenTileView(info: info, width: tw, height: tileH)
                            .position(pos)
                            .gesture(
                                DragGesture(coordinateSpace: .named("canvas"))
                                    .onChanged { v in
                                        positions[info.displayID] = clamped(v.location,
                                            tileSize: CGSize(width: tw, height: tileH),
                                            canvasSize: geo.size)
                                    }
                            )
                    }
                }
                .coordinateSpace(name: "canvas")
                .onAppear {
                    canvasSize = geo.size
                    initPositions(canvas: geo.size)
                }
            }
            .frame(height: canvasHeight)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal)
            .padding(.top, 12)

            // ── Instructions ─────────────────────────────────────────────
            Text("Drag each screen tile to match your physical layout.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 8)

            // ── Legend ───────────────────────────────────────────────────
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(displays) { info in
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color(hex: info.colorHex))
                                .frame(width: 20, height: 14)
                            Text(info.isPrimary ? "\(info.colorName.capitalized) ★" : info.colorName.capitalized)
                                .font(.caption2)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 6)
            }

            Divider().padding(.vertical, 4)

            // ── Error ─────────────────────────────────────────────────────
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal)
            }

            // ── Confirm ───────────────────────────────────────────────────
            Button {
                confirmArrangement()
            } label: {
                Label(isSending ? "Applying…" : "Confirm Arrangement", systemImage: "checkmark.circle.fill")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isSending)
            .padding([.horizontal, .bottom])
        }
        .navigationTitle("Arrange Screens")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Helpers

    private func tileWidth(for info: DisplayInfo) -> CGFloat {
        CGFloat(info.width / info.height) * tileH
    }

    private func clamped(_ point: CGPoint, tileSize: CGSize, canvasSize: CGSize) -> CGPoint {
        CGPoint(
            x: max(tileSize.width / 2,  min(point.x, canvasSize.width  - tileSize.width  / 2)),
            y: max(tileSize.height / 2, min(point.y, canvasSize.height - tileSize.height / 2))
        )
    }

    /// Seed tile positions from image-analysis centroids, scaled to the canvas.
    private func initPositions(canvas: CGSize) {
        var placed = Set<UInt32>()

        for d in detected {
            guard let info = displays.first(where: { $0.colorName == d.colorName }) else { continue }
            let tw = tileWidth(for: info)
            let raw = CGPoint(x: d.centerX * canvas.width, y: d.centerY * canvas.height)
            positions[info.displayID] = clamped(raw, tileSize: CGSize(width: tw, height: tileH), canvasSize: canvas)
            placed.insert(info.displayID)
        }

        // Any display the analyzer missed: stack along the bottom
        let unplaced = displays.filter { !placed.contains($0.displayID) }
        for (i, info) in unplaced.enumerated() {
            let tw = tileWidth(for: info)
            positions[info.displayID] = CGPoint(
                x: canvas.width * 0.1 + CGFloat(i) * (tw + 10),
                y: canvas.height - tileH
            )
        }
    }

    /// Convert canvas positions to Mac pixel coordinates and send.
    private func confirmArrangement() {
        guard let primary = displays.first(where: { $0.isPrimary }),
              let primaryPos = positions[primary.displayID] else { return }

        // Scale: the primary tile's width represents primary.width pixels
        let primaryTileW = tileWidth(for: primary)
        let pixelsPerPoint = primary.width / Double(primaryTileW)

        let newPositions: [DisplayPosition] = displays.compactMap { info in
            guard let pos = positions[info.displayID] else { return nil }
            let dx = Double(pos.x - primaryPos.x) * pixelsPerPoint
            let dy = Double(pos.y - primaryPos.y) * pixelsPerPoint
            // macOS Y axis is flipped (positive Y is up), canvas Y is down
            return DisplayPosition(displayID: info.displayID, x: Int32(dx), y: Int32(-dy))
        }

        isSending = true
        errorMessage = nil
        Task {
            do {
                _ = try await client.arrange(positions: newPositions)
                await MainActor.run {
                    isSending = false
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isSending = false
                }
            }
        }
    }
}

// MARK: - Tile subview

private struct ScreenTileView: View {
    let info: DisplayInfo
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(hex: info.colorHex).opacity(0.85))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(.white.opacity(0.6), lineWidth: 1.5)
                )
                .shadow(radius: 4, y: 2)

            VStack(spacing: 2) {
                if info.isPrimary {
                    Image(systemName: "star.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.white.opacity(0.9))
                }
                Text(info.colorName.capitalized)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: width, height: height)
    }
}
