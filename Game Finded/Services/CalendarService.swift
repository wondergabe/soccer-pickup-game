//
//  CalendarService.swift
//  Game Finded
//
//  Adds a game to the user's Apple Calendar. Wraps EKEventStore behind a
//  protocol. Requires an Info.plist key (NSCalendarsWriteOnlyAccessUsageDescription);
//  we guard for its absence so a misconfigured build can't hard-crash.
//

import Foundation
import EventKit

protocol CalendarWriting {
    /// Adds an event; returns false if calendar access isn't configured or is denied.
    func addEvent(title: String, location: String?, start: Date, end: Date, notes: String?) async -> Bool
}

struct CalendarService: CalendarWriting {
    func addEvent(title: String, location: String?, start: Date, end: Date, notes: String?) async -> Bool {
        // EventKit hard-crashes if the usage description is missing; bail gracefully.
        let hasUsageKey = Bundle.main.object(forInfoDictionaryKey: "NSCalendarsWriteOnlyAccessUsageDescription") != nil
            || Bundle.main.object(forInfoDictionaryKey: "NSCalendarsUsageDescription") != nil
        guard hasUsageKey else { return false }

        let store = EKEventStore()
        let granted: Bool
        if #available(iOS 17.0, *) {
            granted = (try? await store.requestWriteOnlyAccessToEvents()) ?? false
        } else {
            granted = (try? await store.requestAccess(to: .event)) ?? false
        }
        guard granted, let calendar = store.defaultCalendarForNewEvents else { return false }

        let event = EKEvent(eventStore: store)
        event.title = title
        event.location = location
        event.startDate = start
        event.endDate = end
        event.notes = notes
        event.calendar = calendar
        do {
            try store.save(event, span: .thisEvent)
            return true
        } catch {
            return false
        }
    }
}
