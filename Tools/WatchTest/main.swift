import SwiftUI
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.finishLaunching()

let store = LibraryStore(spotlightEnabled: false)
let hostingView = NSHostingView(rootView: RootView().environmentObject(store))
let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 1460, height: 900),
    styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
    backing: .buffered,
    defer: false
)
window.contentView = hostingView
window.setFrame(NSRect(x: 100, y: 100, width: 1460, height: 900), display: true)
window.makeKeyAndOrderFront(nil)
hostingView.frame = window.contentView!.bounds
hostingView.autoresizingMask = [.width, .height]
store.start()

func spin(until condition: () -> Bool, timeout: TimeInterval) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }
    return condition()
}

guard spin(until: { !store.isScanning && store.scannedAt != nil }, timeout: 15) else {
    print("WATCHTEST initial scan timeout")
    exit(1)
}

let testURL = LocationID.downloads.rootURL.appendingPathComponent("__IndexCenter_WatchTest__.txt")
print("WATCHTEST file=\(testURL.path)")
defer {
    var isDirectory: ObjCBool = false
    if FileManager.default.fileExists(atPath: testURL.path, isDirectory: &isDirectory), !isDirectory.boolValue {
        try? FileManager.default.removeItem(at: testURL)
    }
}

func runTool(_ executable: String, _ arguments: [String]) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    do {
        try process.run()
        process.waitUntilExit()
    } catch {
        print("WATCHTEST tool error: \(error)")
    }
}

// Write from a child process so FSEvents IgnoreSelf cannot hide the change.
runTool("/usr/bin/touch", [testURL.path])
let seen = spin(
    until: { store.children(of: LocationID.downloads.rootID).contains { $0.name == testURL.lastPathComponent } },
    timeout: 12
)
print("WATCHTEST created=\(seen)")
guard seen else { exit(2) }

runTool("/bin/rm", ["-f", testURL.path])
let disappeared = spin(
    until: { !store.children(of: LocationID.downloads.rootID).contains { $0.name == testURL.lastPathComponent } },
    timeout: 12
)
print("WATCHTEST removed=\(disappeared)")
exit(disappeared ? 0 : 3)
