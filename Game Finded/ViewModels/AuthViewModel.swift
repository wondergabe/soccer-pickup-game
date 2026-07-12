//
//  AuthViewModel.swift
//  Game Finded
//
//  Owns the app's authentication state and all the sign in / sign up / sign out
//  logic. It's created once in Game_FindedApp and shared through the SwiftUI
//  environment, so every screen reads the same session.
//

import Foundation
import Observation
import Security
import CryptoKit
import Supabase
import AuthenticationServices

@MainActor
@Observable
final class AuthViewModel {

    /// High-level auth status that drives the root navigation.
    enum SessionState {
        case loading    // Checking for a persisted session at launch.
        case signedOut
        case signedIn
    }

    // MARK: - Observable state

    private(set) var sessionState: SessionState = .loading
    /// A friendly, user-facing error message (nil when there's nothing to show).
    var errorMessage: String?
    /// A non-error status note, e.g. "check your email to confirm."
    var infoMessage: String?
    /// True while an auth network call is in flight (drives spinners / disabling).
    var isProcessing = false

    // MARK: - Private

    private let client = SupabaseManager.shared.client
    private var authStateTask: Task<Void, Never>?
    /// The raw nonce for the in-progress Sign in with Apple request.
    private var currentNonce: String?

    init() {
        listenForAuthChanges()
    }

    // MARK: - Session observation

    /// Supabase persists the session in the Keychain automatically. On launch,
    /// the `.initialSession` event tells us whether a returning user is already
    /// signed in — so they skip the login screen entirely.
    private func listenForAuthChanges() {
        authStateTask = Task { [weak self] in
            guard let self else { return }
            for await change in self.client.auth.authStateChanges {
                switch change.event {
                case .initialSession, .signedIn, .tokenRefreshed, .userUpdated:
                    self.sessionState = change.session == nil ? .signedOut : .signedIn
                case .signedOut:
                    self.sessionState = .signedOut
                default:
                    break
                }
            }
        }
    }

    // MARK: - Email / password

    func signUp(email: String, password: String, displayName: String) async {
        guard validate(email: email, password: password) else { return }
        let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            errorMessage = "Please enter your name."
            return
        }
        isProcessing = true
        errorMessage = nil
        infoMessage = nil
        defer { isProcessing = false }
        do {
            // Passed as user metadata; the profiles trigger copies it into display_name.
            let response = try await client.auth.signUp(
                email: email,
                password: password,
                data: ["display_name": .string(trimmedName)]
            )
            // When "Confirm email" is on, Supabase creates the user but returns
            // no session — so the auth listener won't route us in. Tell the user
            // to check their inbox instead of appearing to do nothing.
            if response.session == nil {
                infoMessage = "Account created! Check your email to confirm your address, then sign in."
            }
        } catch {
            errorMessage = Self.friendlyMessage(for: error)
        }
    }

    func signIn(email: String, password: String) async {
        guard validate(email: email, password: password) else { return }
        await run {
            try await self.client.auth.signIn(email: email, password: password)
        }
    }

    func signOut() async {
        await run {
            try await self.client.auth.signOut()
        }
    }

    // MARK: - Sign in with Apple

    /// Called just before Apple's sheet appears: request name + email and attach
    /// a hashed nonce. Apple signs the raw nonce into the token; Supabase then
    /// re-hashes ours to confirm the token isn't being replayed.
    func handleAppleRequest(_ request: ASAuthorizationAppleIDRequest) {
        let nonce = Self.randomNonceString()
        currentNonce = nonce
        request.requestedScopes = [.fullName, .email]
        request.nonce = Self.sha256(nonce)
    }

    /// Called when Apple's sheet finishes. On success we hand the identity token
    /// to Supabase to create/restore the session.
    func handleAppleCompletion(_ result: Result<ASAuthorization, Error>) async {
        errorMessage = nil
        switch result {
        case .failure(let error):
            // A user tapping "Cancel" isn't a real error worth showing.
            if (error as? ASAuthorizationError)?.code == .canceled { return }
            errorMessage = Self.friendlyMessage(for: error)

        case .success(let authorization):
            guard
                let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                let tokenData = credential.identityToken,
                let idToken = String(data: tokenData, encoding: .utf8),
                let nonce = currentNonce
            else {
                errorMessage = "Sign in with Apple failed. Please try again."
                return
            }
            await run {
                try await self.client.auth.signInWithIdToken(
                    credentials: .init(provider: .apple, idToken: idToken, nonce: nonce)
                )
            }
        }
    }

    // MARK: - Helpers

    /// Runs an async auth call with shared loading + friendly error handling so
    /// each public method stays a one-liner.
    private func run(_ operation: @escaping () async throws -> Void) async {
        isProcessing = true
        errorMessage = nil
        infoMessage = nil
        defer { isProcessing = false }
        do {
            try await operation()
        } catch {
            errorMessage = Self.friendlyMessage(for: error)
        }
    }

    /// Lightweight client-side checks so we don't waste a round-trip on obvious
    /// mistakes. Returns false and sets `errorMessage` when input is invalid.
    private func validate(email: String, password: String) -> Bool {
        errorMessage = nil
        infoMessage = nil
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains("@"), trimmed.contains(".") else {
            errorMessage = "Please enter a valid email address."
            return false
        }
        guard password.count >= 6 else {
            errorMessage = "Password must be at least 6 characters."
            return false
        }
        return true
    }

    /// Turns raw SDK errors into something a player can actually read.
    private static func friendlyMessage(for error: Error) -> String {
        let message = error.localizedDescription
        if message.localizedCaseInsensitiveContains("invalid login") {
            return "Incorrect email or password."
        }
        if message.localizedCaseInsensitiveContains("not confirmed") {
            return "Please confirm your email first — check your inbox for the confirmation link."
        }
        if message.localizedCaseInsensitiveContains("rate limit") {
            return "Too many attempts. Please wait a minute and try again."
        }
        if message.localizedCaseInsensitiveContains("already registered") ||
            message.localizedCaseInsensitiveContains("already been registered") {
            return "That email is already registered. Try signing in instead."
        }
        return message.isEmpty ? "Something went wrong. Please try again." : message
    }

    // MARK: - Nonce (Sign in with Apple replay protection)

    /// A cryptographically random string used once per Apple sign-in.
    private static func randomNonceString(length: Int = 32) -> String {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-._")
        var result = ""
        var remaining = length
        while remaining > 0 {
            var byte: UInt8 = 0
            guard SecRandomCopyBytes(kSecRandomDefault, 1, &byte) == errSecSuccess else { continue }
            if byte < charset.count {          // rejection sampling keeps it unbiased
                result.append(charset[Int(byte)])
                remaining -= 1
            }
        }
        return result
    }

    private static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}
