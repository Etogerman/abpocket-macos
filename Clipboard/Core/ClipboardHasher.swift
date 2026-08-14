import CryptoKit
import Foundation

enum ClipboardHasher {
    static func hash(_ payload: ClipboardPayload) -> String {
        digest(payload, includesTextFormatting: false)
    }

    static func exactHash(_ payload: ClipboardPayload) -> String {
        digest(payload, includesTextFormatting: true)
    }

    private static func digest(
        _ payload: ClipboardPayload,
        includesTextFormatting: Bool
    ) -> String {
        var data = Data(payload.kind.rawValue.utf8)
        data.append(0)

        switch payload {
        case let .text(plain, rtf, html):
            data.append(Data(plain.utf8))
            if includesTextFormatting, let rtf {
                data.append(1)
                data.append(rtf)
            }
            if includesTextFormatting, let html {
                data.append(2)
                data.append(html)
            }
        case let .link(url):
            data.append(Data(url.absoluteString.utf8))
        case let .image(imageData):
            data.append(imageData)
        case let .files(urls):
            for url in urls {
                data.append(Data(url.standardizedFileURL.absoluteString.utf8))
                data.append(0)
            }
        }

        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
