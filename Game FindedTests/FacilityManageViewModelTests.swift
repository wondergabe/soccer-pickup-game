//
//  FacilityManageViewModelTests.swift
//  Game FindedTests
//

import Testing
import Foundation
@testable import Game_Finded

@MainActor
struct FacilityManageViewModelTests {

    private func makeVM(_ service: MockFacilityService) -> FacilityManageViewModel {
        FacilityManageViewModel(facility: Fixtures.facility(), service: service)
    }

    @Test func loadHappy_populatesFieldsAndCount() async {
        let service = MockFacilityService()
        service.fieldsResult = .success([Fixtures.field(), Fixtures.field()])
        service.upcomingResult = .success([Fixtures.slot(), Fixtures.slot(), Fixtures.slot()])
        let vm = makeVM(service)

        await vm.load()

        #expect(vm.state == .loaded)
        #expect(vm.fields.count == 2)
        #expect(vm.upcomingSlotCount == 3)
    }

    @Test func loadFieldsFailure_setsError() async {
        let service = MockFacilityService()
        service.fieldsResult = .failure(TestError.notStubbed)
        let vm = makeVM(service)

        await vm.load()

        if case .error = vm.state {} else { Issue.record("Expected .error, got \(vm.state)") }
    }

    @Test func addField_createsAndReloads() async {
        let service = MockFacilityService()
        service.fieldsResult = .success([])
        let vm = makeVM(service)
        await vm.load()

        service.fieldsResult = .success([Fixtures.field()])   // reflects after reload
        await vm.addField(name: "Pod 2", size: "6v6", surface: nil, price: 180)

        #expect(service.createFieldCallCount == 1)
        #expect(vm.fields.count == 1)
        #expect(vm.actionError == nil)
    }

    @Test func generateSlots_success_setsNote() async {
        let service = MockFacilityService()
        service.generateResult = .success(9)
        let vm = makeVM(service)

        await vm.generateSlots()

        #expect(service.generateCallCount == 1)
        #expect(vm.statusNote == "Generated 9 new slots.")
    }

    @Test func generateSlots_failure_setsActionError() async {
        let service = MockFacilityService()
        service.generateResult = .failure(TestError.notStubbed)
        let vm = makeVM(service)

        await vm.generateSlots()

        #expect(vm.actionError != nil)
    }
}
