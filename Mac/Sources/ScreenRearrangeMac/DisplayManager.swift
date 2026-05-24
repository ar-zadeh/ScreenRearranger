import AppKit
import CoreGraphics

class DisplayManager {
    static let shared = DisplayManager()

    struct ColorEntry {
        let name: String
        let hex: String
        let color: NSColor
    }

    // Vivid, easily distinguishable colors — avoid near-white/grey
    let palette: [ColorEntry] = [
        ColorEntry(name: "red",     hex: "#FF3B30", color: NSColor(red: 1.00, green: 0.23, blue: 0.19, alpha: 1)),
        ColorEntry(name: "blue",    hex: "#007AFF", color: NSColor(red: 0.00, green: 0.48, blue: 1.00, alpha: 1)),
        ColorEntry(name: "green",   hex: "#34C759", color: NSColor(red: 0.20, green: 0.78, blue: 0.35, alpha: 1)),
        ColorEntry(name: "yellow",  hex: "#FFCC00", color: NSColor(red: 1.00, green: 0.80, blue: 0.00, alpha: 1)),
        ColorEntry(name: "orange",  hex: "#FF9500", color: NSColor(red: 1.00, green: 0.58, blue: 0.00, alpha: 1)),
        ColorEntry(name: "purple",  hex: "#AF52DE", color: NSColor(red: 0.69, green: 0.32, blue: 0.87, alpha: 1)),
    ]

    func currentDisplayInfos() -> [DisplayInfo] {
        NSScreen.screens.enumerated().map { index, screen in
            let frame = screen.frame
            let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
                      ?? CGDirectDisplayID(index)
            let entry = palette[index % palette.count]
            return DisplayInfo(
                displayID: id,
                colorName: entry.name,
                colorHex: entry.hex,
                x: frame.origin.x,
                y: frame.origin.y,
                width: frame.size.width,
                height: frame.size.height,
                isPrimary: screen == NSScreen.main
            )
        }
    }

    func apply(positions: [DisplayPosition]) throws {
        var configRef: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configRef) == .success, let configRef else {
            throw DisplayError.cannotBeginConfig
        }
        for pos in positions {
            CGConfigureDisplayOrigin(configRef, pos.displayID, pos.x, pos.y)
        }
        if CGCompleteDisplayConfiguration(configRef, .forSession) != .success {
            CGCancelDisplayConfiguration(configRef)
            throw DisplayError.cannotApply
        }
    }

    enum DisplayError: LocalizedError {
        case cannotBeginConfig
        case cannotApply

        var errorDescription: String? {
            switch self {
            case .cannotBeginConfig: return "Could not begin display configuration"
            case .cannotApply:       return "Could not apply display configuration"
            }
        }
    }
}
