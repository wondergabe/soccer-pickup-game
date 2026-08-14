//
//  JoinGameSheet.swift
//  Game Finded
//
//  Compact review-and-pay / waitlist sheet. Form state is transient, payment
//  progress is owned per game by GamesViewModel, and success is shown only after
//  Supabase confirms the reservation.
//

import MapKit
import SwiftUI

struct JoinGameSheet: View {
    let match: Match
    let isWaitlist: Bool
    let joinState: GamesViewModel.JoinState
    let onConfirm: (_ position: PlayerPosition, _ note: String?) async -> Bool
    let onAddCalendar: () async -> Bool
    let onDismiss: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var position: PlayerPosition
    @State private var note = ""
    @State private var noteExpanded = false
    @State private var completed = false
    @State private var calendarAdded = false

    init(
        match: Match,
        isWaitlist: Bool,
        joinState: GamesViewModel.JoinState,
        initialPosition: PlayerPosition?,
        onConfirm: @escaping (_ position: PlayerPosition, _ note: String?) async -> Bool,
        onAddCalendar: @escaping () async -> Bool,
        onDismiss: @escaping () -> Void
    ) {
        self.match = match
        self.isWaitlist = isWaitlist
        self.joinState = joinState
        self.onConfirm = onConfirm
        self.onAddCalendar = onAddCalendar
        self.onDismiss = onDismiss
        _position = State(initialValue: initialPosition ?? .any)
    }

    var body: some View {
        NavigationStack {
            Group {
                if completed {
                    confirmation
                } else {
                    review
                }
            }
            // Without the brand canvas the white `.card()` surfaces sit on the
            // system's white sheet background and read as flat panels, unlike
            // every other card screen in the app.
            .background(Brand.background.ignoresSafeArea())
            .navigationTitle(completed ? (isWaitlist ? "Waitlist joined" : "You’re in!") : sheetTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(completed ? "Done" : "Cancel") { close() }
                        .disabled(isProcessing)
                }
            }
        }
        .interactiveDismissDisabled(isProcessing)
        .sensoryFeedback(.selection, trigger: position)
    }

    private var review: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                gameSummary
                positionPicker
                noteSection
                priceAndPolicy
                if isWaitlist { waitlistExplanation }
                primaryAction
            }
            .padding(20)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var gameSummary: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(match.slot?.fieldSize ?? "Pickup") · \(match.genderLabel) · \(match.vibe.title)")
                .font(.headline)
            Text(match.slot?.facility?.name ?? "Facility")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let kickoff = match.slot?.startTime {
                Label(
                    kickoff.formatted(.dateTime.weekday(.wide).month(.abbreviated).day().hour().minute()),
                    systemImage: "calendar"
                )
                .font(.subheadline.weight(.medium))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var positionPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Position").font(.headline)
            if GameAccessibilityLayout.usesExpandedLayout(dynamicTypeSize) {
                Picker("Position", selection: $position) {
                    ForEach(PlayerPosition.allCases) { option in
                        Text(option.selectionLabel).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .frame(minHeight: GameAccessibilityLayout.minimumTapTarget)
            } else {
                Picker("Position", selection: $position) {
                    ForEach(PlayerPosition.allCases) { option in
                        Text(option.shortLabel).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: GameAccessibilityLayout.minimumTapTarget)
            }
            Text(position.selectionLabel)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var noteSection: some View {
        DisclosureGroup("Note to host (optional)", isExpanded: $noteExpanded) {
            TextField("First-timer, might be 5 min late…", text: $note, axis: .vertical)
                .lineLimit(2...4)
                .textFieldStyle(.roundedBorder)
                .padding(.top, 10)
        }
        .font(.subheadline.weight(.semibold))
        .padding(.vertical, 8)
    }

    private var priceAndPolicy: some View {
        VStack(spacing: 12) {
            policyRow(
                title: isWaitlist ? "Price if a spot opens" : "Player total",
                value: match.perHeadFeeText,
                valueColor: .primary
            )
            if let kickoff = match.slot?.startTime {
                let tier = RefundPolicy(kickoff: kickoff).current(now: Date())
                policyRow(
                    title: "Cancellation",
                    value: tier.refundLabel,
                    valueColor: tier == .none ? .red : Brand.primary
                )
            }
        }
        .font(.subheadline)
        .card()
    }

    private func policyRow(title: String, value: String, valueColor: Color) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).foregroundStyle(.secondary)
                Spacer()
                Text(value)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(valueColor)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).foregroundStyle(.secondary)
                Text(value)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(valueColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var waitlistExplanation: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label("Estimated position: #\(match.waitlistCount + 1)", systemImage: "number")
            Label("No charge until a spot opens", systemImage: "creditcard")
            Label("We’ll notify you when it’s your turn", systemImage: "bell")
            Label("You’ll have 10 minutes to review and pay", systemImage: "timer")
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var primaryAction: some View {
        VStack(spacing: 9) {
            Button {
                Task {
                    let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
                    completed = await onConfirm(position, trimmed.isEmpty ? nil : trimmed)
                }
            } label: {
                HStack(spacing: 8) {
                    if isProcessing { ProgressView().tint(.white) }
                    Text(actionTitle).font(.headline)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 52)
                .background(Brand.primary, in: Capsule())
            }
            .buttonStyle(PressableCardStyle())
            .disabled(isProcessing || (!isWaitlist && !match.hasAuthoritativePrice))

            if !isWaitlist {
                Label("Secure Apple Pay with card fallback", systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("By joining, you agree to the game rules and cancellation policy.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private var confirmation: some View {
        ScrollView {
            VStack(spacing: 22) {
                Image(systemName: isWaitlist ? "hourglass.circle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(isWaitlist ? .orange : Brand.primary)
                Text(isWaitlist ? "You’re on the waitlist" : "You’re in!")
                    .font(.largeTitle.bold())
                if let slot = match.slot {
                    VStack(spacing: 5) {
                        Text(slot.facility?.name ?? "Facility").font(.headline)
                        Text(slot.startTime.formatted(date: .abbreviated, time: .shortened))
                            .foregroundStyle(.secondary)
                    }
                }

                if isWaitlist {
                    Text("No charge now. We’ll notify you when a spot opens, then you’ll have 10 minutes to review and pay \(match.perHeadFeeText).")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                } else {
                    successActions
                }
                Button("Done") { close() }
                    .buttonStyle(.borderedProminent)
                    .tint(Brand.primary)
                    .controlSize(.large)
            }
            .padding(24)
        }
    }

    private var successActions: some View {
        VStack(spacing: 10) {
            Button {
                Task { calendarAdded = await onAddCalendar() }
            } label: {
                Label(calendarAdded ? "Added to Calendar" : "Add to Calendar",
                      systemImage: calendarAdded ? "checkmark" : "calendar.badge.plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            ShareLink(item: DeepLink.webURL(matchId: match.id)) {
                Label("Share game", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Button {
                openDirections()
            } label: {
                Label("View directions", systemImage: "arrow.triangle.turn.up.right.diamond")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(match.slot?.facility == nil)
        }
        .controlSize(.large)
    }

    private var sheetTitle: String { isWaitlist ? "Join Waitlist" : "Review & Pay" }

    private var isProcessing: Bool { joinState.isProcessing }

    private var actionTitle: String {
        switch joinState {
        case .creatingPayment, .awaitingPayment:
            return "Opening Apple Pay…"
        case .confirmingReservation:
            return "Confirming your spot…"
        case .paymentPending:
            return "Resume Payment"
        case .failed:
            return "Try Payment Again"
        default:
            return isWaitlist ? "Join Waitlist" : "Pay \(match.priceAmountText) & Join"
        }
    }

    private func close() {
        onDismiss()
        dismiss()
    }

    private func openDirections() {
        guard let facility = match.slot?.facility,
              let latitude = facility.latitude,
              let longitude = facility.longitude else { return }
        let item = MKMapItem(
            placemark: MKPlacemark(
                coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            )
        )
        item.name = facility.name
        item.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving
        ])
    }
}
