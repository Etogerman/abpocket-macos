import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
final class QuickPreviewCloseCoordinator {
    var requestID = UUID()

    func requestClose() {
        requestID = UUID()
    }
}

@MainActor
final class QuickPreviewWindowController: NSWindowController, NSWindowDelegate {
    static let windowStyleMask: NSWindow.StyleMask = [
        .titled,
        .closable,
        .miniaturizable,
        .resizable
    ]

    let itemID: UUID

    private let closeCoordinator: QuickPreviewCloseCoordinator
    private let onDidClose: (UUID) -> Void
    private var allowsImmediateClose = false

    init(
        model: AppModel,
        item: ClipboardItem,
        onDidClose: @escaping (UUID) -> Void
    ) {
        itemID = item.id
        closeCoordinator = QuickPreviewCloseCoordinator()
        self.onDidClose = onDidClose

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 620),
            styleMask: Self.windowStyleMask,
            backing: .buffered,
            defer: false
        )
        window.title = item.displayTitle
        window.titleVisibility = .visible
        window.minSize = NSSize(width: 560, height: 420)
        window.isReleasedWhenClosed = false
        window.center()

        super.init(window: window)
        window.delegate = self
        window.contentView = NSHostingView(
            rootView: QuickPreviewView(
                model: model,
                item: item,
                closeCoordinator: closeCoordinator,
                onRequestClose: { [weak self] in
                    self?.closeImmediately()
                }
            )
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) не поддерживается")
    }

    func show() {
        guard let window else { return }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func closeImmediately() {
        allowsImmediateClose = true
        close()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !allowsImmediateClose else { return true }
        closeCoordinator.requestClose()
        return false
    }

    func windowWillClose(_ notification: Notification) {
        onDidClose(itemID)
    }
}
