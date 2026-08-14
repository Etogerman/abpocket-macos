import AppKit
import ApplicationServices
import CoreGraphics
import OSLog

enum PasteActionMode: Sendable {
    case pasteOriginal
    case copyOriginal
    case pastePlainText
    case copyPlainText

    var isPaste: Bool {
        self == .pasteOriginal || self == .pastePlainText
    }

    var usesPlainText: Bool {
        self == .pastePlainText || self == .copyPlainText
    }
}

enum PasteOutcome: Equatable, Sendable {
    case pasted
    case copied
    case copiedWithoutAccessibility
    case unavailableFile
    case missingPasteTarget
    case targetActivationFailed
    case pasteEventFailed
}

enum PasteActivationDecision: Equatable, Sendable {
    case ready
    case wait
    case failed
}

struct PasteActivationPolicy: Sendable {
    let maximumAttempts: Int

    init(maximumAttempts: Int = 20) {
        self.maximumAttempts = maximumAttempts
    }

    func decision(
        frontmostProcessIdentifier: pid_t?,
        targetProcessIdentifier: pid_t,
        targetIsTerminated: Bool,
        attempt: Int
    ) -> PasteActivationDecision {
        if targetIsTerminated { return .failed }
        if frontmostProcessIdentifier == targetProcessIdentifier { return .ready }
        return attempt < maximumAttempts ? .wait : .failed
    }
}

@MainActor
final class PasteCoordinator {
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.abrikosov.Clipboard",
        category: "DirectPaste"
    )

    private let sourceResolver: SourceApplicationResolver
    private let mediaStore: MediaStore
    private let pasteboard: NSPasteboard
    private let onPasteboardWrite: () -> Void
    private let activationPolicy = PasteActivationPolicy()
    private var pendingPasteTask: Task<Void, Never>?
    var onRequestHidePanel: (() -> Void)?

    init(
        sourceResolver: SourceApplicationResolver,
        mediaStore: MediaStore,
        pasteboard: NSPasteboard = .general,
        onPasteboardWrite: @escaping () -> Void
    ) {
        self.sourceResolver = sourceResolver
        self.mediaStore = mediaStore
        self.pasteboard = pasteboard
        self.onPasteboardWrite = onPasteboardWrite
    }

    var isAccessibilityGranted: Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    func requestAccessibilityPermission() -> Bool {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    func perform(
        _ item: ClipboardItem,
        mode: PasteActionMode,
        completion: @escaping @MainActor (PasteOutcome) -> Void
    ) {
        pendingPasteTask?.cancel()

        if item.kind == .files, !item.hasAvailableFiles {
            completion(.unavailableFile)
            return
        }

        write(item, plainTextOnly: mode.usesPlainText)

        guard mode.isPaste else {
            completion(.copied)
            return
        }
        guard isAccessibilityGranted else {
            Self.logger.error("Прямая вставка недоступна: текущий процесс не авторизован в Accessibility")
            completion(.copiedWithoutAccessibility)
            return
        }
        guard let target = sourceResolver.pasteTarget() else {
            Self.logger.error("Прямая вставка недоступна: целевая программа не определена")
            completion(.missingPasteTarget)
            return
        }

        onRequestHidePanel?()
        pendingPasteTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let targetName = target.localizedName ?? "Неизвестная программа"
            Self.logger.info(
                "Запрошена вставка в \(targetName, privacy: .public), pid=\(target.processIdentifier)"
            )

            NSApp.yieldActivation(to: target)
            let activationAccepted = target.activate(
                from: NSRunningApplication.current,
                options: [.activateAllWindows]
            )
            guard activationAccepted else {
                Self.logger.error("macOS отклонила запрос активации \(targetName, privacy: .public)")
                completion(.targetActivationFailed)
                return
            }

            for attempt in 0...activationPolicy.maximumAttempts {
                guard !Task.isCancelled else { return }
                let frontmostProcessIdentifier = NSWorkspace.shared.frontmostApplication?.processIdentifier
                switch activationPolicy.decision(
                    frontmostProcessIdentifier: frontmostProcessIdentifier,
                    targetProcessIdentifier: target.processIdentifier,
                    targetIsTerminated: target.isTerminated,
                    attempt: attempt
                ) {
                case .ready:
                    try? await Task.sleep(for: .milliseconds(80))
                    guard !Task.isCancelled else { return }
                    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier else {
                        continue
                    }
                    guard Self.sendPasteShortcut() else {
                        Self.logger.error("Не удалось создать клавиатурное событие Command-V")
                        completion(.pasteEventFailed)
                        return
                    }
                    Self.logger.info("Команда Command-V отправлена в \(targetName, privacy: .public)")
                    completion(.pasted)
                    return
                case .wait:
                    try? await Task.sleep(for: .milliseconds(50))
                case .failed:
                    Self.logger.error("Целевая программа \(targetName, privacy: .public) не получила фокус")
                    completion(.targetActivationFailed)
                    return
                }
            }
        }
    }

    func performText(
        _ text: String,
        shouldPaste: Bool,
        completion: @escaping @MainActor (PasteOutcome) -> Void
    ) {
        let now = Date.now
        let item = ClipboardItem(
            id: UUID(),
            kind: .text,
            contentHash: "ocr-preview",
            plainText: text,
            rtfData: nil,
            htmlData: nil,
            mediaPath: nil,
            fileURLs: [],
            internalByteCount: 0,
            createdAt: now,
            copiedAt: now,
            sourceName: "Распознанный текст",
            sourceBundleIdentifier: nil,
            isFavorite: false,
            favoriteTitle: nil,
            editedText: nil
        )
        perform(
            item,
            mode: shouldPaste ? .pastePlainText : .copyPlainText,
            completion: completion
        )
    }

    private func write(_ item: ClipboardItem, plainTextOnly: Bool) {
        pasteboard.clearContents()

        switch item.kind {
        case .text:
            pasteboard.setString(item.effectiveText, forType: .string)
            guard !plainTextOnly, item.editedText == nil else { break }
            if let rtfData = item.rtfData {
                pasteboard.setData(rtfData, forType: .rtf)
            }
            if let htmlData = item.htmlData {
                pasteboard.setData(htmlData, forType: .html)
            }
        case .link:
            pasteboard.setString(item.effectiveText, forType: .string)
            if let url = URL(string: item.effectiveText) {
                pasteboard.writeObjects([url as NSURL])
            }
        case .image:
            if let data = mediaStore.data(for: item.mediaPath) {
                pasteboard.setData(data, forType: .png)
                if let image = NSImage(data: data), let tiffRepresentation = image.tiffRepresentation {
                    pasteboard.setData(tiffRepresentation, forType: .tiff)
                }
            }
        case .files:
            pasteboard.writeObjects(item.fileURLs as [NSURL])
        }

        onPasteboardWrite()
    }

    private static func sendPasteShortcut() -> Bool {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(9), keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(9), keyDown: false) else {
            return false
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
        return true
    }
}

struct ActionSoundChoice: Identifiable, Hashable, Sendable {
    let id: String
    let title: String

    var displayTitle: String { "\(id) · \(title)" }
}

enum ActionSoundCatalog {
    static let noneIdentifier = "none"
    static let defaultCaptureIdentifier = "C02"
    static let defaultCopyIdentifier = "C02"
    static let defaultPasteIdentifier = "P01"
    static let defaultDeleteIdentifier = noneIdentifier
    static let defaultErrorIdentifier = "ERR"

    static let utilityChoices = [
        ActionSoundChoice(id: defaultErrorIdentifier, title: "Стандартный сигнал ошибки")
    ]

    static let copyLessChoices = [
        ActionSoundChoice(id: "CL01", title: "Wood"),
        ActionSoundChoice(id: "CL02", title: "Wood Reversed"),
        ActionSoundChoice(id: "CL03", title: "Whoosh")
    ]

    static let systemChoices = [
        ActionSoundChoice(id: "M01", title: "Tink"),
        ActionSoundChoice(id: "M02", title: "Basso"),
        ActionSoundChoice(id: "M03", title: "Blow"),
        ActionSoundChoice(id: "M04", title: "Bottle"),
        ActionSoundChoice(id: "M05", title: "Frog"),
        ActionSoundChoice(id: "M06", title: "Funk"),
        ActionSoundChoice(id: "M07", title: "Glass"),
        ActionSoundChoice(id: "M08", title: "Hero"),
        ActionSoundChoice(id: "M09", title: "Morse"),
        ActionSoundChoice(id: "M10", title: "Ping"),
        ActionSoundChoice(id: "M11", title: "Pop"),
        ActionSoundChoice(id: "M12", title: "Purr"),
        ActionSoundChoice(id: "M13", title: "Sosumi"),
        ActionSoundChoice(id: "M14", title: "Submarine")
    ]

    static let lightChoices = choices(
        prefix: "C",
        titles: [
            "Лёгкий трекпад", "Чёткая мышь", "Лёгкая клавиша", "Чистый переключатель", "Сухой пластик",
            "Приглушённое дерево", "Микрометалл", "Мягкая тактильность", "Лёгкая защёлка", "Минимальная точка",
            "Бумажное касание", "Мягкая кнопка", "Стеклянная точка", "Керамический клик", "Войлочная клавиша",
            "Клавиша ноутбука", "Сухой тумблер", "Полый пластик", "Каменное касание", "Короткий хлопок",
            "Светлая отметка", "Низкая отметка", "Двойной микроклик", "Плотный микроклик", "Воздушный клик"
        ]
    )

    static let firmChoices = choices(
        prefix: "P",
        titles: [
            "Плотный трекпад", "Уверенная мышь", "Плотная клавиша", "Глубокий переключатель", "Пластиковый замок",
            "Плотное дерево", "Металлический замок", "Округлая тактильность", "Плотная защёлка", "Короткая фиксация",
            "Нажатие кнопки", "Глубокая клавиша", "Магнитный клик", "Фиксация карточки", "Керамический замок",
            "Мягкий thock", "Короткий затвор", "Плотное касание", "Низкая защёлка", "Чёткая фиксация",
            "Тяжёлая кнопка", "Компактный thock", "Двойной замок", "Округлая защёлка", "Финальный клик"
        ]
    )

    static let allChoices = utilityChoices + copyLessChoices + systemChoices + lightChoices + firmChoices
    static let selectableIdentifiers = [noneIdentifier] + allChoices.map(\.id)

    private static let copyLessResourceNames = [
        "CL01": "multimedia_max_min_interface_sound_wooden_min.mp3",
        "CL02": "multimedia_max_min_interface_sound_wooden_min_reversed.mp3",
        "CL03": "multimedia_max_min_interface_sound_whoosh_min.mp3"
    ]

    private static let systemSoundNames = Dictionary(
        uniqueKeysWithValues: zip(systemChoices.map(\.id), systemChoices.map(\.title))
    )

    static func contains(_ identifier: String) -> Bool {
        allChoices.contains { $0.id == identifier }
    }

    static func containsSelectable(_ identifier: String) -> Bool {
        identifier == noneIdentifier || contains(identifier)
    }

    static func adjacentIdentifier(to identifier: String, offset: Int) -> String {
        guard !selectableIdentifiers.isEmpty else { return noneIdentifier }
        let currentIndex = selectableIdentifiers.firstIndex(of: identifier) ?? 0
        let nextIndex = min(max(0, currentIndex + offset), selectableIdentifiers.count - 1)
        return selectableIdentifiers[nextIndex]
    }

    static func copyLessResourceName(for identifier: String) -> String? {
        copyLessResourceNames[identifier]
    }

    static func systemSoundName(for identifier: String) -> String? {
        systemSoundNames[identifier]
    }

    private static func choices(prefix: String, titles: [String]) -> [ActionSoundChoice] {
        titles.enumerated().map { index, title in
            ActionSoundChoice(id: String(format: "%@%02d", prefix, index + 1), title: title)
        }
    }
}

private struct ProceduralClickProfile: Sendable {
    let duration: Double
    let primaryFrequency: Double
    let secondaryFrequency: Double
    let primaryDecay: Double
    let secondaryDecay: Double
    let noiseAmplitude: Double
    let noiseDecay: Double
    let secondImpulseDelay: Double?
    let seed: UInt64
}

@MainActor
final class ActionSoundPlayer {
    enum Event {
        case captured
        case copied
        case pasted
        case deleted
        case failed
    }

    var isEnabled = true
    var masterVolume = 0.70
    var captureSoundIdentifier = ActionSoundCatalog.defaultCaptureIdentifier
    var copySoundIdentifier = ActionSoundCatalog.defaultCopyIdentifier
    var pasteSoundIdentifier = ActionSoundCatalog.defaultPasteIdentifier
    var deleteSoundIdentifier = ActionSoundCatalog.defaultDeleteIdentifier
    var errorSoundIdentifier = ActionSoundCatalog.defaultErrorIdentifier

    private var soundCache: [String: NSSound] = [:]
    private let failedSound = ActionSoundPlayer.bundledSound(named: "Failed")
    private var activeSound: NSSound?
    private var lastCapturedContentHash: String?
    private var lastCaptureSoundDate: Date?

    func play(_ event: Event) {
        play(event, previewIdentifier: nil, ignoringEnabled: false)
    }

    func preview(_ event: Event, identifier: String? = nil) {
        play(event, previewIdentifier: identifier, ignoringEnabled: true)
    }

    private func play(_ event: Event, previewIdentifier: String?, ignoringEnabled: Bool) {
        guard isEnabled || ignoringEnabled else { return }

        let sound: NSSound?
        let volumeMultiplier: Double
        switch event {
        case .captured:
            sound = configuredSound(for: previewIdentifier ?? captureSoundIdentifier)
            volumeMultiplier = 0.64
        case .copied:
            sound = configuredSound(for: previewIdentifier ?? copySoundIdentifier)
            volumeMultiplier = 0.64
        case .pasted:
            sound = configuredSound(for: previewIdentifier ?? pasteSoundIdentifier)
            volumeMultiplier = 0.82
        case .deleted:
            sound = configuredSound(for: previewIdentifier ?? deleteSoundIdentifier)
            volumeMultiplier = 0.72
        case .failed:
            sound = configuredSound(for: previewIdentifier ?? errorSoundIdentifier)
            volumeMultiplier = 0.58
        }

        activeSound?.stop()
        activeSound = sound
        sound?.volume = Float(min(max(masterVolume, 0), 1) * volumeMultiplier)
        sound?.play()
    }

    private func configuredSound(for identifier: String) -> NSSound? {
        guard identifier != ActionSoundCatalog.noneIdentifier else { return nil }
        if let cached = soundCache[identifier] { return cached }

        let sound: NSSound?
        switch identifier {
        case ActionSoundCatalog.defaultErrorIdentifier:
            sound = failedSound
        case "C02":
            sound = Self.bundledSound(named: "Captured")
        case "P01":
            sound = Self.bundledSound(named: "Inserted")
        default:
            guard ActionSoundCatalog.contains(identifier) else { return nil }
            if let resourceName = ActionSoundCatalog.copyLessResourceName(for: identifier) {
                sound = Self.copyLessSound(resourceName: resourceName)
            } else if let systemName = ActionSoundCatalog.systemSoundName(for: identifier) {
                sound = Self.systemSound(named: systemName)
            } else {
                sound = Self.proceduralSound(identifier: identifier)
            }
        }

        if let sound { soundCache[identifier] = sound }
        return sound
    }

    private static func bundledSound(named name: String) -> NSSound? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "aiff") else { return nil }
        return NSSound(contentsOf: url, byReference: false)
    }

    private static func copyLessSound(resourceName: String) -> NSSound? {
        guard let applicationURL = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: "net.maxbor.CopyLess"
        ) else { return nil }
        let soundURL = applicationURL
            .appendingPathComponent("Contents")
            .appendingPathComponent("Resources")
            .appendingPathComponent(resourceName)
        guard FileManager.default.fileExists(atPath: soundURL.path) else { return nil }
        return NSSound(contentsOf: soundURL, byReference: false)
    }

    private static func systemSound(named name: String) -> NSSound? {
        if let sound = NSSound(named: NSSound.Name(name)) {
            return sound
        }
        let soundURL = URL(fileURLWithPath: "/System/Library/Sounds")
            .appendingPathComponent(name)
            .appendingPathExtension("aiff")
        return NSSound(contentsOf: soundURL, byReference: false)
    }

    private static func proceduralSound(identifier: String) -> NSSound? {
        let profile = profile(for: identifier)
        let sampleRate = 48_000
        let sampleCount = max(1, Int(profile.duration * Double(sampleRate)))
        var randomState = profile.seed
        var samples = [Double]()
        samples.reserveCapacity(sampleCount)
        var peak = 0.0

        for sampleIndex in 0..<sampleCount {
            let time = Double(sampleIndex) / Double(sampleRate)
            let attack = min(1, time / 0.00065)
            let primary = 0.72 * sin(2 * .pi * profile.primaryFrequency * time) * exp(-profile.primaryDecay * time)
            let secondary = 0.28 * sin(2 * .pi * profile.secondaryFrequency * time) * exp(-profile.secondaryDecay * time)

            randomState = randomState &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let randomUnit = Double((randomState >> 40) & 0x00FF_FFFF) / Double(0x00FF_FFFF)
            let noise = (randomUnit * 2 - 1) * profile.noiseAmplitude * exp(-profile.noiseDecay * time)

            var value = attack * (primary + secondary + noise)
            if let delay = profile.secondImpulseDelay, time >= delay {
                let delayedTime = time - delay
                value += 0.22 * sin(2 * .pi * profile.secondaryFrequency * 1.12 * delayedTime) * exp(-150 * delayedTime)
            }

            samples.append(value)
            peak = max(peak, abs(value))
        }

        let normalization = peak > 0 ? 0.72 / peak : 1
        var pcm = Data(capacity: sampleCount * 2)
        for sample in samples {
            let clamped = min(max(sample * normalization, -1), 1)
            let integer = Int16(clamped * Double(Int16.max))
            pcm.appendUInt16LittleEndian(UInt16(bitPattern: integer))
        }

        var wave = Data()
        wave.appendASCII("RIFF")
        wave.appendUInt32LittleEndian(UInt32(36 + pcm.count))
        wave.appendASCII("WAVE")
        wave.appendASCII("fmt ")
        wave.appendUInt32LittleEndian(16)
        wave.appendUInt16LittleEndian(1)
        wave.appendUInt16LittleEndian(1)
        wave.appendUInt32LittleEndian(UInt32(sampleRate))
        wave.appendUInt32LittleEndian(UInt32(sampleRate * 2))
        wave.appendUInt16LittleEndian(2)
        wave.appendUInt16LittleEndian(16)
        wave.appendASCII("data")
        wave.appendUInt32LittleEndian(UInt32(pcm.count))
        wave.append(pcm)
        return NSSound(data: wave)
    }

    private static func profile(for identifier: String) -> ProceduralClickProfile {
        let isFirm = identifier.hasPrefix("P")
        let number = Int(identifier.dropFirst()) ?? 1
        let row = (number - 1) / 5
        let column = (number - 1) % 5

        let primary = isFirm
            ? 210 + Double(column * 135 + row * 38)
            : 470 + Double(column * 255 + row * 72)
        let secondaryRatio = 1.72 + Double(number % 4) * 0.19
        let duration = isFirm
            ? 0.068 + Double(number % 6) * 0.007
            : 0.040 + Double(number % 7) * 0.006

        return ProceduralClickProfile(
            duration: duration,
            primaryFrequency: primary,
            secondaryFrequency: primary * secondaryRatio,
            primaryDecay: isFirm ? 48 + Double(number % 5) * 7 : 78 + Double(number % 6) * 13,
            secondaryDecay: isFirm ? 82 + Double(number % 6) * 10 : 122 + Double(number % 5) * 18,
            noiseAmplitude: (isFirm ? 0.13 : 0.09) + Double(number % 4) * 0.012,
            noiseDecay: isFirm ? 92 + Double(number % 5) * 9 : 145 + Double(number % 6) * 13,
            secondImpulseDelay: [13, 23].contains(number) ? (isFirm ? 0.020 : 0.013) : nil,
            seed: UInt64(isFirm ? 20_000 + number : 10_000 + number)
        )
    }

    func playCapture(contentHash: String, now: Date = .now) {
        guard shouldPlayCapture(contentHash: contentHash, now: now) else { return }
        play(.captured)
    }

    func shouldPlayCapture(contentHash: String, now: Date = .now) -> Bool {
        if lastCapturedContentHash == contentHash,
           let lastCaptureSoundDate,
           now.timeIntervalSince(lastCaptureSoundDate) < 1.5 {
            self.lastCaptureSoundDate = now
            return false
        }

        lastCapturedContentHash = contentHash
        lastCaptureSoundDate = now
        return true
    }
}

private extension Data {
    mutating func appendASCII(_ string: String) {
        append(contentsOf: string.utf8)
    }

    mutating func appendUInt16LittleEndian(_ value: UInt16) {
        append(UInt8(truncatingIfNeeded: value))
        append(UInt8(truncatingIfNeeded: value >> 8))
    }

    mutating func appendUInt32LittleEndian(_ value: UInt32) {
        append(UInt8(truncatingIfNeeded: value))
        append(UInt8(truncatingIfNeeded: value >> 8))
        append(UInt8(truncatingIfNeeded: value >> 16))
        append(UInt8(truncatingIfNeeded: value >> 24))
    }
}
