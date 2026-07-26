//
//  FacilityAdminView.swift
//  Game Finded
//
//  The facility-operator surface, reached from Profile → Facility when the signed-
//  in user manages one or more facilities. It combines live reporting with the
//  narrow, manager-approved weekly-game workflow. Every row comes from Supabase;
//  no facility or customer data is bundled in the app.
//

import SwiftUI

// MARK: - Managed facilities list

struct FacilityAdminView: View {
    let facilities: [Facility]

    var body: some View {
        List {
            Section {
                ForEach(facilities) { facility in
                    NavigationLink {
                        FacilityDashboardView(facility: facility)
                    } label: {
                        facilityRow(facility)
                    }
                }
            } footer: {
                Text("Live figures from your facilities. To edit fields, pricing, or availability, use the getkickr.com portal.")
            }
        }
        .navigationTitle("Facility")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func facilityRow(_ facility: Facility) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "building.2.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Brand.primary)
                .frame(width: 34, height: 34)
                .background(Brand.primary.opacity(0.15), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(facility.name).font(.body.weight(.semibold))
                if let city = facility.city {
                    Text(city).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if facility.status != .active {
                TagChip(text: facility.status.rawValue.capitalized, tint: Brand.warning)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - One facility's dashboard

struct FacilityDashboardView: View {
    @State private var viewModel: FacilityAdminViewModel
    @State private var selectedPeriod: EarningsPeriod
    @State private var seriesPendingEnd: RecurringGameSeries?

    init(facility: Facility) {
        let vm = FacilityAdminViewModel(facility: facility)
        _viewModel = State(initialValue: vm)
        _selectedPeriod = State(initialValue: vm.period)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                switch viewModel.state {
                case .loading:
                    loadingState
                case .error(let message):
                    ContentUnavailableView {
                        Label("Couldn't load dashboard", systemImage: "chart.bar.xaxis")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("Retry") { Task { await viewModel.load() } }
                            .buttonStyle(.borderedProminent).tint(Brand.primary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 320)
                case .loaded:
                    loadedContent
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .background(Brand.background)
        .navigationTitle(viewModel.facility.name)
        .navigationBarTitleDisplayMode(.large)
        .refreshable { await viewModel.load() }
        .task { await viewModel.load() }
        .alert("Heads up", isPresented: Binding(
            get: { viewModel.actionError != nil },
            set: { if !$0 { viewModel.actionError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.actionError ?? "")
        }
        .confirmationDialog(
            "End this weekly series?",
            isPresented: Binding(
                get: { seriesPendingEnd != nil },
                set: { if !$0 { seriesPendingEnd = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let series = seriesPendingEnd {
                Button("End future generation", role: .destructive) {
                    seriesPendingEnd = nil
                    Task { await viewModel.end(series) }
                }
            }
            Button("Keep weekly series", role: .cancel) {
                seriesPendingEnd = nil
            }
        } message: {
            Text("Already scheduled games stay on the calendar because their field time has been purchased. No additional weeks will be created.")
        }
    }

    // MARK: Loaded

    @ViewBuilder private var loadedContent: some View {
        if let dashboard = viewModel.dashboard {
            kpiSection(dashboard)
        }
        weeklyGamesSection
        earningsSection
        utilizationSection
    }

    // MARK: Weekly games

    private var weeklyGamesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("WEEKLY GAMES")

            if viewModel.residencyCandidates.isEmpty && viewModel.recurringSeries.isEmpty {
                unavailableCard("No weekly opportunities yet. A game becomes eligible after filling at least 90% of its spots three times in four weeks.")
            } else {
                if !viewModel.residencyCandidates.isEmpty {
                    Text("Ready for approval")
                        .font(.subheadline.weight(.semibold))
                        .padding(.leading, 4)
                    ForEach(viewModel.residencyCandidates) { candidate in
                        residencyCandidateCard(candidate)
                    }
                }

                if !viewModel.recurringSeries.isEmpty {
                    Text("Current series")
                        .font(.subheadline.weight(.semibold))
                        .padding(.leading, 4)
                        .padding(.top, viewModel.residencyCandidates.isEmpty ? 0 : 4)
                    ForEach(viewModel.recurringSeries) { series in
                        recurringSeriesCard(series)
                    }
                }
            }
        }
    }

    private func residencyCandidateCard(_ candidate: ResidencyCandidate) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "repeat.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Brand.primary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(candidate.scheduleText)
                        .font(.headline)
                    Text("\(candidate.fieldName) · \(candidate.hostName ?? "Approved host")")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
            }

            HStack(spacing: 8) {
                TagChip(text: "\(candidate.streakLength) strong games", tint: Brand.teal)
                TagChip(text: "\(candidate.fillPercent)% average fill", tint: Brand.primary)
            }

            Text("\(candidate.revenueText) collected across qualifying games. Approval creates only the next two weekly occurrences; players still join and pay for each game.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            Button {
                Task { await viewModel.approve(candidate) }
            } label: {
                HStack {
                    if viewModel.residencyActionId == candidate.id {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "checkmark.seal.fill")
                    }
                    Text("Make this game weekly")
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Brand.primary)
            .disabled(viewModel.residencyActionId != nil)
        }
        .padding(16)
        .card()
    }

    private func recurringSeriesCard(_ series: RecurringGameSeries) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: series.isPaused ? "pause.circle.fill" : "calendar.badge.checkmark")
                    .font(.title2)
                    .foregroundStyle(series.isPaused ? Brand.warning : Brand.primary)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(series.scheduleText).font(.headline)
                        if series.isPaused {
                            TagChip(text: "Paused", tint: Brand.warning)
                        }
                    }
                    Text("\(series.fieldName) · \(series.hostName ?? "Approved host")")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(series.nextGameText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
            }

            Button("End weekly series", role: .destructive) {
                seriesPendingEnd = series
            }
            .font(.footnote.weight(.semibold))
            .disabled(viewModel.residencyActionId != nil)
        }
        .padding(16)
        .card()
    }

    // MARK: KPIs

    private func kpiSection(_ dashboard: FacilityDashboard) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("AT A GLANCE")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                KPITile(value: "\(dashboard.upcomingOpenSlots)",
                        label: "Open slots", systemImage: "calendar.badge.clock", tint: Brand.primary)
                KPITile(value: "\(dashboard.claimedMatchesUpcoming)",
                        label: "Upcoming games", systemImage: "sportscourt.fill", tint: Brand.teal)
                KPITile(value: "\(dashboard.confirmedPlayers7d)",
                        label: "Players (7d)", systemImage: "person.2.fill", tint: Brand.assists)
                KPITile(value: "\(dashboard.fillRatePercent)%",
                        label: "Fill rate (7d)", systemImage: "gauge.with.dots.needle.67percent", tint: Brand.games)
            }
        }
    }

    // MARK: Player sales

    private var earningsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("PLAYER SALES")
            Text("Operational player charges shown here are not Facility compensation, an invoice balance, or a payout. Facility compensation follows the separate partner agreement.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Picker("Period", selection: $selectedPeriod) {
                ForEach(EarningsPeriod.allCases, id: \.self) { period in
                    Text(period.label).tag(period)
                }
            }
            .pickerStyle(.segmented)
            .sensoryFeedback(.selection, trigger: selectedPeriod)
            .onChange(of: selectedPeriod) { _, newValue in
                Task { await viewModel.selectPeriod(newValue) }
            }

            if let earnings = viewModel.earnings {
                VStack(spacing: 0) {
                    earningsRow("Player sales (net of refunds)", earnings.grossText, emphasize: true)
                    Divider().padding(.leading, 16)
                    earningsRow("Games run", "\(earnings.gamesRun)")
                    Divider().padding(.leading, 16)
                    earningsRow("Players served", "\(earnings.playersServed)")
                    Divider().padding(.leading, 16)
                    earningsRow("Off-peak recovered", earnings.recoveredOffpeakText)
                    Divider().padding(.leading, 16)
                    earningsRow("Refunded", earnings.refundedText)
                    Divider().padding(.leading, 16)
                    earningsRow("Unsold inventory", earnings.unsoldText, tint: Brand.deadInventory)
                }
                .card()
            } else {
                unavailableCard("Player sales aren't available right now.")
            }
        }
    }

    private func earningsRow(_ label: String, _ value: String,
                             emphasize: Bool = false, tint: Color? = nil) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .font(emphasize ? .title3.weight(.bold) : .subheadline.weight(.semibold))
                .foregroundStyle(tint ?? .primary)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    // MARK: Utilization

    private var utilizationSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("UTILIZATION · LAST 4 WEEKS")
            let summary = viewModel.utilization
            if summary.hasData {
                HStack(spacing: 12) {
                    KPITile(value: "\(summary.claimRatePercent)%",
                            label: "Slots claimed", systemImage: "checkmark.seal.fill", tint: Brand.primary)
                    KPITile(value: summary.unsoldText,
                            label: "Left on table", systemImage: "banknote.fill", tint: Brand.deadInventory)
                }

                if summary.topDeadHours.isEmpty {
                    Label("No dead hours — every offered slot got claimed.",
                          systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(Brand.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(summary.topDeadHours.enumerated()), id: \.element.id) { index, bucket in
                            if index > 0 { Divider().padding(.leading, 16) }
                            deadHourRow(bucket)
                        }
                    }
                    .card()
                }
            } else {
                unavailableCard("Not enough slot history yet to chart utilization.")
            }
        }
    }

    private func deadHourRow(_ bucket: FacilityUtilizationBucket) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "moon.zzz.fill")
                .font(.footnote)
                .foregroundStyle(Brand.deadInventory)
                .frame(width: 30, height: 30)
                .background(Brand.deadInventory.opacity(0.15), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(bucket.weekdayHourLabel).font(.subheadline.weight(.semibold))
                Text(bucket.fieldName).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(CurrencyFormat.string(cents: bucket.unsoldCents))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Brand.deadInventory)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: Shared pieces

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.bold)).tracking(0.5)
            .foregroundStyle(.secondary)
            .padding(.leading, 4)
    }

    private func unavailableCard(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .card()
    }

    private var loadingState: some View {
        VStack(spacing: 12) {
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: Brand.cornerRadius, style: .continuous)
                    .fill(Brand.card)
                    .frame(height: 96)
                    .softCardShadow()
                    .shimmering()
            }
        }
        .padding(.top, 8)
    }
}

// MARK: - KPI tile

private struct KPITile: View {
    let value: String
    let label: String
    let systemImage: String
    var tint: Color = Brand.primary

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text(value)
                .font(.system(size: 26, weight: .heavy)).tracking(-0.5)
                .foregroundStyle(.primary)
                .contentTransition(.numericText())
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(label)
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .card()
    }
}
