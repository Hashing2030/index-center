import Foundation

let scanner = IndexScanner()
let first = scanner.scan()
print("CACHE first nodes=\(first.nodes.count) reused=\(first.reusedDirectoryCount) rescanned=\(first.rescannedDirectoryCount)")
guard !first.nodes.isEmpty, first.rescannedDirectoryCount > 0 else { exit(1) }

let second = scanner.scan(previous: first)
print("CACHE unchanged reused=\(second.reusedDirectoryCount) rescanned=\(second.rescannedDirectoryCount) nodes=\(second.nodes.count)")
guard second.rescannedDirectoryCount == 0, second.reusedDirectoryCount == first.rescannedDirectoryCount,
      second.nodes.count == first.nodes.count else { exit(2) }

let encoder = PropertyListEncoder()
encoder.outputFormat = .binary
let encoded = try encoder.encode(second)
let decoded = try PropertyListDecoder().decode(ScanResult.self, from: encoded)
print("CACHE serialized bytes=\(encoded.count) nodes=\(decoded.nodes.count)")
guard decoded.nodes.count == second.nodes.count,
      decoded.roots[.desktop]?.directoryModified != nil else { exit(3) }

let testURL = LocationID.downloads.rootURL.appendingPathComponent("__IndexCenter_CacheTest__.txt")
let testID = "downloads::__IndexCenter_CacheTest__.txt"
guard !FileManager.default.fileExists(atPath: testURL.path) else {
    print("CACHE test file already exists; refusing to touch it")
    exit(4)
}
defer {
    var isDirectory: ObjCBool = false
    if FileManager.default.fileExists(atPath: testURL.path, isDirectory: &isDirectory), !isDirectory.boolValue {
        try? FileManager.default.removeItem(at: testURL)
    }
}

try Data("one".utf8).write(to: testURL)
let third = scanner.scan(previous: second)
print("CACHE added reused=\(third.reusedDirectoryCount) rescanned=\(third.rescannedDirectoryCount) node=\(third.nodes[testID]?.sizeBytes ?? -1)")
guard let created = third.nodes[testID], created.sizeBytes == 3 else { exit(5) }

Thread.sleep(forTimeInterval: 0.05)
try Data("two longer content".utf8).write(to: testURL)
let fourth = scanner.scan(previous: third)
print("CACHE inplace-without-force reused=\(fourth.reusedDirectoryCount) rescanned=\(fourth.rescannedDirectoryCount) size=\(fourth.nodes[testID]?.sizeBytes ?? -1)")
guard fourth.nodes[testID]?.sizeBytes == 3 else { exit(6) }

let fifth = scanner.scan(previous: third, forcedDirectoryIDs: ["downloads::"])
print("CACHE inplace-forced reused=\(fifth.reusedDirectoryCount) rescanned=\(fifth.rescannedDirectoryCount) size=\(fifth.nodes[testID]?.sizeBytes ?? -1)")
guard let updated = fifth.nodes[testID], updated.sizeBytes == 18, updated.modified > created.modified else { exit(7) }

try FileManager.default.removeItem(at: testURL)
let sixth = scanner.scan(previous: fifth)
print("CACHE removed reused=\(sixth.reusedDirectoryCount) rescanned=\(sixth.rescannedDirectoryCount) present=\(sixth.nodes[testID] != nil)")
guard sixth.nodes[testID] == nil else { exit(8) }

print("CACHE TEST PASSED")
