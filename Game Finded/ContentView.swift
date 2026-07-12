//
//  ContentView.swift
//  Game Finded
//
//  The root router: shows a brief loading state while we check for a persisted
//  session, then routes to the auth screen or the main app.
//

import SwiftUI

struct ContentView: View {
    @Environment(AuthViewModel.self) private var auth

    var body: some View {
        switch auth.sessionState {
        case .loading:
            ProgressView("Loading…")
        case .signedOut:
            AuthView()
        case .signedIn:
            MainTabView()
        }
    }
}
