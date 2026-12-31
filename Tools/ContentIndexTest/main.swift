import Foundation
import AppKit

let fileManager = FileManager.default
let relBase = "__IndexCenterContentTest__-\(getpid())"
let root = LocationID.downloads.rootURL.appendingPathComponent(relBase, isDirectory: true)
let databasePath = root.appendingPathComponent("content.sqlite").path
let model = "mock/embedding"

func fail(_ message: String) -> Never {
    try? fileManager.removeItem(at: root)
    print("CONTENT TEST FAILED: \(message)")
    exit(1)
}

func makeItem(url: URL, id: String, kind: FileKind) -> IndexItem {
    let values = try? fileManager.attributesOfItem(atPath: url.path)
    return IndexItem(
        id: id,
        location: .downloads,
        relPath: id.replacingOccurrences(of: "downloads::", with: ""),
        name: url.lastPathComponent,
        kind: kind,
        isDirectory: false,
        isPackage: false,
        isCondensed: false,
        isProtected: false,
        sizeBytes: (values?[.size] as? NSNumber)?.int64Value ?? 0,
        modified: values?[.modificationDate] as? Date ?? Date(),
        directoryModified: nil,
        fileCount: 1,
        childCount: 0,
        parentID: "downloads::",
        childrenIDs: []
    )
}

func mockVector(_ text: String) -> [Float] {
    let words = ["预算", "成本", "控制", "旅行", "大理", "数学", "函数", "会议"]
    let counts = words.map { Float(text.components(separatedBy: $0).count - 1) }
    let norm = sqrt(counts.reduce(0) { $0 + $1 * $1 }) + 0.0001
    return counts.map { $0 / norm } + [0.01]
}

func run() async throws {
    try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    let alphaURL = root.appendingPathComponent("alpha.md")
    let betaURL = root.appendingPathComponent("beta.txt")
    try """
    # 明年预算

    明年的预算要求控制服务器成本，成本控制以季度会议复盘为准。

    ## 行动

    降本措施需要列出负责人。
    """.write(to: alphaURL, atomically: true, encoding: .utf8)
    try """
    旅行计划：去大理看洱海。
    第二行是旅途备忘。
    """.write(to: betaURL, atomically: true, encoding: .utf8)

    let alphaID = "downloads::\(relBase)/alpha.md"
    let betaID = "downloads::\(relBase)/beta.txt"
    var candidates = [
        makeItem(url: alphaURL, id: alphaID, kind: .markdown),
        makeItem(url: betaURL, id: betaID, kind: .text)
    ]
    var embedCalls = 0
    var embeddedTexts = 0
    let embed: ([String]) async throws -> [[Float]] = { texts in
        embedCalls += 1
        embeddedTexts += texts.count
        return texts.map(mockVector)
    }

    let first = try await ContentIndexEngine.update(
        candidates: candidates,
        databasePath: databasePath,
        model: model,
        extractorVersion: ContentExtractor.version,
        embed: embed,
        progress: { _ in }
    )
    guard first.newFiles == 2, first.newEmbeddings > 0, first.documentCount == 2, first.chunkCount > 0 else {
        fail("first update did not build both documents: \(first)")
    }
    let firstCalls = embedCalls
    print("CONTENT first build OK: docs=\(first.documentCount) chunks=\(first.chunkCount) embeddings=\(first.newEmbeddings)")

    let second = try await ContentIndexEngine.update(
        candidates: candidates,
        databasePath: databasePath,
        model: model,
        extractorVersion: ContentExtractor.version,
        embed: embed,
        progress: { _ in }
    )
    guard second.newEmbeddings == 0, second.unchangedFiles == 2, embedCalls == firstCalls else {
        fail("unchanged update called embedding API")
    }
    print("CONTENT unchanged rerun reused everything")

    // Touch changes mtime only: the content hash must prevent re-embedding.
    try fileManager.setAttributes([.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: alphaURL.path)
    candidates[0] = makeItem(url: alphaURL, id: alphaID, kind: .markdown)
    let touched = try await ContentIndexEngine.update(
        candidates: candidates,
        databasePath: databasePath,
        model: model,
        extractorVersion: ContentExtractor.version,
        embed: embed,
        progress: { _ in }
    )
    guard touched.newEmbeddings == 0, embedCalls == firstCalls else {
        fail("touch triggered re-embedding")
    }
    print("CONTENT touch/open did not re-embed")

    // Rename changes the id but not the bytes: copy the existing file record,
    // reuse its chunks and do not call the embedding API.
    let renamedURL = root.appendingPathComponent("alpha-renamed.md")
    try fileManager.moveItem(at: alphaURL, to: renamedURL)
    let renamedID = "downloads::\(relBase)/alpha-renamed.md"
    candidates[0] = makeItem(url: renamedURL, id: renamedID, kind: .markdown)
    let renamed = try await ContentIndexEngine.update(
        candidates: candidates,
        databasePath: databasePath,
        model: model,
        extractorVersion: ContentExtractor.version,
        embed: embed,
        progress: { _ in }
    )
    guard renamed.newEmbeddings == 0, renamed.removedFiles == 1, embedCalls == firstCalls else {
        fail("rename re-embedded or did not remove old id: \(renamed)")
    }
    let renameDB = try ContentIndexDatabase(path: databasePath)
    guard try renameDB.chunks(for: renamedID).count > 0, try renameDB.chunks(for: alphaID).isEmpty else {
        fail("rename did not move chunks to the new id")
    }
    print("CONTENT rename reused chunks without API calls")

    // A real edit appends content and sends only the missing chunk vectors.
    let handle = try FileHandle(forWritingTo: betaURL)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data("\n新增会议：把成本控制预算表发出来。".utf8))
    try handle.close()
    candidates[1] = makeItem(url: betaURL, id: betaID, kind: .text)
    let edited = try await ContentIndexEngine.update(
        candidates: candidates,
        databasePath: databasePath,
        model: model,
        extractorVersion: ContentExtractor.version,
        embed: embed,
        progress: { _ in }
    )
    guard edited.changedFiles == 1, edited.newEmbeddings > 0, embedCalls > firstCalls else {
        fail("edited file was not re-indexed: \(edited)")
    }
    print("CONTENT edit embedded changed chunks only: +\(edited.newEmbeddings)")

    let vector = mockVector("成本控制预算会议")
    let hits = try ContentSearchEngine.search(
        queryVector: vector,
        query: "成本控制预算会议",
        model: model,
        databasePath: databasePath
    )
    guard hits.first?.fileID == betaID || hits.first?.fileID == renamedID, !hits.isEmpty else {
        fail("vector search did not return the related document")
    }
    print("CONTENT vector search OK: top=\(hits.first?.fileID ?? "nil")")

    try fileManager.removeItem(at: renamedURL)
    candidates.remove(at: 0)
    let deleted = try await ContentIndexEngine.update(
        candidates: candidates,
        databasePath: databasePath,
        model: model,
        extractorVersion: ContentExtractor.version,
        embed: embed,
        progress: { _ in }
    )
    guard deleted.removedFiles == 1, deleted.documentCount == 1 else {
        fail("deleted file was not removed from the index")
    }
    print("CONTENT deleted file was removed")

    let imageURL = root.appendingPathComponent("picture.png")
    let imageSource = NSImage(size: NSSize(width: 700, height: 240))
    imageSource.lockFocus()
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: 700, height: 240).fill()
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 40, weight: .medium),
        .foregroundColor: NSColor.black
    ]
    "HELLO OCR 2026 预算".draw(at: NSPoint(x: 30, y: 90), withAttributes: attributes)
    imageSource.unlockFocus()
    let bitmap = NSBitmapImageRep(data: imageSource.tiffRepresentation!)!
    try bitmap.representation(using: .png, properties: [:])!.write(to: imageURL)
    let image = makeItem(url: imageURL, id: "downloads::\(relBase)/picture.png", kind: .image)
    guard ContentExtractor.supports(image) else { fail("image should now be eligible for local OCR text indexing") }
    let recognized = try ContentExtractor.extract(url: imageURL, kind: .image) ?? ""
    guard recognized.contains("OCR") || recognized.contains("预算") || recognized.contains("2026") else {
        fail("local Vision OCR did not recognize the generated image text")
    }
    print("CONTENT local Vision OCR text recognized")
    guard ContentExtractor.isCameraPhoto(name: "L1001384.JPG") else {
        fail("L-prefixed camera photo should be excluded from OCR")
    }
    guard !ContentExtractor.isCameraPhoto(name: "Screenshot 2026-12-27.png", url: imageURL) else {
        fail("screenshot without camera metadata should remain OCR eligible")
    }
    print("CONTENT camera photo exclusion OK")
    let audio = makeItem(url: root.appendingPathComponent("sound.m4a"), id: "downloads::\(relBase)/sound.m4a", kind: .audio)
    guard !ContentExtractor.supports(audio) else { fail("audio should not be eligible for text content indexing") }
    try? fileManager.removeItem(at: root)
    print("CONTENT TEST PASSED")
}

Task {
    do {
        try await run()
        exit(0)
    } catch {
        print("CONTENT TEST ERROR: \(error)")
        exit(1)
    }
}
RunLoop.main.run()
