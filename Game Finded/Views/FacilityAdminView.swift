//
//  FacilityAdminView.swift
//  Game Finded
//
//  The read-only facility-operator surface, reached from Profile → Facility when
//  the signed-in user manages one or more facilities. FacilityAdminView lists the
//  managed facilities; FacilityDashboardView shows one facility's KPIs, earnings,
//  and utilization. Every number comes from the shared Supabase reporting RPCs —
//  the same data the getkickr.com portal reads. No writes happen here.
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
    }

    // MARK: Loaded

    @ViewBuilder private var loadedContent: some View {
        if let dashboard = viewModel.dashboard {
            kpiSection(dashboard)
        }
        earningsSection
        utilizationSection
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

    // MARK: Earnings

    private var earningsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("EARNINGS")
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
                    earningsRow("Gross (net of refunds)", earnings.grossText, emphasize: true)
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
                unavailableCard("Earnings aren't available right now.")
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
