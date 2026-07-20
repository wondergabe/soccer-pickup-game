//
//  RebookSuggestion.swift
//  Game Finded
//
//  Pure "same time next week?" matcher, in the MatchGuidance / MatchRanker style.
//  Given a game the player just finished, it finds the soonest FUTURE, joinable game
//  that's the same recurring slot — same facility, weekday, start time, and field
//  size — so the post-game card can offer a one-tap rebook while momentum is high.
//  Nil when nothing matches (the CTA simply hides; we never suggest a game that
//  isn't there).
//

import Foundation

enum RebookSuggestion {

    /// The soonest future game matching `finished`'s recurring slot, or nil.
    static func nextWeek(after finished: Match,
                         in candidates: [Match],
                         now: Date = Date(),
                         calendar: Calendar = .current) -> Match? {
        guard let target = finished.slot?.startTime,
              let facilityId = finished.slot?.facilityId else { return nil }
        let targetSize = finished.slot?.fieldSize
        let targetWeekday = calendar.component(.weekday, from: target)
        let targetHM = calendar.dateComponents([.hour, .minute], from: target)

        return candidates
            .filter { candidate in
                guard candidate.id != finished.id,
                      candidate.status != "cancelled",
                      let slot = candidate.slot,
                      slot.startTime > now,
                      slot.facilityId == facilityId,
                      slot.fieldSize == targetSize else { return false }
                // Same weekday + same clock time = "same time next week".
                let weekday = calendar.component(.weekday, from: slot.startTime)
                let hm = calendar.dateComponents([.hour, .minute], from: slot.startTime)
                return weekday == targetWeekday && hm.hour == targetHM.hour && hm.minute == targetHM.minute
            }
            .min { ($0.slot?.startTime ?? .distantFuture) < ($1.slot?.startTime ?? .distantFuture) }
    }
}
