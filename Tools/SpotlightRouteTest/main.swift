import SwiftUI
import AppKit
import CoreSpotlight

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.finishLaunching()

let store = LibraryStore(spotlightEnabled: false)

func spin(until condition: () -> Bool, timeout: TimeInterval) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }
    return condition()
}

guard spin(until: { !store.isScanning && store.scannedAt != nil && !store.nodes.isEmpty }, timeout: 15) else {
    print("ROUTE initial scan timeout")
    exit(1)
}

func activity(for identifier: String) -> NSUserActivity {
    let activity = NSUserActivity(activityType: CSSearchableItemActionType)
    activity.userInfo = [CSSearchableItemActivityIdentifier: identifier]
    return activity
}

let fileID = "desktop::02_图片截屏/c fvgbh.tif"
store.handleSpotlightActivity(activity(for: fileID))
let fileOK = store.section == .location(.desktop)
    && store.selectedID == fileID
    && store.path.last == "desktop::02_图片截屏"
    && store.isInspectorPresented
print("ROUTE file=\(fileOK) path=\(store.path)")
guard fileOK else { exit(2) }

let folderID = "desktop::04_电子书"
store.handleSpotlightActivity(activity(for: folderID))
let folderOK = store.section == .location(.desktop)
    && store.selectedID == nil
    && store.path.last == folderID
print("ROUTE folder=\(folderOK) path=\(store.path)")
guard folderOK else { exit(3) }

let nestedFileID = "documents::untitled folder/工作区索引.md"
store.handleSpotlightActivity(activity(for: nestedFileID))
let nestedOK = store.section == .location(.documents)
    && store.selectedID == nestedFileID
    && store.path.last == "documents::untitled folder"
print("ROUTE nested=\(nestedOK) path=\(store.path)")
guard nestedOK else { exit(4) }

store.handleSpotlightActivity(activity(for: SpotlightIndexer.overviewIdentifier))
let overviewOK = store.section == .overview && store.selectedID == nil && store.path.isEmpty
print("ROUTE overview=\(overviewOK)")
guard overviewOK else { exit(5) }

store.handleSpotlightActivity(activity(for: "local.liuzhaoyang.missing"))
let missingOK = store.spotlightNotice != nil && store.selectedID == nil
print("ROUTE missingNotice=\(missingOK)")
guard missingOK else { exit(6) }

print("ROUTE TEST PASSED")
