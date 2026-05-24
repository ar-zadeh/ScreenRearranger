import AppKit

// Must be called on the main thread.
class ColorWindowManager {
    static let shared = ColorWindowManager()
    private var windows: [NSWindow] = []

    /// Covers every screen with its assigned color. Returns the display info for each screen.
    @discardableResult
    func show() -> [DisplayInfo] {
        dismiss()
        let infos = DisplayManager.shared.currentDisplayInfos()
        let palette = DisplayManager.shared.palette

        for (index, screen) in NSScreen.screens.enumerated() {
            let entry = palette[index % palette.count]
            let win = makeWindow(for: screen, color: entry.color)
            windows.append(win)
        }
        return infos
    }

    func dismiss() {
        windows.forEach { $0.close() }
        windows.removeAll()
    }

    private func makeWindow(for screen: NSScreen, color: NSColor) -> NSWindow {
        // screen.frame is in global screen coordinates.
        // Omitting the `screen:` parameter is intentional — passing it causes
        // NSWindow to interpret contentRect in the screen's *local* coordinate
        // space (origin = screen bottom-left), which mis-places the window on
        // any non-primary display (e.g. a display at global x=1920 would end up
        // 1920 pts to the right of itself, showing only a sliver).
        let win = NSWindow(
            contentRect: screen.frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        win.backgroundColor = color
        // screenSaver level sits above the menu bar and Dock
        win.level = .screenSaver
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        win.ignoresMouseEvents = true
        win.isReleasedWhenClosed = false
        win.makeKeyAndOrderFront(nil)
        return win
    }
}
