import AppKit
import SwiftUI

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.finishLaunching()

let fm = FileManager.default
let testRoot = LocationID.downloads.rootURL.appendingPathComponent("__IndexCenter_OperationsTest__", isDirectory: true)
let testPrefix = "downloads::__IndexCenter_OperationsTest__"

guard !fm.fileExists(atPath: testRoot.path) else {
    print("OPS test root already exists; refusing to touch it")
    exit(1)
}

func makeTestTree() throws {
    let from = testRoot.appendingPathComponent("from", isDirectory: true)
    let sub = from.appendingPathComponent("sub", isDirectory: true)
    try fm.createDirectory(at: sub, withIntermediateDirectories: true)
    try fm.createDirectory(at: testRoot.appendingPathComponent("to", isDirectory: true), withIntermediateDirectories: true)
    try fm.createDirectory(at: testRoot.appendingPathComponent("collision", isDirectory: true), withIntermediateDirectories: true)
    try fm.createDirectory(at: testRoot.appendingPathComponent("collision/from", isDirectory: true), withIntermediateDirectories: true)
    let deleteMe = testRoot.appendingPathComponent("delete_me", isDirectory: true)
    try fm.createDirectory(at: deleteMe, withIntermediateDirectories: true)
    try Data("a".utf8).write(to: from.appendingPathComponent("a.txt"))
    try Data("b".utf8).write(to: sub.appendingPathComponent("b.txt"))
    try Data("c".utf8).write(to: deleteMe.appendingPathComponent("c.txt"))
}

try makeTestTree()

defer {
    if fm.fileExists(atPath: testRoot.path) {
        try? fm.removeItem(at: testRoot)
    }
}

let store = LibraryStore(spotlightEnabled: false)

func spin(until condition: () -> Bool, timeout: TimeInterval) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }
    return condition()
}

func waitIdleAnd(_ condition: () -> Bool) -> Bool {
    spin(until: { !store.isScanning && condition() }, timeout: 12)
}

guard waitIdleAnd({ store.scannedAt != nil }) else {
    print("OPS initial scan timeout")
    exit(2)
}
store.fullReload()
guard waitIdleAnd({
    store.nodes["\(testPrefix)/from"] != nil
        && store.nodes["\(testPrefix)/from/sub"] != nil
        && store.nodes["\(testPrefix)/to"] != nil
        && store.nodes["\(testPrefix)/delete_me"] != nil
}) else {
    print("OPS test tree not indexed")
    exit(3)
}

guard let from = store.nodes["\(testPrefix)/from"],
      let sub = store.nodes["\(testPrefix)/from/sub"],
      let to = store.nodes["\(testPrefix)/to"],
      let collision = store.nodes["\(testPrefix)/collision"],
      let deleteMe = store.nodes["\(testPrefix)/delete_me"],
      let testRootNode = store.nodes[testPrefix],
      let fileA = store.nodes["\(testPrefix)/from/a.txt"] else {
    print("OPS missing test nodes")
    exit(4)
}

// A folder cannot be moved into itself or one of its children.
guard store.moveValidation(item: from, to: from) != nil,
      store.moveValidation(item: from, to: sub) != nil else {
    print("OPS self/descendant guard failed")
    exit(5)
}
// A same-name destination is rejected without overwriting anything.
guard let collisionReason = store.moveValidation(item: from, to: collision),
      collisionReason.contains("同名") else {
    print("OPS collision guard failed: \(String(describing: store.moveValidation(item: from, to: collision)))")
    exit(6)
}
// Dropping on the folder that already contains the item is a no-op.
guard !store.moveDropped(ids: [from.id], to: testRootNode),
      store.operationError == nil,
      fm.fileExists(atPath: from.url.path) else {
    print("OPS same-parent drop guard failed")
    exit(7)
}

// Move a folder by drag/drop, then undo it from the top bar action.
let moved = store.moveDropped(ids: [from.id], to: to)
let moveRefreshOK = waitIdleAnd({
    store.nodes["\(testPrefix)/to/from"] != nil
        && store.nodes["\(testPrefix)/to/from/sub/b.txt"] != nil
        && store.nodes["\(testPrefix)/from"] == nil
})
guard moved,
      store.lastMoveUndo?.itemName == "from",
      !fm.fileExists(atPath: from.url.path),
      fm.fileExists(atPath: to.url.appendingPathComponent("from/sub/b.txt").path),
      moveRefreshOK else {
    print("OPS drag/drop move failed")
    exit(8)
}
print("OPS folder move OK")

store.undoLastMove()
guard store.lastMoveUndo == nil,
      waitIdleAnd({ store.nodes["\(testPrefix)/from"] != nil && store.nodes["\(testPrefix)/to/from"] == nil }),
      fm.fileExists(atPath: from.url.appendingPathComponent("sub/b.txt").path) else {
    print("OPS undo failed")
    exit(9)
}
print("OPS undo OK")

// Move a regular file into another folder and undo it.
guard let movedFile = store.nodes["\(testPrefix)/from/a.txt"],
      store.performMove(movedFile, to: to),
      fm.fileExists(atPath: to.url.appendingPathComponent("a.txt").path),
      !fm.fileExists(atPath: movedFile.url.path),
      waitIdleAnd({ store.nodes["\(testPrefix)/to/a.txt"] != nil && store.nodes["\(testPrefix)/from/a.txt"] == nil }) else {
    print("OPS file move failed")
    exit(10)
}
store.undoLastMove()
guard waitIdleAnd({ store.nodes["\(testPrefix)/from/a.txt"] != nil && store.nodes["\(testPrefix)/to/a.txt"] == nil }),
      fm.fileExists(atPath: testRoot.appendingPathComponent("from/a.txt").path) else {
    print("OPS file move undo failed")
    exit(11)
}
print("OPS file move + undo OK")

// Protected original directories cannot be selected for destructive operations.
if let protected = store.nodes["documents::untitled folder"] {
    store.operationError = nil
    store.requestMove(protected)
    guard !store.canModify(protected), store.moveCandidate == nil, store.operationError != nil else {
        print("OPS protected folder guard failed")
        exit(12)
    }
    store.operationError = nil
}

// Delete an entire folder to the system Trash, then remove the test copy from Trash.
guard let trashed = store.moveItemToTrash(deleteMe),
      !fm.fileExists(atPath: deleteMe.url.path),
      waitIdleAnd({ store.nodes["\(testPrefix)/delete_me"] == nil }) else {
    print("OPS recursive trash failed: \(store.operationError ?? "no error")")
    exit(13)
}
try? fm.removeItem(at: trashed)
print("OPS recursive trash OK")

// Clean up the test tree and let the index and cache record its removal.
try fm.removeItem(at: testRoot)
store.fullReload()
guard waitIdleAnd({ store.nodes[testPrefix] == nil }),
      !fm.fileExists(atPath: testRoot.path) else {
    print("OPS cleanup failed")
    exit(14)
}
spin(until: { false }, timeout: 0.5)
print("OPS TEST PASSED")
