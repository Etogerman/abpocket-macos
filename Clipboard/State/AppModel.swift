import AppKit
import Observation
import ServiceManagement

enum ClipboardPeriod: String, CaseIterable, Identifiable, Sendable {
    case all
    case today
    case yesterday
    case sevenDays
    case thirtyDays
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "Всё время"
        case .today: "Сегодня"
        case .yesterday: "Вчера"
        case .sevenDays: "Последние 7 дней"
        case .thirtyDays: "Последние 30 дней"
        case .custom: "Диапазон"
        }
    }
}

enum ClipboardSort: String, CaseIterable, Identifiable, Sendable {
    case newest
    case oldest
    case kind
    case source

    var id: String { rawValue }

    var title: String {
        switch self {
        case .newest: "Сначала новые"
        case .oldest: "Сначала старые"
        case .kind: "По типу данных"
        case .source: "По программе"
        }
    }

    var shortTitle: String {
        switch self {
        case .newest: "Новые"
        case .oldest: "Старые"
        case .kind: "По типу"
        case .source: "По программе"
        }
    }
}

enum AppearancePreference: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "Системная"
        case .light: "Светлая"
        case .dark: "Тёмная"
        }
    }
}

enum HistoryLayout: String, CaseIterable, Identifiable, Sendable {
    case grid
    case list

    var id: String { rawValue }

    var title: String {
        switch self {
        case .grid: "Сетка"
        case .list: "Список"
        }
    }

    var symbolName: String {
        switch self {
        case .grid: "square.grid.2x2"
        case .list: "list.bullet"
        }
    }

    func selectionOffset(horizontal: Int, vertical: Int) -> Int {
        switch self {
        case .grid:
            horizontal + (vertical * 2)
        case .list:
            vertical
        }
    }
}

struct ClipboardSourceSummary: Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var bundleIdentifier: String?
    var count: Int
}

struct ClipboardItemGroup: Identifiable, Sendable {
    var id: String
    var title: String
    var items: [ClipboardItem]
}

@MainActor
@Observable
final class AppModel {
    private let repository: ClipboardRepository
    let mediaStore: MediaStore
    let sourceResolver: SourceApplicationResolver
    private let defaults: UserDefaults
    private let soundPlayer = ActionSoundPlayer()
    private var monitor: ClipboardMonitor?
    private(set) var pasteCoordinator: PasteCoordinator!
    private var ocrCoordinator: OCRProcessingCoordinator!

    var allItems: [ClipboardItem] = []
    var searchText = "" {
        didSet { normalizeSelection() }
    }
    var selectedKind: ClipboardItemKind? {
        didSet { normalizeSelection() }
    }
    var favoritesOnly = false {
        didSet { normalizeSelection() }
    }
    var selectedSourceIdentifier: String? {
        didSet { normalizeSelection() }
    }
    var period: ClipboardPeriod = .all {
        didSet { normalizeSelection() }
    }
    var sort: ClipboardSort = .newest {
        didSet { normalizeSelection() }
    }
    var customStartDate = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now
    var customEndDate = Date.now
    var selectedItemID: UUID?
    var previewedItem: ClipboardItem?
    var toastMessage: String?
    var errorMessage: String?
    var focusRequestID = UUID()
    var storageStatistics = StorageStatistics.empty
    var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding) }
    }
    var appearance: AppearancePreference {
        didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) }
    }
    var windowTransparencyEnabled: Bool {
        didSet {
            defaults.set(windowTransparencyEnabled, forKey: Keys.windowTransparencyEnabled)
            onWindowTransparencyChanged?(windowTransparencyEnabled)
        }
    }
    var historyLayout: HistoryLayout {
        didSet { defaults.set(historyLayout.rawValue, forKey: Keys.historyLayout) }
    }
    var ocrEnabled: Bool {
        didSet { handleOCRPreferenceChange() }
    }
    var soundFeedbackEnabled: Bool {
        didSet {
            defaults.set(soundFeedbackEnabled, forKey: Keys.soundFeedbackEnabled)
            soundPlayer.isEnabled = soundFeedbackEnabled
        }
    }
    var soundFeedbackVolume: Double {
        didSet {
            defaults.set(soundFeedbackVolume, forKey: Keys.soundFeedbackVolume)
            soundPlayer.masterVolume = soundFeedbackVolume
        }
    }
    var captureSoundIdentifier = ActionSoundCatalog.defaultCaptureIdentifier {
        didSet {
            defaults.set(captureSoundIdentifier, forKey: Keys.captureSoundIdentifier)
            soundPlayer.captureSoundIdentifier = captureSoundIdentifier
        }
    }
    var copySoundIdentifier = ActionSoundCatalog.defaultCopyIdentifier {
        didSet {
            defaults.set(copySoundIdentifier, forKey: Keys.copySoundIdentifier)
            soundPlayer.copySoundIdentifier = copySoundIdentifier
        }
    }
    var pasteSoundIdentifier = ActionSoundCatalog.defaultPasteIdentifier {
        didSet {
            defaults.set(pasteSoundIdentifier, forKey: Keys.pasteSoundIdentifier)
            soundPlayer.pasteSoundIdentifier = pasteSoundIdentifier
        }
    }
    var deleteSoundIdentifier = ActionSoundCatalog.defaultDeleteIdentifier {
        didSet {
            defaults.set(deleteSoundIdentifier, forKey: Keys.deleteSoundIdentifier)
            soundPlayer.deleteSoundIdentifier = deleteSoundIdentifier
        }
    }
    var errorSoundIdentifier = ActionSoundCatalog.defaultErrorIdentifier {
        didSet {
            defaults.set(errorSoundIdentifier, forKey: Keys.errorSoundIdentifier)
            soundPlayer.errorSoundIdentifier = errorSoundIdentifier
        }
    }
    var onRequestHidePanel: (() -> Void)? {
        didSet { pasteCoordinator?.onRequestHidePanel = onRequestHidePanel }
    }
    var onWindowTransparencyChanged: ((Bool) -> Void)?
    var onRequestEditImage: ((ClipboardItem) -> Void)?
    var onRequestPreview: ((ClipboardItem) -> Void)?
    var onRequestClosePreview: (() -> Void)?

    private var lastDeletedItem: ClipboardItem?

    init(
        repository: ClipboardRepository,
        mediaStore: MediaStore,
        sourceResolver: SourceApplicationResolver,
        defaults: UserDefaults = .standard,
        ocrRecognizer: OCRTextRecognizer = .local
    ) {
        self.repository = repository
        self.mediaStore = mediaStore
        self.sourceResolver = sourceResolver
        self.defaults = defaults
        hasCompletedOnboarding = defaults.bool(forKey: Keys.hasCompletedOnboarding)
        appearance = AppearancePreference(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .system
        windowTransparencyEnabled = defaults.object(forKey: Keys.windowTransparencyEnabled) as? Bool ?? false
        historyLayout = HistoryLayout(rawValue: defaults.string(forKey: Keys.historyLayout) ?? "") ?? .list
        ocrEnabled = defaults.object(forKey: Keys.ocrEnabled) as? Bool ?? true
        soundFeedbackEnabled = defaults.object(forKey: Keys.soundFeedbackEnabled) as? Bool ?? true
        soundFeedbackVolume = defaults.object(forKey: Keys.soundFeedbackVolume) as? Double ?? 0.70
        let savedCopySound = defaults.string(forKey: Keys.copySoundIdentifier) ?? ActionSoundCatalog.defaultCopyIdentifier
        copySoundIdentifier = ActionSoundCatalog.containsSelectable(savedCopySound)
            ? savedCopySound
            : ActionSoundCatalog.defaultCopyIdentifier
        let savedCaptureSound = defaults.string(forKey: Keys.captureSoundIdentifier) ?? savedCopySound
        captureSoundIdentifier = ActionSoundCatalog.containsSelectable(savedCaptureSound)
            ? savedCaptureSound
            : ActionSoundCatalog.defaultCaptureIdentifier
        let savedPasteSound = defaults.string(forKey: Keys.pasteSoundIdentifier) ?? ActionSoundCatalog.defaultPasteIdentifier
        pasteSoundIdentifier = ActionSoundCatalog.containsSelectable(savedPasteSound)
            ? savedPasteSound
            : ActionSoundCatalog.defaultPasteIdentifier
        let savedDeleteSound = defaults.string(forKey: Keys.deleteSoundIdentifier) ?? ActionSoundCatalog.defaultDeleteIdentifier
        deleteSoundIdentifier = ActionSoundCatalog.containsSelectable(savedDeleteSound)
            ? savedDeleteSound
            : ActionSoundCatalog.defaultDeleteIdentifier
        let savedErrorSound = defaults.string(forKey: Keys.errorSoundIdentifier) ?? ActionSoundCatalog.defaultErrorIdentifier
        errorSoundIdentifier = ActionSoundCatalog.containsSelectable(savedErrorSound)
            ? savedErrorSound
            : ActionSoundCatalog.defaultErrorIdentifier
        soundPlayer.isEnabled = soundFeedbackEnabled
        soundPlayer.masterVolume = soundFeedbackVolume
        soundPlayer.captureSoundIdentifier = captureSoundIdentifier
        soundPlayer.copySoundIdentifier = copySoundIdentifier
        soundPlayer.pasteSoundIdentifier = pasteSoundIdentifier
        soundPlayer.deleteSoundIdentifier = deleteSoundIdentifier
        soundPlayer.errorSoundIdentifier = errorSoundIdentifier

        ocrCoordinator = OCRProcessingCoordinator(recognizer: ocrRecognizer) { [weak self] event in
            self?.handleOCREvent(event)
        }
        ocrCoordinator.setEnabled(ocrEnabled)

        pasteCoordinator = PasteCoordinator(
            sourceResolver: sourceResolver,
            mediaStore: mediaStore,
            onPasteboardWrite: { [weak self] in self?.monitor?.ignoreCurrentChange() }
        )
        refresh()
    }

    var visibleItems: [ClipboardItem] {
        let calendar = Calendar.current
        let now = Date.now

        let filtered = allItems.filter { item in
            if favoritesOnly, !item.isFavorite { return false }
            if let selectedKind, item.kind != selectedKind { return false }
            if let selectedSourceIdentifier,
               sourceIdentifier(for: item) != selectedSourceIdentifier { return false }
            if !searchText.isEmpty,
               !item.searchableText.localizedCaseInsensitiveContains(searchText) { return false }

            switch period {
            case .all:
                return true
            case .today:
                return calendar.isDateInToday(item.copiedAt)
            case .yesterday:
                return calendar.isDateInYesterday(item.copiedAt)
            case .sevenDays:
                return item.copiedAt >= calendar.date(byAdding: .day, value: -7, to: now) ?? .distantPast
            case .thirtyDays:
                return item.copiedAt >= calendar.date(byAdding: .day, value: -30, to: now) ?? .distantPast
            case .custom:
                let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: customEndDate)) ?? customEndDate
                return item.copiedAt >= calendar.startOfDay(for: customStartDate) && item.copiedAt < end
            }
        }

        return filtered.sorted { lhs, rhs in
            switch sort {
            case .newest:
                lhs.copiedAt > rhs.copiedAt
            case .oldest:
                lhs.copiedAt < rhs.copiedAt
            case .kind:
                lhs.kind.sortOrder == rhs.kind.sortOrder
                    ? lhs.copiedAt > rhs.copiedAt
                    : lhs.kind.sortOrder < rhs.kind.sortOrder
            case .source:
                lhs.sourceName.localizedCaseInsensitiveCompare(rhs.sourceName) == .orderedSame
                    ? lhs.copiedAt > rhs.copiedAt
                    : lhs.sourceName.localizedCaseInsensitiveCompare(rhs.sourceName) == .orderedAscending
            }
        }
    }

    var groups: [ClipboardItemGroup] {
        var result: [ClipboardItemGroup] = []
        for item in visibleItems {
            let descriptor = groupDescriptor(for: item)
            if let index = result.firstIndex(where: { $0.id == descriptor.id }) {
                result[index].items.append(item)
            } else {
                result.append(ClipboardItemGroup(id: descriptor.id, title: descriptor.title, items: [item]))
            }
        }
        return result
    }

    var sources: [ClipboardSourceSummary] {
        var values: [String: ClipboardSourceSummary] = [:]
        for item in allItems {
            let identifier = sourceIdentifier(for: item)
            values[identifier, default: ClipboardSourceSummary(
                id: identifier,
                name: item.sourceName,
                bundleIdentifier: item.sourceBundleIdentifier,
                count: 0
            )].count += 1
        }
        return values.values.sorted {
            $0.count == $1.count
                ? $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                : $0.count > $1.count
        }
    }

    var selectedItem: ClipboardItem? {
        guard let selectedItemID else { return visibleItems.first }
        return visibleItems.first(where: { $0.id == selectedItemID }) ?? visibleItems.first
    }

    var activeConditionCount: Int {
        var count = 0
        if !searchText.isEmpty { count += 1 }
        if favoritesOnly { count += 1 }
        if selectedKind != nil { count += 1 }
        if selectedSourceIdentifier != nil { count += 1 }
        if period != .all { count += 1 }
        return count
    }

    var isAccessibilityGranted: Bool {
        pasteCoordinator.isAccessibilityGranted
    }

    var isLaunchAtLoginEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    var pendingOCRItemCount: Int {
        allItems.count(where: { $0.ocrStatus == .pending || $0.ocrStatus == .processing })
    }

    var isOCRProcessing: Bool {
        allItems.contains(where: { $0.ocrStatus == .processing })
    }

    func start() {
        guard monitor == nil else { return }
        ocrCoordinator.setEnabled(ocrEnabled)
        if ocrEnabled {
            resumeInterruptedOCRJobs()
        } else {
            disablePendingOCRJobs()
        }
        let monitor = ClipboardMonitor(sourceResolver: sourceResolver) { [weak self] payload, source in
            self?.capture(payload, source: source)
        }
        self.monitor = monitor
        monitor.start()
    }

    func stop() {
        monitor?.stop()
        monitor = nil
        ocrCoordinator.stop()
    }

    func requestSearchFocus() {
        focusRequestID = UUID()
    }

    func rememberCurrentPasteTarget() {
        sourceResolver.rememberPasteTarget()
    }

    func showPreview(_ item: ClipboardItem) {
        selectedItemID = item.id
        previewedItem = item
        onRequestPreview?(item)
    }

    func closePreview() {
        previewedItem = nil
        onRequestClosePreview?()
    }

    func refresh() {
        do {
            allItems = try repository.loadAll()
            if let previewedItem,
               let refreshedPreview = allItems.first(where: { $0.id == previewedItem.id }) {
                self.previewedItem = refreshedPreview
            }
            storageStatistics = try repository.statistics(mediaBytes: mediaStore.totalBytes())
            normalizeSelection()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func toggleKind(_ kind: ClipboardItemKind) {
        selectedKind = selectedKind == kind ? nil : kind
    }

    func toggleSource(_ identifier: String) {
        selectedSourceIdentifier = selectedSourceIdentifier == identifier ? nil : identifier
    }

    func showAllHistory() {
        favoritesOnly = false
        selectedKind = nil
        selectedSourceIdentifier = nil
    }

    func showFavorites() {
        favoritesOnly.toggle()
    }

    func resetFilters() {
        searchText = ""
        favoritesOnly = false
        selectedKind = nil
        selectedSourceIdentifier = nil
        period = .all
    }

    func handleEscape() {
        if activeConditionCount > 0 {
            resetFilters()
        } else {
            hidePanel()
        }
    }

    func hidePanel() {
        onRequestHidePanel?()
    }

    func moveSelection(horizontal: Int = 0, vertical: Int = 0) {
        let items = visibleItems
        guard !items.isEmpty else { return }
        let currentIndex = selectedItemID.flatMap { id in items.firstIndex(where: { $0.id == id }) } ?? 0
        let offset = historyLayout.selectionOffset(horizontal: horizontal, vertical: vertical)
        guard offset != 0 else { return }
        let nextIndex = min(max(0, currentIndex + offset), items.count - 1)
        selectedItemID = items[nextIndex].id
    }

    func performSelected(modifiers: NSEvent.ModifierFlags = []) {
        guard let selectedItem else { return }
        perform(selectedItem, modifiers: modifiers)
    }

    func previewSound(_ event: ActionSoundPlayer.Event, identifier: String? = nil) {
        soundPlayer.preview(event, identifier: identifier)
    }

    func perform(_ item: ClipboardItem, modifiers: NSEvent.ModifierFlags = []) {
        selectedItemID = item.id
        let option = modifiers.contains(.option)
        let shift = modifiers.contains(.shift)
        let mode: PasteActionMode
        switch (option, shift) {
        case (false, false): mode = .pasteOriginal
        case (true, false): mode = .copyOriginal
        case (false, true): mode = .pastePlainText
        case (true, true): mode = .copyPlainText
        }

        pasteCoordinator.perform(item, mode: mode) { [weak self] outcome in
            self?.handlePasteOutcome(outcome)
        }
    }

    func copyOCRText(from item: ClipboardItem) {
        performOCRText(from: item, shouldPaste: false)
    }

    func pasteOCRText(from item: ClipboardItem) {
        performOCRText(from: item, shouldPaste: true)
    }

    func recognizeOCRAgain(_ item: ClipboardItem) {
        guard item.kind == .image else { return }

        if !ocrEnabled {
            ocrEnabled = true
        }

        do {
            try repository.updateOCR(
                id: item.id,
                text: nil,
                status: .pending,
                updatedAt: nil
            )
            try reloadItem(id: item.id)
            guard let updatedItem = allItems.first(where: { $0.id == item.id }) else { return }
            enqueueOCR(for: updatedItem)
            showToast("Распознавание запущено")
        } catch ClipboardRepositoryError.itemNotFound {
            showToast("Изображение уже удалено")
            soundPlayer.play(.failed)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func performOCRText(from item: ClipboardItem, shouldPaste: Bool) {
        let currentItem = allItems.first(where: { $0.id == item.id }) ?? item
        guard currentItem.hasRecognizedText,
              let recognizedText = currentItem.ocrText else {
            showToast("На изображении нет распознанного текста")
            soundPlayer.play(.failed)
            return
        }

        pasteCoordinator.performText(recognizedText, shouldPaste: shouldPaste) { [weak self] outcome in
            self?.handlePasteOutcome(outcome)
        }
    }

    private func handlePasteOutcome(_ outcome: PasteOutcome) {
        switch outcome {
        case .pasted:
            toastMessage = nil
            soundPlayer.play(.pasted)
        case .copied:
            showToast("Скопировано")
            soundPlayer.play(.copied)
        case .copiedWithoutAccessibility:
            showToast("Скопировано. Текущая сборка не имеет «Универсального доступа»")
            soundPlayer.play(.failed)
        case .unavailableFile:
            showToast("Исходный файл недоступен")
            soundPlayer.play(.failed)
        case .missingPasteTarget:
            showToast("Скопировано. Не удалось определить программу для вставки")
            soundPlayer.play(.failed)
        case .targetActivationFailed:
            showToast("Скопировано. Не удалось вернуть фокус в программу для вставки")
            soundPlayer.play(.failed)
        case .pasteEventFailed:
            showToast("Скопировано. Не удалось отправить команду вставки")
            soundPlayer.play(.failed)
        }
    }

    func toggleFavorite(_ item: ClipboardItem) {
        do {
            try repository.updateMetadata(
                id: item.id,
                isFavorite: !item.isFavorite,
                title: item.favoriteTitle,
                editedText: item.editedText
            )
            refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func saveItemEdits(
        _ item: ClipboardItem,
        title: String,
        editedText: String,
        isFavorite: Bool
    ) {
        do {
            let normalizedEditedText: String?
            if item.kind == .text {
                normalizedEditedText = editedText == item.plainText ? nil : editedText
            } else {
                normalizedEditedText = item.editedText
            }

            try repository.updateMetadata(
                id: item.id,
                isFavorite: isFavorite,
                title: title.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
                editedText: normalizedEditedText
            )
            closePreview()
            refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func delete(_ item: ClipboardItem) {
        do {
            lastDeletedItem = try repository.delete(id: item.id)
            refresh()
            showToast("Удалено · ⌘Z — отменить")
            if lastDeletedItem != nil {
                soundPlayer.play(.deleted)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func undoLastDeletion() {
        guard let lastDeletedItem else { return }
        do {
            _ = try repository.upsert(lastDeletedItem)
            self.lastDeletedItem = nil
            refresh()
            showToast("Удаление отменено")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func clearHistory(keepingFavorites: Bool) {
        do {
            let removed = try repository.clear(keepingFavorites: keepingFavorites)
            for item in removed {
                mediaStore.delete(relativePath: item.mediaPath)
            }
            refresh()
            if !removed.isEmpty {
                soundPlayer.play(.deleted)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func revealInFinder(_ item: ClipboardItem) {
        guard item.kind == .files, item.hasAvailableFiles else { return }
        NSWorkspace.shared.activateFileViewerSelecting(item.fileURLs)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func requestAccessibilityPermission() {
        _ = pasteCoordinator.requestAccessibilityPermission()
    }

    func editImage(_ item: ClipboardItem) {
        guard item.kind == .image,
              mediaStore.data(for: item.mediaPath) != nil else {
            showToast("Исходное изображение недоступно")
            soundPlayer.play(.failed)
            return
        }

        closePreview()
        onRequestHidePanel?()
        onRequestEditImage?(item)
    }

    func commitEditedImage(
        _ data: Data,
        original: ClipboardItem,
        shouldPaste: Bool
    ) {
        let payload = ClipboardPayload.image(data)
        let contentHash = ClipboardHasher.hash(payload)

        do {
            let mediaPath = try mediaStore.storeImage(data, contentHash: contentHash)
            let now = Date.now
            let item = ClipboardItem(
                id: UUID(),
                kind: .image,
                contentHash: contentHash,
                plainText: "",
                rtfData: nil,
                htmlData: nil,
                mediaPath: mediaPath,
                fileURLs: [],
                internalByteCount: Int64(data.count),
                createdAt: now,
                copiedAt: now,
                sourceName: "ABPocket",
                sourceBundleIdentifier: Bundle.main.bundleIdentifier,
                isFavorite: false,
                favoriteTitle: nil,
                editedText: nil,
                ocrStatus: ocrEnabled ? .pending : .disabled
            )
            let saved = try repository.upsert(item)
            refresh()
            selectedItemID = saved.id
            if saved.ocrStatus == .pending {
                enqueueOCR(for: saved)
            }
            pasteCoordinator.perform(
                saved,
                mode: shouldPaste ? .pasteOriginal : .copyOriginal
            ) { [weak self] outcome in
                self?.handlePasteOutcome(outcome)
            }
        } catch {
            errorMessage = "Не удалось сохранить отредактированное изображение: \(error.localizedDescription)"
            soundPlayer.play(.failed)
        }
    }

    func capture(_ payload: ClipboardPayload, source: SourceApplication) {
        let contentHash = ClipboardHasher.hash(payload)
        do {
            let mediaPath = try payload.imageData.map { try mediaStore.storeImage($0, contentHash: contentHash) }
            let now = Date.now
            let initialOCRStatus: ClipboardOCRStatus = switch payload.kind {
            case .image: ocrEnabled ? .pending : .disabled
            case .text, .link, .files: .notApplicable
            }
            let item = ClipboardItem(
                id: UUID(),
                kind: payload.kind,
                contentHash: contentHash,
                plainText: payload.plainText,
                rtfData: payload.rtfData,
                htmlData: payload.htmlData,
                mediaPath: mediaPath,
                fileURLs: payload.fileURLs,
                internalByteCount: Int64(payload.imageData?.count ?? 0),
                createdAt: now,
                copiedAt: now,
                sourceName: source.name,
                sourceBundleIdentifier: source.bundleIdentifier,
                isFavorite: false,
                favoriteTitle: nil,
                editedText: nil,
                ocrStatus: initialOCRStatus
            )
            var saved = try repository.upsert(item)
            if saved.kind == .image,
               ocrEnabled,
               saved.ocrStatus != .ready,
               saved.ocrStatus != .pending,
               saved.ocrStatus != .processing {
                try repository.updateOCR(
                    id: saved.id,
                    text: nil,
                    status: .pending,
                    updatedAt: nil
                )
                saved.ocrText = nil
                saved.ocrStatus = .pending
                saved.ocrUpdatedAt = nil
                saved.ocrErrorCode = nil
            }
            refresh()
            selectedItemID = saved.id
            soundPlayer.playCapture(contentHash: contentHash, now: now)
            if saved.kind == .image, ocrEnabled, saved.ocrStatus != .ready {
                enqueueOCR(for: saved)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handleOCRPreferenceChange() {
        defaults.set(ocrEnabled, forKey: Keys.ocrEnabled)
        guard ocrCoordinator != nil else { return }

        ocrCoordinator.setEnabled(ocrEnabled)
        if ocrEnabled {
            resumeInterruptedOCRJobs()
        } else {
            disablePendingOCRJobs()
        }
    }

    private func resumeInterruptedOCRJobs() {
        guard ocrEnabled else { return }

        do {
            let interruptedItems = allItems.filter {
                $0.kind == .image && $0.ocrStatus == .processing
            }
            for item in interruptedItems {
                try repository.updateOCR(
                    id: item.id,
                    text: nil,
                    status: .pending,
                    updatedAt: nil
                )
            }
            if !interruptedItems.isEmpty {
                refresh()
            }

            for item in allItems where item.kind == .image && item.ocrStatus == .pending {
                enqueueOCR(for: item)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func disablePendingOCRJobs() {
        do {
            let pendingItems = allItems.filter {
                $0.kind == .image && ($0.ocrStatus == .pending || $0.ocrStatus == .processing)
            }
            for item in pendingItems {
                try repository.updateOCR(
                    id: item.id,
                    text: nil,
                    status: .disabled,
                    updatedAt: .now
                )
            }
            if !pendingItems.isEmpty {
                refresh()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func enqueueOCR(for item: ClipboardItem) {
        guard let imageURL = mediaStore.url(for: item.mediaPath),
              FileManager.default.fileExists(atPath: imageURL.path) else {
            do {
                try repository.updateOCR(
                    id: item.id,
                    text: nil,
                    status: .failed,
                    updatedAt: .now,
                    errorCode: "missing_media"
                )
                try reloadItem(id: item.id)
            } catch ClipboardRepositoryError.itemNotFound {
                return
            } catch {
                errorMessage = error.localizedDescription
            }
            return
        }

        ocrCoordinator.enqueue(itemID: item.id, imageURL: imageURL)
    }

    private func handleOCREvent(_ event: OCRProcessingEvent) {
        do {
            let itemID: UUID
            switch event {
            case let .processing(id):
                itemID = id
                try repository.updateOCR(
                    id: id,
                    text: nil,
                    status: .processing,
                    updatedAt: .now
                )
            case let .ready(id, text):
                itemID = id
                try repository.updateOCR(
                    id: id,
                    text: text,
                    status: .ready,
                    updatedAt: .now
                )
            case let .failed(id, errorCode):
                itemID = id
                try repository.updateOCR(
                    id: id,
                    text: nil,
                    status: .failed,
                    updatedAt: .now,
                    errorCode: errorCode
                )
            }
            try reloadItem(id: itemID)
        } catch ClipboardRepositoryError.itemNotFound {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func reloadItem(id: UUID) throws {
        guard let updatedItem = try repository.load(id: id) else { return }
        if let index = allItems.firstIndex(where: { $0.id == id }) {
            allItems[index] = updatedItem
        } else {
            allItems.append(updatedItem)
            allItems.sort { $0.copiedAt > $1.copiedAt }
        }
        if previewedItem?.id == id {
            previewedItem = updatedItem
        }
        normalizeSelection()
    }

    private func normalizeSelection() {
        let items = visibleItems
        if let selectedItemID, items.contains(where: { $0.id == selectedItemID }) { return }
        selectedItemID = items.first?.id
    }

    private func sourceIdentifier(for item: ClipboardItem) -> String {
        item.sourceBundleIdentifier ?? "name:\(item.sourceName)"
    }

    private func groupDescriptor(for item: ClipboardItem) -> (id: String, title: String) {
        switch sort {
        case .kind:
            return ("kind:\(item.kind.rawValue)", item.kind.singularTitle.uppercased())
        case .source:
            return ("source:\(sourceIdentifier(for: item))", item.sourceName.uppercased())
        case .newest, .oldest:
            let calendar = Calendar.current
            if calendar.isDateInToday(item.copiedAt) { return ("date:today", "СЕГОДНЯ") }
            if calendar.isDateInYesterday(item.copiedAt) { return ("date:yesterday", "ВЧЕРА") }
            let start = calendar.startOfDay(for: item.copiedAt)
            return ("date:\(start.timeIntervalSince1970)", item.copiedAt.formatted(.dateTime.day().month(.wide)).uppercased())
        }
    }

    private func showToast(_ message: String) {
        toastMessage = message
        let expected = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
            guard self?.toastMessage == expected else { return }
            self?.toastMessage = nil
        }
    }

    private enum Keys {
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
        static let appearance = "appearance"
        static let windowTransparencyEnabled = "windowTransparencyEnabled"
        static let historyLayout = "historyLayout"
        static let ocrEnabled = "ocrEnabled"
        static let soundFeedbackEnabled = "soundFeedbackEnabled"
        static let soundFeedbackVolume = "soundFeedbackVolume"
        static let captureSoundIdentifier = "captureSoundIdentifier"
        static let copySoundIdentifier = "copySoundIdentifier"
        static let pasteSoundIdentifier = "pasteSoundIdentifier"
        static let deleteSoundIdentifier = "deleteSoundIdentifier"
        static let errorSoundIdentifier = "errorSoundIdentifier"
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
