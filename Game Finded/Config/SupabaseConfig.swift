//
//  SupabaseConfig.swift
//  Game Finded
//
//  Central place for Supabase connection values so they're easy to swap.
//
//  NOTE: The anon / publishable key below is a *public* client key. Supabase
//  protects your data with Row Level Security (RLS) on the server, so shipping
//  this key inside the app is expected and safe. We still keep it in its own
//  gitignored file to build the habit — later, any truly-secret values live here.
//

import Foundation

enum SupabaseConfig {
    /// Project URL from Supabase → Project Settings → API.
    static let projectURL = URL(string: "https://xrduhifwueagtlwibhme.supabase.co")!

    /// Anon / publishable key from Supabase → Project Settings → API.
    static let anonKey = "sb_publishable_D6zmIj7lObZailzzOT0gSw_MBwsQUhK"
}
