import AppKit
import Combine
import QuickLookUI

/// Finder-style preview: the file list keeps its width, and Space opens the
/// native Quick Look panel for the selected item.
final class QuickLookPreviewController: NSObject, ObservableObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = QuickLookPreviewController()

    private weak var store: LibraryStore?
    private var selectionSink: AnyCancellable?
    private var keyMonitor: Any?
    private var didPositionPanel = false
    private var items: [URL] = []

    func attach(to store: LibraryStore) {
        guard self.store == nil else { return }
        self.store = store
        selectionSink = store.$selectedID
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.selectionDidChange()
            }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleKey(event)
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(applicationDidResignActive),
            name: NSApplication.didResignActiveNotification,
            object: nil
        )
    }

    deinit {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        NotificationCenter.default.removeObserver(self)
    }

    func toggle() {
        if let panel = QLPreviewPanel.shared(), panel.isVisible {
            close()
        } else {
            showSelected()
        }
    }

    var isPanelVisible: Bool {
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared() else { return false }
        return panel.isVisible
    }

    func closePreview() {
        close()
    }

    func showSelected() {
        guard let item = store?.selectedItem, let panel = QLPreviewPanel.shared() else { return }
        items = [item.url]
        panel.dataSource = self
        panel.delegate = self
        if !didPositionPanel {
            position(panel)
            didPositionPanel = true
        }
        panel.reloadData()
        panel.currentPreviewItemIndex = 0
        panel.makeKeyAndOrderFront(nil)
    }

    private func position(_ panel: QLPreviewPanel) {
        guard let visible = (NSApp.keyWindow?.screen ?? NSScreen.main)?.visibleFrame else { return }
        let width = min(960, max(760, visible.width * 0.66))
        let height = min(780, max(600, visible.height * 0.82))
        let frame = NSRect(
            x: visible.midX - width / 2,
            y: visible.midY - height / 2,
            width: width,
            height: height
        )
        panel.setFrame(frame, display: false)
    }

    private func close() {
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared() else { return }
        panel.orderOut(nil)
        if let main = NSApp.windows.first(where: { $0.title == "索引中心" && $0.isVisible && $0 !== panel }) {
            main.makeKeyAndOrderFront(nil)
        }
    }

    private func selectionDidChange() {
        guard QLPreviewPanel.sharedPreviewPanelExists(),
              let panel = QLPreviewPanel.shared(),
              panel.isVisible else { return }
        guard let item = store?.selectedItem else {
            close()
            return
        }
        if items.first != item.url {
            items = [item.url]
            panel.reloadData()
            panel.currentPreviewItemIndex = 0
        }
    }

    private func handleKey(_ event: NSEvent) -> NSEvent? {
        guard let store else { return event }

        if let panel = QLPreviewPanel.shared(), panel.isVisible {
            if event.keyCode == 49 || event.keyCode == 53 {
                close()
                return nil
            }
            return event
        }

        guard event.keyCode == 49 else { return event }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard modifiers.isEmpty else { return event }
        // Never steal Space while editing the search field or any other text.
        guard !(NSApp.keyWindow?.firstResponder is NSTextView) else { return event }
        // Don't open Quick Look over a sheet or alert.
        guard NSApp.keyWindow?.title == "索引中心", store.selectedItem != nil else { return event }

        showSelected()
        return nil
    }

    @objc private func applicationDidResignActive() {
        close()
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel) -> Int {
        items.count
    }

    func previewPanel(_ panel: QLPreviewPanel, previewItemAt index: Int) -> QLPreviewItem {
        items[index] as NSURL
    }

    func previewPanel(_ panel: QLPreviewPanel, handle event: NSEvent) -> Bool {
        false
    }
}
