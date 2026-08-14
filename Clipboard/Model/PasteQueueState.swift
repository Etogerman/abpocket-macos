import Foundation

enum PasteQueueMode: String, Codable, Sendable {
    case empty
    case prepared
    case active
    case paused
    case completed
    case stopped
}

enum PasteQueueEntryStatus: String, Codable, Sendable {
    case pending
    case pasted
    case skipped
}

struct PasteQueueEntry: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let clipboardItemID: UUID
    var status: PasteQueueEntryStatus

    init(id: UUID = UUID(), clipboardItemID: UUID, status: PasteQueueEntryStatus = .pending) {
        self.id = id
        self.clipboardItemID = clipboardItemID
        self.status = status
    }
}

struct PasteQueueState: Codable, Equatable, Sendable {
    private(set) var entries: [PasteQueueEntry]
    private(set) var currentEntryID: UUID?
    private(set) var mode: PasteQueueMode

    init(itemIDs: [UUID] = []) {
        var seen: Set<UUID> = []
        entries = itemIDs.compactMap { itemID in
            guard seen.insert(itemID).inserted else { return nil }
            return PasteQueueEntry(clipboardItemID: itemID)
        }
        currentEntryID = entries.first?.id
        mode = entries.isEmpty ? .empty : .prepared
    }

    var currentEntry: PasteQueueEntry? {
        guard let currentEntryID else { return nil }
        return entries.first(where: { $0.id == currentEntryID })
    }

    var currentClipboardItemID: UUID? {
        currentEntry?.clipboardItemID
    }

    var remainingCount: Int {
        entries.count(where: { $0.status == .pending })
    }

    var pastedCount: Int {
        entries.count(where: { $0.status == .pasted })
    }

    @discardableResult
    mutating func append(clipboardItemID: UUID) -> Bool {
        guard !entries.contains(where: { $0.clipboardItemID == clipboardItemID }) else { return false }

        let entry = PasteQueueEntry(clipboardItemID: clipboardItemID)
        entries.append(entry)
        if currentEntryID == nil || mode == .completed || mode == .empty {
            currentEntryID = entry.id
        }
        if mode == .completed || mode == .empty || mode == .stopped {
            mode = .prepared
        }
        return true
    }

    @discardableResult
    mutating func remove(entryID: UUID) -> Bool {
        guard let removedIndex = entries.firstIndex(where: { $0.id == entryID }) else { return false }
        let removedCurrentEntry = currentEntryID == entryID
        entries.remove(at: removedIndex)

        guard !entries.isEmpty else {
            currentEntryID = nil
            mode = .empty
            return true
        }

        if removedCurrentEntry {
            let nextIndex = min(removedIndex, entries.count - 1)
            currentEntryID = pendingEntry(startingAt: nextIndex)?.id ?? firstPendingEntry?.id
        }
        reconcileMode()
        return true
    }

    @discardableResult
    mutating func move(from sourceIndex: Int, to destinationIndex: Int) -> Bool {
        guard entries.indices.contains(sourceIndex),
              destinationIndex >= 0,
              destinationIndex <= entries.count else { return false }

        let entry = entries.remove(at: sourceIndex)
        let adjustedDestination = sourceIndex < destinationIndex ? destinationIndex - 1 : destinationIndex
        entries.insert(entry, at: min(adjustedDestination, entries.count))
        return true
    }

    @discardableResult
    mutating func start() -> Bool {
        guard !entries.isEmpty else {
            mode = .empty
            return false
        }

        if mode == .completed || remainingCount == 0 {
            reset()
        }
        if currentEntry?.status != .pending {
            currentEntryID = firstPendingEntry?.id
        }
        guard currentEntryID != nil else {
            mode = .completed
            return false
        }
        mode = .active
        return true
    }

    mutating func pause() {
        guard mode == .active else { return }
        mode = .paused
    }

    mutating func stop() {
        guard !entries.isEmpty else {
            mode = .empty
            return
        }
        mode = .stopped
    }

    mutating func reset() {
        for index in entries.indices {
            entries[index].status = .pending
        }
        currentEntryID = entries.first?.id
        mode = entries.isEmpty ? .empty : .prepared
    }

    @discardableResult
    mutating func markCurrentPasted() -> UUID? {
        completeCurrentEntry(with: .pasted)
    }

    @discardableResult
    mutating func skipCurrent() -> UUID? {
        completeCurrentEntry(with: .skipped)
    }

    func restoredAfterLaunch() -> PasteQueueState {
        var restored = self
        if restored.mode == .active || restored.mode == .prepared {
            restored.mode = .paused
        }
        restored.reconcileMode()
        return restored
    }

    private mutating func completeCurrentEntry(with status: PasteQueueEntryStatus) -> UUID? {
        guard mode == .active,
              let currentID = currentEntryID,
              let currentIndex = entries.firstIndex(where: { $0.id == currentID }),
              entries[currentIndex].status == .pending else { return nil }

        let completedClipboardItemID = entries[currentIndex].clipboardItemID
        entries[currentIndex].status = status
        currentEntryID = pendingEntry(startingAt: currentIndex + 1)?.id ?? firstPendingEntry?.id
        if currentEntryID == nil {
            mode = .completed
        }
        return completedClipboardItemID
    }

    private var firstPendingEntry: PasteQueueEntry? {
        entries.first(where: { $0.status == .pending })
    }

    private func pendingEntry(startingAt index: Int) -> PasteQueueEntry? {
        guard index < entries.count else { return nil }
        return entries[index...].first(where: { $0.status == .pending })
    }

    private mutating func reconcileMode() {
        guard !entries.isEmpty else {
            currentEntryID = nil
            mode = .empty
            return
        }

        if remainingCount == 0 {
            currentEntryID = nil
            mode = .completed
            return
        }

        if currentEntry?.status != .pending {
            currentEntryID = firstPendingEntry?.id
        }
        if mode == .empty || mode == .completed {
            mode = .prepared
        }
    }
}
