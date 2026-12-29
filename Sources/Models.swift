import Foundation
import SwiftUI

enum LocationID: String, CaseIterable, Identifiable, Hashable, Codable {
    case downloads
    case desktop
    case documents

    var id: String { rawValue }

    var label: String {
        switch self {
        case .downloads: "下载"
        case .desktop: "桌面"
        case .documents: "文稿"
        }
    }

    var folderName: String {
        switch self {
        case .downloads: "Downloads"
        case .desktop: "Desktop"
        case .documents: "Documents"
        }
    }

    var summary: String {
        switch self {
        case .downloads: "安装包、学习资料与下载内容"
        case .desktop: "学习、图片、音频、电子书与游戏"
        case .documents: "学习文档、知识库与长期资料"
        }
    }

    var symbol: String {
        switch self {
        case .downloads: "arrow.down.circle.fill"
        case .desktop: "desktopcomputer"
        case .documents: "doc.on.doc.fill"
        }
    }

    var palette: Palette {
        switch self {
        case .downloads: .blue
        case .desktop: .indigo
        case .documents: .teal
        }
    }

    var rootID: String { "\(rawValue)::" }

    var rootURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(folderName, isDirectory: true)
    }
}

enum FileKind: String, Hashable, Codable {
    case folder
    case application
    case pdf
    case document
    case spreadsheet
    case presentation
    case image
    case audio
    case video
    case text
    case markdown
    case code
    case archive
    case ebook
    case knowledgeBase
    case discImage
    case link
    case data
    case other

    var label: String {
        switch self {
        case .folder: "文件夹"
        case .application: "应用程序"
        case .pdf: "PDF 文稿"
        case .document: "文稿"
        case .spreadsheet: "表格"
        case .presentation: "演示文稿"
        case .image: "图片"
        case .audio: "音频"
        case .video: "视频"
        case .text: "文本"
        case .markdown: "Markdown"
        case .code: "代码 / 脚本"
        case .archive: "压缩包"
        case .ebook: "电子书"
        case .knowledgeBase: "离线知识库"
        case .discImage: "磁盘映像 / 安装包"
        case .link: "网页链接"
        case .data: "数据文件"
        case .other: "文件"
        }
    }

    var symbol: String {
        switch self {
        case .folder: "folder.fill"
        case .application: "app.fill"
        case .pdf: "doc.richtext.fill"
        case .document: "doc.text.fill"
        case .spreadsheet: "tablecells.fill"
        case .presentation: "rectangle.inset.filled.and.person.filled"
        case .image: "photo.fill"
        case .audio: "waveform"
        case .video: "play.rectangle.fill"
        case .text: "text.alignleft"
        case .markdown: "text.alignleft"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .archive: "archivebox.fill"
        case .ebook: "book.closed.fill"
        case .knowledgeBase: "globe.americas.fill"
        case .discImage: "arrow.down.circle.fill"
        case .link: "link"
        case .data: "cylinder.split.1x2.fill"
        case .other: "doc.fill"
        }
    }

    var palette: Palette {
        switch self {
        case .folder: .blue
        case .application: .blue
        case .pdf: .red
        case .document: .blue
        case .spreadsheet: .green
        case .presentation: .orange
        case .image: .pink
        case .audio: .purple
        case .video: .indigo
        case .text: .slate
        case .markdown: .slate
        case .code: .cyan
        case .archive: .brown
        case .ebook: .orange
        case .knowledgeBase: .teal
        case .discImage: .blue
        case .link: .cyan
        case .data: .slate
        case .other: .slate
        }
    }

    static func detect(extension ext: String, isDirectory: Bool, isPackage: Bool) -> FileKind {
        if isPackage {
            if ext == "app" { return .application }
            if ext == "epub" { return .ebook }
            return .application
        }
        if isDirectory { return .folder }
        switch ext {
        case "pdf": return .pdf
        case "doc", "docx", "rtf", "rtfd", "odt", "pages": return .document
        case "xls", "xlsx", "numbers", "csv": return .spreadsheet
        case "ppt", "pptx", "key": return .presentation
        case "png", "jpg", "jpeg", "gif", "tif", "tiff", "heic", "heif", "webp", "bmp", "svg", "raw", "psd":
            return .image
        case "mp3", "wav", "m4a", "aac", "flac", "ogg", "opus", "aif", "aiff":
            return .audio
        case "mp4", "mov", "m4v", "webm", "mkv", "avi":
            return .video
        case "md", "markdown": return .markdown
        case "txt", "log": return .text
        case "swift", "js", "mjs", "cjs", "ts", "tsx", "jsx", "py", "sh", "zsh", "command", "html", "htm",
             "css", "json", "yaml", "yml", "toml", "xml", "plist", "conf", "cfg", "ini", "patch", "m":
            return .code
        case "zip", "rar", "7z", "gz", "tar", "bz2", "xz":
            return .archive
        case "epub", "mobi", "azw3", "djvu": return .ebook
        case "zim": return .knowledgeBase
        case "dmg", "iso", "pkg", "img": return .discImage
        case "webloc", "url", "alias", "inetloc": return .link
        case "db", "sqlite", "sqlite3", "db-wal", "db-shm": return .data
        default: return .other
        }
    }
}

struct IndexItem: Identifiable, Hashable, Codable {
    let id: String
    let location: LocationID
    let relPath: String
    let name: String
    let kind: FileKind
    let isDirectory: Bool
    let isPackage: Bool
    let isCondensed: Bool
    let isProtected: Bool
    let sizeBytes: Int64
    let modified: Date
    let directoryModified: Date?
    let fileCount: Int
    let childCount: Int
    let parentID: String?
    let childrenIDs: [String]

    var url: URL {
        if relPath.isEmpty { return location.rootURL }
        return location.rootURL.appendingPathComponent(relPath, isDirectory: isDirectory)
    }

    var ext: String {
        isDirectory ? "" : (name as NSString).pathExtension.lowercased()
    }

    var isRoot: Bool { relPath.isEmpty }
    var isFolderLike: Bool { isDirectory && !isPackage }
    var canBrowse: Bool { isFolderLike && !isCondensed }
    var isPreviewableFile: Bool { !isDirectory || isPackage }

    var breadcrumb: String {
        if relPath.isEmpty { return location.label }
        return "\(location.label) / \(relPath.replacingOccurrences(of: "/", with: " / "))"
    }
}

struct ScanResult {
    var roots: [LocationID: IndexItem] = [:]
    var nodes: [String: IndexItem] = [:]
    var children: [String: [String]] = [:]
    var allIDs: [String] = []
    var errors: [LocationID: String] = [:]
    var condensedCount: Int = 0
    var packageCount: Int = 0
    var scannedAt: Date = Date()
    var duration: TimeInterval = 0
    var reusedDirectoryCount: Int = 0
    var rescannedDirectoryCount: Int = 0
}

struct CategoryMeta: Hashable {
    var title: String
    var blurb: String
    var symbol: String
    var palette: Palette
    var badge: String? = nil
}

struct MoveUndoRecord {
    let itemName: String
    let originalURL: URL
    let movedURL: URL
    let originalParentID: String
    let destinationID: String
}

struct FolderNamePrompt: Identifiable {
    enum Mode {
        case create(parentID: String)
        case rename(itemID: String)
    }

    let id = UUID()
    let mode: Mode
    let initialName: String
}

enum SidebarSection: Equatable {
    case overview
    case location(LocationID)
}

enum SortOption: String, CaseIterable, Identifiable {
    case name
    case modified
    case size

    var id: String { rawValue }
    var label: String {
        switch self {
        case .name: "按名称"
        case .modified: "按修改时间"
        case .size: "按大小"
        }
    }
}

enum SearchFilter: String, CaseIterable, Identifiable {
    case all
    case files
    case folders
    case media

    var id: String { rawValue }
    var label: String {
        switch self {
        case .all: "全部"
        case .files: "文件"
        case .folders: "文件夹"
        case .media: "图片与音视频"
        }
    }

    func includes(_ item: IndexItem) -> Bool {
        switch self {
        case .all: true
        case .files: item.isPreviewableFile
        case .folders: item.isFolderLike
        case .media: [.image, .audio, .video].contains(item.kind)
        }
    }
}
