import Foundation
import PDFKit
import UniformTypeIdentifiers
import Vision

enum DocumentFileError: LocalizedError {
    case tooLarge
    var errorDescription: String? { AppLocalization.string("document.error.tooLarge") }
}

enum DocumentFileStore {
    static let maximumFileSize = 25 * 1_024 * 1_024

    static func directoryURL(fileManager: FileManager = .default) throws -> URL {
        let base = try fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let directory = base.appendingPathComponent("EmploymentDocuments", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
        return directory
    }

    static func store(_ data: Data, preferredExtension: String, fileManager: FileManager = .default) throws -> (fileName: String, size: Int64) {
        guard data.count <= maximumFileSize else { throw DocumentFileError.tooLarge }
        let cleanExtension = preferredExtension.lowercased().filter { $0.isLetter || $0.isNumber }
        let fileName = UUID().uuidString + (cleanExtension.isEmpty ? "" : ".\(cleanExtension)")
        let url = try directoryURL(fileManager: fileManager).appendingPathComponent(fileName)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return (fileName, Int64(data.count))
    }

    static func url(for fileName: String, fileManager: FileManager = .default) throws -> URL {
        let safeName = URL(fileURLWithPath: fileName).lastPathComponent
        guard safeName == fileName, !safeName.isEmpty else { throw CocoaError(.fileReadInvalidFileName) }
        return try directoryURL(fileManager: fileManager).appendingPathComponent(safeName)
    }

    static func remove(_ fileName: String, fileManager: FileManager = .default) throws {
        let fileURL = try url(for: fileName, fileManager: fileManager)
        if fileManager.fileExists(atPath: fileURL.path) { try fileManager.removeItem(at: fileURL) }
    }
}

enum DeviceOCRService {
    static func recognizeText(at url: URL) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["ja-JP", "zh-Hans", "zh-Hant", "ko-KR", "en-US"]

        if url.pathExtension.lowercased() == "pdf" {
            guard let document = PDFDocument(url: url), let page = document.page(at: 0) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let image = page.thumbnail(of: CGSize(width: 2_000, height: 2_000), for: .mediaBox)
            guard let cgImage = image.cgImage else { throw CocoaError(.fileReadCorruptFile) }
            try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
        } else {
            try VNImageRequestHandler(url: url, options: [:]).perform([request])
        }

        return (request.results ?? [])
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
    }
}

extension DeviceOCRService {
    /// Recognises text in an image and returns it one visual row per line: pieces of text side by
    /// side (a date cell and a time cell in a schedule table) are joined left to right, so a row
    /// reads like "12/5 (金) 18:00-22:00" instead of the cells arriving in separate lines.
    static func recognizeRows(in imageData: Data) throws -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["ja-JP", "zh-Hans", "zh-Hant", "ko-KR", "en-US"]
        try VNImageRequestHandler(data: imageData, options: [:]).perform([request])
        let pieces = (request.results ?? []).compactMap { observation -> OCRPiece? in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            return OCRPiece(text: text, box: observation.boundingBox)
        }
        return OCRRowGrouper.rows(pieces)
    }
}

struct OCRPiece: Equatable, Sendable {
    let text: String
    /// Vision's normalised box: origin at the bottom left, 0...1.
    let box: CGRect
}

enum OCRRowGrouper {
    /// Groups pieces whose vertical centres are within half a line height of each other.
    static func rows(_ pieces: [OCRPiece]) -> [String] {
        let sorted = pieces.sorted { $0.box.midY > $1.box.midY }
        var rows: [[OCRPiece]] = []
        for piece in sorted {
            if let last = rows.last?.last,
               abs(last.box.midY - piece.box.midY) < max(last.box.height, piece.box.height) * 0.5 {
                rows[rows.count - 1].append(piece)
            } else {
                rows.append([piece])
            }
        }
        return rows.map { row in row.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ") }
    }
}

