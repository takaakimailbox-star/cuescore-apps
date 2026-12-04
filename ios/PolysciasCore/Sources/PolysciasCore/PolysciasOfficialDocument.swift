import Foundation

// Polyscias full-native Gate3 G3C (2026-11-26): the public legal page renderer (official-document.js renderOfficialMarkdown /
// appendInlineMarkdown / safeLinkUrl) for the bundled official Markdown documents (Terms of Use, Privacy Policy, Support).

public enum PolysciasOfficialDocument {
    public enum Inline: Equatable { case text(String), strong(String), code(String), link(text: String, url: String) }
    public enum Block: Equatable { case heading(level: Int, [Inline]), rule, list([[Inline]]), paragraph([Inline]) }

    /// `safeLinkUrl(value)`: http / https / mailto only (relative links are not followed in the native app).
    static func safeURL(_ value: String) -> String? {
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) else { return nil }
        return url.absoluteString
    }

    /// `appendInlineMarkdown(parent, text)`: **strong**, `code`, [text](url).
    public static func inline(_ text: String) -> [Inline] {
        let pattern = try! NSRegularExpression(pattern: "(\\*\\*([^*]+)\\*\\*|`([^`]+)`|\\[([^\\]]+)\\]\\(([^)]+)\\))")
        let ns = text as NSString
        var out: [Inline] = []
        var cursor = 0
        func append(_ s: String) { guard !s.isEmpty else { return }; if case .text(let prev)? = out.last { out[out.count - 1] = .text(prev + s) } else { out.append(.text(s)) } }
        for m in pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            append(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)))
            func group(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i)) }
            if let strong = group(2) { out.append(.strong(strong)) }
            else if let code = group(3) { out.append(.code(code)) }
            else if let label = group(4), let target = group(5) {
                if let url = safeURL(target) { out.append(.link(text: label, url: url)) } else { append(ns.substring(with: m.range)) }
            }
            cursor = m.range.location + m.range.length
        }
        append(ns.substring(from: cursor))
        return out
    }

    /// `renderOfficialMarkdown(markdown)`.
    public static func parse(_ markdown: String) -> [Block] {
        var blocks: [Block] = []
        var list: [[Inline]]?
        func closeList() { if let l = list { blocks.append(.list(l)); list = nil } }
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        for raw in lines {
            var line = raw
            while let last = line.last, last.isWhitespace { line.removeLast() }
            if line.trimmingCharacters(in: .whitespaces).isEmpty { closeList(); continue }
            if let m = line.range(of: "^#{1,6}\\s+.+$", options: .regularExpression), m.lowerBound == line.startIndex {
                closeList()
                let level = line.prefix { $0 == "#" }.count
                let text = line.dropFirst(level).drop { $0.isWhitespace }
                blocks.append(.heading(level: level, inline(String(text)))); continue
            }
            if line.range(of: "^\\s*---+\\s*$", options: .regularExpression) != nil { closeList(); blocks.append(.rule); continue }
            if let m = line.range(of: "^\\s*-\\s+", options: .regularExpression) {
                let item = String(line[m.upperBound...])
                if !item.isEmpty { if list == nil { list = [] }; list!.append(inline(item)); continue }
            }
            closeList()
            blocks.append(.paragraph(inline(line.trimmingCharacters(in: .whitespaces))))
        }
        closeList()
        return blocks
    }
}
