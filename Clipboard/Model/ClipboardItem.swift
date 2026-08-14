import Foundation

enum ClipboardItemKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case text
    case link
    case image
    case files

    var id: String { rawValue }

    var title: String {
        switch self {
        case .text: "Текст"
        case .link: "Ссылки"
        case .image: "Изображения"
        case .files: "Файлы"
        }
    }

    var singularTitle: String {
        switch self {
        case .text: "Текст"
        case .link: "Ссылка"
        case .image: "Изображение"
        case .files: "Файл"
        }
    }

    var symbolName: String {
        switch self {
        case .text: "textformat"
        case .link: "link"
        case .image: "photo"
        case .files: "doc"
        }
    }

    var sortOrder: Int {
        switch self {
        case .text: 0
        case .link: 1
        case .image: 2
        case .files: 3
        }
    }
}

enum ClipboardOCRStatus: String, Codable, CaseIterable, Sendable {
    case notApplicable = "not_applicable"
    case pending
    case processing
    case ready
    case failed
    case disabled
}

struct ClipboardItem: Identifiable, Hashable, Sendable {
    var id: UUID
    var kind: ClipboardItemKind
    var contentHash: String
    var plainText: String
    var rtfData: Data?
    var htmlData: Data?
    var mediaPath: String?
    var fileURLs: [URL]
    var internalByteCount: Int64
    var createdAt: Date
    var copiedAt: Date
    var sourceName: String
    var sourceBundleIdentifier: String?
    var isFavorite: Bool
    var favoriteTitle: String?
    var editedText: String?
    var ocrText: String? = nil
    var ocrStatus: ClipboardOCRStatus = .notApplicable
    var ocrUpdatedAt: Date? = nil
    var ocrErrorCode: String? = nil

    var effectiveText: String {
        let edited = editedText?.trimmingCharacters(in: .whitespacesAndNewlines)
        return edited?.isEmpty == false ? edited! : plainText
    }

    var displayTitle: String {
        if let favoriteTitle = favoriteTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
           !favoriteTitle.isEmpty {
            return favoriteTitle
        }

        switch kind {
        case .text:
            return firstMeaningfulLine(in: effectiveText) ?? "Текст"
        case .link:
            guard let url = URL(string: effectiveText) else { return effectiveText }
            return url.host(percentEncoded: false) ?? effectiveText
        case .image:
            return "Изображение"
        case .files:
            guard let first = fileURLs.first else { return "Файл" }
            if fileURLs.count == 1 { return first.lastPathComponent }
            return "\(first.lastPathComponent) и ещё \(fileURLs.count - 1)"
        }
    }

    var previewText: String {
        switch kind {
        case .text:
            let lines = effectiveText
                .split(whereSeparator: { $0.isNewline })
                .dropFirst()
                .joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return lines.isEmpty ? effectiveText : lines
        case .link:
            return effectiveText
        case .image:
            return "Сохранено локально"
        case .files:
            return fileURLs.first?.deletingLastPathComponent().path(percentEncoded: false) ?? ""
        }
    }

    var searchableText: String {
        let searchableOCRText = ocrStatus == .ready ? ocrText : nil
        return [effectiveText, favoriteTitle, searchableOCRText, sourceName, fileURLs.map(\.lastPathComponent).joined(separator: " ")]
            .compactMap { $0 }
            .joined(separator: " ")
    }

    var hasRecognizedText: Bool {
        guard kind == .image,
              ocrStatus == .ready,
              let ocrText else { return false }
        return !ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var hasAvailableFiles: Bool {
        guard kind == .files, !fileURLs.isEmpty else { return kind != .files }
        return fileURLs.allSatisfy { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func firstMeaningfulLine(in text: String) -> String? {
        text.split(whereSeparator: { $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty })
            .map { String($0.prefix(100)) }
    }
}

struct SourceApplication: Hashable, Sendable {
    let name: String
    let bundleIdentifier: String?

    static let unknown = SourceApplication(name: "Неизвестная программа", bundleIdentifier: nil)
}

struct StorageStatistics: Equatable, Sendable {
    var itemCount: Int
    var totalBytes: Int64
    var oldestItemDate: Date?

    static let empty = StorageStatistics(itemCount: 0, totalBytes: 0, oldestItemDate: nil)
}
