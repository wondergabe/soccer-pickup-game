//
//  FacilityManagerViews.swift
//  Game Finded
//
//  In-app Facility mode for managers: fields, recurring availability, blackouts,
//  one-off slots, generation, and per-field bookings. Views are thin; all I/O is
//  in the injected view models. Sheets live in FacilityManagerSheets.swift.
//

import SwiftUI

// MARK: - Home (facilities you manage)

struct FacilityHomeView: View {
    @State private var viewModel = FacilityHomeViewModel()

    var body: some View {
        List {
            switch viewModel.state {
            case .loading:
                ProgressView()
            case .error(let message):
                Text(message).foregroundStyle(.red)
            case .loaded:
                if viewModel.facilities.isEmpty {
                    ContentUnavailableView("No Facilities", systemImage: "building.2",
                                           description: Text("You don't manage any facilities yet."))
                }
                ForEach(viewModel.facilities) { facility in
                    NavigationLink {
                        FacilityManageView(facility: facility)
                    } label: {
                        Label(facility.name, systemImage: "building.2.fill")
                    }
                }
            }
        }
        .navigationTitle("Manage Facility")
        .task { await viewModel.load() }
    }
}

// MARK: - One facility: fields + generation

struct FacilityManageView: View {
    @State private var viewModel: FacilityManageViewModel
    @State private var showAddField = false

    init(facility: Facility) {
        _viewModel = State(initialValue: FacilityManageViewModel(facility: facility))
    }

    var body: some View {
        List {
            Section("Fields") {
                ForEach(viewModel.fields) { field in
                    NavigationLink {
                        FieldManageView(field: field)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(field.name).font(.headline)
                            Text("\(field.size) · \(field.defaultPrice.formatted(.currency(code: "USD")))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Button { showAddField = true } label: { Label("Add field", systemImage: "plus") }
            }

            Section("Availability") {
                LabeledContent("Upcoming published slots", value: "\(viewModel.upcomingSlotCount)")
                Button {
                    Task { await viewModel.generateSlots() }
                } label: {
                    Label("Generate slots from rules", systemImage: "wand.and.stars")
                }
                if let note = viewModel.statusNote {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(viewModel.facility.name)
        .task { await viewModel.load() }
        .sheet(isPresented: $showAddField) {
            AddFieldSheet { name, size, surface, price in
                await viewModel.addField(name: name, size: size, surface: surface, price: price)
            }
        }
        .alert("Heads up", isPresented: actionErrorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.actionError ?? "")
        }
    }

    private var actionErrorBinding: Binding<Bool> {
        Binding(get: { viewModel.actionError != nil }, set: { if !$0 { viewModel.actionError = nil } })
    }
}

// MARK: - One field: rules + blackouts + slots + bookings

struct FieldManageView: View {
    @State private var viewModel: FieldManageViewModel
    @State private var showAddRule = false
    @State private var editingRule: AvailabilityRule?
    @State private var showAddBlackout = false
    @State private var showAddSlot = false

    init(field: Field) {
        _viewModel = State(initialValue: FieldManageViewModel(field: field))
    }

    var body: some View {
        List {
            rulesSection
            blackoutsSection
            oneOffSection
            bookingsSection
        }
        .navigationTitle(viewModel.field.name)
        .task { await viewModel.load() }
        .sheet(isPresented: $showAddRule) {
            RuleSheet(defaultPrice: viewModel.field.defaultPrice) { weekday, start, end, block, price in
                await viewModel.addRule(weekday: weekday, startMinute: start, endMinute: end, slotMinutes: block, price: price)
            }
        }
        .sheet(item: $editingRule) { rule in
            RuleSheet(rule: rule, defaultPrice: viewModel.field.defaultPrice) { weekday, start, end, block, price in
                await viewModel.updateRule(id: rule.id, weekday: weekday, startMinute: start, endMinute: end,
                                           slotMinutes: block, price: price, active: rule.active)
            }
        }
        .sheet(isPresented: $showAddBlackout) {
            AddBlackoutSheet { start, end, reason in
                await viewModel.addBlackout(start: start, end: end, reason: reason)
            }
        }
        .sheet(isPresented: $showAddSlot) {
            AddSlotSheet(field: viewModel.field) { start, duration in
                await viewModel.addSlot(start: start, durationMinutes: duration)
            }
        }
        .alert("Heads up", isPresented: actionErrorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.actionError ?? "")
        }
    }

    private var rulesSection: some View {
        Section("Recurring availability") {
            ForEach(viewModel.rules) { rule in
                Button {
                    editingRule = rule
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(rule.weekdayName) · \(rule.timeRange)").font(.subheadline.weight(.medium))
                        Text("\(rule.slotMinutes)-min blocks · \((rule.price ?? viewModel.field.defaultPrice).formatted(.currency(code: "USD")))"
                             + (rule.active ? "" : " · paused"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .tint(.primary)
            }
            .onDelete { indexSet in
                Task { for i in indexSet { await viewModel.deleteRule(viewModel.rules[i]) } }
            }
            Button { showAddRule = true } label: { Label("Add availability", systemImage: "plus") }
        }
    }

    private var blackoutsSection: some View {
        Section("Blackouts (closures)") {
            ForEach(viewModel.blackouts) { blackout in
                VStack(alignment: .leading, spacing: 2) {
                    Text(blackout.rangeText).font(.subheadline)
                    if let reason = blackout.reason, !reason.isEmpty {
                        Text(reason).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .onDelete { indexSet in
                Task { for i in indexSet { await viewModel.deleteBlackout(viewModel.blackouts[i]) } }
            }
            Button { showAddBlackout = true } label: { Label("Add blackout", systemImage: "moon.zzz") }
        }
    }

    private var oneOffSection: some View {
        Section("One-off slot") {
            Button { showAddSlot = true } label: { Label("Add a single slot", systemImage: "calendar.badge.plus") }
        }
    }

    @ViewBuilder
    private var bookingsSection: some View {
        Section("Upcoming bookings") {
            if viewModel.slots.isEmpty {
                Text("No upcoming slots on this field.").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(viewModel.slots) { slot in
                HStack {
                    Text(slot.startTime.formatted(date: .abbreviated, time: .shortened))
                        .font(.subheadline)
                    Spacer()
                    Text(slot.status == "open" ? "Open" : "Booked")
                        .font(.caption.bold())
                        .foregroundStyle(slot.status == "open" ? .secondary : Brand.primary)
                }
            }
        }
    }

    private var actionErrorBinding: Binding<Bool> {
        Binding(get: { viewModel.actionError != nil }, set: { if !$0 { viewModel.actionError = nil } })
    }
}
