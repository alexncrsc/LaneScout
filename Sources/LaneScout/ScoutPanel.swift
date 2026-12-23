import AppKit
import SwiftUI

/// Fereastră obișnuită, deasupra celorlalte, care nu ia focusul de la joc.
final class ScoutPanel: NSPanel {
    init(rootView: some View) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 320, height: 200),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .screenSaver // peste joc și peste celelalte ferestre
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true

        let host = NSHostingView(rootView: rootView.fixedSize().onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] in
            self?.fit($0)
        })
        host.sizingOptions = []
        contentView = host

        if !setFrameUsingName("ScoutPanelTop"), let screen = NSScreen.main?.visibleFrame {
            setFrameTopLeftPoint(NSPoint(x: screen.maxX - 328, y: screen.maxY - 8))
        }
        setFrameAutosaveName("ScoutPanelTop")
    }

    /// Readuce fereastra în colțul din dreapta sus.
    func moveToTop() {
        guard let area = (NSScreen.main ?? screen)?.visibleFrame else { return }
        setFrameTopLeftPoint(NSPoint(x: area.maxX - frame.width - 8, y: area.maxY - 8))
    }

    override var canBecomeKey: Bool { false }

    /// Păstrează colțul din stânga sus când se schimbă înălțimea.
    private func fit(_ size: CGSize) {
        guard size.width > 0, size.height > 0, size != frame.size else { return }
        setFrame(NSRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height), display: true)
        invalidateShadow()
    }
}
