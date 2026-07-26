//
//  LegalMarkdownTests.swift
//  Game FindedTests
//
//  The block parser behind the in-app Terms and Privacy readers. These are the
//  only two documents it will ever see, so the cases below are drawn from what
//  those documents actually contain — headings, tiered refund tables, definition
//  lists, numbered obligations — plus the malformed inputs that would otherwise
//  make a section silently disappear.
//

import Testing
import Foundation
@testable import Game_Finded

@MainActor
struct LegalMarkdownTests {

    // MARK: - Headings

    @Test func parsesHeadingLevels() {
        let blocks = LegalMarkdown.parse("# One\n\n## Two\n\n### Three\n\n###### Six")
        #expect(blocks == [
            .heading(level: 1, text: "One"),
            .heading(level: 2, text: "Two"),
            .heading(level: 3, text: "Three"),
            .heading(level: 6, text: "Six")
        ])
    }

    @Test func hashWithoutSpaceIsNotAHeading() {
        #expect(LegalMarkdown.parse("#NotAHeading") == [.paragraph("#NotAHeading")])
    }

    @Test func sevenHashesIsNotAHeading() {
        #expect(LegalMarkdown.parse("####### Too deep") == [.paragraph("####### Too deep")])
    }

    // MARK: - Paragraphs

    @Test func joinsWrappedLinesIntoOneParagraph() {
        let blocks = LegalMarkdown.parse("You must be at least\n18 years old.")
        #expect(blocks == [.paragraph("You must be at least 18 years old.")])
    }

    @Test func blankLineSeparatesParagraphs() {
        let blocks = LegalMarkdown.parse("First.\n\nSecond.")
        #expect(blocks == [.paragraph("First."), .paragraph("Second.")])
    }

    @Test func preservesInlineMarkdownForTheRenderer() {
        // Inline syntax is AttributedString's job, so the parser must hand it
        // through untouched rather than stripping it.
        let blocks = LegalMarkdown.parse("See our [Privacy Policy](https://getkickr.com/privacy) and **agree**.")
        #expect(blocks == [.paragraph("See our [Privacy Policy](https://getkickr.com/privacy) and **agree**.")])
    }

    // MARK: - Lists

    @Test func parsesBulletedList() {
        let blocks = LegalMarkdown.parse("- Player\n- Host\n* Facility")
        #expect(blocks == [.bulleted(["Player", "Host", "Facility"])])
    }

    @Test func parsesNumberedListAndDropsSourceNumbering() {
        let blocks = LegalMarkdown.parse("1. First\n2. Second\n10. Tenth")
        #expect(blocks == [.numbered(["First", "Second", "Tenth"])])
    }

    @Test func listEndsAtBlankLine() {
        let blocks = LegalMarkdown.parse("- One\n- Two\n\nAfter.")
        #expect(blocks == [.bulleted(["One", "Two"]), .paragraph("After.")])
    }

    // MARK: - Rules

    @Test func parsesHorizontalRule() {
        #expect(LegalMarkdown.parse("---") == [.rule])
        #expect(LegalMarkdown.parse("***") == [.rule])
    }

    @Test func dashListItemIsNotMistakenForARule() {
        #expect(LegalMarkdown.parse("- item") == [.bulleted(["item"])])
    }

    // MARK: - Quotes

    @Test func parsesQuoteAndJoinsItsLines() {
        let blocks = LegalMarkdown.parse("> kickr does not\n> sell personal information.")
        #expect(blocks == [.quote("kickr does not sell personal information.")])
    }

    // MARK: - Tables

    @Test func parsesTable() {
        let markdown = """
        | Situation | Outcome |
        |---|---|
        | Player cancels more than 24 hours before kickoff | **Full refund** |
        | Player cancels within 24 hours of kickoff | No refund |
        """
        #expect(LegalMarkdown.parse(markdown) == [
            .table(headers: ["Situation", "Outcome"],
                   rows: [["Player cancels more than 24 hours before kickoff", "**Full refund**"],
                          ["Player cancels within 24 hours of kickoff", "No refund"]])
        ])
    }

    @Test func padsShortRowsToTheHeaderWidth() {
        // A ragged row would otherwise shift every later cell one column left.
        let markdown = "| A | B | C |\n|---|---|---|\n| 1 | 2 |"
        #expect(LegalMarkdown.parse(markdown) == [
            .table(headers: ["A", "B", "C"], rows: [["1", "2", ""]])
        ])
    }

    @Test func trimsRowsLongerThanTheHeader() {
        let markdown = "| A | B |\n|---|---|\n| 1 | 2 | 3 |"
        #expect(LegalMarkdown.parse(markdown) == [
            .table(headers: ["A", "B"], rows: [["1", "2"]])
        ])
    }

    @Test func tableWithoutSeparatorFallsBackToText() {
        // Better to render a stray pipe row as text than to swallow the content.
        let blocks = LegalMarkdown.parse("| A | B |\nnot a separator")
        #expect(blocks.first == .paragraph("| A | B |"))
        #expect(blocks.count == 2)
    }

    @Test func tableWithNoRowsStillParses() {
        #expect(LegalMarkdown.parse("| A | B |\n|---|---|") == [
            .table(headers: ["A", "B"], rows: [])
        ])
    }

    @Test func honorsEscapedPipeInsideACell() {
        let blocks = LegalMarkdown.parse("| Key | Value |\n|---|---|\n| Sizes | 5v5 \\| 7v7 |")
        #expect(blocks == [
            .table(headers: ["Key", "Value"], rows: [["Sizes", "5v5 | 7v7"]])
        ])
    }

    // MARK: - Whole-document behavior

    @Test func emptyDocumentProducesNoBlocks() {
        #expect(LegalMarkdown.parse("").isEmpty)
        #expect(LegalMarkdown.parse("\n\n   \n").isEmpty)
    }

    @Test func parsesAMixedDocumentInOrder() {
        let markdown = """
        # Terms

        Intro line.

        ## 7. Refunds

        | Situation | Outcome |
        |---|---|
        | Cancelled | Full refund |

        - One
        - Two

        ---
        """
        #expect(LegalMarkdown.parse(markdown) == [
            .heading(level: 1, text: "Terms"),
            .paragraph("Intro line."),
            .heading(level: 2, text: "7. Refunds"),
            .table(headers: ["Situation", "Outcome"], rows: [["Cancelled", "Full refund"]]),
            .bulleted(["One", "Two"]),
            .rule
        ])
    }
}
