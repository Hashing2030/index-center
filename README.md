<p align="center">
  <img src="Resources/AppIcon-1024.png" width="112" alt="索引中心图标">
</p>

# 索引中心 · Index Center

一个原生 macOS 本地资料中心：把「下载、桌面、文稿」整理成清晰的列表，支持搜索、空格 Quick Look、新建／重命名／移动／删除文件夹，并按目录缓存实现增量索引。它还能用 OhMyGPT 的文本向量搜索文档正文的大概内容。它同时提供只监听本机的 JSON 接口，让 AI 直接读取完整页面状态并执行操作，不需要靠截图猜界面。

> 当前版本：1.2.1（Apple Silicon / macOS 14 及以上）。应用为本地构建的 ad-hoc 签名版本，未做 Apple 公证。除开启“文档内容搜索”后向 OhMyGPT 发送文档正文或 OCR 文本外，应用没有遥测或远程服务。

## 下载安装

- 到 [Releases](https://github.com/Hashing2030/index-center/releases/latest) 下载 `IndexCenter-1.2.1-arm64.dmg`。
- 打开 DMG，把「索引中心.app」拖进 `Applications`。
- 首次打开若被 Gatekeeper 拦住，请在访达里右键应用选择「打开」，或到「系统设置 → 隐私与安全性」点「仍要打开」。只有在信任来源时才这样做。
- 第一次扫描会请求访问「下载、桌面、文稿」。拒绝后对应位置会显示读取错误，可在系统设置里重新授权。

## 它能做什么

- **列表浏览**：按位置、分类、文件夹层级展示内容；单击选中，双击文件夹进入，双击文件用默认应用打开。
- **空格预览**：选中任意项目后按 `空格`，用 macOS 原生 Quick Look 浮窗打开大预览；再按空格或 `Esc` 关闭。主列表不再被常驻预览栏压窄。
- **搜索与排序**：应用内搜索名称、路径、类型和自动摘要；支持按名称、修改时间、大小排序。
- **文档内容搜索**：工具栏打开“文档内容搜索”，输入大概内容即可按向量相似度找文档；只索引文档正文，不识别图片、不做 OCR。
- **真实文件操作**：
  - 当前文件夹顶部「新建文件夹」；选中文件夹后「重命名…」；
  - 把项目拖到面包屑路径或任意文件夹行即可移动；移动后顶部出现「撤销移动」；
  - 删除先确认，整个文件夹（连同内容）移到系统废纸篓，仍可恢复；
  - 重名、非法名称以及标记为「原位保留」的目录会被拒绝，避免误伤。
- **目录简介**：栏目摘要由当前子项、类型和大小实时生成，不是写死的过时文案。
- **增量索引**：启动先读缓存，未变目录直接复用；FSEvents 只触发受影响目录；完整重扫由 `⌘R` 或菜单手动发起。
- **Spotlight 深链**：把精选条目写入 CoreSpotlight；显式索引的目录与文件在系统聚焦里可见时，回车会回到本应用定位。
- **AI 可读写接口**：见下文；整页状态是结构化 JSON，界面和接口共用同一份状态。

## 文档内容搜索（OhMyGPT 文本向量）

在工具栏点击“文档内容搜索”，把 OhMyGPT API Key 填进面板；Key 存在 macOS 钥匙串的 `org.indexcenter.ohmygpt` / `apiKey`，不写入仓库或偏好设置。保存后点“建立内容索引”。

- 索引文档正文和截图/文字图片中的文字：Markdown、TXT、PDF 文本层、Word、RTF、ODT 等（PDF 用 PDFKit，Word/RTF/ODT 经系统 `textutil` 抽取）；图片用 macOS **本地 Vision OCR** 识别中英文字，原图不上传，不做图片描述或“以图搜图”。带相机 EXIF/TIFF 元数据（厂商、机型、镜头、曝光、焦距、ISO、GPS 等）或以 `L####` 命名的相机照片会自动跳过 OCR，不进入内容索引；截图和普通文字图片仍继续 OCR。音频、视频、压缩包不进去；扫描版 PDF 目前仍不做 OCR，没有文本层时会被记录为空。
- 通过 `https://api.ohmygpt.com/v1/embeddings` 调用 `cohere/embed-v5.0-fast`。只发送文档正文或 OCR 识别出的文字分块，不发送图片本身或文件名列表；该云端功能默认关闭，保存 Key 并点建立索引后才开始。
- 正文按约 700 字（80 字重叠）切块，文件记录用原始文件 SHA-256，片段用文本哈希；索引和向量保存在 `~/Library/Application Support/IndexCenter/content-index.sqlite`。
- 首次建立后默认开启“自动增量”：启动、FSEvents 变化和手动“更新内容索引”都只处理新增或内容变化（size/mtime 或内容哈希变化）的文档与图片；只被打开、Quick Look 预览、重命名或移动但内容未变时，不重新 OCR、不重新请求云端 embedding，已有段落向量直接复用。修改文件时也只向量化新增/变化片段。
- 首次建立前先确认上传范围和费用；逐文件上限 60 MB、PDF 最多 200 页或 300,000 字符；图片按最长边 3000 像素在本机做 OCR。游戏资源等候选之外的文件不会发送。

## 快捷键

| 快捷键 | 动作 |
| --- | --- |
| `⌃⌥Space` | 全局显示／隐藏窗口（应用常驻菜单栏） |
| `⌘Space` | 在系统聚焦里搜索「索引中心」启动应用 |
| `空格` | 用 Quick Look 打开／关闭所选项目的预览 |
| `Esc` | 关闭 Quick Look 预览 |
| `⌘F` | 搜索 |
| `⌘1` / `⌘2` / `⌘3` / `⌘4` | 总览／下载／桌面／文稿 |
| `⌘R` | 完整重扫 |

## 安装、构建与测试

环境：macOS 14 或更高，Swift 命令行工具（无需 Xcode）。默认目标为 `arm64-apple-macos14.0`。

```sh
./build.sh             # 构建到 .build/索引中心.app
./build.sh --install   # 另外安装到 ~/Applications 并创建桌面入口
```

构建脚本优先使用 macOS 26.5 SDK 的 CLT 路径，找不到时回退到 `xcrun --show-sdk-path`。这样可以避开 macOS 27 命令行工具中 SwiftUI 宏插件缺失的问题。

自检工具都在 `Tools/<名称>/main.swift`，把 `Sources/*.swift` 中除 `IndexCenterApp.swift` 之外的文件一起编译即可：

- `SelfTest`：扫描完整性、根位置与父子索引一致性。
- `CacheTest`：未变目录复用、序列化往返、增删和原地修改后的增量重扫。
- `WatchTest`：FSEvents 实时创建／删除。
- `OperationTest`：移动、撤销、同名保护、递归移到废纸篓。
- `FolderOpsTest`：真实磁盘上的新建与重命名、子项跟随、受保护目录拒绝。
- `ContentIndexTest`：内容分块、本地 Vision OCR、第一次建立、未变跳过、touch/打开不重算、改名复用、修改只增量、删除清理和向量搜索。
- `SpotlightRouteTest`：聚焦条目的文件／目录／总览／失效路由。
- `Tools/indexcenter-ctl`：调用正在运行的本地 AI 接口。

测试会在 `~/Downloads` 创建临时目录并清理，不会修改用户现有的资料文件。应用内的写操作都直接调用 `FileManager`，索引随后重扫受影响目录。

## 给 AI / 自动化的本地接口

应用运行后在 `127.0.0.1` 的随机端口提供 JSON 接口，实际端口写在：

```text
~/Library/Application Support/IndexCenter/automation.port
```

接口只绑定本机回环地址、**没有额外的身份认证**；任何能在这台 Mac 上运行的本地程序都可以调用。不要把这个端口转发到外网。端口文件权限设为 `0600`。

- `GET /health`：存活检查与端口。
- `GET /schema`：全部命令与参数说明。
- `GET /state`：整页状态——`view`、`section`、`path`、`items`、`selected`、`overview`、`dialogs`、`preview.visible`、`lastMoveUndo`、`contentIndex`、`contentSearch`、`stats` 和可用命令。每个条目有 id、标题、名称、真实路径、类型、大小、修改时间、摘要与 `canBrowse / canModify / canRename / canCreateChildren`。
- `POST /command`：发送一个 JSON 命令；响应包含 `ok`、`message` 以及执行后的 `state`。

命令覆盖：`openOverview`、`openLocation`、`openFolder`、`goBack`、`search`、`clearSearch`、`sort`、`select`、`clearSelection`、`preview`、`newFolder`、`renameFolder`、`move`、`delete`、`undoMove`、`refresh`、`openExternal`、`revealInFinder`、`dismissDialogs`，以及 `contentSearch`、`clearContentSearch`、`startContentIndex`、`setContentAutoUpdate`。删除必须带 `"confirm": true`；文件和文件夹修改会进入异步重扫，轮询 `state.stats.isScanning` 等到 false。内容搜索返回前请轮询 `state.contentSearch.isSearching`；API 不能在未认证的本地端口里设置 Key（只能在界面/钥匙串配置）。

```sh
TOOL="$PWD/Tools/indexcenter-ctl"
"$TOOL" state
"$TOOL" schema
"$TOOL" command '{"action":"openLocation","location":"downloads"}'
"$TOOL" command '{"action":"select","id":"downloads::下载索引.md"}'
"$TOOL" command '{"action":"preview","show":true}'
```

## 隐私与数据

- 仓库不包含用户资料、索引正文、账号密码、API token 或浏览器数据；`.build`、`.DS_Store` 等本机产物已忽略。
- 应用只读取用户允许访问的下载、桌面、文稿三个位置；索引缓存位于 `~/Library/Application Support/IndexCenter/scan-cache.plist`。
- 开启文档内容搜索后，应用会把候选文档正文或图片 OCR 后的文字分块发送到 `api.ohmygpt.com` 生成向量；图片本身、音频、视频不会上传。图片文字用 macOS Vision 在本机识别（不做图片描述/以图搜图）；不启用该功能就不会发起内容检索请求。应用没有遥测或其他远程服务；Quick Look 预览由 macOS 及其扩展提供，是否联网取决于系统扩展本身。
- `Sources/Curation.swift` 里的分类标签、保护／折叠目录 ID 是为特定目录布局提供的示例配置，可按自己的目录修改；不包含文件内容。
- DMG 与仓库中不包含 GitHub token。发布时从系统钥匙串读取凭据，不会把凭据写进文件或 Git 远程 URL。

## 目录结构

```text
Sources/                 SwiftUI + AppKit 源码
Resources/               Info.plist、应用图标
Tools/                   自检工具、接口 CLI、图标生成脚本
build.sh                 构建与安装脚本
```

主要模块：`IndexScanner`（扫描与目录摘要）、`ScanCache`（缓存）、`FileSystemWatcher`（FSEvents）、`LibraryStore`（状态与文件操作）、`QuickLookPreviewController`（空格预览）、`ContentExtractor` / `ContentIndexEngine` / `ContentIndexDatabase` / `ContentIndexStore`（文档正文与增量向量索引）、`AutomationServer`（本地 AI 接口）、`SpotlightIndexer`（系统聚焦索引）。
