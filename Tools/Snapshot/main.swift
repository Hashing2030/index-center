import SwiftUI
import AppKit

let outputDirectory = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "/tmp/indexcenter-snapshots", isDirectory: true)
try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.finishLaunching()
let lightSnapshot = ProcessInfo.processInfo.environment["INDEXCENTER_SNAPSHOT_LIGHT"] == "1"
if lightSnapshot {
    app.appearance = NSAppearance(named: .aqua)
}

let store = LibraryStore(spotlightEnabled: false)
let rootView = RootView().environmentObject(store)
let hostingView = NSHostingView(rootView: rootView)
let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 1240, height: 780),
    styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
    backing: .buffered,
    defer: false
)
window.title = "索引中心"
window.contentView = hostingView
if lightSnapshot {
    window.appearance = NSAppearance(named: .aqua)
}
window.setFrame(NSRect(x: 100, y: 100, width: 1240, height: 780), display: true)
window.makeKeyAndOrderFront(nil)
hostingView.frame = window.contentView!.bounds
hostingView.autoresizingMask = [.width, .height]

func runLoop(_ seconds: TimeInterval) {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }
}

func waitForScan() {
    var waited = 0.0
    while store.isScanning && waited < 15 {
        runLoop(0.1)
        waited += 0.1
    }
    runLoop(0.5)
}

func snapshot(_ name: String, settle: TimeInterval = 0.7) {
    runLoop(settle)
    hostingView.layoutSubtreeIfNeeded()
    window.displayIfNeeded()
    guard let representation = hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds) else {
        print("SNAPSHOT FAILED bitmap: \(name)")
        return
    }
    hostingView.cacheDisplay(in: hostingView.bounds, to: representation)
    guard let data = representation.representation(using: .png, properties: [:]) else {
        print("SNAPSHOT FAILED png: \(name)")
        return
    }
    let url = outputDirectory.appendingPathComponent("\(name).png")
    do {
        try data.write(to: url)
        print("SNAPSHOT \(name) -> \(url.path) bytes=\(data.count)")
    } catch {
        print("SNAPSHOT FAILED write: \(name) \(error)")
    }
}

waitForScan()
runLoop(2.2)
waitForScan()
print("SCAN done nodes=\(store.nodes.count) roots=\(store.roots.count) errors=\(store.errors.count)")
print("TOOLBAR items=\((window.toolbar?.items ?? []).map { $0.itemIdentifier.rawValue })")

// Only for the visual snapshot: show the same status the real app would show after indexing.
store.spotlightState = .ready(store.spotlightCandidateCount)
print("STATE before=\(store.spotlightState) text=\(store.sidebarSpotlightLine)")
snapshot("01-overview")
print("STATE after=\(store.spotlightState) text=\(store.sidebarSpotlightLine)")

store.openLocation(.desktop)
snapshot("02-desktop-root")

if let imageFolder = store.nodes["desktop::02_图片截屏"] {
    store.openFolder(imageFolder)
    snapshot("03-images")
    if let image = store.childFiles(of: imageFolder.id).first(where: { $0.kind == .image }) {
        store.selectItem(image)
        snapshot("04-image-preview", settle: 1.4)
    }
}

if let english = store.nodes["desktop::01_学习/英语积累"] {
    store.openFolder(english)
    snapshot("05-english-list")
    if let doc = store.childFiles(of: english.id).first(where: { $0.kind == .document }) {
        store.selectItem(doc)
        snapshot("06-docx-preview", settle: 2.4)
    }
}

if let protected = store.nodes["documents::untitled folder"] {
    store.openOverview()
    store.selectItem(protected)
    snapshot("07-workspace-collapsed")
}

if let installer = store.nodes["downloads::01_安装包"] {
    store.openFolder(installer)
    snapshot("09-installer-folder")
    if let child = store.childFiles(of: installer.id).first {
        store.selectItem(child)
        snapshot("10-selected-actions")
    }
}

store.openLocation(.downloads)
if let markdown = store.rootLevelFiles(for: .downloads).first(where: { $0.kind == .markdown }) {
    store.selectItem(markdown)
    snapshot("11-markdown-preview", settle: 1.2)
}

store.openOverview()
store.searchText = "数学"
snapshot("08-search")

print("SNAPSHOT DONE")
