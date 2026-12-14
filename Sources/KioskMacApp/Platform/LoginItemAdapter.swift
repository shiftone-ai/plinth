import Foundation
import KioskCore
import ServiceManagement

@MainActor
protocol LoginService {
  var status: SMAppService.Status { get }
  func register() throws
  func unregister() throws
}

extension SMAppService: LoginService {}

@MainActor
struct LoginItemAdapter {
  let service: any LoginService

  init(service: any LoginService = SMAppService.agent(plistName: "ai.shiftone.plinth.launch.plist"))
  {
    self.service = service
  }

  func perform(_ action: LoginItemAction) -> LoginItemStatus {
    do {
      switch (action, service.status) {
      case (.setEnabled(true), .notRegistered), (.setEnabled(true), .notFound):
        try service.register()
      case (.setEnabled(false), .enabled), (.setEnabled(false), .requiresApproval):
        try service.unregister()
      default: break
      }
    } catch {
      return service.status == .requiresApproval ? .requiresApproval : .unavailable
    }
    switch service.status {
    case .enabled: return .enabled
    case .requiresApproval: return .requiresApproval
    case .notRegistered: return .notRegistered
    default: return .unavailable
    }
  }
}
