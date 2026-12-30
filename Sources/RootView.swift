import SwiftUI
import AppKit
import Combine
import CoreSpotlight

struct RootView: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    private let quickLook = QuickLookPreviewController.shared
    private let contentIndex = ContentIndexStore.shared
    @State private var isContentSearchPresented = false

    private var isSearching: Bool {
        !store.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
        } detail: {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
                .navigationTitle("索引中心")
                .searchable(text: $store.searchText, placement: .toolbar, prompt: "搜索")
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button {
                            isContentSearchPresented = true
                        } label: {
                            Image(systemName: "doc.text.magnifyingglass")
                        }
                        .help("文档内容搜索")
                        .accessibilityLabel("文档内容搜索")

                        Button {
                            store.fullReload()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .disabled(store.isScanning)
                        .help("重新扫描（⌘R）")
                        .accessibilityLabel("重新扫描")

                        Button {
                            quickLook.toggle()
                        } label: {
                            Image(systemName: "eye")
                        }
                        .disabled(store.selectedItem == nil)
                        .help("预览所选项目（空格）")
                        .accessibilityLabel("预览所选项目")
                    }
                }
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 960, minHeight: 620)
        .onAppear {
            store.start()
            quickLook.attach(to: store)
            contentIndex.attach(to: store)
            AutomationServer.shared.start(store: store)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            store.reloadIfStale()
        }
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            store.handleSpotlightActivity(activity)
        }
        .sheet(isPresented: $isContentSearchPresented) {
            ContentSearchView()
                .environmentObject(store)
                .environmentObject(contentIndex)
        }
        .sheet(item: $store.moveCandidate) { item in
            DestinationPickerView(item: item)
                .environmentObject(store)
        }
        .sheet(item: $store.namePrompt) { prompt in
            FolderNameSheet(prompt: prompt)
                .environmentObject(store)
        }
        .alert(
            store.deleteCandidate.map { "将“\($0.name)”移到废纸篓？" } ?? "移到废纸篓？",
            isPresented: Binding(
                get: { store.deleteCandidate != nil },
                set: { if !$0 { store.deleteCandidate = nil } }
            )
        ) {
            Button("取消", role: .cancel) {
                store.deleteCandidate = nil
            }
            Button("移到废纸篓", role: .destructive) {
                store.confirmDeleteCandidate()
            }
        } message: {
            if let item = store.deleteCandidate {
                Text(item.isDirectory
                    ? "整个文件夹及其中的全部内容会一起移到废纸篓，之后可从废纸篓恢复。"
                    : "这个文件会移到废纸篓，之后可从废纸篓恢复。")
            }
        }
        .alert(
            "操作未完成",
            isPresented: Binding(
                get: { store.operationError != nil },
                set: { if !$0 { store.operationError = nil } }
            )
        ) {
            Button("好", role: .cancel) { }
        } message: {
            Text(store.operationError ?? "")
        }
        .alert(
            "无法定位该条目",
            isPresented: Binding(
                get: { store.spotlightNotice != nil },
                set: { if !$0 { store.spotlightNotice = nil } }
            )
        ) {
            Button("好", role: .cancel) { }
        } message: {
            Text(store.spotlightNotice ?? "")
        }
    }

    @ViewBuilder
    private var content: some View {
        if isSearching {
            SearchView()
        } else if store.section == .overview {
            OverviewView()
        } else {
            BrowserView()
        }
    }
}
