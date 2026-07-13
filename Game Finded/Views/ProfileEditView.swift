//
//  ProfileEditView.swift
//  Game Finded
//
//  Edit your name, preferred position, and avatar photo. The photo uploads to
//  Supabase Storage; name/position save to the profiles row.
//

import SwiftUI
import PhotosUI

struct ProfileEditView: View {
    @State var profile: Profile
    var welcome = false
    var onSaved: (Profile) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var position: String?
    @State private var avatarURL: String?
    @State private var photoItem: PhotosPickerItem?
    @State private var isUploading = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    private let service = ProfileService()

    init(profile: Profile, welcome: Bool = false, onSaved: @escaping (Profile) -> Void) {
        _profile = State(initialValue: profile)
        self.welcome = welcome
        self.onSaved = onSaved
        _name = State(initialValue: profile.displayName ?? "")
        _position = State(initialValue: profile.preferredPosition)
        _avatarURL = State(initialValue: profile.avatarURL)
    }

    var body: some View {
        NavigationStack {
            Form {
                if welcome {
                    Section {
                        Text("Welcome! Set up your player profile so teammates recognize you on rosters.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    HStack {
                        Spacer()
                        VStack(spacing: 12) {
                            InitialsAvatar(name: name.isEmpty ? "?" : name, imageURL: avatarURL, size: 92)
                                .overlay(alignment: .bottomTrailing) {
                                    if isUploading { ProgressView() }
                                }
                            PhotosPicker("Change photo", selection: $photoItem, matching: .images)
                                .font(.subheadline)
                        }
                        Spacer()
                    }
                }

                Section("Name") {
                    TextField("Your name", text: $name)
                        .textContentType(.name)
                }

                Section("Preferred position") {
                    Picker("Position", selection: $position) {
                        Text("No preference").tag(String?.none)
                        Text("ST").tag(String?("st"))
                        Text("CM").tag(String?("cm"))
                        Text("CB").tag(String?("cb"))
                        Text("GK").tag(String?("gk"))
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle(welcome ? "Set Up Profile" : "Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .sensoryFeedback(.selection, trigger: position)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(welcome ? "Skip" : "Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(welcome ? "Get Started" : "Save") { Task { await save() } }
                        .disabled(isSaving || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onChange(of: photoItem) { _, newItem in
                Task { await upload(newItem) }
            }
            .alert("Something went wrong", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func upload(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        isUploading = true
        defer { isUploading = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                errorMessage = "Couldn't read that photo. Try another."
                Haptics.warning()
                return
            }
            avatarURL = try await service.uploadAvatar(data)
            Haptics.success()
        } catch {
            errorMessage = "Couldn't upload your photo. Please try again."
            Haptics.warning()
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await service.updateProfile(displayName: trimmed, preferredPosition: position)
            profile.displayName = trimmed
            profile.preferredPosition = position
            profile.avatarURL = avatarURL
            Haptics.success()
            onSaved(profile)
            dismiss()
        } catch {
            errorMessage = "Couldn't save your profile. Please try again."
            Haptics.warning()
        }
    }
}
