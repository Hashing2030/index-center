import SwiftUI
import AppKit
import PDFKit

struct PDFKitPreview: NSViewRepresentable {
    let url: URL
    let refreshToken: Int

    final class Coordinator {
        var loadedKey: String?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        configure(view)
        if let document = PDFDocument(url: url) {
            view.document = document
            view.autoScales = true
        }
        context.coordinator.loadedKey = "\(url.path)|\(refreshToken)"
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        let key = "\(url.path)|\(refreshToken)"
        guard context.coordinator.loadedKey != key else { return }
        context.coordinator.loadedKey = key
        if let document = PDFDocument(url: url) {
            view.document = document
            view.autoScales = true
        }
    }

    private func configure(_ view: PDFView) {
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.displaysPageBreaks = true
        view.pageShadowsEnabled = true
        view.autoScales = true
        view.minScaleFactor = 0.25
        view.maxScaleFactor = 6.0
        view.backgroundColor = NSColor.underPageBackgroundColor
    }
}

struct ImagePreview: View {
    let url: URL
    let refreshToken: Int
    @State private var image: NSImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            Color.previewBackground
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .padding(10)
                    .shadow(color: Color.black.opacity(0.18), radius: 10, x: 0, y: 5)
                    .transition(.opacity)
            } else if failed {
                VStack(spacing: 9) {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.system(size: 32, weight: .medium))
                        .foregroundStyle(Color.textTertiary)
                    Text("无法读取这张图片的预览")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Color.textSecondary)
                    Text("可用默认应用打开原文件。")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.textTertiary)
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: "\(url.path)|\(refreshToken)") {
            failed = false
            let loaded = await Task.detached(priority: .userInitiated) { NSImage(contentsOf: url) }.value
            if let loaded {
                image = loaded
            } else {
                image = nil
                failed = true
            }
        }
    }
}
