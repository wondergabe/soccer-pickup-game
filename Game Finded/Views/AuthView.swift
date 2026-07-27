//
//  AuthView.swift
//  Game Finded
//
//  The signed-out welcome screen: email/password (toggling between Sign In and
//  Create Account) plus Sign in with Apple.
//

import SwiftUI
import AuthenticationServices

struct AuthView: View {
    @Environment(AuthViewModel.self) private var auth

    @State private var isSignUp = false
    @State private var displayName = ""
    @State private var email = ""
    @State private var password = ""
    @State private var isPasswordVisible = false
    /// Set once the player has tried to create an account, so the consent
    /// requirement turns red only after they've had a chance to tick it.
    @State private var attemptedSignUp = false

    var body: some View {
        // @Bindable lets the error text below re-render when the view model updates.
        @Bindable var auth = auth

        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    header

                    VStack(spacing: 12) {
                        if isSignUp {
                            TextField("Your name", text: $displayName)
                                .textContentType(.name)
                                .autocorrectionDisabled()
                        }

                        TextField("Email", text: $email)
                            .textContentType(.emailAddress)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        passwordField

                        if !isSignUp {
                            forgotPasswordButton
                        }
                    }
                    .textFieldStyle(.roundedBorder)

                    if let errorMessage = auth.errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if let infoMessage = auth.infoMessage {
                        Text(infoMessage)
                            .font(.footnote)
                            .foregroundStyle(.green)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    // Clickwrap. Only on the sign-up side — this is where an
                    // account gets created, and it's what the acceptance record
                    // is evidence of.
                    if isSignUp {
                        LegalConsentCheckbox(
                            consent: $auth.consent,
                            showsRequirement: attemptedSignUp && !auth.consent.isComplete
                        )
                    }

                    primaryButton
                    toggleModeButton
                    dividerRow

                    if !isSignUp {
                        Text("Apple may create an account the first time you continue.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        LegalConsentCheckbox(
                            consent: $auth.consent,
                            showsRequirement: attemptedSignUp && !auth.consent.isComplete
                        )
                    }

                    appleButton
                }
                .padding()
                .animation(Motion.snappy, value: attemptedSignUp)
            }
            .navigationBarTitleDisplayMode(.inline)
            .disabled(auth.isProcessing)
            .tint(Brand.primary)
        }
    }

    /// Sign in with Apple is always gated because Apple may create an account
    /// even when the control is presented as "Sign in".
    ///
    /// The gate matters more here than it looks: Apple creates an account
    /// silently, with no form to submit, so without this the consent step is
    /// simply skippable. Rather than disable the button (which would leave the
    /// player guessing), an overlay swallows the tap and points at the checkbox.
    private var appleButton: some View {
        SignInWithAppleButton(isSignUp ? .signUp : .signIn) { request in
            auth.handleAppleRequest(request)
        } onCompletion: { result in
            Task { await auth.handleAppleCompletion(result) }
        }
        .signInWithAppleButtonStyle(.black)
        .frame(height: 50)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay {
            if !auth.consent.isComplete {
                Color.black.opacity(0.001)      // hit-testable, invisible
                    .contentShape(Rectangle())
                    .onTapGesture { requireConsent() }
                    .accessibilityLabel("Continue with Apple. Agree to the required legal documents first.")
            }
        }
    }

    /// Flags the consent row and nudges, without starting any network work.
    private func requireConsent() {
        attemptedSignUp = true
        auth.errorMessage = SignupConsent.validationMessage
        Haptics.warning()
    }

    // MARK: - Pieces

    /// Password entry with an inline eye toggle to reveal/hide the text. The eye
    /// lives inside the field's trailing edge so it reads as one control.
    private var passwordField: some View {
        Group {
            if isPasswordVisible {
                TextField("Password", text: $password)
            } else {
                SecureField("Password", text: $password)
            }
        }
        .textContentType(isSignUp ? .newPassword : .password)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .overlay(alignment: .trailing) {
            Button {
                Haptics.tap()
                isPasswordVisible.toggle()
            } label: {
                Image(systemName: isPasswordVisible ? "eye.slash.fill" : "eye.fill")
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 8)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPasswordVisible ? "Hide password" : "Show password")
        }
    }

    /// Trailing "Forgot password?" link shown only in Sign In mode. It reuses the
    /// email already typed above and hands it to the view model, which sends the
    /// reset email and reports back through the shared info/error message rows.
    private var forgotPasswordButton: some View {
        Button {
            Haptics.tap()
            Task { await auth.resetPassword(email: email) }
        } label: {
            Text("Forgot password?")
                .font(.footnote)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var header: some View {
        VStack(spacing: 8) {
            BrandLockup(markSize: 56, showTagline: false)
                .padding(.bottom, 8)
            Text(isSignUp ? "Create your account" : "Welcome back")
                .font(.title2.bold())
            Text("Find and host indoor pickup soccer near you.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 24)
    }

    private var primaryButton: some View {
        Button {
            if isSignUp { attemptedSignUp = true }
            Task {
                if isSignUp {
                    await auth.signUp(email: email, password: password, displayName: displayName)
                } else {
                    await auth.signIn(email: email, password: password)
                }
            }
        } label: {
            HStack {
                if auth.isProcessing { ProgressView().tint(.white) }
                Text(isSignUp ? "Create Account" : "Sign In")
                    .fontWeight(.semibold)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 50)
        }
        .buttonStyle(.borderedProminent)
    }

    private var toggleModeButton: some View {
        Button {
            withAnimation {
                isSignUp.toggle()
                attemptedSignUp = false
                auth.consent = SignupConsent()
            }
        } label: {
            Text(isSignUp
                 ? "Already have an account? Sign in"
                 : "New here? Create an account")
                .font(.footnote)
        }
    }

    private var dividerRow: some View {
        HStack {
            VStack { Divider() }
            Text("or").font(.footnote).foregroundStyle(.secondary)
            VStack { Divider() }
        }
    }
}
