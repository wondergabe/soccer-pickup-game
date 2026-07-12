//
//  SupabaseManager.swift
//  Game Finded
//
//  A single, shared Supabase client for the whole app. Access it anywhere with
//  `SupabaseManager.shared.client`. Creating it once means one connection pool,
//  one auth session, and one place to configure options later.
//

import Foundation
import Supabase

final class SupabaseManager {
    /// The app-wide singleton.
    static let shared = SupabaseManager()

    /// The configured Supabase client (auth, database, realtime).
    let client: SupabaseClient

    private init() {
        client = SupabaseClient(
            supabaseURL: SupabaseConfig.projectURL,
            supabaseKey: SupabaseConfig.anonKey
        )
    }
}
