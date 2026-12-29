import Foundation

let result = IndexScanner().scan()

print("SCAN time=\(String(format: "%.2f", result.duration))s nodes=\(result.nodes.count) packages=\(result.packageCount) condensed=\(result.condensedCount)")
for location in LocationID.allCases {
    if let root = result.roots[location] {
        print("[\(location.rawValue)] files=\(root.fileCount) size=\(Fmt.bytes(root.sizeBytes)) children=\(root.childCount)")
    } else {
        print("[\(location.rawValue)] ERROR: \(result.errors[location] ?? "unknown")")
    }
}

let missingRoots = LocationID.allCases.map(\.rootID).filter { result.nodes[$0] == nil }
let brokenLinks = result.allIDs.filter { id in
    guard let item = result.nodes[id], let parentID = item.parentID else { return false }
    return result.nodes[parentID] == nil || !(result.children[parentID] ?? []).contains(id)
}

print("ROOT missing=\(missingRoots)")
print("BROKEN links=\(brokenLinks.count)")
if !missingRoots.isEmpty || !brokenLinks.isEmpty {
    exit(2)
}
print("SELF TEST PASSED")
