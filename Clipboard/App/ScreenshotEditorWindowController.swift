import AppKit
import SwiftUI

@MainActor
final class ScreenshotEditorWindowController: NSWindowController, NSWindowDelegate {
    init(model: AppModel, item: ClipboardItem, image: NSImage) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Редактор скриншота"
        window.titleVisibility = .visible
        window.minSize = NSSize(width: 1040, height: 560)
        window.isReleasedWhenClosed = false
        window.center()

        super.init(window: window)
        window.delegate = self
        window.contentView = NSHostingView(
            rootView: ScreenshotEditorView(
                sourceImage: image,
                sourceTitle: item.sourceName,
                onCopy: { [weak model] data in
                    model?.commitEditedImage(data, original: item, shouldPaste: false)
                },
                onPaste: { [weak model] data in
                    model?.commitEditedImage(data, original: item, shouldPaste: true)
                },
                onClose: { [weak self] in
                    self?.close()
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
        showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
