import UIKit
import CoreGraphics

struct DetectedDisplay {
    let colorName: String
    // Normalized image-space centroid (0–1, origin = top-left)
    var centerX: Double
    var centerY: Double
    // Normalized corner points (0–1), clockwise from top-left:
    // [topLeft, topRight, bottomRight, bottomLeft]
    var corners: [CGPoint]
}

class ImageAnalyzer {

    struct ColorRange {
        let name: String
        let hueMin: Float
        let hueMax: Float
        let isRedWrap: Bool   // red spans hue 0 and wraps near 1
        let satMin: Float = 0.35
        let briMin: Float = 0.30
    }

    // Ranges must stay in sync with the Mac palette in DisplayManager.swift
    static let ranges: [ColorRange] = [
        ColorRange(name: "red",    hueMin: 0.00, hueMax: 0.05, isRedWrap: true),
        ColorRange(name: "blue",   hueMin: 0.55, hueMax: 0.70, isRedWrap: false),
        ColorRange(name: "green",  hueMin: 0.28, hueMax: 0.45, isRedWrap: false),
        ColorRange(name: "yellow", hueMin: 0.12, hueMax: 0.19, isRedWrap: false),
        ColorRange(name: "orange", hueMin: 0.06, hueMax: 0.12, isRedWrap: false),
        ColorRange(name: "purple", hueMin: 0.70, hueMax: 0.88, isRedWrap: false),
    ]

    /// Analyze the photo and return the centroid + corners of each detected screen color.
    /// - Parameter knownColors: color names the Mac reported (e.g. ["red","blue","green"])
    func analyze(_ image: UIImage, knownColors: [String]) -> [DetectedDisplay] {
        guard let (pixelData, width, height) = getPixelData(image, targetWidth: 640) else { return [] }

        let bytesPerRow = width * 4  // RGBA = 4 bytes per pixel
        let pixelCount  = width * height
        let activeRanges = Self.ranges.filter { knownColors.contains($0.name) }

        // ── Step 1: Build color classification mask ──────────────────────
        // -1 = no color, 0..N-1 = index into activeRanges
        var mask = [Int](repeating: -1, count: pixelCount)

        for y in 0..<height {
            for x in 0..<width {
                let off = y * bytesPerRow + x * 4
                let r = Float(pixelData[off])     / 255.0
                let g = Float(pixelData[off + 1]) / 255.0
                let b = Float(pixelData[off + 2]) / 255.0
                let (h, s, v) = rgb2hsv(r, g, b)

                for (ri, range) in activeRanges.enumerated() {
                    guard s >= range.satMin, v >= range.briMin else { continue }
                    let match = range.isRedWrap
                        ? (h <= range.hueMax || h >= 1.0 - range.hueMax)
                        : (h >= range.hueMin && h <= range.hueMax)
                    guard match else { continue }
                    mask[y * width + x] = ri
                    break
                }
            }
        }

        // ── Step 2: Morphological close (dilate then erode, 3×3) ─────────
        // Fills small gaps within screens (text, icons showing through)

        // Dilate: if enough neighbors share a color, adopt it
        var dilated = [Int](repeating: -1, count: pixelCount)
        for y in 0..<height {
            for x in 0..<width {
                let idx = y * width + x
                if mask[idx] >= 0 {
                    dilated[idx] = mask[idx]
                } else {
                    var counts = [Int: Int]()
                    for dy in -1...1 {
                        for dx in -1...1 {
                            let ny = y + dy, nx = x + dx
                            guard ny >= 0, ny < height, nx >= 0, nx < width else { continue }
                            let val = mask[ny * width + nx]
                            if val >= 0 { counts[val, default: 0] += 1 }
                        }
                    }
                    if let (color, count) = counts.max(by: { $0.value < $1.value }), count >= 5 {
                        dilated[idx] = color
                    }
                }
            }
        }

        // Erode: keep only if entire 3×3 neighborhood is the same color
        var closed = [Int](repeating: -1, count: pixelCount)
        for y in 0..<height {
            for x in 0..<width {
                let idx = y * width + x
                let color = dilated[idx]
                guard color >= 0 else { continue }
                var allSame = true
                outer: for dy in -1...1 {
                    for dx in -1...1 {
                        let ny = y + dy, nx = x + dx
                        if ny >= 0, ny < height, nx >= 0, nx < width {
                            if dilated[ny * width + nx] != color { allSame = false; break outer }
                        } else {
                            allSame = false; break outer
                        }
                    }
                }
                if allSame { closed[idx] = color }
            }
        }

        // ── Step 3: Connected-component labeling via BFS ─────────────────
        var visited = [Bool](repeating: false, count: pixelCount)
        // colorIndex → [component as list of pixel indices]
        var componentsByColor = [Int: [[Int]]]()

        for y in 0..<height {
            for x in 0..<width {
                let idx = y * width + x
                guard !visited[idx], closed[idx] >= 0 else { continue }
                let color = closed[idx]

                // BFS flood-fill
                var component = [Int]()
                var queue = [idx]
                visited[idx] = true
                var head = 0

                while head < queue.count {
                    let current = queue[head]; head += 1
                    component.append(current)

                    let cy = current / width, cx = current % width
                    for (dx, dy) in [(-1,0),(1,0),(0,-1),(0,1)] {
                        let nx = cx + dx, ny = cy + dy
                        guard nx >= 0, nx < width, ny >= 0, ny < height else { continue }
                        let ni = ny * width + nx
                        if !visited[ni] && closed[ni] == color {
                            visited[ni] = true
                            queue.append(ni)
                        }
                    }
                }

                componentsByColor[color, default: []].append(component)
            }
        }

        // ── Step 4: Largest blob → centroid + corners ────────────────────
        var results = [DetectedDisplay]()

        for (colorIdx, components) in componentsByColor {
            guard let largest = components.max(by: { $0.count < $1.count }) else { continue }
            guard largest.count > 500 else { continue }

            // Center of mass
            var sumX = 0.0, sumY = 0.0
            for pixIdx in largest {
                sumX += Double(pixIdx % width)
                sumY += Double(pixIdx / width)
            }
            let cx = sumX / Double(largest.count)
            let cy = sumY / Double(largest.count)

            // Convex hull → 4-corner quadrilateral
            let points = largest.map { CGPoint(x: CGFloat($0 % width), y: CGFloat($0 / width)) }
            let hull = convexHull(points)
            let quad = approximateQuad(hull: hull)

            let w = Double(width), h = Double(height)
            let normalizedCorners = quad.map { CGPoint(x: Double($0.x) / w, y: Double($0.y) / h) }

            results.append(DetectedDisplay(
                colorName: activeRanges[colorIdx].name,
                centerX: cx / w,
                centerY: cy / h,
                corners: normalizedCorners
            ))
        }

        return results
    }

    // MARK: - Convex Hull (Andrew's monotone chain)

    private func convexHull(_ points: [CGPoint]) -> [CGPoint] {
        // Subsample for performance – hull accuracy needs boundary pixels, not interior
        let sampled: [CGPoint]
        if points.count > 3000 {
            let step = points.count / 3000
            sampled = stride(from: 0, to: points.count, by: step).map { points[$0] }
        } else {
            sampled = points
        }

        let sorted = sampled.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        guard sorted.count >= 3 else { return sorted }

        var lower = [CGPoint]()
        for p in sorted {
            while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 {
                lower.removeLast()
            }
            lower.append(p)
        }

        var upper = [CGPoint]()
        for p in sorted.reversed() {
            while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 {
                upper.removeLast()
            }
            upper.append(p)
        }

        lower.removeLast()
        upper.removeLast()
        return lower + upper
    }

    private func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
    }

    /// Approximate convex hull to a 4-point quadrilateral.
    /// Finds the extreme points in the four diagonal directions.
    private func approximateQuad(hull: [CGPoint]) -> [CGPoint] {
        guard hull.count >= 4 else {
            let xs = hull.map { $0.x }, ys = hull.map { $0.y }
            let minX = xs.min() ?? 0, maxX = xs.max() ?? 0
            let minY = ys.min() ?? 0, maxY = ys.max() ?? 0
            return [
                CGPoint(x: minX, y: minY), CGPoint(x: maxX, y: minY),
                CGPoint(x: maxX, y: maxY), CGPoint(x: minX, y: maxY)
            ]
        }

        // Top-left: minimize x+y   |  Top-right: maximize x-y
        // Bottom-right: maximize x+y | Bottom-left: minimize x-y
        let topLeft     = hull.min(by: { ($0.x + $0.y) < ($1.x + $1.y) })!
        let topRight    = hull.max(by: { ($0.x - $0.y) < ($1.x - $1.y) })!
        let bottomRight = hull.max(by: { ($0.x + $0.y) < ($1.x + $1.y) })!
        let bottomLeft  = hull.min(by: { ($0.x - $0.y) < ($1.x - $1.y) })!

        return [topLeft, topRight, bottomRight, bottomLeft]
    }

    // MARK: - Helpers

    /// Render the image into a CGContext with **guaranteed RGBA byte order**.
    /// This avoids the byte-order ambiguity of UIGraphicsImageRenderer / CGImage.dataProvider,
    /// which can produce BGRA on iOS — swapping Red and Blue channels.
    private func getPixelData(_ image: UIImage, targetWidth: Int) -> (data: [UInt8], width: Int, height: Int)? {
        guard let cgImage = image.cgImage else { return nil }

        let scale = CGFloat(targetWidth) / CGFloat(cgImage.width)
        let width  = targetWidth
        let height = Int(CGFloat(cgImage.height) * scale)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        // premultipliedLast = RGBA byte order (R at offset 0, G at 1, B at 2, A at 3)
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)

        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ) else { return nil }

        // CGContext has origin at bottom-left; draw the image into the full rect
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        guard let data = context.data else { return nil }
        let count = width * height * 4
        let buffer = data.bindMemory(to: UInt8.self, capacity: count)

        // CGContext Y-axis is flipped (origin at bottom-left), so flip rows
        var pixels = [UInt8](repeating: 0, count: count)
        for y in 0..<height {
            let srcRow = (height - 1 - y) * width * 4
            let dstRow = y * width * 4
            for i in 0..<(width * 4) {
                pixels[dstRow + i] = buffer[srcRow + i]
            }
        }

        return (pixels, width, height)
    }

    private func rgb2hsv(_ r: Float, _ g: Float, _ b: Float) -> (Float, Float, Float) {
        let maxC = max(r, g, b), minC = min(r, g, b), delta = maxC - minC
        let s: Float = maxC == 0 ? 0 : delta / maxC
        var h: Float = 0
        if delta > 0 {
            if maxC == r      { h = (g - b) / delta; if h < 0 { h += 6 } }
            else if maxC == g { h = (b - r) / delta + 2 }
            else              { h = (r - g) / delta + 4 }
            h /= 6
        }
        return (h, s, maxC)
    }
}
