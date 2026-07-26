//
//  ContentView.swift
//  Game Finded
//
//  The root router: shows a brief loading state while we check for a persisted
//  session, then routes to the auth screen or the main app.
//
//  One session state can't go straight to the app: an account that exists but
//  has no recorded agreement to the Terms. Sign in with Apple can create one of
//  those from the "Sign In" side of AuthView, so the gate sits between the
//  session and the feed rather than inside either screen.
//

import SwiftUI

struct ContentView: View {
    @Environment(AuthViewModel.self) private var auth
    @State private var legalCenter = LegalCenterViewModel()

    var body: some View {
        switch auth.sessionState {
        case .loading:
            ProgressView("Loading…")
        case .signedOut:
            AuthView()
                .onAppear { legalCenter.reset() }
        case .signedIn:
            signedInContent
        }
    }

    @ViewBuilder
    private var signedInContent: some View {
        switch legalCenter.state {
        case .loading:
            ProgressView("Verifying legal documents…")
                .task { await legalCenter.load() }
        case .ready:
            MainTabView()
                .task {
                    // Returning players refresh their APNs token without seeing
                    // another permission prompt. The token is then stored only
                    // in their authenticated Supabase row.
                    await NotificationService.registerWithAPNsIfAuthorized()
                }
        case .consentRequired(let publications):
            NavigationStack {
                ConsentGateView(
                    legalCenter: legalCenter,
                    requiredPublications: publications
                )
            }
        case .blocked(let blockers):
            NavigationStack {
                LegalWindDownView(blockers: blockers)
            }
        }
    }
}
