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
            mainAppContent
        }
    }

    private var mainAppContent: some View {
        MainTabView()
            .task {
                // Returning players refresh their APNs token without seeing
                // another permission prompt. The token is then stored only
                // in their authenticated Supabase row.
                await NotificationService.registerWithAPNsIfAuthorized()
            }
    }
}
