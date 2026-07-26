//
//  LegalMarkdown.swift
//  Game Finded
//
//  A tiny, pure Markdown *block* parser, written for one job: rendering the
//  Terms of Service and Privacy Policy in-app without pulling in a dependency
//  or a web view. It splits a document into headings, paragraphs, lists,
//  tables, quotes, and rules — everything the legal documents actually use.
//
//  Inline syntax (**bold**, *italic*, `code`, [links](…)) is deliberately NOT
//  handled here: SwiftUI's `AttributedString(markdown:)` already does it, and
//  the renderer calls that on each block's raw text. Keeping this type free of
//  SwiftUI is what makes it unit-testable.
//

import Foundation

// MARK: - Blocks

/// One renderable chunk of a legal document.
enum LegalBlock: Equatable, Identifiable {
    /// `# Heading` … `###### Heading`. Level is clamped to 1…6.
    case heading(level: Int, text: String)
    /// A run of consecutive non-blank lines, joined into one flowing paragraph.
    case paragraph(String)
    /// `- item` / `* item`.
    case bulleted([String])
    /// `1. item` — the source numbering is discarded; the renderer re-numbers.
    case numbered([String])
    /// A pipe table. `rows` never includes the header or the `---` separator.
    case table(headers: [String], rows: [[String]])
    /// `> quoted` — call-out styling in the renderer.
    case quote(String)
    /// `---` horizontal rule.
    case rule

    /// Stable within a parse: blocks are identified by their position, which the
    /// parser assigns via `LegalMarkdown.parse`. Equatable ignores it by design,
    /// so tests can compare parsed output against literals.
    var id: String {
        switch self {
        case .heading(let level, let text): "h\(level):\(text)"
        case .paragraph(let text): "p:\(text.prefix(64))"
        case .bulleted(let items): "ul:\(items.first ?? "")\(items.count)"
        case .numbered(let items): "ol:\(items.first ?? "")\(items.count)"
        case .table(let headers, let rows): "tbl:\(headers.joined(separator: "|")):\(rows.count)"
        case .quote(let text): "q:\(text.prefix(64))"
        case .rule: "hr"
        }
    }
}

// MARK: - Parser

enum LegalMarkdown {

    /// Splits a Markdown document into blocks, top to bottom.
    ///
    /// The parser is line-oriented and greedy: it looks at the first line of a
    /// run, decides what kind of block starts there, then consumes every
    /// following line that belongs to the same block. Unrecognized lines fall
    /// through to `.paragraph`, so a malformed document still renders as text
    /// rather than disappearing.
    static func parse(_ markdown: String) -> [LegalBlock] {
        var blocks: [LegalBlock] = []
        let lines = markdown.components(separatedBy: .newlines)
        var index = 0

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Blank lines only separate blocks.
            if trimmed.isEmpty {
                index += 1
                continue
            }

            if isRule(trimmed) {
                blocks.append(.rule)
                index += 1
            } else if let heading = heading(from: trimmed) {
                blocks.append(heading)
                index += 1
            } else if isTableRow(trimmed) {
                let (block, next) = table(from: lines, at: index)
                if let block { blocks.append(block) }
                index = next
            } else if isQuote(trimmed) {
                let (text, next) = run(from: lines, at: index, while: isQuote) { stripMarker($0, prefixLength: 1) }
                blocks.append(.quote(text.joined(separator: " ")))
                index = next
            } else if isBullet(trimmed) {
                let (items, next) = run(from: lines, at: index, while: isBullet) { stripMarker($0, prefixLength: 1) }
                blocks.append(.bulleted(items))
                index = next
            } else if isNumbered(trimmed) {
                let (items, next) = run(from: lines, at: index, while: isNumbered) { stripNumberMarker($0) }
                blocks.append(.numbered(items))
                index = next
            } else {
                // A paragraph runs until a blank line or the start of any other block.
                let (parts, next) = run(from: lines, at: index, while: { !startsNewBlock($0) }) { $0 }
                let text = parts.joined(separator: " ").trimmingCharacters(in: .whitespaces)
                if !text.isEmpty { blocks.append(.paragraph(text)) }
                index = next
            }
        }

        return blocks
    }

    // MARK: - Line classification

    /// `---`, `***`, `___` (three or more of the same character).
    private static func isRule(_ line: String) -> Bool {
        guard line.count >= 3 else { return false }
        return ["-", "*", "_"].contains { marker in
            line.allSatisfy { String($0) == marker }
        }
    }

    private static func heading(from line: String) -> LegalBlock? {
        let hashes = line.prefix { $0 == "#" }.count
        guard hashes >= 1, hashes <= 6 else { return nil }
        let rest = line.dropFirst(hashes)
        // `#Tag` isn't a heading — Markdown requires the space.
        guard rest.first == " " else { return nil }
        return .heading(level: hashes, text: rest.trimmingCharacters(in: .whitespaces))
    }

    private static func isTableRow(_ line: String) -> Bool { line.hasPrefix("|") }
    private static func isQuote(_ line: String) -> Bool { line.hasPrefix(">") }

    private static func isBullet(_ line: String) -> Bool {
        (line.hasPrefix("- ") || line.hasPrefix("* ")) && !isRule(line)
    }

    private static func isNumbered(_ line: String) -> Bool {
        let digits = line.prefix { $0.isNumber }
        guard !digits.isEmpty else { return false }
        return line.dropFirst(digits.count).hasPrefix(". ")
    }

    /// Whether a line would begin a block of its own, and so must not be swallowed
    /// into the paragraph currently being accumulated.
    private static func startsNewBlock(_ line: String) -> Bool {
        line.isEmpty
            || isRule(line)
            || heading(from: line) != nil
            || isTableRow(line)
            || isQuote(line)
            || isBullet(line)
            || isNumbered(line)
    }

    // MARK: - Runs

    /// Consumes consecutive lines matching `predicate`, applying `transform` to
    /// each, and returns them plus the index of the first line that didn't match.
    /// Lines are trimmed before both the test and the transform.
    private static func run(
        from lines: [String],
        at start: Int,
        while predicate: (String) -> Bool,
        transform: (String) -> String
    ) -> ([String], Int) {
        var collected: [String] = []
        var index = start
        while index < lines.count {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            guard predicate(trimmed) else { break }
            collected.append(transform(trimmed))
            index += 1
        }
        // A predicate that rejects the very first line would loop forever upstream.
        return (collected, max(index, start + 1))
    }

    /// Drops a leading `-`/`*`/`>` marker and the whitespace after it.
    private static func stripMarker(_ line: String, prefixLength: Int) -> String {
        String(line.dropFirst(prefixLength)).trimmingCharacters(in: .whitespaces)
    }

    /// Drops a leading `12. ` ordered-list marker.
    private static func stripNumberMarker(_ line: String) -> String {
        let digits = line.prefix { $0.isNumber }.count
        return String(line.dropFirst(digits + 1)).trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Tables

    /// Reads a GitHub-style pipe table starting at `start`. The first row is the
    /// header, the second must be the `|---|---|` separator; anything else means
    /// this wasn't really a table, so the caller gets `nil` and the line is
    /// re-read as a paragraph.
    private static func table(from lines: [String], at start: Int) -> (LegalBlock?, Int) {
        let headers = cells(in: lines[start])
        let separatorIndex = start + 1
        guard separatorIndex < lines.count else {
            return (.paragraph(lines[start].trimmingCharacters(in: .whitespaces)), start + 1)
        }
        let separator = lines[separatorIndex].trimmingCharacters(in: .whitespaces)
        guard isTableRow(separator), isSeparatorRow(separator) else {
            return (.paragraph(lines[start].trimmingCharacters(in: .whitespaces)), start + 1)
        }

        var rows: [[String]] = []
        var index = separatorIndex + 1
        while index < lines.count {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            guard isTableRow(trimmed) else { break }
            // Pad or trim so every row lines up with the header — a ragged row
            // would otherwise silently drop a cell in the rendered grid.
            var row = cells(in: trimmed)
            if row.count < headers.count {
                row.append(contentsOf: Array(repeating: "", count: headers.count - row.count))
            } else if row.count > headers.count {
                row = Array(row.prefix(headers.count))
            }
            rows.append(row)
            index += 1
        }

        return (.table(headers: headers, rows: rows), index)
    }

    /// A separator row is pipes, dashes, colons, and spaces only — and at least
    /// one dash, so an all-empty row isn't mistaken for one.
    private static func isSeparatorRow(_ line: String) -> Bool {
        let allowed = Set("|-: ")
        return line.contains("-") && line.allSatisfy { allowed.contains($0) }
    }

    /// Splits `| a | b |` into `["a", "b"]`, honoring `\|` as a literal pipe.
    private static func cells(in line: String) -> [String] {
        var cells: [String] = []
        var current = ""
        var escaped = false
        for character in line.trimmingCharacters(in: .whitespaces) {
            if escaped {
                current.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "|" {
                cells.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        cells.append(current)
        // The leading and trailing pipes produce empty edge cells; drop them.
        if cells.first?.trimmingCharacters(in: .whitespaces).isEmpty == true { cells.removeFirst() }
        if cells.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { cells.removeLast() }
        return cells.map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
