import SwiftUI
import QuickLookUI
import AppKit

struct QuickLookPreview: NSViewRepresentable {
    let url: URL
    let refreshToken: Int

    final class Coordinator {
        var lastKey: String?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> QLPreviewView {
        guard let view = QLPreviewView(frame: .zero, style: .compact) else {
            fatalError("Unable to create a Quick Look preview view.")
        }
        view.autostarts = true
        view.previewItem = url as NSURL
        context.coordinator.lastKey = "\(url.path)|\(refreshToken)"
        return view
    }

    func updateNSView(_ nsView: QLPreviewView, context: Context) {
        let key = "\(url.path)|\(refreshToken)"
        guard context.coordinator.lastKey != key else { return }
        context.coordinator.lastKey = key
        nsView.previewItem = url as NSURL
        nsView.refreshPreviewItem()
    }
}
