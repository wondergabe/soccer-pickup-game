//
//  SupabaseConfig.example.swift  (TEMPLATE — committed to git, NOT compiled)
//
//  The real file — Game Finded/Config/SupabaseConfig.swift — is gitignored.
//  If you clone this repo fresh, copy this file's contents into
//  Game Finded/Config/SupabaseConfig.swift and fill in your own values from
//  Supabase → Project Settings → API.
//
//  This template lives at the repo root (outside the app's source folder) on
//  purpose, so Xcode does NOT try to compile it as a second copy.
//

import Foundation

enum SupabaseConfig {
    static let projectURL = URL(string: "https://YOUR-PROJECT-ref.supabase.co")!
    static let anonKey = "YOUR-ANON-OR-PUBLISHABLE-KEY"
}
