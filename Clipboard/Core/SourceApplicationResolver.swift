import AppKit

@MainActor
final class SourceApplicationResolver {
    private var activationObserver: NSObjectProtocol?
    private(set) var lastExternalApplication: NSRunningApplication?
    private var rememberedPasteTarget: NSRunningApplication?

    init() {
        rememberFrontmostExternalApplication()

        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            Task { @MainActor [weak self] in
                guard application.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
                self?.lastExternalApplication = application
            }
        }
    }

    func rememberFrontmostExternalApplication() {
        guard let frontmost = NSWorkspace.shared.frontmostApplication,
              frontmost.bundleIdentifier != Bundle.main.bundleIdentifier,
              !frontmost.isTerminated else {
            return
        }
        lastExternalApplication = frontmost
    }

    func rememberPasteTarget() {
        rememberFrontmostExternalApplication()

        guard let lastExternalApplication, !lastExternalApplication.isTerminated else {
            rememberedPasteTarget = nil
            return
        }
        rememberedPasteTarget = lastExternalApplication
    }

    func currentSource() -> SourceApplication {
        let application = NSWorkspace.shared.frontmostApplication
        let externalApplication: NSRunningApplication?

        if application?.bundleIdentifier != Bundle.main.bundleIdentifier {
            externalApplication = application
        } else {
            externalApplication = lastExternalApplication
        }

        guard let externalApplication else { return .unknown }
        return SourceApplication(
            name: externalApplication.localizedName ?? "Неизвестная программа",
            bundleIdentifier: externalApplication.bundleIdentifier
        )
    }

    func pasteTarget() -> NSRunningApplication? {
        guard let rememberedPasteTarget, !rememberedPasteTarget.isTerminated else {
            self.rememberedPasteTarget = nil
            return nil
        }
        return rememberedPasteTarget
    }

    static func icon(for bundleIdentifier: String?) -> NSImage {
        guard let bundleIdentifier,
              let applicationURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
        }
        return NSWorkspace.shared.icon(forFile: applicationURL.path)
    }
}
