//
//  PlayerSafetyProfileView.swift
//  Game Finded
//
//  Limited player/host profile used from roster and host contexts, with private
//  report, block, and unblock controls.
//

import SwiftUI

struct PlayerSafetyProfileView: View {
    let player: PlayerProfile
    let context: SafetyReportContext
    var sharedGameConflict = false
    let onBoundaryChanged: @MainActor @Sendable () async -> Void

    @State private var safety: SafetyCenterViewModel
    @State private var initiallyBlocked: Bool
    @State private var showsBlockConfirmation = false

    init(
        player: PlayerProfile,
        context: SafetyReportContext,
        sharedGameConflict: Bool = false,
        initiallyBlocked: Bool = false,
        onBoundaryChanged: @escaping @MainActor @Sendable () async -> Void = {},
        service: SafetyServicing? = nil
    ) {
        self.player = player
        self.context = context
        self.sharedGameConflict = sharedGameConflict
        self.onBoundaryChanged = onBoundaryChanged
        _safety = State(initialValue: SafetyCenterViewModel(service: service))
        _initiallyBlocked = State(initialValue: initiallyBlocked)
    }

    private var isBlocked: Bool {
        initiallyBlocked || safety.blockedUserIDs.contains(player.id)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 10) {
                    if isBlocked {
                        Image(systemName: "person.crop.circle.badge.xmark")
                            .font(.system(size: 64))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    } else {
                        InitialsAvatar(
                            name: player.displayName ?? "Player",
                            imageURL: player.avatarURL,
                            preset: player.avatarPreset,
                            size: 76
                        )
                    }
                    Text(isBlocked ? "Blocked player" : (player.displayName ?? "Player"))
                        .font(.title2.bold())
                    if !isBlocked {
                        Text(Tenure.badge(gamesPlayed: player.gamesPlayed))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Nonessential profile details are hidden")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .card()

                if sharedGameConflict && isBlocked {
                    Label(SafetyCopy.sharedGameWarning, systemImage: "exclamationmark.shield.fill")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                        .card()
                        .accessibilityElement(children: .combine)
                }

                VStack(spacing: 12) {
                    NavigationLink {
                        SafetyReportView(context: context) {
                            await safety.load()
                            initiallyBlocked = safety.blockedUserIDs.contains(player.id)
                            await onBoundaryChanged()
                        }
                    } label: {
                        Label("Report privately", systemImage: "exclamationmark.bubble.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Brand.primary)

                    if !isBlocked {
                        NavigationLink {
                            SafetyReportView(context: SafetyReportContext(
                                subjectType: .content,
                                subjectID: player.id,
                                subjectDisplayName: "Player profile content",
                                matchID: context.matchID,
                                source: .playerProfile
                            ))
                        } label: {
                            Label("Report profile content", systemImage: "text.badge.xmark")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }

                    Button(role: isBlocked ? nil : .destructive) {
                        if isBlocked {
                            Task {
                                await safety.unblock(userID: player.id)
                                initiallyBlocked = safety.blockedUserIDs.contains(player.id)
                                if !isBlocked {
                                    await onBoundaryChanged()
                                }
                            }
                        } else {
                            showsBlockConfirmation = true
                        }
                    } label: {
                        Label(
                            isBlocked ? "Unblock player" : "Block player",
                            systemImage: isBlocked ? "person.crop.circle.badge.checkmark" : "person.crop.circle.badge.xmark"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .card()

                Text("Blocking is private and does not cancel or refund an existing booking. The other person is not notified.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
            }
            .padding()
        }
        .background(Brand.background)
        .navigationTitle("Player")
        .navigationBarTitleDisplayMode(.inline)
        .task { await safety.load() }
        .confirmationDialog(
            "Block this player?",
            isPresented: $showsBlockConfirmation,
            titleVisibility: .visible
        ) {
            Button("Block", role: .destructive) {
                Task {
                    await safety.block(userID: player.id, source: .direct)
                    initiallyBlocked = safety.blockedUserIDs.contains(player.id)
                    if isBlocked {
                        await onBoundaryChanged()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(sharedGameConflict ? SafetyCopy.sharedGameWarning : "You won't see each other in future people discovery or social interactions. Existing bookings remain.")
        }
    }
}
