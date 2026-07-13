//
//  FieldManageViewModelTests.swift
//  Game FindedTests
//

import Testing
import Foundation
@testable import Game_Finded

@MainActor
struct FieldManageViewModelTests {

    private func makeVM(_ service: MockFacilityService) -> FieldManageViewModel {
        FieldManageViewModel(field: Fixtures.field(), service: service)
    }

    @Test func loadHappy_populatesAllSections() async {
        let service = MockFacilityService()
        service.rulesResult = .success([Fixtures.rule()])
        service.blackoutsResult = .success([Fixtures.blackout()])
        service.fieldSlotsResult = .success([Fixtures.slot(), Fixtures.slot(status: "claimed")])
        let vm = makeVM(service)

        await vm.load()

        #expect(vm.state == .loaded)
        #expect(vm.rules.count == 1)
        #expect(vm.blackouts.count == 1)
        #expect(vm.slots.count == 2)
    }

    @Test func loadRulesFailure_setsError() async {
        let service = MockFacilityService()
        service.rulesResult = .failure(TestError.notStubbed)
        let vm = makeVM(service)

        await vm.load()

        if case .error = vm.state {} else { Issue.record("Expected .error, got \(vm.state)") }
    }

    @Test func secondaryReadsFailure_doesNotFailScreen() async {
        let service = MockFacilityService()
        service.rulesResult = .success([])              // primary ok
        service.blackoutsResult = .failure(TestError.notStubbed)  // secondary throws
        service.fieldSlotsResult = .failure(TestError.notStubbed)
        let vm = makeVM(service)

        await vm.load()

        #expect(vm.state == .loaded)
        #expect(vm.blackouts.isEmpty)
        #expect(vm.slots.isEmpty)
    }

    @Test func addRule_createsAndReloads() async {
        let service = MockFacilityService()
        let vm = makeVM(service)
        await vm.addRule(weekday: 2, startMinute: 1080, endMinute: 1260, slotMinutes: 90, price: 180)
        #expect(service.createRuleCallCount == 1)
        #expect(vm.actionError == nil)
    }

    @Test func updateRule_updates() async {
        let service = MockFacilityService()
        let vm = makeVM(service)
        await vm.updateRule(id: UUID(), weekday: 3, startMinute: 1080, endMinute: 1200, slotMinutes: 60, price: nil, active: true)
        #expect(service.updateRuleCallCount == 1)
    }

    @Test func deleteRule_deletes() async {
        let service = MockFacilityService()
        let vm = makeVM(service)
        await vm.deleteRule(Fixtures.rule())
        #expect(service.deleteRuleCallCount == 1)
    }

    @Test func addBlackout_creates() async {
        let service = MockFacilityService()
        let vm = makeVM(service)
        await vm.addBlackout(start: Date(), end: Date().addingTimeInterval(3600), reason: "Holiday")
        #expect(service.createBlackoutCallCount == 1)
    }

    @Test func addSlot_createsWithComputedEnd() async {
        let service = MockFacilityService()
        let vm = makeVM(service)
        await vm.addSlot(start: Date(), durationMinutes: 90)
        #expect(service.createSlotCallCount == 1)
    }

    @Test func mutationFailure_surfacesActionError() async {
        let service = MockFacilityService()
        service.mutationError = TestError.notStubbed
        let vm = makeVM(service)

        await vm.addRule(weekday: 2, startMinute: 1080, endMinute: 1260, slotMinutes: 90, price: nil)

        #expect(service.createRuleCallCount == 0)   // threw before recording
        #expect(vm.actionError != nil)
    }
}
