import Foundation

struct CuratedFolder {
    let id: String
    let meta: CategoryMeta
}

final class Curation {
    static let shared = Curation()

    let folders: [String: CuratedFolder]
    let overviewOrder: [LocationID: [String]]
    let pinnedIDs: [String]
    let condensedIDs: Set<String>
    let protectedIDs: Set<String>
    let condensedVisibleFiles: [String: [String]]

    private init() {
        let entries: [CuratedFolder] = [
            CuratedFolder(
                id: "downloads::01_安装包",
                meta: CategoryMeta(
                    title: "安装包",
                    blurb: "应用程序安装包与磁盘映像。",
                    symbol: "shippingbox.fill",
                    palette: .blue
                )
            ),
            CuratedFolder(
                id: "downloads::02_学习",
                meta: CategoryMeta(
                    title: "数学错题",
                    blurb: "错题资料与打印版。",
                    symbol: "pencil.and.ruler.fill",
                    palette: .orange
                )
            ),

            CuratedFolder(
                id: "desktop::01_学习",
                meta: CategoryMeta(
                    title: "学习资料",
                    blurb: "学习资料与文档。",
                    symbol: "book.closed.fill",
                    palette: .orange
                )
            ),
            CuratedFolder(
                id: "desktop::02_图片截屏",
                meta: CategoryMeta(
                    title: "图片与截屏",
                    blurb: "图片与截屏收藏。",
                    symbol: "photo.on.rectangle.angled",
                    palette: .pink
                )
            ),
            CuratedFolder(
                id: "desktop::03_音乐音频",
                meta: CategoryMeta(
                    title: "音乐与音频",
                    blurb: "音乐、音频与工程文件。",
                    symbol: "music.note",
                    palette: .purple
                )
            ),
            CuratedFolder(
                id: "desktop::04_电子书",
                meta: CategoryMeta(
                    title: "电子书",
                    blurb: "电子书与阅读资料。",
                    symbol: "books.vertical.fill",
                    palette: .brown
                )
            ),
            CuratedFolder(
                id: "desktop::05_游戏",
                meta: CategoryMeta(
                    title: "游戏与实例",
                    blurb: "游戏、实例与使用说明。",
                    symbol: "gamecontroller.fill",
                    palette: .green
                )
            ),

            CuratedFolder(
                id: "documents::01_学习",
                meta: CategoryMeta(
                    title: "学习资料",
                    blurb: "学习资料与文档。",
                    symbol: "book.closed.fill",
                    palette: .orange
                )
            ),
            CuratedFolder(
                id: "documents::02_图片",
                meta: CategoryMeta(
                    title: "图片",
                    blurb: "图片素材。",
                    symbol: "photo.fill",
                    palette: .pink
                )
            ),
            CuratedFolder(
                id: "documents::03_知识库",
                meta: CategoryMeta(
                    title: "知识库",
                    blurb: "离线知识库。",
                    symbol: "globe.americas.fill",
                    palette: .teal
                )
            ),
            CuratedFolder(
                id: "documents::04_游戏",
                meta: CategoryMeta(
                    title: "游戏",
                    blurb: "游戏与相关文件。",
                    symbol: "gamecontroller.fill",
                    palette: .green
                )
            ),
            CuratedFolder(
                id: "documents::05_杂项",
                meta: CategoryMeta(
                    title: "杂项",
                    blurb: "其他归档资料。",
                    symbol: "archivebox.fill",
                    palette: .yellow
                )
            ),
            CuratedFolder(
                id: "documents::QQ2分身",
                meta: CategoryMeta(
                    title: "QQ2 分身",
                    blurb: "独立应用数据，由外部应用依赖，保持原位。",
                    symbol: "bubble.left.and.bubble.right.fill",
                    palette: .slate,
                    badge: "原位保留 · 已收起"
                )
            ),
            CuratedFolder(
                id: "documents::calibre书库",
                meta: CategoryMeta(
                    title: "Calibre 书库",
                    blurb: "外部书库目录，移动后会导致书库失联。",
                    symbol: "books.vertical.fill",
                    palette: .brown,
                    badge: "原位保留"
                )
            ),
            CuratedFolder(
                id: "documents::untitled folder",
                meta: CategoryMeta(
                    title: "工作区",
                    blurb: "工作区目录，文件较多；保持原位并在索引中收起。",
                    symbol: "hammer.fill",
                    palette: .indigo,
                    badge: "原位保留 · 已收起"
                )
            )
        ]

        self.folders = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
        self.overviewOrder = [
            .downloads: ["downloads::01_安装包", "downloads::02_学习"],
            .desktop: [
                "desktop::01_学习", "desktop::02_图片截屏", "desktop::03_音乐音频",
                "desktop::04_电子书", "desktop::05_游戏"
            ],
            .documents: [
                "documents::01_学习", "documents::02_图片", "documents::03_知识库",
                "documents::04_游戏", "documents::05_杂项",
                "documents::QQ2分身", "documents::calibre书库", "documents::untitled folder"
            ]
        ]
        self.pinnedIDs = [
            "downloads::01_安装包",
            "desktop::03_音乐音频",
            "desktop::04_电子书",
            "documents::03_知识库"
        ]
        self.condensedIDs = ["documents::QQ2分身", "documents::untitled folder"]
        self.protectedIDs = ["documents::QQ2分身", "documents::calibre书库", "documents::untitled folder"]
        self.condensedVisibleFiles = ["documents::untitled folder": ["工作区索引.md"]]
    }

    func meta(for item: IndexItem) -> CategoryMeta {
        if let curated = folders[item.id] { return curated.meta }
        if item.isRoot {
            return CategoryMeta(
                title: item.location.label,
                blurb: item.location.summary,
                symbol: item.location.symbol,
                palette: item.location.palette
            )
        }
        if item.parentID == item.location.rootID {
            if item.isFolderLike {
                return CategoryMeta(
                    title: item.name,
                    blurb: "新出现的目录，尚未归类。",
                    symbol: "folder.badge.questionmark",
                    palette: .slate,
                    badge: "待归类"
                )
            }
            return CategoryMeta(
                title: item.name,
                blurb: "根目录文件",
                symbol: item.kind.symbol,
                palette: item.kind.palette
            )
        }
        return CategoryMeta(
            title: item.name,
            blurb: item.isFolderLike ? "文件夹" : item.kind.label,
            symbol: item.isFolderLike ? "folder.fill" : item.kind.symbol,
            palette: item.isFolderLike ? .blue : item.kind.palette
        )
    }

    func rank(of id: String, in location: LocationID) -> Int? {
        overviewOrder[location]?.firstIndex(of: id)
    }

    func isProtected(_ id: String) -> Bool { protectedIDs.contains(id) }
    func isCondensed(_ id: String) -> Bool { condensedIDs.contains(id) }
}
