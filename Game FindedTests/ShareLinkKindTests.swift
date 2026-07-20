//
//  ShareLinkKindTests.swift
//  Game FindedTests
//
//  Unit tests for the pure share-link model: destinations, per-type copy, referral
//  encoding, and the "which card fits this game right now" selector. The rendered
//  card (ShareCard) is a view and isn't unit-tested here — the strings it draws are.
//

import Testing
import Foundation
@testable import Game_Finded

@MainActor
struct ShareLinkKindTests {

    // MARK: - Destinations

    @Test func gameSharesTheCanonicalMatchLink() {
        let match = Fixtures.match()
        #expect(ShareLinkKind.game(match).url == DeepLink.webURL(matchId: match.id))
        #expect(ShareLinkKind.urgentGame(match).url == DeepLink.webURL(matchId: match.id))
        #expect(ShareLinkKind.recap(match).url == DeepLink.webURL(matchId: match.id))
    }

    @Test func inviteLinkPointsAtTheSiteRoot() {
        let url = ShareLinkKind.invite(referrerName: nil).url
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        #expect(components?.host == "getkickr.com")
        #expect(components?.path == "/")
        #expect(components?.queryItems == nil)
    }

    @Test func becomeHostLinkPointsAtTheHostPage() {
        let url = ShareLinkKind.becomeHost(referrerName: nil).url
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        #expect(components?.host == "getkickr.com")
        #expect(components?.path == "/host")
    }

    @Test func referralNameIsCarriedAndEncoded() {
        let url = ShareLinkKind.invite(referrerName: "Gabe R").url
        let ref = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "ref" }?.value
        #expect(ref == "Gabe R")                    // decoded value round-trips
        #expect(url.absoluteString.contains("ref=Gabe%20R"))   // space is percent-encoded
    }

    @Test func emptyReferralNameIsOmitted() {
        let url = ShareLinkKind.becomeHost(referrerName: "").url
        #expect(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems == nil)
    }

    // MARK: - Tone (per-type visual identity)

    @Test func eachKindWearsItsOwnTone() {
        let m = Fixtures.match()
        #expect(ShareLinkKind.game(m).tone == .pitch)
        #expect(ShareLinkKind.urgentGame(m).tone == .rally)
        #expect(ShareLinkKind.invite(referrerName: nil).tone == .invite)
        #expect(ShareLinkKind.becomeHost(referrerName: nil).tone == .host)
        #expect(ShareLinkKind.recap(m).tone == .recap)
    }

    // MARK: - Smart selection

    @Test func roomyGameSharesAsAStandardInvite() {
        let match = Fixtures.match(confirmedCount: 0)   // 12 open of 12
        #expect(ShareLinkKind.forGame(match) == .game(match))
    }

    @Test func almostFullGameSharesAsUrgent() {
        let match = Fixtures.match(confirmedCount: 10)  // 2 spots left
        #expect(ShareLinkKind.forGame(match) == .urgentGame(match))
    }

    @Test func lastSpotGameSharesAsUrgent() {
        let match = Fixtures.match(confirmedCount: 11)  // 1 spot left
        #expect(ShareLinkKind.forGame(match) == .urgentGame(match))
    }

    @Test func belowMinimumGameSharesAsUrgentAndAsksForTheRightCount() {
        let match = matchNeedingPlayers(confirmed: 3, minimum: 8)   // needs 5 more
        #expect(ShareLinkKind.forGame(match) == .urgentGame(match))
        #expect(ShareLinkKind.urgentGame(match).message.contains("5 more players"))
        #expect(ShareLinkKind.urgentGame(match).cardBadge == "PLAYERS NEEDED")
    }

    // MARK: - Copy

    @Test func gameCopyNamesTheFacility() {
        let match = Fixtures.match()   // facility "Castle Rock Indoor"
        #expect(ShareLinkKind.game(match).message.contains("Castle Rock Indoor"))
        #expect(ShareLinkKind.game(match).cardTitle == "Castle Rock Indoor")
        #expect(ShareLinkKind.game(match).cardBadge == "GAME INVITE")
    }

    @Test func inviteCopyCreditsTheReferrer() {
        #expect(ShareLinkKind.invite(referrerName: "Gabe").message.contains("Gabe invited you"))
        #expect(ShareLinkKind.invite(referrerName: nil).message.contains("Come play"))
    }

    @Test func recapCopyReadsAsFullTime() {
        let match = Fixtures.match(confirmedCount: 6)
        #expect(ShareLinkKind.recap(match).cardBadge == "FULL TIME")
        #expect(ShareLinkKind.recap(match).cardFootnote?.contains("6 played") == true)
    }

    // MARK: - Helpers

    /// Fixtures.match hardcodes `minPlayers: 0`; rebuild it below the minimum so the
    /// "needs players" urgency path is reachable.
    private func matchNeedingPlayers(confirmed: Int, minimum: Int) -> Match {
        let base = Fixtures.match(confirmedCount: confirmed)
        return Match(id: base.id, slotId: base.slotId, hostId: base.hostId,
                     skillLevel: base.skillLevel, genderMix: base.genderMix,
                     playerCap: base.playerCap, minPlayers: minimum, description: base.description,
                     status: base.status, slot: base.slot, reservations: base.reservations)
    }
}
