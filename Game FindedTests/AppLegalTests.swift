//
//  AppLegalTests.swift
//  Game FindedTests
//
//  Pins the company identity: the operating entity is named exactly once, in one
//  place, and every derived string (copyright, footer, agreement copy) reads off
//  it. If someone renames the LLC, these are the tests that catch the surfaces
//  that were missed.
//

import Testing
@testable import Game_Finded

struct AppLegalTests {

    // MARK: - Identity

    @Test func namesTheColoradoOperatingEntity() {
        #expect(AppLegal.entityName == "kickr LLC")
        #expect(AppLegal.formationState == "Colorado")
        #expect(AppLegal.entityDescription == "kickr LLC, a Colorado limited liability company")
    }

    @Test func operatorLineReadsAsASentence() {
        #expect(AppLegal.operatorLine == "kickr is operated by kickr LLC, a Colorado limited liability company.")
    }

    // MARK: - Copyright

    @Test func copyrightCarriesTheEntityNotTheBrand() {
        #expect(AppLegal.copyright(year: 2026) == "© 2026 kickr LLC")
        #expect(AppLegal.copyright(year: 2031) == "© 2031 kickr LLC")
    }

    @Test func currentCopyrightNoticeUsesTheEntity() {
        #expect(AppLegal.copyrightNotice.contains(AppLegal.entityName))
        #expect(AppLegal.copyrightNotice.hasPrefix("© "))
    }

    // MARK: - Version line

    @Test func versionLineShowsShortVersionAndBuild() {
        #expect(AppLegal.versionLine(shortVersion: "1.0", build: "2") == "v1.0 (2)")
    }

    @Test func versionLineDropsAnEmptyBuild() {
        #expect(AppLegal.versionLine(shortVersion: "1.0", build: nil) == "v1.0")
        #expect(AppLegal.versionLine(shortVersion: "1.0", build: "") == "v1.0")
    }

    @Test func versionLineIsNilWithoutAShortVersion() {
        #expect(AppLegal.versionLine(shortVersion: nil, build: "2") == nil)
        #expect(AppLegal.versionLine(shortVersion: "", build: "2") == nil)
    }

    // MARK: - Footer

    @Test func footerJoinsCopyrightAndVersion() {
        #expect(AppLegal.footerLine(copyright: "© 2026 kickr LLC", version: "v1.0 (2)")
                == "© 2026 kickr LLC · v1.0 (2)")
    }

    @Test func footerFallsBackToCopyrightAloneWithoutAVersion() {
        #expect(AppLegal.footerLine(copyright: "© 2026 kickr LLC", version: nil)
                == "© 2026 kickr LLC")
        #expect(AppLegal.footerLine(copyright: "© 2026 kickr LLC", version: "")
                == "© 2026 kickr LLC")
    }

    // MARK: - Agreements

    @Test func liabilityWaiverReleasesTheLegalEntity() {
        #expect(HostAgreements.liabilityWaiver.contains(AppLegal.entityDescription))
    }

    @Test func agreementsNeverUseTheRetiredWorkingTitle() {
        #expect(!HostAgreements.codeOfConduct.contains("Game Finded"))
        #expect(!HostAgreements.liabilityWaiver.contains("Game Finded"))
        #expect(HostAgreements.codeOfConduct.contains("kickr"))
    }

    @Test func unapprovedHostTemplateKeepsProductionApplicationClosed() {
        #expect(HostAgreements.isPublicationReady == false)
        #expect(HostAgreements.publicationBlocker.contains("Host Addendum"))
    }
}
