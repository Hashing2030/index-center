import SwiftUI
import Foundation

/// A small, native Markdown reader for the preview pane.
///
/// Quick Look's Markdown generator renders tables for a wide page, which turns
/// into unreadable two-character columns in a narrow inspector. This view keeps
/// table rows as label/value blocks and lets everything else use the full pane
/// width. It intentionally supports only reading-oriented Markdown.
struct MarkdownPreview: View {
    let url: URL
    let refreshToken: Int

    @State private var blocks: [MarkdownBlock] = []
    @State private var state: LoadState = .loading

    private enum LoadState: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    var body: some View {
        Group {
            switch state {
            case .loading:
                ProgressView()
                    .controlSize(.small)
            case .failed(let message):
                VStack(spacing: 6) {
                    Image(systemName: "doc.text")
                        .foregroundStyle(Color.secondary)
                    Text(message)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(16)
            case .loaded:
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                            MarkdownBlockView(block: block)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: "\(url.path)|\(refreshToken)") {
            state = .loading
            do {
                let source = try String(contentsOf: url, encoding: .utf8)
                guard !Task.isCancelled else { return }
                blocks = MarkdownBlock.parse(source)
                state = .loaded
            } catch {
                guard !Task.isCancelled else { return }
                state = .failed("无法读取这个 Markdown 文件")
            }
        }
    }
}

private struct MarkdownBlockView: View {
    let block: MarkdownBlock

    var body: some View {
        switch block {
        case .heading(let level, let text):
            Text(inlineMarkdown(text))
                .font(.system(size: headingSize(level), weight: .semibold))
                .foregroundStyle(Color.primary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .padding(.top, level <= 2 ? 4 : 1)

        case .paragraph(let text):
            Text(inlineMarkdown(text))
                .font(.system(size: 13))
                .lineSpacing(3)
                .foregroundStyle(Color.primary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

        case .quote(let text):
            Text(inlineMarkdown(text))
                .font(.system(size: 12))
                .lineSpacing(2)
                .foregroundStyle(Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .padding(.leading, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(Color.secondary.opacity(0.35))
                        .frame(width: 2)
                }

        case .list(let items):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(item.marker)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color.secondary)
                            .frame(width: item.marker == "•" ? 10 : 22, alignment: .trailing)
                        Text(inlineMarkdown(item.text))
                            .font(.system(size: 13))
                            .lineSpacing(2)
                            .foregroundStyle(Color.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                    .padding(.leading, CGFloat(item.level) * 12)
                }
            }

        case .code(let code):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Color.primary)
                    .fixedSize(horizontal: true, vertical: false)
                    .textSelection(.enabled)
                    .padding(10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

        case .table(let headers, let rows):
            MarkdownTableView(headers: headers, rows: rows)

        case .rule:
            Divider()
        }
    }

    private func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: return 21
        case 2: return 15.5
        case 3: return 14
        default: return 13
        }
    }
}

private struct MarkdownTableView: View {
    let headers: [String]
    let rows: [[String]]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !headers.isEmpty {
                Text(headers.joined(separator: " · "))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                    .padding(.bottom, 2)
            }

            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                VStack(alignment: .leading, spacing: 3) {
                    if let first = row.first, !first.isEmpty {
                        Text(inlineMarkdown(first))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Color.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }

                    ForEach(Array(row.dropFirst().enumerated()), id: \.offset) { column, cell in
                        if headers.count > 2, headers.indices.contains(column + 1) {
                            Text(headers[column + 1])
                                .font(.system(size: 10.5))
                                .foregroundStyle(Color.secondary)
                        }
                        Text(inlineMarkdown(cell))
                            .font(.system(size: 13))
                            .lineSpacing(3)
                            .foregroundStyle(Color.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)

                if index < rows.count - 1 {
                    Divider().opacity(0.45)
                }
            }
        }
    }
}

private func inlineMarkdown(_ text: String) -> AttributedString {
    var options = AttributedString.MarkdownParsingOptions()
    options.interpretedSyntax = .inlineOnlyPreservingWhitespace
    return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
}

private enum MarkdownBlock {
    case heading(level: Int, text: String)
    case paragraph(String)
    case quote(String)
    case list([MarkdownListItem])
    case code(String)
    case table(headers: [String], rows: [[String]])
    case rule

    static func parse(_ source: String) -> [MarkdownBlock] {
        let normalized = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var index = 0

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                index += 1
                continue
            }

            // Fenced code block.
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let fence = String(trimmed.prefix(3))
                index += 1
                var code: [String] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    if candidate.hasPrefix(fence) {
                        index += 1
                        break
                    }
                    code.append(lines[index])
                    index += 1
                }
                blocks.append(.code(code.joined(separator: "\n")))
                continue
            }

            if let heading = parseHeading(trimmed) {
                blocks.append(.heading(level: heading.level, text: heading.text))
                index += 1
                continue
            }

            if isHorizontalRule(trimmed) {
                blocks.append(.rule)
                index += 1
                continue
            }

            // Markdown table. The separator line is the definitive signal.
            if line.contains("|"), index + 1 < lines.count, isTableSeparator(lines[index + 1]) {
                let headers = splitTableRow(line)
                index += 2
                var rows: [[String]] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    guard !candidate.isEmpty, candidate.contains("|") else { break }
                    let cells = splitTableRow(lines[index])
                    guard !cells.isEmpty else { break }
                    rows.append(cells)
                    index += 1
                }
                if !rows.isEmpty {
                    blocks.append(.table(headers: headers, rows: rows))
                }
                continue
            }

            if trimmed.hasPrefix(">") {
                var quoted: [String] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    guard candidate.hasPrefix(">") else { break }
                    var content = String(candidate.dropFirst())
                    if content.hasPrefix(" ") { content.removeFirst() }
                    quoted.append(content)
                    index += 1
                }
                blocks.append(.quote(quoted.joined(separator: "\n")))
                continue
            }

            if let firstItem = parseListItem(line) {
                var items = [firstItem]
                index += 1
                while index < lines.count {
                    let candidate = lines[index]
                    let candidateTrimmed = candidate.trimmingCharacters(in: .whitespaces)
                    if candidateTrimmed.isEmpty { break }
                    if let item = parseListItem(candidate) {
                        items.append(item)
                        index += 1
                    } else if candidate.hasPrefix(" ") || candidate.hasPrefix("\t") {
                        // Continuation line for the previous list item.
                        let last = items.count - 1
                        items[last].text += " " + candidateTrimmed
                        index += 1
                    } else {
                        break
                    }
                }
                blocks.append(.list(items))
                continue
            }

            // Paragraph: consume soft-wrapped lines until the next block.
            var paragraph: [String] = [line]
            index += 1
            while index < lines.count {
                let candidate = lines[index]
                let candidateTrimmed = candidate.trimmingCharacters(in: .whitespaces)
                if candidateTrimmed.isEmpty { break }
                if candidateTrimmed.hasPrefix("```") || candidateTrimmed.hasPrefix("~~~") { break }
                if candidateTrimmed.hasPrefix(">") { break }
                if parseHeading(candidateTrimmed) != nil { break }
                if isHorizontalRule(candidateTrimmed) { break }
                if parseListItem(candidate) != nil { break }
                if candidate.contains("|"), index + 1 < lines.count, isTableSeparator(lines[index + 1]) { break }
                paragraph.append(candidateTrimmed)
                index += 1
            }
            blocks.append(.paragraph(paragraph.joined(separator: " ")))
        }

        return blocks
    }

    private static func parseHeading(_ line: String) -> (level: Int, text: String)? {
        var level = 0
        for character in line {
            if character == "#" { level += 1 } else { break }
        }
        guard (1...6).contains(level), line.count > level else { return nil }
        var rest = line.dropFirst(level)
        guard rest.first == " " || rest.first == "\t" else { return nil }
        rest = rest.drop(while: { $0 == " " || $0 == "\t" })
        return (level, String(rest))
    }

    private static func isHorizontalRule(_ line: String) -> Bool {
        let compact = line.filter { $0 != " " && $0 != "\t" }
        guard compact.count >= 3, let first = compact.first, "-*_".contains(first) else { return false }
        return compact.allSatisfy { $0 == first }
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("-") else { return false }
        let cells = splitTableRow(trimmed)
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            let core = cell.replacingOccurrences(of: ":", with: "")
            return core.count >= 3 && core.allSatisfy { $0 == "-" }
        }
    }

    private static func splitTableRow(_ line: String) -> [String] {
        var text = line.trimmingCharacters(in: .whitespaces)
        while text.hasPrefix("|") { text.removeFirst() }
        while text.hasSuffix("|") { text.removeLast() }
        guard !text.isEmpty else { return [] }
        return text.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func parseListItem(_ line: String) -> MarkdownListItem? {
        let leading = line.prefix(while: { $0 == " " || $0 == "\t" }).count
        let level = leading / 2
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)

        for bullet in ["-", "*", "+"] where trimmed.hasPrefix(bullet + " ") {
            let text = String(trimmed.dropFirst(2))
            return MarkdownListItem(marker: "•", text: text, level: level)
        }

        if let space = trimmed.firstIndex(of: " ") {
            let token = trimmed[..<space]
            if token.count >= 2, token.last == "." || token.last == ")" {
                let digits = token.dropLast()
                if digits.allSatisfy({ $0.isNumber }) {
                    return MarkdownListItem(marker: String(token), text: String(trimmed[trimmed.index(after: space)...]), level: level)
                }
            }
        }
        return nil
    }
}

private struct MarkdownListItem {
    let marker: String
    var text: String
    let level: Int
}
