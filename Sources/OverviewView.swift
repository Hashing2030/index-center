import SwiftUI

struct OverviewView: View {
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        Group {
            if store.roots.isEmpty && store.isScanning {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("正在扫描下载、桌面与文稿…")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        intro
                        ForEach(LocationID.allCases) { location in
                            locationSection(location)
                        }
                        footnote
                    }
                    .padding(.horizontal, 26)
                    .padding(.top, 22)
                    .padding(.bottom, 30)
                    .frame(maxWidth: 920, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("总览")
                .font(.system(size: 22, weight: .semibold))
            Text("下载、桌面与文稿。单击选中，双击进入或打开，按空格用 Quick Look 预览。")
                .font(.system(size: 12))
                .foregroundStyle(Color.secondary)
        }
    }

    @ViewBuilder
    private func locationSection(_ location: LocationID) -> some View {
        if let message = store.errors[location] {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.orange)
                    Text("无法读取“\(location.label)”")
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    Button("重试") { store.fullReload() }
                        .controlSize(.small)
                        .font(.system(size: 12))
                }
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
        } else if let root = store.roots[location] {
            let folders = store.topLevelFolders(for: location)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(location.label)
                        .font(.system(size: 14, weight: .semibold))
                    Text("· \(root.fileCount.formatted()) 项")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.secondary)
                    Spacer()
                    Button("查看全部") {
                        store.openLocation(location)
                    }
                    .font(.system(size: 12))
                    .buttonStyle(.link)
                }
                .padding(.horizontal, 10)
                Text(store.summary(for: root))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.secondary)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 2)

                if folders.isEmpty {
                    Text("这个位置还没有分类目录。")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                } else {
                    VStack(spacing: 0) {
                        ForEach(folders) { item in
                            CategoryRow(item: item, singleClickOpens: true)
                        }
                    }
                    .padding(.top, 3)
                }
            }
        } else {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("正在读取“\(location.label)”…")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.secondary)
            }
            .padding(.horizontal, 10)
        }
    }

    private var footnote: some View {
        VStack(alignment: .leading, spacing: 5) {
            Divider()
            Text("单击选中，按空格用 Quick Look 预览，双击进入文件夹或用默认应用打开。移动、重命名、新建和删除会直接修改磁盘；原位保留目录除外。隐藏项目与应用包内部不展开。")
            Text(store.spotlightFootline)
            Text(store.cacheFootline)
        }
        .font(.system(size: 10.5))
        .foregroundStyle(Color.secondary.opacity(0.85))
        .lineSpacing(1.5)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 8)
    }
}
