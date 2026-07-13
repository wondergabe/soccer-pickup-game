//
//  FacilityManagerViews.swift
//  Game Finded
//
//  In-app Facility mode for facility managers: manage fields, publish recurring
//  availability, add one-off slots, and generate bookable slots.
//

import SwiftUI

// MARK: - Home (facilities you manage)

struct FacilityHomeView: View {
    @State private var facilities: [Facility] = []
    @State private var isLoading = true
    private let service = FacilityService()

    var body: some View {
        List {
            if facilities.isEmpty && !isLoading {
                ContentUnavailableView(
                    "No Facilities",
                    systemImage: "building.2",
                    description: Text("You don't manage any facilities yet.")
                )
            }
            ForEach(facilities) { facility in
                NavigationLink {
                    FacilityManageView(facility: facility)
                } label: {
                    Label(facility.name, systemImage: "building.2.fill")
                }
            }
        }
        .navigationTitle("Manage Facility")
        .task {
            facilities = (try? await service.fetchManagedFacilities()) ?? []
            isLoading = false
        }
    }
}

// MARK: - One facility: fields + generation

struct FacilityManageView: View {
    let facility: Facility

    @State private var fields: [Field] = []
    @State private var upcomingCount = 0
    @State private var showAddField = false
    @State private var statusNote: String?
    private let service = FacilityService()

    var body: some View {
        List {
            Section("Fields") {
                ForEach(fields) { field in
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
                Button {
                    showAddField = true
                } label: {
                    Label("Add field", systemImage: "plus")
                }
            }

            Section("Availability") {
                LabeledContent("Upcoming published slots", value: "\(upcomingCount)")
                Button {
                    Task {
                        let created = (try? await service.generateSlots(daysAhead: 14)) ?? 0
                        statusNote = "Generated \(created) new slot\(created == 1 ? "" : "s")."
                        Haptics.success()
                        await load()
                    }
                } label: {
                    Label("Generate slots from rules", systemImage: "wand.and.stars")
                }
                if let statusNote {
                    Text(statusNote).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(facility.name)
        .sheet(isPresented: $showAddField) {
            AddFieldSheet(facilityId: facility.id) { await load() }
        }
        .task { await load() }
    }

    private func load() async {
        fields = (try? await service.fetchFields(facilityId: facility.id)) ?? []
        upcomingCount = ((try? await service.fetchUpcomingSlots(facilityId: facility.id)) ?? []).count
    }
}

// MARK: - One field: rules + one-off slots

struct FieldManageView: View {
    let field: Field

    @State private var rules: [AvailabilityRule] = []
    @State private var showAddRule = false
    @State private var showAddSlot = false
    private let service = FacilityService()

    var body: some View {
        List {
            Section("Recurring availability") {
                ForEach(rules) { rule in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(rule.weekdayName) · \(rule.timeRange)").font(.subheadline.weight(.medium))
                        Text("\(rule.slotMinutes)-min blocks · \((rule.price ?? field.defaultPrice).formatted(.currency(code: "USD")))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .onDelete { indexSet in
                    Task { await deleteRules(indexSet) }
                }
                Button {
                    showAddRule = true
                } label: {
                    Label("Add availability", systemImage: "plus")
                }
            }

            Section("One-off slot") {
                Button {
                    showAddSlot = true
                } label: {
                    Label("Add a single slot", systemImage: "calendar.badge.plus")
                }
            }
        }
        .navigationTitle(field.name)
        .sheet(isPresented: $showAddRule) {
            AddRuleSheet(fieldId: field.id, defaultPrice: field.defaultPrice) { await load() }
        }
        .sheet(isPresented: $showAddSlot) {
            AddSlotSheet(field: field) { await load() }
        }
        .task { await load() }
    }

    private func load() async {
        rules = (try? await service.fetchRules(fieldId: field.id)) ?? []
    }

    private func deleteRules(_ indexSet: IndexSet) async {
        for index in indexSet {
            try? await service.deleteRule(id: rules[index].id)
        }
        await load()
    }
}

// MARK: - Add field

private struct AddFieldSheet: View {
    let facilityId: UUID
    let onSaved: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var size = "6v6"
    @State private var surface = ""
    @State private var price = 180.0
    @State private var isSaving = false
    private let service = FacilityService()

    var body: some View {
        NavigationStack {
            Form {
                TextField("Field name (e.g. Turf Pod 2)", text: $name)
                Picker("Size", selection: $size) {
                    ForEach(["5v5", "6v6", "7v7", "8v8"], id: \.self) { Text($0).tag($0) }
                }
                TextField("Surface (optional)", text: $surface)
                HStack {
                    Text("Default price")
                    Spacer()
                    TextField("Price", value: $price, format: .currency(code: "USD"))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
            }
            .navigationTitle("Add Field")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        Task {
                            isSaving = true
                            try? await service.createField(
                                facilityId: facilityId, name: name.trimmingCharacters(in: .whitespaces),
                                size: size, surface: surface.isEmpty ? nil : surface, defaultPrice: price)
                            Haptics.success()
                            await onSaved()
                            dismiss()
                        }
                    }
                    .disabled(isSaving || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

// MARK: - Add availability rule

private struct AddRuleSheet: View {
    let fieldId: UUID
    let defaultPrice: Double
    let onSaved: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var weekday = 2                                  // Tuesday
    @State private var start = Self.time(18, 0)
    @State private var end = Self.time(21, 0)
    @State private var blockMinutes = 90
    @State private var price = 0.0
    @State private var isSaving = false
    private let service = FacilityService()

    var body: some View {
        NavigationStack {
            Form {
                Picker("Day", selection: $weekday) {
                    ForEach(0..<7, id: \.self) { i in
                        Text(Calendar.current.weekdaySymbols[i]).tag(i)
                    }
                }
                DatePicker("Opens", selection: $start, displayedComponents: .hourAndMinute)
                DatePicker("Closes", selection: $end, displayedComponents: .hourAndMinute)
                Stepper("Block length: \(blockMinutes) min", value: $blockMinutes, in: 30...180, step: 15)
                HStack {
                    Text("Price per slot")
                    Spacer()
                    TextField("Default", value: $price, format: .currency(code: "USD"))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
            }
            .navigationTitle("Add Availability")
            .navigationBarTitleDisplayMode(.inline)
            .sensoryFeedback(.selection, trigger: weekday)
            .sensoryFeedback(.selection, trigger: blockMinutes)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        Task {
                            isSaving = true
                            try? await service.createRule(
                                fieldId: fieldId, weekday: weekday,
                                startMinute: Self.minutes(start), endMinute: Self.minutes(end),
                                slotMinutes: blockMinutes, price: price > 0 ? price : nil)
                            Haptics.success()
                            await onSaved()
                            dismiss()
                        }
                    }
                    .disabled(isSaving || Self.minutes(end) <= Self.minutes(start))
                }
            }
        }
    }

    private static func time(_ h: Int, _ m: Int) -> Date {
        Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: Date()) ?? Date()
    }
    private static func minutes(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}

// MARK: - Add one-off slot

private struct AddSlotSheet: View {
    let field: Field
    let onSaved: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var start = Date().addingTimeInterval(3600)
    @State private var durationMinutes = 90
    @State private var isSaving = false
    private let service = FacilityService()

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Starts", selection: $start, in: Date()...)
                Stepper("Duration: \(durationMinutes) min", value: $durationMinutes, in: 30...180, step: 15)
                LabeledContent("Field", value: "\(field.name) · \(field.size)")
                LabeledContent("Price", value: field.defaultPrice.formatted(.currency(code: "USD")))
            }
            .navigationTitle("Add Slot")
            .navigationBarTitleDisplayMode(.inline)
            .sensoryFeedback(.selection, trigger: durationMinutes)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        Task {
                            isSaving = true
                            let end = start.addingTimeInterval(Double(durationMinutes) * 60)
                            try? await service.createSlot(
                                facilityId: field.facilityId, fieldId: field.id,
                                size: field.size, price: field.defaultPrice, start: start, end: end)
                            Haptics.success()
                            await onSaved()
                            dismiss()
                        }
                    }
                    .disabled(isSaving)
                }
            }
        }
    }
}
