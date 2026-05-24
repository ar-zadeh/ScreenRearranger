import SwiftUI

/// Interactive photo overlay where the user adjusts detected screen corners
/// before proceeding to the arrangement canvas.
struct CornerAdjustmentView: View {
    let image: UIImage
    @State var detected: [DetectedDisplay]
    let displays: [DisplayInfo]
    let client: MacClient

    @State private var navigateToArrangement = false

    var body: some View {
        VStack(spacing: 0) {
            // ── Photo + corner overlays ─────────────────────────────────
            GeometryReader { geo in
                let imageRect = aspectFitRect(imageSize: image.size, viewSize: geo.size)

                ZStack {
                    Color.black // letterbox fill

                    // Original photo
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: geo.size.width, height: geo.size.height)

                    // Overlays for each detected screen
                    ForEach(detected.indices, id: \.self) { di in
                        let display = detected[di]
                        let viewCorners = display.corners.map {
                            normalizedToView($0, imageRect: imageRect)
                        }
                        let fillColor = colorForName(display.colorName)

                        // Semi-transparent quad fill
                        QuadShape(corners: viewCorners)
                            .fill(fillColor.opacity(0.15))

                        // Quad border
                        QuadShape(corners: viewCorners)
                            .stroke(fillColor, lineWidth: 2.5)

                        // Edge lines between adjacent corners (clearer visual)
                        ForEach(0..<4, id: \.self) { ci in
                            let from = viewCorners[ci]
                            let to   = viewCorners[(ci + 1) % 4]
                            Path { path in
                                path.move(to: from)
                                path.addLine(to: to)
                            }
                            .stroke(fillColor, style: StrokeStyle(lineWidth: 2, dash: [6, 3]))
                        }

                        // Color label at centroid
                        let centroid = CGPoint(
                            x: viewCorners.reduce(0) { $0 + $1.x } / 4,
                            y: viewCorners.reduce(0) { $0 + $1.y } / 4
                        )
                        Text(display.colorName.capitalized)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(fillColor.opacity(0.75), in: Capsule())
                            .shadow(radius: 2)
                            .position(centroid)

                        // Draggable corner handles
                        ForEach(0..<4, id: \.self) { ci in
                            let handlePos = viewCorners[ci]
                            cornerHandle(color: fillColor)
                                .position(handlePos)
                                .gesture(
                                    DragGesture(coordinateSpace: .named("adjustCanvas"))
                                        .onChanged { value in
                                            let clamped = clampToImageRect(value.location, imageRect: imageRect)
                                            detected[di].corners[ci] = viewToNormalized(clamped, imageRect: imageRect)
                                        }
                                )
                        }
                    }
                }
                .coordinateSpace(name: "adjustCanvas")
            }

            // ── Bottom bar ──────────────────────────────────────────────
            VStack(spacing: 10) {
                Text("Drag corners to align with each screen's edges")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.top, 10)

                Button {
                    confirmCorners()
                } label: {
                    Label("Confirm Corners", systemImage: "checkmark.circle.fill")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.horizontal)
                .padding(.bottom)
            }
            .background(Color(.systemBackground))
        }
        .navigationTitle("Adjust Corners")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $navigateToArrangement) {
            ArrangementView(detected: detected, displays: displays, client: client)
        }
    }

    // MARK: - Corner Handle

    @ViewBuilder
    private func cornerHandle(color: Color) -> some View {
        ZStack {
            // Outer ring for visibility on any background
            Circle()
                .fill(color)
                .frame(width: 30, height: 30)
            Circle()
                .strokeBorder(.white, lineWidth: 2.5)
                .frame(width: 30, height: 30)
            // Inner dot
            Circle()
                .fill(.white)
                .frame(width: 8, height: 8)
        }
        .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
        // Expand hit area for easier finger targeting
        .contentShape(Circle().scale(2.0))
    }

    // MARK: - Actions

    private func confirmCorners() {
        // Recompute centroids from the user-adjusted corners
        for i in detected.indices {
            let corners = detected[i].corners
            detected[i].centerX = corners.reduce(0.0) { $0 + $1.x } / 4.0
            detected[i].centerY = corners.reduce(0.0) { $0 + $1.y } / 4.0
        }
        navigateToArrangement = true
    }

    // MARK: - Coordinate Helpers

    /// Compute the rect where the image is actually drawn inside the view (aspect-fit).
    private func aspectFitRect(imageSize: CGSize, viewSize: CGSize) -> CGRect {
        let imageAspect = imageSize.width / imageSize.height
        let viewAspect  = viewSize.width  / viewSize.height

        if imageAspect > viewAspect {
            // Image wider → letterbox top/bottom
            let w = viewSize.width
            let h = w / imageAspect
            return CGRect(x: 0, y: (viewSize.height - h) / 2, width: w, height: h)
        } else {
            // Image taller → pillarbox left/right
            let h = viewSize.height
            let w = h * imageAspect
            return CGRect(x: (viewSize.width - w) / 2, y: 0, width: w, height: h)
        }
    }

    /// Convert a normalized 0–1 image point to view coordinates.
    private func normalizedToView(_ normalized: CGPoint, imageRect: CGRect) -> CGPoint {
        CGPoint(
            x: imageRect.origin.x + normalized.x * imageRect.width,
            y: imageRect.origin.y + normalized.y * imageRect.height
        )
    }

    /// Convert a view-space point to normalized 0–1 image coordinates.
    private func viewToNormalized(_ viewPoint: CGPoint, imageRect: CGRect) -> CGPoint {
        CGPoint(
            x: (viewPoint.x - imageRect.origin.x) / imageRect.width,
            y: (viewPoint.y - imageRect.origin.y) / imageRect.height
        )
    }

    /// Clamp a point to stay within the image display rect.
    private func clampToImageRect(_ point: CGPoint, imageRect: CGRect) -> CGPoint {
        CGPoint(
            x: max(imageRect.minX, min(point.x, imageRect.maxX)),
            y: max(imageRect.minY, min(point.y, imageRect.maxY))
        )
    }

    /// Map color name to SwiftUI Color.
    private func colorForName(_ name: String) -> Color {
        switch name {
        case "red":    return .red
        case "blue":   return .blue
        case "green":  return .green
        case "yellow": return .yellow
        case "orange": return .orange
        case "purple": return .purple
        default:       return .gray
        }
    }
}

// MARK: - Quadrilateral Shape

/// A closed polygon from exactly 4 corner points.
struct QuadShape: Shape {
    let corners: [CGPoint]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard corners.count == 4 else { return path }
        path.move(to: corners[0])
        path.addLine(to: corners[1])
        path.addLine(to: corners[2])
        path.addLine(to: corners[3])
        path.closeSubpath()
        return path
    }
}
