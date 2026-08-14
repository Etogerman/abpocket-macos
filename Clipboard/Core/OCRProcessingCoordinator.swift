import Foundation

enum OCRProcessingEvent: Equatable, Sendable {
    case processing(itemID: UUID)
    case ready(itemID: UUID, text: String)
    case failed(itemID: UUID, errorCode: String)
}

@MainActor
final class OCRProcessingCoordinator {
    struct Job: Equatable, Sendable {
        let itemID: UUID
        let imageURL: URL
    }

    private let recognizer: OCRTextRecognizer
    private let maximumAttempts: Int
    private let retryDelay: Duration
    private let onEvent: @MainActor (OCRProcessingEvent) -> Void

    private var jobs: [Job] = []
    private var scheduledItemIDs: Set<UUID> = []
    private var activeItemID: UUID?
    private var workerTask: Task<Void, Never>?
    private var generation = 0
    private(set) var isEnabled = false

    init(
        recognizer: OCRTextRecognizer = .local,
        maximumAttempts: Int = 3,
        retryDelay: Duration = .milliseconds(150),
        onEvent: @escaping @MainActor (OCRProcessingEvent) -> Void
    ) {
        self.recognizer = recognizer
        self.maximumAttempts = max(1, maximumAttempts)
        self.retryDelay = retryDelay
        self.onEvent = onEvent
    }

    var pendingCount: Int {
        jobs.count + (activeItemID == nil ? 0 : 1)
    }

    func setEnabled(_ enabled: Bool) {
        if isEnabled == enabled {
            if enabled { startWorkerIfNeeded() }
            return
        }

        isEnabled = enabled
        generation &+= 1
        workerTask?.cancel()
        workerTask = nil
        activeItemID = nil

        if enabled {
            startWorkerIfNeeded()
        } else {
            jobs.removeAll()
            scheduledItemIDs.removeAll()
        }
    }

    func enqueue(itemID: UUID, imageURL: URL) {
        guard isEnabled, scheduledItemIDs.insert(itemID).inserted else { return }
        jobs.append(Job(itemID: itemID, imageURL: imageURL))
        startWorkerIfNeeded()
    }

    func stop() {
        isEnabled = false
        generation &+= 1
        workerTask?.cancel()
        workerTask = nil
        jobs.removeAll()
        scheduledItemIDs.removeAll()
        activeItemID = nil
    }

    private func startWorkerIfNeeded() {
        guard isEnabled, workerTask == nil, !jobs.isEmpty else { return }
        let currentGeneration = generation
        workerTask = Task { @MainActor [weak self] in
            await self?.runWorker(generation: currentGeneration)
        }
    }

    private func runWorker(generation workerGeneration: Int) async {
        defer {
            if generation == workerGeneration {
                workerTask = nil
                activeItemID = nil
                startWorkerIfNeeded()
            }
        }

        while isEnabled,
              generation == workerGeneration,
              !Task.isCancelled,
              !jobs.isEmpty {
            let job = jobs.removeFirst()
            activeItemID = job.itemID
            onEvent(.processing(itemID: job.itemID))

            let outcome = await recognize(job: job)
            guard isEnabled,
                  generation == workerGeneration,
                  !Task.isCancelled else { return }

            switch outcome {
            case let .success(text):
                onEvent(.ready(itemID: job.itemID, text: text))
            case let .failure(errorCode):
                onEvent(.failed(itemID: job.itemID, errorCode: errorCode))
            }

            scheduledItemIDs.remove(job.itemID)
            activeItemID = nil
        }
    }

    private func recognize(job: Job) async -> RecognitionOutcome {
        var lastErrorCode = "recognition_failed"

        for attempt in 1...maximumAttempts {
            do {
                return .success(try await recognizer.recognize(job.imageURL))
            } catch {
                lastErrorCode = errorCode(for: error)
                guard attempt < maximumAttempts, !Task.isCancelled else { break }
                try? await Task.sleep(for: retryDelay)
            }
        }

        return .failure(errorCode: lastErrorCode)
    }

    private func errorCode(for error: Error) -> String {
        (error as? LocalOCRError)?.code ?? "recognition_failed"
    }

    private enum RecognitionOutcome {
        case success(String)
        case failure(errorCode: String)
    }
}
