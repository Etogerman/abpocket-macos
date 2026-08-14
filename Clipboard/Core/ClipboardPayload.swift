import Foundation

enum ClipboardPayload: Sendable {
    case text(plain: String, rtf: Data?, html: Data?)
    case link(URL)
    case image(Data)
    case files([URL])

    var kind: ClipboardItemKind {
        switch self {
        case .text: .text
        case .link: .link
        case .image: .image
        case .files: .files
        }
    }

    var plainText: String {
        switch self {
        case let .text(plain, _, _): plain
        case let .link(url): url.absoluteString
        case .image: ""
        case let .files(urls): urls.map(\.lastPathComponent).joined(separator: "\n")
        }
    }

    var rtfData: Data? {
        guard case let .text(_, rtf, _) = self else { return nil }
        return rtf
    }

    var htmlData: Data? {
        guard case let .text(_, _, html) = self else { return nil }
        return html
    }

    var imageData: Data? {
        guard case let .image(data) = self else { return nil }
        return data
    }

    var fileURLs: [URL] {
        guard case let .files(urls) = self else { return [] }
        return urls
    }
}
