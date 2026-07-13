//
//  SessionProvider.swift
//  Game Finded
//
//  A thin, injectable wrapper around the Supabase auth session so view models can
//  read the current user id without depending on the client singleton directly.
//

import Foundation
import Supabase

protocol SessionProviding {
    /// The signed-in user's id, or nil if there's no session.
    func currentUserID() async -> UUID?
}

struct SupabaseSessionProvider: SessionProviding {
    func currentUserID() async -> UUID? {
        try? await SupabaseManager.shared.client.auth.session.user.id
    }
}
