import AppKit
import SwiftUI

@MainActor
final class ClipboardPanelController: NSObject, NSWindowDelegate {
    static let windowStyleMask: NSWindow.StyleMask = [
        .titled,
        .closable,
        .miniaturizable,
        .resizable,
        .fullSizeContentView,
        .nonactivatingPanel
    ]

    private let model: AppModel
    private let panel: ClipboardPanel
    private weak var visualEffectView: NSVisualEffectView?
    private var keyboardMonitor: Any?

    var isVisible: Bool { panel.isVisible && !panel.isMiniaturized }

    init(model: AppModel) {
        self.model = model
        panel = ClipboardPanel(
            contentRect: NSRect(x: 0, y: 0, width: 1_024, height: 560),
            styleMask: Self.windowStyleMask,
            backing: .buffered,
            defer: false
        )
        super.init()
        configurePanel()
        installKeyboardMonitor()
    }

    func show() {
        model.rememberCurrentPasteTarget()
        positionPanelIfNeeded()
        if panel.isMiniaturized {
            panel.deminiaturize(nil)
        }
        panel.makeKeyAndOrderFront(nil)
        model.requestSearchFocus()
    }

    func hide() {
        panel.orderOut(nil)
    }

    func setTransparencyEnabled(_ isEnabled: Bool) {
        panel.isOpaque = !isEnabled
        panel.backgroundColor = isEnabled ? .clear : .windowBackgroundColor
        visualEffectView?.material = isEnabled ? .hudWindow : .windowBackground
        visualEffectView?.blendingMode = isEnabled ? .behindWindow : .withinWindow
        visualEffectView?.layer?.backgroundColor = isEnabled
            ? NSColor.clear.cgColor
            : NSColor.windowBackgroundColor.cgColor
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hide()
        return false
    }

    private func configurePanel() {
        panel.delegate = self
        panel.title = "ABPocket"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = true
        panel.animationBehavior = .utilityWindow
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.contentMinSize = NSSize(width: 720, height: 480)

        let visualEffectView = NSVisualEffectView()
        visualEffectView.material = .hudWindow
        visualEffectView.blendingMode = .behindWindow
        visualEffectView.state = .active
        visualEffectView.wantsLayer = true
        visualEffectView.layer?.cornerRadius = 16
        visualEffectView.layer?.masksToBounds = true
        self.visualEffectView = visualEffectView

        let hostingView = NSHostingView(rootView: HistoryPanelView(model: model))
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        visualEffectView.addSubview(hostingView)
        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: visualEffectView.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: visualEffectView.trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: visualEffectView.topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: visualEffectView.bottomAnchor)
        ])
        panel.contentView = visualEffectView
        setTransparencyEnabled(model.windowTransparencyEnabled)

        panel.setFrameAutosaveName("ClipboardPanelFrame")
    }

    private func positionPanelIfNeeded() {
        guard UserDefaults.standard.object(forKey: "NSWindow Frame ClipboardPanelFrame") == nil else { return }
        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) ?? NSScreen.main
        guard let visibleFrame = screen?.visibleFrame else { return }

        let currentSize = panel.frame.size
        let width = min(max(currentSize.width, 720), visibleFrame.width - 32)
        let height = min(max(currentSize.height, 480), visibleFrame.height - 32)
        let origin = NSPoint(
            x: visibleFrame.midX - width / 2,
            y: visibleFrame.minY + 16
        )
        panel.setFrame(NSRect(origin: origin, size: NSSize(width: width, height: height)), display: false)
    }

    private func installKeyboardMonitor() {
        keyboardMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self,
                  self.panel.isVisible,
                  event.window === self.panel else {
                return event
            }

            if !self.isTextEntryActive,
               event.modifierFlags.contains(.command),
               event.charactersIgnoringModifiers == "z" {
                self.model.undoLastDeletion()
                return nil
            }

            switch event.keyCode {
            case 53:
                guard !self.isTextEntryActive else { return event }
                self.model.handleEscape()
                return nil
            case 123:
                guard !self.isTextEntryActive else { return event }
                self.model.moveSelection(horizontal: -1)
                return nil
            case 124:
                guard !self.isTextEntryActive else { return event }
                self.model.moveSelection(horizontal: 1)
                return nil
            case 125:
                guard !self.isTextEntryActive else { return event }
                self.model.moveSelection(vertical: 1)
                return nil
            case 126:
                guard !self.isTextEntryActive else { return event }
                self.model.moveSelection(vertical: -1)
                return nil
            case 36, 76:
                guard !self.isTextEntryActive else { return event }
                self.model.performSelected(modifiers: event.modifierFlags)
                return nil
            case 49:
                guard ClipboardPanelKeyboardRouting.shouldOpenPreview(
                    keyCode: event.keyCode,
                    modifierFlags: event.modifierFlags,
                    isTextEntryActive: self.isTextEntryActive
                ), let selectedItem = self.model.selectedItem else {
                    return event
                }
                self.model.showPreview(selectedItem)
                return nil
            default:
                return event
            }
        }
    }

    private var isTextEntryActive: Bool {
        panel.firstResponder is NSTextView || panel.firstResponder is NSTextField
    }
}

enum ClipboardPanelKeyboardRouting {
    private static let previewBlockingModifiers: NSEvent.ModifierFlags = [
        .command,
        .control,
        .option,
        .shift,
        .function
    ]

    static func shouldOpenPreview(
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        isTextEntryActive: Bool
    ) -> Bool {
        guard keyCode == 49, !isTextEntryActive else { return false }
        let effectiveModifiers = modifierFlags.intersection(.deviceIndependentFlagsMask)
        return effectiveModifiers.intersection(previewBlockingModifiers).isEmpty
    }
}

private final class ClipboardPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
