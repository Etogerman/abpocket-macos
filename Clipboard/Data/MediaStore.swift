import Foundation

@MainActor
final class MediaStore {
    let rootURL: URL

    init(applicationSupportURL: URL) throws {
        rootURL = applicationSupportURL.appending(path: "Media", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
    }

    func storeImage(_ data: Data, contentHash: String) throws -> String {
        let filename = "\(contentHash).png"
        let destination = rootURL.appending(path: filename)
        if !FileManager.default.fileExists(atPath: destination.path) {
            try data.write(to: destination, options: .atomic)
        }
        return filename
    }

    func data(for relativePath: String?) -> Data? {
        guard let relativePath else { return nil }
        return try? Data(contentsOf: rootURL.appending(path: relativePath))
    }

    func url(for relativePath: String?) -> URL? {
        guard let relativePath else { return nil }
        return rootURL.appending(path: relativePath)
    }

    func delete(relativePath: String?) {
        guard let relativePath else { return }
        try? FileManager.default.removeItem(at: rootURL.appending(path: relativePath))
    }

    func totalBytes() -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey])
            total += Int64(values?.fileSize ?? 0)
        }
        return total
    }
}
