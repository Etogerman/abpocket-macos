import AppKit
import Foundation

@MainActor
struct ClipboardDecoder {
    static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    private static let ignoredMetadataTypes: Set<NSPasteboard.PasteboardType> = [
        concealedType,
        transientType
    ]

    func shouldIgnore(_ pasteboard: NSPasteboard = .general) -> Bool {
        let availableTypes = Set(pasteboard.types ?? [])
        return !availableTypes.isDisjoint(with: Self.ignoredMetadataTypes)
    }

    func decode(_ pasteboard: NSPasteboard = .general) -> ClipboardPayload? {
        guard !shouldIgnore(pasteboard) else { return nil }

        if let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty {
            return .files(urls)
        }

        if let pngData = pasteboard.data(forType: .png) {
            return .image(pngData)
        }

        if let tiffData = pasteboard.data(forType: .tiff),
           let image = NSImage(data: tiffData),
           let pngData = image.pngData {
            return .image(pngData)
        }

        guard let plainText = pasteboard.string(forType: .string), !plainText.isEmpty else {
            return nil
        }

        let trimmed = plainText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            return .link(url)
        }

        return .text(
            plain: plainText,
            rtf: pasteboard.data(forType: .rtf),
            html: pasteboard.data(forType: .html)
        )
    }
}

private extension NSImage {
    var pngData: Data? {
        guard let tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffRepresentation) else {
            return nil
        }
        return bitmap.representation(using: .png, properties: [:])
    }
}
