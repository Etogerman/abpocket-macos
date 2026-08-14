import AppKit

@MainActor
final class ClipboardMonitor {
    typealias CaptureHandler = @MainActor (ClipboardPayload, SourceApplication) -> Void

    private let pasteboard: NSPasteboard
    private let decoder: ClipboardDecoder
    private let sourceResolver: SourceApplicationResolver
    private let onCapture: CaptureHandler
    private var timer: Timer?
    private var lastChangeCount: Int
    private var lastAcceptedExactHash: String?
    private var suppressedRestoreHash: String?
    private var suppressedRestoreDeadline: Date?

    init(
        pasteboard: NSPasteboard = .general,
        decoder: ClipboardDecoder = ClipboardDecoder(),
        sourceResolver: SourceApplicationResolver,
        onCapture: @escaping CaptureHandler
    ) {
        self.pasteboard = pasteboard
        self.decoder = decoder
        self.sourceResolver = sourceResolver
        self.onCapture = onCapture
        lastChangeCount = pasteboard.changeCount
        lastAcceptedExactHash = decoder.decode(pasteboard).map(ClipboardHasher.exactHash)
    }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.45, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.poll()
            }
        }
        timer.tolerance = 0.15
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func ignoreCurrentChange() {
        lastChangeCount = pasteboard.changeCount
        lastAcceptedExactHash = decoder.decode(pasteboard).map(ClipboardHasher.exactHash)
        clearSuppressedRestore()
    }

    func poll() {
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount

        if decoder.shouldIgnore(pasteboard) {
            suppressedRestoreHash = lastAcceptedExactHash
            suppressedRestoreDeadline = Date.now.addingTimeInterval(3)
            return
        }

        guard let payload = decoder.decode(pasteboard) else { return }
        let exactHash = ClipboardHasher.exactHash(payload)

        if let suppressedRestoreHash,
           let suppressedRestoreDeadline,
           Date.now <= suppressedRestoreDeadline,
           exactHash == suppressedRestoreHash {
            clearSuppressedRestore()
            return
        }

        clearSuppressedRestore()
        onCapture(payload, sourceResolver.currentSource())
        lastAcceptedExactHash = exactHash
    }

    private func clearSuppressedRestore() {
        suppressedRestoreHash = nil
        suppressedRestoreDeadline = nil
    }
}
