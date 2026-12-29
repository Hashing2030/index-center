import SwiftUI

@main
struct IndexCenterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store: LibraryStore

    init() {
        if let index = CommandLine.arguments.firstIndex(of: "--spotlight-query") {
            let term = CommandLine.arguments.indices.contains(index + 1)
                ? CommandLine.arguments[index + 1]
                : "索引中心"
            SpotlightMaintenance.queryAndExit(term: term)
        }
        if CommandLine.arguments.contains("--spotlight-reindex") {
            SpotlightMaintenance.reindexAndExit()
        }
        _store = StateObject(wrappedValue: LibraryStore())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
        }
        .defaultSize(width: 1240, height: 780)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) { }
            CommandGroup(after: .toolbar) {
                Divider()
                Button("总览") { store.openOverview() }
                    .keyboardShortcut("1", modifiers: .command)
                Button("下载") { store.openLocation(.downloads) }
                    .keyboardShortcut("2", modifiers: .command)
                Button("桌面") { store.openLocation(.desktop) }
                    .keyboardShortcut("3", modifiers: .command)
                Button("文稿") { store.openLocation(.documents) }
                    .keyboardShortcut("4", modifiers: .command)
                Divider()
                Button("预览所选项目") {
                    QuickLookPreviewController.shared.toggle()
                }
                Button("重新扫描") { store.fullReload() }
                    .keyboardShortcut("r", modifiers: .command)
            }
        }
    }
}
