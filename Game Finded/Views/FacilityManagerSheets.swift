//
//  FacilityManagerSheets.swift
//  Game Finded
//
//  Input sheets for Facility mode. Each collects values and hands them to a
//  closure — the owning view model performs the I/O (sheets do none).
//

import SwiftUI

// MARK: - Add field

struct AddFieldSheet: View {
    let onSave: (_ name: String, _ size: String, _ surface: String?, _ price: Double) async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var size = "6v6"
    @State private var surface = ""
    @State private var price = 180.0
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Field name (e.g. Turf Pod 2)", text: $name)
                Picker("Size", selection: $size) {
                    ForEach(["5v5", "6v6", "7v7", "8v8"], id: \.self) { Text($0).tag($0) }
                }
                TextField("Surface (optional)", text: $surface)
                HStack {
                    Text("Default price"); Spacer()
                    TextField("Price", value: $price, format: .currency(code: "USD"))
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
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
                            await onSave(name.trimmingCharacters(in: .whitespaces), size,
                                         surface.isEmpty ? nil : surface, price)
                            isSaving = false
                            dismiss()
                        }
                    }
                    .disabled(isSaving || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

// MARK: - Add / edit availability rule

struct RuleSheet: View {
    var rule: AvailabilityRule?
    let defaultPrice: Double
    let onSave: (_ weekday: Int, _ startMinute: Int, _ endMinute: Int, _ slotMinutes: Int, _ price: Double?) async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var weekday: Int
    @State private var start: Date
    @State private var end: Date
    @State private var blockMinutes: Int
    @State private var price: Double
    @State private var isSaving = false

    init(rule: AvailabilityRule? = nil, defaultPrice: Double,
         onSave: @escaping (Int, Int, Int, Int, Double?) async -> Void) {
        self.rule = rule
        self.defaultPrice = defaultPrice
        self.onSave = onSave
        _weekday = State(initialValue: rule?.weekday ?? 2)
        _start = State(initialValue: Self.time(rule?.startMinute ?? 18 * 60))
        _end = State(initialValue: Self.time(rule?.endMinute ?? 21 * 60))
        _blockMinutes = State(initialValue: rule?.slotMinutes ?? 90)
        _price = State(initialValue: rule?.price ?? 0)
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Day", selection: $weekday) {
                    ForEach(0..<7, id: \.self) { Text(Calendar.current.weekdaySymbols[$0]).tag($0) }
                }
                DatePicker("Opens", selection: $start, displayedComponents: .hourAndMinute)
                DatePicker("Closes", selection: $end, displayedComponents: .hourAndMinute)
                Stepper("Block length: \(blockMinutes) min", value: $blockMinutes, in: 30...180, step: 15)
                HStack {
                    Text("Price per slot"); Spacer()
                    TextField("Default", value: $price, format: .currency(code: "USD"))
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
            }
            .navigationTitle(rule == nil ? "Add Availability" : "Edit Availability")
            .navigationBarTitleDisplayMode(.inline)
            .sensoryFeedback(.selection, trigger: weekday)
            .sensoryFeedback(.selection, trigger: blockMinutes)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(rule == nil ? "Add" : "Save") {
                        Task {
                            isSaving = true
                            await onSave(weekday, Self.minutes(start), Self.minutes(end), blockMinutes, price > 0 ? price : nil)
                            isSaving = false
                            dismiss()
                        }
                    }
                    .disabled(isSaving || Self.minutes(end) <= Self.minutes(start))
                }
            }
        }
    }

    private static func time(_ minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }
    private static func minutes(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}

// MARK: - Add blackout

struct AddBlackoutSheet: View {
    let onSave: (_ start: Date, _ end: Date, _ reason: String?) async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var start = Date()
    @State private var end = Date().addingTimeInterval(2 * 3600)
    @State private var reason = ""
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Closed from", selection: $start)
                DatePicker("Until", selection: $end, in: start...)
                TextField("Reason (optional)", text: $reason)
            }
            .navigationTitle("Add Blackout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        Task {
                            isSaving = true
                            await onSave(start, end, reason.isEmpty ? nil : reason)
                            isSaving = false
                            dismiss()
                        }
                    }
                    .disabled(isSaving || end <= start)
                }
            }
        }
    }
}

// MARK: - Add one-off slot

struct AddSlotSheet: View {
    let field: Field
    let onSave: (_ start: Date, _ durationMinutes: Int) async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var start = Date().addingTimeInterval(3600)
    @State private var durationMinutes = 90
    @State private var isSaving = false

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
                            await onSave(start, durationMinutes)
                            isSaving = false
                            dismiss()
                        }
                    }
                    .disabled(isSaving)
                }
            }
        }
    }
}
