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
    /// Set for the brand-new account created in this session (a sign-up that landed
    /// a session), so the app shows the first-run player guide once — right after
    /// account creation — and never to a returning player who just signs in.
    private(set) var justSignedUp = false
    /// The display name Apple returned for a brand-new account (Apple only sends it
    /// on the very first authorization). Onboarding consumes it once to prefill the
    /// name field; nil for email sign-ups and returning players.
    private(set) var pendingAppleName: String?

    // MARK: - Consent

    /// The signup clickwrap. Bound by `AuthView`'s checkbox and by the consent
    /// gate; starts unticked and is reset after every account creation so the
    /// next sign-up can't inherit someone else's assent.
    var consent = SignupConsent()

    /// True when an account exists but nobody has agreed to the Terms for it yet.
    ///
    /// This is the Sign in with Apple hole: Apple silently *creates* an account
    /// from the "Sign In" side of the screen, where no consent was collected. We
    /// don't get to decide that hasn't happened, so instead the app blocks on a
    /// consent gate before the player reaches the feed. `ContentView` routes on it.
    private(set) var needsConsentGate = false

    // MARK: - Private

    private let client = SupabaseManager.shared.client
    private let legal: LegalServicing
    private var authStateTask: Task<Void, Never>?
    /// The raw nonce for the in-progress Sign in with Apple request.
    private var currentNonce: String?
    /// Consent was given but the durable record hasn't landed yet — because the
    /// sign-up returned no session (email confirmation is on), or because the RPC
    /// failed. Retried on the next authenticated session event.
    private var acceptanceIsPending = false

    init(legal: LegalServicing = LegalService()) {
        self.legal = legal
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
                    // A sign-up that returned no session (email confirmation on)
                    // couldn't write its acceptance — there was no authenticated
                    // caller yet. Now there is, so land it.
                    if change.session != nil, self.acceptanceIsPending {
                        await self.recordAcceptance()
                    }
                case .signedOut:
                    self.sessionState = .signedOut
                    self.needsConsentGate = false
                    self.acceptanceIsPending = false
                    self.consent = SignupConsent()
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
        // Checked before the network call, so an account is never created for
        // someone who hasn't agreed to the Terms.
        if let consentError = consent.validationMessage {
            errorMessage = consentError
            infoMessage = nil
            Haptics.warning()
            return
        }
        await createAccount(email: email, password: password, displayName: trimmedName)
    }

    /// The account-creation half of `signUp`, split out so the consent gate above
    /// reads as a single guard.
    private func createAccount(email: String, password: String, displayName: String) async {
        isProcessing = true
        errorMessage = nil
        infoMessage = nil
        defer { isProcessing = false }
        do {
            // Passed as user metadata; the profiles trigger copies display_name
            // into the profile. The legal fields ride along so the agreed-to
            // versions are captured on the auth user even when no session comes
            // back — the durable, IP-stamped record follows in `recordAcceptance`.
            let response = try await client.auth.signUp(
                email: email,
                password: password,
                data: [
                    "display_name": .string(displayName),
                    "terms_version": .string(LegalDocument.termsOfService.version),
                    "privacy_version": .string(LegalDocument.privacyPolicy.version),
                    "terms_accepted_at": .string(ISO8601DateFormatter().string(from: Date()))
                ]
            )
            // When "Confirm email" is on, Supabase creates the user but returns
            // no session — so the auth listener won't route us in. Tell the user
            // to check their inbox instead of appearing to do nothing.
            if response.session == nil {
                infoMessage = "Account created! Check your email to confirm your address, then sign in."
                // No authenticated caller yet; the listener replays this on sign-in.
                acceptanceIsPending = true
            } else {
                // Brand-new account with an active session → show the player guide once.
                justSignedUp = true
                await recordAcceptance()
            }
            consent = SignupConsent()
        } catch {
            errorMessage = Self.friendlyMessage(for: error)
        }
    }

    // MARK: - Recording acceptance

    /// Writes the acceptance log for the current user. Best-effort by design: a
    /// player who has agreed shouldn't be bounced out of the app because the log
    /// write failed, so a failure re-arms `acceptanceIsPending` and the next
    /// authenticated session event tries again.
    private func recordAcceptance() async {
        do {
            try await legal.recordSignupAcceptance()
            acceptanceIsPending = false
        } catch {
            acceptanceIsPending = true
        }
    }

    /// Called by the consent gate once the player ticks the box. Returns false and
    /// leaves the gate up if the acceptance couldn't be recorded — here, unlike the
    /// best-effort path above, there is no earlier record to fall back on, so the
    /// write has to succeed before we let them through.
    @discardableResult
    func acceptConsentGate() async -> Bool {
        guard consent.isComplete else {
            errorMessage = SignupConsent.validationMessage
            Haptics.warning()
            return false
        }
        isProcessing = true
        errorMessage = nil
        defer { isProcessing = false }
        do {
            try await legal.recordSignupAcceptance()
            needsConsentGate = false
            consent = SignupConsent()
            return true
        } catch {
            errorMessage = Self.friendlyMessage(for: error)
            return false
        }
    }

    /// Called once the first-run guide has been shown, so it never repeats.
    func acknowledgeOnboarding() {
        justSignedUp = false
        pendingAppleName = nil
    }

    func signIn(email: String, password: String) async {
        guard validate(email: email, password: password) else { return }
        await run {
            try await self.client.auth.signIn(email: email, password: password)
        }
    }

    func signOut() async {
        await run {
            // Best effort while the authenticated RLS context still exists. A
            // rotated token is also safely reassigned by register_push_device.
            try? await PushDeviceService().unregisterCurrentDevice()
            try await self.client.auth.signOut()
        }
    }

    /// Sends a password-reset email. Only the email is needed — no password — so
    /// this validates the address on its own rather than going through `validate`.
    /// Supabase always returns success here (it won't confirm whether an address is
    /// registered, to avoid leaking who has an account), so we show the same
    /// reassuring note regardless and let the email itself be the source of truth.
    func resetPassword(email: String) async {
        errorMessage = nil
        infoMessage = nil
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidEmail(trimmed) else {
            errorMessage = "Enter your email above first, then tap Forgot password."
            return
        }
        isProcessing = true
        defer { isProcessing = false }
        do {
            try await client.auth.resetPasswordForEmail(trimmed)
            infoMessage = "If an account exists for \(trimmed), we've sent a link to reset your password. Check your inbox."
        } catch {
            errorMessage = Self.friendlyMessage(for: error)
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
            // Apple only sends the name on the very first authorization — grab it now.
            let appleName = Self.appleDisplayName(from: credential.fullName)
            isProcessing = true
            infoMessage = nil
            defer { isProcessing = false }
            do {
                let session = try await client.auth.signInWithIdToken(
                    credentials: .init(provider: .apple, idToken: idToken, nonce: nonce)
                )
                // A brand-new Apple account gets the first-run guide (with the name
                // prefilled); a returning player drops straight into the feed.
                if Self.isNewAccount(createdAt: session.user.createdAt,
                                     lastSignInAt: session.user.lastSignInAt) {
                    justSignedUp = true
                    pendingAppleName = appleName
                    // Apple just created an account. If the player ticked the box
                    // on the sign-up side of the screen, record it; if they came
                    // through "Sign In", nobody has agreed to anything yet, so
                    // block on the gate before they reach the feed.
                    if consent.isComplete {
                        await recordAcceptance()
                        consent = SignupConsent()
                    } else {
                        needsConsentGate = true
                    }
                }
            } catch {
                errorMessage = Self.friendlyMessage(for: error)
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
        guard Self.isValidEmail(trimmed) else {
            errorMessage = "Please enter a valid email address."
            return false
        }
        guard password.count >= 6 else {
            errorMessage = "Password must be at least 6 characters."
            return false
        }
        return true
    }

    /// Format-validates an email with a pragmatic RFC-5322-style pattern: a local
    /// part, a single `@`, a domain, and a dotted TLD of at least two letters.
    /// This rejects typos (missing `@`, no domain, trailing dot, spaces) without a
    /// network round-trip — true deliverability is confirmed by Supabase's email
    /// confirmation step. Left non-private so it can be unit-tested directly.
    static func isValidEmail(_ email: String) -> Bool {
        let pattern = #"^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$"#
        return email.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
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

    // MARK: - Sign in with Apple helpers (pure, unit-tested)

    /// Formats Apple's `PersonNameComponents` into a single display name. Returns
    /// nil when Apple gives us nothing usable (empty components or all-whitespace),
    /// so callers can fall back to asking the player for their name in onboarding.
    static func appleDisplayName(from components: PersonNameComponents?) -> String? {
        guard let components else { return nil }
        let formatted = PersonNameComponentsFormatter().string(from: components)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return formatted.isEmpty ? nil : formatted
    }

    /// Whether a freshly returned session belongs to a brand-new account. Supabase
    /// Swift exposes no explicit "new user" flag, so we use the standard signal:
    /// on a first sign-in the account was created moments ago, so `lastSignInAt`
    /// is missing or effectively equal to `createdAt`.
    static func isNewAccount(createdAt: Date, lastSignInAt: Date?) -> Bool {
        guard let lastSignInAt else { return true }
        return lastSignInAt.timeIntervalSince(createdAt) < 5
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
