import AppKit
import SwiftUI

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.finishLaunching()

let fm = FileManager.default
let testRoot = LocationID.downloads.rootURL.appendingPathComponent("__IndexCenter_FolderOpsTest__", isDirectory: true)
let testPrefix = "downloads::__IndexCenter_FolderOpsTest__"

guard !fm.fileExists(atPath: testRoot.path) else {
    print("FOLDER OPS test root already exists; refusing to touch it")
    exit(1)
}
try fm.createDirectory(at: testRoot, withIntermediateDirectories: true)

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
    print("FOLDER OPS initial scan timeout")
    exit(2)
}
store.fullReload()
guard waitIdleAnd({ store.nodes[testPrefix] != nil }), let rootNode = store.nodes[testPrefix] else {
    print("FOLDER OPS test root not indexed")
    exit(3)
}
store.openFolder(rootNode)

// New folder is created on disk, indexed, and selected.
guard store.canCreateFolder(in: rootNode),
      store.createFolder(named: "新建文件夹", in: testPrefix) == nil,
      fm.fileExists(atPath: testRoot.appendingPathComponent("新建文件夹").path),
      waitIdleAnd({
          store.nodes["\(testPrefix)/新建文件夹"] != nil
              && store.selectedID == "\(testPrefix)/新建文件夹"
      }) else {
    print("FOLDER OPS create failed")
    exit(4)
}
print("FOLDER OPS create OK")

// Name validation and collisions never touch an existing item.
guard store.createFolder(named: "新建文件夹", in: testPrefix)?.contains("同名") == true,
      store.createFolder(named: "bad/name", in: testPrefix) != nil,
      store.createFolder(named: ".hidden", in: testPrefix) != nil else {
    print("FOLDER OPS name validation failed")
    exit(5)
}

// Rename follows the real folder and refreshes its subtree.
let firstID = "\(testPrefix)/新建文件夹"
try Data("child".utf8).write(to: testRoot.appendingPathComponent("新建文件夹/inside.txt"))
guard store.renameFolder(firstID, to: "已重命名") == nil,
      !fm.fileExists(atPath: testRoot.appendingPathComponent("新建文件夹").path),
      fm.fileExists(atPath: testRoot.appendingPathComponent("已重命名/inside.txt").path),
      waitIdleAnd({
          store.nodes["\(testPrefix)/已重命名"] != nil
              && store.nodes["\(testPrefix)/已重命名/inside.txt"] != nil
              && store.nodes[firstID] == nil
              && store.selectedID == "\(testPrefix)/已重命名"
      }) else {
    print("FOLDER OPS rename failed")
    exit(6)
}
print("FOLDER OPS rename OK")

// Existing names are protected from collision.
guard store.createFolder(named: "其他文件夹", in: testPrefix) == nil,
      waitIdleAnd({ store.nodes["\(testPrefix)/其他文件夹"] != nil }),
      store.renameFolder("\(testPrefix)/已重命名", to: "其他文件夹")?.contains("同名") == true,
      fm.fileExists(atPath: testRoot.appendingPathComponent("已重命名/inside.txt").path),
      fm.fileExists(atPath: testRoot.appendingPathComponent("其他文件夹").path) else {
    print("FOLDER OPS rename collision failed")
    exit(7)
}

// Protected, condensed locations cannot be renamed.
if let protected = store.nodes["documents::untitled folder"] {
    guard !store.canRenameFolder(protected),
          store.renameFolder(protected.id, to: "改名测试") != nil,
          fm.fileExists(atPath: protected.url.path) else {
        print("FOLDER OPS protected guard failed")
        exit(8)
    }
}

// Clean up the test tree and let the index and cache record its removal.
try fm.removeItem(at: testRoot)
store.fullReload()
guard waitIdleAnd({ store.nodes[testPrefix] == nil }),
      !fm.fileExists(atPath: testRoot.path) else {
    print("FOLDER OPS cleanup failed")
    exit(9)
}
spin(until: { false }, timeout: 0.5)
print("FOLDER OPS TEST PASSED")
