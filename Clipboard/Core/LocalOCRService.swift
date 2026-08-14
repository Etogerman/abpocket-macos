import Foundation
import ImageIO
import Vision

enum LocalOCRError: LocalizedError, Sendable {
    case invalidImage
    case recognitionFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidImage:
            "Не удалось прочитать изображение для распознавания текста"
        case let .recognitionFailed(message):
            "Не удалось распознать текст: \(message)"
        }
    }

    var code: String {
        switch self {
        case .invalidImage: "invalid_image"
        case .recognitionFailed: "vision_failed"
        }
    }
}

struct OCRTextRecognizer: Sendable {
    let recognize: @Sendable (URL) async throws -> String

    static let local = OCRTextRecognizer { imageURL in
        try await LocalOCRService().recognizeText(at: imageURL)
    }
}

struct LocalOCRService: Sendable {
    static let defaultRecognitionLanguages = ["ru-RU", "en-US"]

    func recognizeText(
        in imageData: Data,
        recognitionLanguages: [String] = defaultRecognitionLanguages
    ) async throws -> String {
        try await Task.detached(priority: .utility) {
            guard !imageData.isEmpty,
                  let source = CGImageSourceCreateWithData(imageData as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                throw LocalOCRError.invalidImage
            }

            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = recognitionLanguages

            do {
                try VNImageRequestHandler(cgImage: image).perform([request])
            } catch {
                throw LocalOCRError.recognitionFailed(error.localizedDescription)
            }

            return (request.results ?? [])
                .compactMap { observation -> (text: String, top: CGFloat, left: CGFloat)? in
                    guard let candidate = observation.topCandidates(1).first else { return nil }
                    return (candidate.string, observation.boundingBox.maxY, observation.boundingBox.minX)
                }
                .sorted { lhs, rhs in
                    if abs(lhs.top - rhs.top) > 0.015 {
                        return lhs.top > rhs.top
                    }
                    return lhs.left < rhs.left
                }
                .map(\.text)
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }.value
    }

    func recognizeText(
        at imageURL: URL,
        recognitionLanguages: [String] = defaultRecognitionLanguages
    ) async throws -> String {
        let imageData: Data
        do {
            imageData = try await Task.detached(priority: .utility) {
                try Data(contentsOf: imageURL, options: .mappedIfSafe)
            }.value
        } catch {
            throw LocalOCRError.invalidImage
        }
        return try await recognizeText(in: imageData, recognitionLanguages: recognitionLanguages)
    }
}
