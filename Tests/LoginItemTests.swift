import ServiceManagement
import XCTest
@testable import Switching

@MainActor
private final class SimulatedLoginItem: LoginItemService {
    var status: SMAppService.Status = .notRegistered
    var registrationResult: SMAppService.Status = .enabled
    var fail = false
    var registrations = 0
    var removals = 0

    func register() throws {
        registrations += 1
        if fail { throw CocoaError(.fileWriteUnknown) }
        status = registrationResult
    }

    func unregister() throws {
        removals += 1
        if fail { throw CocoaError(.fileWriteUnknown) }
        status = .notRegistered
    }
}

@MainActor
final class LoginItemTests: XCTestCase {
    func testOnlyExplicitChangesRegisterAndUnregister() {
        let service = SimulatedLoginItem()
        let login = LoginItem(service: service)
        login.refresh()
        XCTAssertFalse(login.isEnabled)
        XCTAssertEqual(service.registrations, 0)
        XCTAssertEqual(service.removals, 0)

        login.setEnabled(true)
        login.setEnabled(true)
        XCTAssertTrue(login.isEnabled)
        XCTAssertEqual(service.registrations, 1)
        login.setEnabled(false)
        login.setEnabled(false)
        XCTAssertFalse(login.isEnabled)
        XCTAssertEqual(service.removals, 1)
    }

    func testApprovalRequiredIsNotEnabledUntilMacOSAllowsIt() {
        let service = SimulatedLoginItem()
        service.registrationResult = .requiresApproval
        let login = LoginItem(service: service)
        login.setEnabled(true)
        XCTAssertEqual(login.status, .requiresApproval)
        XCTAssertFalse(login.isEnabled)
        XCTAssertFalse(login.canChange)
        login.setEnabled(true)
        XCTAssertEqual(service.registrations, 1)

        service.status = .enabled
        login.refresh()
        XCTAssertTrue(login.isEnabled)
        XCTAssertTrue(login.canChange)
        service.status = .requiresApproval
        login.refresh()
        XCTAssertFalse(login.isEnabled)
        XCTAssertEqual(service.removals, 0)
    }

    func testRechecksExternalChangesBeforeWriting() {
        let service = SimulatedLoginItem()
        service.status = .enabled
        let login = LoginItem(service: service)
        XCTAssertTrue(login.isEnabled)
        service.status = .notRegistered
        login.setEnabled(false)
        XCTAssertEqual(service.removals, 0)
        XCTAssertFalse(login.isEnabled)

        service.status = .requiresApproval
        login.setEnabled(true)
        XCTAssertFalse(login.canChange)
        XCTAssertEqual(service.registrations, 0)
    }

    func testMainAppNotFoundBeforeFirstRegistrationIsOffAndEditable() {
        let service = SimulatedLoginItem()
        service.status = .notFound
        let login = LoginItem(service: service)
        XCTAssertFalse(login.isEnabled)
        XCTAssertTrue(login.canChange)
        XCTAssertEqual(service.registrations, 0)

        login.setEnabled(true)
        XCTAssertEqual(service.registrations, 1)
        XCTAssertTrue(login.isEnabled)
    }

    func testFailedChangesKeepSystemStateAndCanRecover() {
        let service = SimulatedLoginItem()
        let login = LoginItem(service: service)
        service.fail = true
        login.setEnabled(true)
        XCTAssertNotNil(login.errorMessage)
        XCTAssertFalse(login.isEnabled)
        service.fail = false
        login.setEnabled(true)
        XCTAssertNil(login.errorMessage)
        XCTAssertTrue(login.isEnabled)

        service.fail = true
        login.setEnabled(false)
        XCTAssertNotNil(login.errorMessage)
        XCTAssertTrue(login.isEnabled)
        service.status = .notRegistered
        login.refresh()
        XCTAssertFalse(login.isEnabled)
        XCTAssertNil(login.errorMessage)
    }
}
