//
//  ProfileEditView.swift
//  Game Finded
//
//  Edit your name, preferred position, and avatar. The avatar is a slug from the
//  curated PresetAvatar catalog; name/position/avatar all save to the profiles row.
//

import SwiftUI

struct ProfileEditView: View {
    @State var profile: Profile
    var welcome = false
    var onSaved: (Profile) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var position: String?
    @State private var avatarPreset: String?
    @State private var isSaving = false
    @State private var errorMessage: String?

    private let service = ProfileService()

    init(profile: Profile, welcome: Bool = false, onSaved: @escaping (Profile) -> Void) {
        _profile = State(initialValue: profile)
        self.welcome = welcome
        self.onSaved = onSaved
        _name = State(initialValue: profile.displayName ?? "")
        _position = State(initialValue: profile.preferredPosition)
        _avatarPreset = State(initialValue: profile.avatarPreset)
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
                        InitialsAvatar(name: name.isEmpty ? "?" : name,
                                       imageURL: profile.avatarURL,
                                       preset: avatarPreset,
                                       size: 92)
                        Spacer()
                    }
                }

                Section("Avatar") {
                    AvatarPickerGrid(name: name, selection: $avatarPreset)
                        .padding(.vertical, 4)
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

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await service.updateProfile(displayName: trimmed,
                                            preferredPosition: position,
                                            avatarPreset: avatarPreset)
            profile.displayName = trimmed
            profile.preferredPosition = position
            profile.avatarPreset = avatarPreset
            Haptics.success()
            onSaved(profile)
            dismiss()
        } catch {
            errorMessage = "Couldn't save your profile. Please try again."
            Haptics.warning()
        }
    }
}
