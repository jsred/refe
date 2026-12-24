import ServiceManagement
import Testing
@testable import RefeCore

private final class TestLoginService: LoginService {
    enum Failure: Error { case denied }

    var status: SMAppService.Status = .notRegistered
    var registrationStatus: SMAppService.Status = .enabled
    var registrations = 0
    var fails = false

    func register() throws {
        registrations += 1
        if fails { throw Failure.denied }
        status = registrationStatus
    }

    func unregister() throws {
        if fails { throw Failure.denied }
        status = .notRegistered
    }
}

@MainActor @Test func loginItemFollowsSystemChanges() throws {
    let service = TestLoginService()
    service.status = .enabled
    let item = LoginItem(service: service) { Issue.record("Unexpected settings request") }
    #expect(item.isEnabled)
    try item.setEnabled(false)
    #expect(service.status == .notRegistered)
    #expect(!item.isEnabled)
    try item.setEnabled(true)
    #expect(item.isEnabled)
    service.status = .requiresApproval
    item.refresh()
    #expect(!item.isEnabled)
}

@MainActor @Test func loginItemRequestsApprovalWithoutRegisteringTwice() throws {
    let service = TestLoginService()
    service.registrationStatus = .requiresApproval
    var requests = 0
    let item = LoginItem(service: service) { requests += 1 }
    try item.setEnabled(true)
    #expect(!item.isEnabled)
    try item.setEnabled(true)
    #expect(requests == 2)
    #expect(service.registrations == 1)
    service.status = .enabled
    item.refresh()
    #expect(item.isEnabled)
}

@MainActor @Test func loginItemRefreshesAfterErrors() {
    let service = TestLoginService()
    service.fails = true
    let item = LoginItem(service: service) { Issue.record("Unexpected settings request") }
    #expect(throws: TestLoginService.Failure.denied) { try item.setEnabled(true) }
    #expect(!item.isEnabled)
    service.status = .enabled
    #expect(throws: TestLoginService.Failure.denied) { try item.setEnabled(false) }
    #expect(item.isEnabled)
}
