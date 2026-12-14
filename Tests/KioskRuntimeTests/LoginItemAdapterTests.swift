import KioskCore
import ServiceManagement
import Testing

@testable import KioskMacApp

@MainActor
private final class TestLoginService: LoginService {
  var status = SMAppService.Status.notRegistered
  var registrations = 0
  func register() throws {
    registrations += 1
    status = .requiresApproval
  }
  func unregister() throws { status = .notRegistered }
}

@MainActor
struct LoginItemAdapterTests {
  @Test func anExplicitOptInAttemptsRegistrationEvenIfTheServiceWasNotFound() {
    let service = TestLoginService()
    service.status = .notFound
    let adapter = LoginItemAdapter(service: service)
    #expect(adapter.perform(.readStatus) == .notRegistered)
    #expect(service.registrations == 0)
    #expect(adapter.perform(.setEnabled(true)) == .requiresApproval)
    #expect(service.registrations == 1)
  }

  @Test func missingBundledAgentCannotBeEnabled() {
    let adapter = LoginItemAdapter(service: nil)
    #expect(adapter.perform(.readStatus) == .unavailable)
    #expect(adapter.perform(.setEnabled(true)) == .unavailable)
  }

  @Test func disabledLoginItemIsNotRegisteredAgain() {
    let service = TestLoginService()
    let adapter = LoginItemAdapter(service: service)
    #expect(adapter.perform(.setEnabled(true)) == .requiresApproval)
    service.status = .enabled
    #expect(adapter.perform(.readStatus) == .enabled)
    service.status = .requiresApproval
    #expect(adapter.perform(.readStatus) == .requiresApproval)
    #expect(adapter.perform(.setEnabled(true)) == .requiresApproval)
    #expect(service.registrations == 1)
    #expect(adapter.perform(.setEnabled(false)) == .notRegistered)
  }
}
