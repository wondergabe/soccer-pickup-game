//
//  ShareLinkKind.swift
//  Game Finded
//
//  Every shareable kickr link, described in one place so the share sheet and its
//  rendered preview card always agree on the destination URL, the invitation copy,
//  and the look. Pure and side-effect-free (like `DeepLink` / `MatchUrgency`), so
//  the content is unit-tested in isolation; the SwiftUI card (`ShareCard`) and the
//  reusable control (`LinkShareLink`) read everything they show from here.
//
//  Each case is its own "link share view": a game invite, an urgent rally for a
//  game that needs players, a friend invite, a host recruit, or a post-game recap.
//  The bare `getkickr.com/match/{id}` link previews as a plain chip in Messages
//  because nothing rich travels with it; attaching a `SharePreview` built from the
//  strings below is what makes it land as a polished card.
//

import Foundation

nonisolated enum ShareLinkKind: Equatable {
    /// A standard "come play" invite to a specific game.
    case game(Match)
    /// A game that needs players right now (below its minimum, or nearly gone) —
    /// same destination as `.game`, but punchier copy and a warm accent.
    case urgentGame(Match)
    /// "Try kickr" — invite a friend to sign up and start playing.
    case invite(referrerName: String?)
    /// "Host on kickr" — recruit someone to run their own games.
    case becomeHost(referrerName: String?)
    /// "That was a good one" — a post-game recap of a match the sender played.
    case recap(Match)

    // MARK: - Visual tone

    /// The palette the rendered card should wear. Kept SwiftUI-free (no `Color`) so
    /// this model stays pure; `ShareCard` maps each tone to a brand gradient.
    nonisolated enum Tone { case pitch, rally, invite, host, recap }

    var tone: Tone {
        switch self {
        case .game:        .pitch
        case .urgentGame:  .rally
        case .invite:      .invite
        case .becomeHost:  .host
        case .recap:       .recap
        }
    }

    // MARK: - Smart selection

    /// Picks the right game share for the moment: a rally when the game genuinely
    /// needs players (below its minimum) or is down to its last seats, otherwise a
    /// standard invite. Lets a single share button do the honest thing without the
    /// caller reasoning about roster math.
    static func forGame(_ match: Match) -> ShareLinkKind {
        switch MatchUrgency.evaluate(match) {
        case .needsPlayers, .lastSpot, .almostFull:
            return .urgentGame(match)
        case .full, .fillingFast, .roomy:
            return .game(match)
        }
    }

    // MARK: - Destination

    /// The link that gets shared. Games (and recaps) point at the canonical match
    /// Universal Link so recipients can open the game or the app; invite / host
    /// point at the marketing pages, carrying an optional referral tag.
    var url: URL {
        switch self {
        case let .game(match), let .urgentGame(match), let .recap(match):
            return DeepLink.webURL(matchId: match.id)
        case let .invite(ref):
            return Self.marketingURL(path: nil, ref: ref)
        case let .becomeHost(ref):
            return Self.marketingURL(path: "host", ref: ref)
        }
    }

    // MARK: - Share-sheet copy

    /// Email subject line (used only by mail-style targets).
    var subject: String {
        switch self {
        case .game, .urgentGame: "kickr — pickup soccer"
        case .invite:            "Come play on kickr"
        case .becomeHost:        "Host pickup games on kickr"
        case .recap:             "kickr — good game"
        }
    }

    /// The bold title Messages shows under the preview image, and the `SharePreview`
    /// title. Short and specific — the card carries the detail.
    var title: String {
        switch self {
        case let .game(match):
            return "Join the game · \(Self.whenShort(match))"
        case let .urgentGame(match):
            switch MatchUrgency.evaluate(match) {
            case .needsPlayers: return "Players needed · \(Self.whenShort(match))"
            case .lastSpot:     return "Last spot · \(Self.whenShort(match))"
            default:            return "Grab a spot · \(Self.whenShort(match))"
            }
        case .invite:     return "Play pickup soccer on kickr"
        case .becomeHost: return "Host pickup games on kickr"
        case let .recap(match): return "Good game at \(Self.facility(match))"
        }
    }

    /// The text placed in the message body alongside the link.
    var message: String {
        switch self {
        case let .game(match):
            return "Join my game \(Self.whenShort(match)) at \(Self.facility(match)) ⚽️"
        case let .urgentGame(match):
            switch MatchUrgency.evaluate(match) {
            case let .needsPlayers(remaining):
                let n = remaining == 1 ? "1 more player" : "\(remaining) more players"
                return "We need \(n) for my game \(Self.whenShort(match)) at \(Self.facility(match)) — can you make it? ⚽️"
            case .lastSpot:
                return "Last spot in my game \(Self.whenShort(match)) at \(Self.facility(match)) — grab it ⚽️"
            default:
                return "Spots are going fast for my game \(Self.whenShort(match)) at \(Self.facility(match)) — jump in ⚽️"
            }
        case let .invite(ref):
            if let ref, !ref.isEmpty {
                return "\(ref) invited you to play pickup soccer on kickr ⚽️ Find a game near you:"
            }
            return "Come play pickup soccer with me on kickr ⚽️ Find a game near you:"
        case .becomeHost:
            return "Run your own pickup soccer games on kickr — pick a field, set the time, and players show up ⚽️"
        case let .recap(match):
            return "Great game \(Self.whenShort(match)) at \(Self.facility(match)) ⚽️ Come to the next one:"
        }
    }

    // MARK: - Rendered-card content

    /// Small uppercase kicker at the top of the card.
    var cardBadge: String {
        switch self {
        case .game:        "GAME INVITE"
        case let .urgentGame(match):
            switch MatchUrgency.evaluate(match) {
            case .needsPlayers: "PLAYERS NEEDED"
            case .lastSpot:     "LAST SPOT"
            case .almostFull:   "ALMOST FULL"
            default:            "JUMP IN"
            }
        case .invite:      "YOU'RE INVITED"
        case .becomeHost:  "BECOME A HOST"
        case .recap:       "FULL TIME"
        }
    }

    /// The headline — the largest line on the card.
    var cardTitle: String {
        switch self {
        case let .game(match), let .urgentGame(match), let .recap(match):
            return Self.facility(match)
        case .invite:      return "Find your\nnext game."
        case .becomeHost:  return "Run the\ngame."
        }
    }

    /// Secondary line under the headline.
    var cardSubtitle: String? {
        switch self {
        case let .game(match), let .urgentGame(match), let .recap(match):
            return Self.whenFull(match)
        case .invite:      return "Browse open games, RSVP, and just show up."
        case .becomeHost:  return "Claim a field, set the time, rally your players."
        }
    }

    /// Third line — capacity, status, or a domain footnote.
    var cardFootnote: String? {
        switch self {
        case let .game(match):
            return "\(Self.fieldSize(match)) · \(MatchUrgency.evaluate(match).label)"
        case let .urgentGame(match):
            return MatchUrgency.evaluate(match).label
        case let .recap(match):
            let played = match.joinedCount
            return played > 0 ? "\(played) played · pickup soccer" : "pickup soccer"
        case .invite:      return "getkickr.com"
        case .becomeHost:  return "getkickr.com/host"
        }
    }

    /// SF Symbol motif drawn large + faint on the card.
    var cardSymbol: String {
        switch self {
        case .game:        "soccerball"
        case .urgentGame:  "bolt.fill"
        case .invite:      "sportscourt.fill"
        case .becomeHost:  "megaphone.fill"
        case .recap:       "flag.checkered"
        }
    }

    // MARK: - Derived display strings

    private static func facility(_ match: Match) -> String {
        match.slot?.facility?.name ?? "our pickup game"
    }

    private static func fieldSize(_ match: Match) -> String {
        (match.slot?.fieldSize ?? "").uppercased()
    }

    /// "Mon 1 PM" — the compact when, for message bodies and titles.
    private static func whenShort(_ match: Match) -> String {
        guard let start = match.slot?.startTime else { return "soon" }
        return start.formatted(.dateTime.weekday(.abbreviated).hour())
    }

    /// "Mon, Jul 21, 1:00 PM" — the full when, for the card.
    private static func whenFull(_ match: Match) -> String {
        guard let start = match.slot?.startTime else { return "See game details for time" }
        return start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())
    }

    /// Builds a `getkickr.com` marketing link with an optional `?ref=` referral tag.
    /// These are web-only landing pages (not app deep links), so `DeepLink.parse`
    /// deliberately ignores them.
    private static func marketingURL(path: String?, ref: String?) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = DeepLink.webHost
        components.path = path.map { "/\($0)" } ?? "/"
        if let ref, !ref.isEmpty {
            components.queryItems = [URLQueryItem(name: "ref", value: ref)]
        }
        // Safe: host + scheme are always valid, path is a literal.
        return components.url!
    }
}
