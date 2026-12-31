import Foundation
import Vision
import UIKit
import ImageIO

nonisolated struct OCRResult: Sendable, Equatable {
    var fullText: String
    var urls: [String]
    var emails: [String]
    var barcodePayloads: [String]
    var confidence: Float
}

nonisolated enum OCRServiceError: Error, LocalizedError, Sendable {
    case invalidImage
    case recognitionFailed
    case cancelled

    var errorDescription: String? {
        switch self {
        case .invalidImage: return "Could not create an image for OCR."
        case .recognitionFailed: return "Text recognition failed."
        case .cancelled: return "OCR was cancelled."
        }
    }
}

protocol OCRService: Sendable {
    func recognize(from imageData: Data) async throws -> OCRResult
}

nonisolated struct VisionOCRService: OCRService {
    private let log = SiftLogger.ocr

    func recognize(from imageData: Data) async throws -> OCRResult {
        try await Task.detached(priority: .userInitiated) {
            try Self.performRecognition(imageData: imageData)
        }.value
    }

    private static func performRecognition(imageData: Data) throws -> OCRResult {
        guard let cgImage = makeCGImage(from: imageData) else {
            throw OCRServiceError.invalidImage
        }

        let textRequest = VNRecognizeTextRequest()
        textRequest.recognitionLevel = .accurate
        textRequest.usesLanguageCorrection = true
        textRequest.recognitionLanguages = ["en-US"]

        let barcodeRequest = VNDetectBarcodesRequest()
        barcodeRequest.symbologies = [.qr, .aztec, .dataMatrix, .pdf417]

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([textRequest])
        } catch {
            SiftLogger.ocr.error("Text recognition failed", error: error)
            throw OCRServiceError.recognitionFailed
        }

        // Barcodes are a bonus: a detector failure (e.g. in the Simulator) must not discard recognized text.
        do {
            try handler.perform([barcodeRequest])
        } catch {
            SiftLogger.ocr.error("Barcode detection failed; continuing with text only", error: error)
        }

        let observations = textRequest.results ?? []
        var lines: [String] = []
        var confidenceSum: Float = 0
        var confidenceCount: Int = 0

        for observation in observations {
            guard let candidate = observation.topCandidates(1).first else { continue }
            lines.append(candidate.string)
            confidenceSum += candidate.confidence
            confidenceCount += 1
        }

        let fullText = lines.joined(separator: "\n")
        let averageConfidence = confidenceCount > 0 ? confidenceSum / Float(confidenceCount) : 0

        var urls = extractURLs(from: fullText)
        var emails = extractEmails(from: fullText)
        var barcodes: [String] = []

        for barcode in barcodeRequest.results ?? [] {
            guard let payload = barcode.payloadStringValue, !payload.isEmpty else { continue }
            barcodes.append(payload)
            if let normalized = URLNormalizer.normalize(payload) {
                urls.append(normalized)
            } else if payload.contains("@") {
                emails.append(payload.lowercased())
            }
        }

        urls = Array(Set(urls)).sorted()
        emails = Array(Set(emails.map { $0.lowercased() })).sorted()
        barcodes = Array(Set(barcodes)).sorted()

        SiftLogger.ocr.info("OCR completed with \(lines.count) lines")

        return OCRResult(
            fullText: fullText,
            urls: urls,
            emails: emails,
            barcodePayloads: barcodes,
            confidence: averageConfidence
        )
    }

    private static func makeCGImage(from data: Data) -> CGImage? {
        if let image = UIImage(data: data)?.cgImage {
            return image
        }
        if let source = CGImageSourceCreateWithData(data as CFData, nil) {
            return CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
        return nil
    }

    private static func extractURLs(from text: String) -> [String] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        var results: [String] = []
        detector.enumerateMatches(in: text, options: [], range: range) { match, _, _ in
            guard let match, let url = match.url else { return }
            if let normalized = URLNormalizer.normalize(url) {
                results.append(normalized)
            } else {
                results.append(url.absoluteString)
            }
        }
        return results
    }

    private static func extractEmails(from text: String) -> [String] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        var results: [String] = []
        detector.enumerateMatches(in: text, options: [], range: range) { match, _, _ in
            guard let match, let url = match.url, url.scheme?.lowercased() == "mailto" else { return }
            if let email = url.absoluteString.replacingOccurrences(of: "mailto:", with: "").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                _ = email
            }
            let address = url.absoluteString.replacingOccurrences(of: "mailto:", with: "")
            if !address.isEmpty {
                results.append(address)
            }
        }

        // Fallback regex for plain emails without mailto:
        let pattern = #"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
            regex.enumerateMatches(in: text, options: [], range: range) { match, _, _ in
                guard let match, let swiftRange = Range(match.range, in: text) else { return }
                results.append(String(text[swiftRange]))
            }
        }
        return results
    }
}
