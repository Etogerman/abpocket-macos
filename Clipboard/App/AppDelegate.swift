import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model: AppModel
    private var panelController: ClipboardPanelController?
    private var quickPreviewController: QuickPreviewWindowController?
    private var screenshotEditorController: ScreenshotEditorWindowController?
    private var hotKeyController: GlobalHotKeyController?

    override init() {
        do {
            let baseURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appending(path: Bundle.main.bundleIdentifier ?? "com.abrikosov.Clipboard", directoryHint: .isDirectory)
            let repository = try ClipboardRepository(applicationSupportURL: baseURL)
            let mediaStore = try MediaStore(applicationSupportURL: baseURL)
            let sourceResolver = SourceApplicationResolver()
            model = AppModel(
                repository: repository,
                mediaStore: mediaStore,
                sourceResolver: sourceResolver
            )
        } catch {
            fatalError("Не удалось запустить ABPocket: \(error.localizedDescription)")
        }
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)

        let panelController = ClipboardPanelController(model: model)
        self.panelController = panelController
        model.onRequestHidePanel = { [weak panelController] in
            panelController?.hide()
        }
        model.onWindowTransparencyChanged = { [weak panelController] isEnabled in
            panelController?.setTransparencyEnabled(isEnabled)
        }
        model.onRequestEditImage = { [weak self] item in
            self?.showScreenshotEditor(for: item)
        }
        model.onRequestPreview = { [weak self] item in
            self?.showQuickPreview(for: item)
        }
        model.onRequestClosePreview = { [weak self] in
            self?.closeQuickPreview()
        }

        let hotKeyController = GlobalHotKeyController { [weak self] in
            self?.togglePanel()
        }
        hotKeyController.registerDefaultShortcut()
        self.hotKeyController = hotKeyController

        model.start()
        panelController.show()
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeyController?.unregister()
        model.stop()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panelController?.show()
        return true
    }

    private func togglePanel() {
        guard let panelController else { return }
        panelController.isVisible ? panelController.hide() : panelController.show()
    }

    private func showQuickPreview(for item: ClipboardItem) {
        if let quickPreviewController,
           quickPreviewController.itemID == item.id {
            quickPreviewController.show()
            return
        }

        let previousController = quickPreviewController
        quickPreviewController = nil
        previousController?.closeImmediately()

        let controller = QuickPreviewWindowController(
            model: model,
            item: item,
            onDidClose: { [weak self] closedItemID in
                guard let self else { return }
                if self.quickPreviewController?.itemID == closedItemID {
                    self.quickPreviewController = nil
                }
                if self.model.previewedItem?.id == closedItemID {
                    self.model.previewedItem = nil
                }
            }
        )
        quickPreviewController = controller
        controller.show()
    }

    private func closeQuickPreview() {
        let controller = quickPreviewController
        quickPreviewController = nil
        controller?.closeImmediately()
        if model.previewedItem != nil {
            model.previewedItem = nil
        }
    }

    private func showScreenshotEditor(for item: ClipboardItem) {
        guard let data = model.mediaStore.data(for: item.mediaPath),
              let image = NSImage(data: data) else {
            model.errorMessage = "Не удалось открыть исходное изображение"
            return
        }

        screenshotEditorController?.close()
        let controller = ScreenshotEditorWindowController(
            model: model,
            item: item,
            image: image
        )
        screenshotEditorController = controller
        controller.show()
    }
}
