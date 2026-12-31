import Foundation
import PDFKit
import CryptoKit
import Vision
import ImageIO

enum ContentExtractor {
    static let supportedKinds: Set<FileKind> = [.markdown, .text, .pdf, .document, .image]
    static let maxFileBytes: Int64 = 60_000_000
    static let maxCharacters = 300_000
    static let maxPDFPages = 200
    static let version = 2

    static func candidates(from allIDs: [String], nodes: [String: IndexItem]) -> [IndexItem] {
        SpotlightIndexer.candidates(from: allIDs, nodes: nodes).filter { item in
            guard !item.isDirectory, !item.isPackage, supports(item) else { return false }
            if item.kind == .image && isCameraPhoto(name: item.name, url: item.url) { return false }
            return true
        }
    }

    static func supports(_ item: IndexItem) -> Bool {
        supportedKinds.contains(item.kind) && item.sizeBytes <= maxFileBytes
    }

    /// Camera-roll photos are not useful OCR targets: their EXIF/TIFF metadata
    /// identifies them and OCR tends to produce noise. Screenshots have no
    /// camera Make/Model/lens/exposure fields and stay eligible.
    static func isCameraPhoto(name: String, url: URL? = nil) -> Bool {
        if name.range(of: #"^L\d+"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return true
        }
        guard let url,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? NSDictionary else {
            return false
        }
        if let tiff = properties[kCGImagePropertyTIFFDictionary] as? NSDictionary,
           let make = tiff[kCGImagePropertyTIFFMake] as? String, !make.trimmingCharacters(in: .whitespaces).isEmpty {
            return true
        }
        if let tiff = properties[kCGImagePropertyTIFFDictionary] as? NSDictionary,
           let model = tiff[kCGImagePropertyTIFFModel] as? String, !model.trimmingCharacters(in: .whitespaces).isEmpty {
            return true
        }
        if let gps = properties[kCGImagePropertyGPSDictionary] as? NSDictionary, gps.count > 0 {
            return true
        }
        if let exif = properties[kCGImagePropertyExifDictionary] as? NSDictionary {
            let cameraFields: [CFString] = [
                kCGImagePropertyExifLensModel,
                kCGImagePropertyExifFNumber,
                kCGImagePropertyExifExposureTime,
                kCGImagePropertyExifFocalLenIn35mmFilm,
                kCGImagePropertyExifISOSpeedRatings,
                kCGImagePropertyExifDateTimeOriginal
            ]
            if cameraFields.contains(where: { exif[$0] != nil }) { return true }
        }
        return false
    }

    /// Extracts text only. Images use local macOS Vision OCR (no cloud image
    /// upload); scanned PDFs are not OCRed yet and return nil when no text layer exists.
    static func extract(url: URL, kind: FileKind) throws -> String? {
        let text: String?
        switch kind {
        case .markdown, .text, .code:
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            text = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .utf16)
        case .pdf:
            text = extractPDF(url: url)
        case .document:
            text = extractWithTextutil(url: url)
        case .image:
            text = extractImageOCR(url: url)
        default:
            text = nil
        }
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(maxCharacters))
    }

    private static func extractPDF(url: URL) -> String? {
        guard let document = PDFDocument(url: url) else { return nil }
        var parts: [String] = []
        var count = 0
        let pages = min(document.pageCount, maxPDFPages)
        for index in 0..<pages {
            guard let pageText = document.page(at: index)?.string else { continue }
            let trimmed = pageText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            parts.append(trimmed)
            count += trimmed.count + 2
            if count >= maxCharacters { break }
        }
        return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
    }

    private static func extractWithTextutil(url: URL) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/textutil")
        process.arguments = ["-convert", "txt", "-stdout", url.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    /// Local, free OCR for screenshot/photo text. The original image never
    /// leaves the Mac; only the recognized text can reach the text-embedding API.
    private static func extractImageOCR(url: URL) -> String? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 3000
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}

struct ContentChunk: Sendable {
    let index: Int
    let text: String
    let hash: String
}

enum ContentChunker {
    static let targetCharacters = 700
    static let overlapCharacters = 80
    static let breakCharacters = Set("。！？；.!?;\n ".map { $0 })

    static func chunks(from raw: String) -> [ContentChunk] {
        let text = normalize(raw)
        guard !text.isEmpty else { return [] }
        let characters = Array(text)
        var pieces: [String] = []
        var start = 0

        while start < characters.count {
            let hardEnd = min(start + targetCharacters, characters.count)
            var end = hardEnd
            if hardEnd < characters.count {
                let lowerBound = max(start + targetCharacters / 2, start + 1)
                var probe = hardEnd - 1
                while probe >= lowerBound {
                    if breakCharacters.contains(characters[probe]) {
                        end = probe + 1
                        break
                    }
                    probe -= 1
                }
            }
            let piece = String(characters[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !piece.isEmpty { pieces.append(piece) }
            if end >= characters.count { break }
            start = max(end - overlapCharacters, start + 1)
        }

        return pieces.enumerated().map { index, piece in
            ContentChunk(index: index, text: piece, hash: Hashing.sha256(piece))
        }
    }

    static func normalize(_ raw: String) -> String {
        let unified = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var output: [String] = []
        var blankRun = 0
        for line in unified.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                blankRun += 1
                if blankRun <= 2 && !output.isEmpty { output.append("") }
            } else {
                blankRun = 0
                output.append(trimmed)
            }
        }
        return output.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum Hashing {
    static func sha256(_ string: String) -> String {
        let digest = SHA256.hash(data: Data(string.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func sha256(fileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let data = try handle.read(upToCount: 1_048_576) ?? Data()
            if data.isEmpty { break }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
