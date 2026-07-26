//
//  LegalDocumentView.swift
//  Game Finded
//
//  Reads a `LegalDocument` in-app: the Terms of Service and Privacy Policy,
//  rendered from their Markdown rather than opened in a browser. Keeping them
//  in-app means they're readable offline, they inherit Dynamic Type, and the
//  signup consent row can link straight to the exact text being agreed to.
//
//  Block structure comes from `LegalMarkdown` (pure, tested); inline syntax is
//  handed to `AttributedString(markdown:)`, which already handles **bold**,
//  *italic*, `code`, and [links](…) — including making them tappable.
//

import SwiftUI

struct PublishedLegalDocumentView: View {
    let document: LegalDocument
    @State private var viewModel: LegalDocumentReaderViewModel

    init(
        document: LegalDocument,
        legalService: LegalServicing = LegalService()
    ) {
        self.document = document
        _viewModel = State(
            initialValue: LegalDocumentReaderViewModel(legalService: legalService)
        )
    }

    var body: some View {
        switch viewModel.state {
        case .loading:
            ProgressView("Loading \(document.title)…")
                .task { await viewModel.load(document: document) }
        case .loaded(let publication):
            LegalDocumentView(document: document, publication: publication)
        case .unavailable:
            ContentUnavailableView(
                "Document unavailable",
                systemImage: "doc.badge.clock",
                description: Text("An effective approved version could not be verified.")
            )
            .navigationTitle(document.title)
        }
    }
}

struct LegalDocumentView: View {
    let document: LegalDocument
    var publication: LegalDocumentPublication?

    var body: some View {
        Group {
            if mayRenderDocument {
                documentBody
            } else {
                ContentUnavailableView(
                    "Document not published",
                    systemImage: "doc.badge.clock",
                    description: Text(
                        "This document is awaiting approved publication. Draft wording is not shown."
                    )
                )
            }
        }
        .background(Brand.background)
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
        .tint(Brand.primary)
        .toolbar {
            if mayRenderDocument {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: document.url) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share \(document.title)")
                }
            }
        }
    }

    private var documentBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if AppLegal.usesSimulatedCounselApproval {
                    simulationBanner
                }

                #if DEBUG
                if !document.isReadyToPublish { unresolvedBanner }
                #endif

                ForEach(Array(document.blocks.enumerated()), id: \.offset) { _, block in
                    LegalBlockView(block: block)
                }

                footer
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
        }
    }

    private var mayRenderDocument: Bool {
        if AppLegal.usesSimulatedCounselApproval {
            guard let publication else { return false }
            return publication.document == document &&
                publication.version == document.version &&
                publication.contentChecksum == document.contentChecksum
        }
        #if DEBUG
        return true
        #else
        guard let publication else { return false }
        return document.isReadyForPublicationRecord &&
            publication.document == document &&
            publication.version == document.version &&
            publication.contentChecksum == document.contentChecksum &&
            publication.appContentChecksum == document.contentChecksum &&
            publication.webContentChecksum == document.contentChecksum &&
            publication.approvalTimestamp != nil &&
            publication.contactReady &&
            publication.productControlsReady &&
            publication.effectiveAt <= Date()
        #endif
    }

    private var simulationBanner: some View {
        Label(
            "PRE-LAUNCH SIMULATION — this document has not been approved by counsel and is not effective.",
            systemImage: "testtube.2"
        )
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Brand.warning)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Brand.warning.opacity(0.12),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .accessibilityLabel(
            "Pre-launch simulation. This document has not been approved by counsel and is not effective."
        )
    }

    /// Version stamp, so a player reporting a problem can tell us which wording
    /// they read — and so it matches what we recorded them accepting.
    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            Divider().padding(.vertical, 8)
            Text("Version \(document.version) · Effective \(effectiveDateText)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Last updated \(lastUpdatedText)")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let contact = publication?.contactMethod, !contact.isEmpty {
                Text("Contact: \(contact)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("Also available at \(document.url.host() ?? "getkickr.com")\(document.url.path())")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.bottom, 12)
    }

    private var effectiveDateText: String {
        publication?.effectiveAt.formatted(date: .long, time: .omitted)
            ?? document.effectiveDate
    }

    private var lastUpdatedText: String {
        publication?.lastUpdatedAt.formatted(date: .long, time: .omitted)
            ?? document.lastUpdatedDate
    }

    #if DEBUG
    /// Debug-only, and deliberately loud: this document still contains bracketed
    /// business decisions and must not ship to the App Store as-is.
    private var unresolvedBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Not ready to publish", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.bold))
            Text("\(document.unresolvedDecisions.count) unresolved decision(s): "
                 + document.unresolvedDecisions.joined(separator: ", "))
                .font(.caption)
        }
        .foregroundStyle(Brand.warning)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.warning.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
    #endif
}

// MARK: - Block rendering

/// One parsed Markdown block as SwiftUI. Split out so the document body stays a
/// flat `ForEach` and each block kind is readable on its own.
private struct LegalBlockView: View {
    let block: LegalBlock

    var body: some View {
        switch block {
        case .heading(let level, let text):
            LegalInlineText(text)
                .font(headingFont(for: level))
                .padding(.top, level <= 2 ? 14 : 8)

        case .paragraph(let text):
            LegalInlineText(text)
                .font(.subheadline)
                .lineSpacing(2)

        case .bulleted(let items):
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    marker("•", item)
                }
            }

        case .numbered(let items):
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    marker("\(index + 1).", item)
                }
            }

        case .table(let headers, let rows):
            LegalTableView(headers: headers, rows: rows)

        case .quote(let text):
            LegalInlineText(text)
                .font(.subheadline)
                .padding(.leading, 12)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Brand.primary.opacity(0.5))
                        .frame(width: 3)
                }

        case .rule:
            Divider().padding(.vertical, 6)
        }
    }

    /// A hanging-indent list row: the marker keeps its own column so wrapped
    /// lines line up under the text, not under the bullet.
    private func marker(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(symbol)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(minWidth: 18, alignment: .trailing)
            LegalInlineText(text)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func headingFont(for level: Int) -> Font {
        switch level {
        case 1: .title.bold()
        case 2: .title3.bold()
        case 3: .headline
        default: .subheadline.weight(.semibold)
        }
    }
}

// MARK: - Tables

/// A pipe table. Legal documents lean on these heavily (refund tiers, retention
/// periods, CCPA categories), and they don't compress gracefully onto a phone —
/// so the grid keeps readable column widths and scrolls sideways instead of
/// squeezing every cell into three characters.
private struct LegalTableView: View {
    let headers: [String]
    let rows: [[String]]

    /// Wide enough for a short sentence, narrow enough that a three-column table
    /// still hints at the next column on an iPhone.
    private let columnWidth: CGFloat = 172

    var body: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(headers.enumerated()), id: \.offset) { _, header in
                        cell(header, isHeader: true)
                    }
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, value in
                            cell(value, isHeader: false, isAlternate: index.isMultiple(of: 2))
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Brand.line, lineWidth: 1)
            )
            .padding(.vertical, 4)
            .padding(.horizontal, 1)   // room for the stroke
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }

    private func cell(_ text: String, isHeader: Bool, isAlternate: Bool = false) -> some View {
        LegalInlineText(text)
            .font(.caption)
            .fontWeight(isHeader ? .bold : .regular)
            .frame(width: columnWidth, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(background(isHeader: isHeader, isAlternate: isAlternate))
            .overlay(alignment: .trailing) {
                Rectangle().fill(Brand.line).frame(width: 1)
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(Brand.line).frame(height: 1)
            }
    }

    private func background(isHeader: Bool, isAlternate: Bool) -> Color {
        if isHeader { return Brand.primary.opacity(0.10) }
        return isAlternate ? Brand.card : Brand.ground.opacity(0.5)
    }
}

// MARK: - Inline Markdown

/// `Text` that interprets inline Markdown, falling back to the raw string if the
/// document ever contains syntax `AttributedString` can't parse — a legal
/// document that silently renders as an empty view would be far worse than one
/// that renders its own asterisks.
struct LegalInlineText: View {
    private let raw: String

    init(_ raw: String) { self.raw = raw }

    var body: some View {
        Text(attributed)
            .tint(Brand.primary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var attributed: AttributedString {
        (try? AttributedString(
            markdown: raw,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(raw)
    }
}

// MARK: - Previews

#Preview("Terms") {
    NavigationStack { LegalDocumentView(document: .termsOfService) }
}

#Preview("Privacy") {
    NavigationStack { LegalDocumentView(document: .privacyPolicy) }
}
