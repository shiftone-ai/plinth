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
  private let service: (any LoginService)?

  init() {
    let name = "ai.shiftone.plinth.launch.plist"
    let plist = Bundle.main.bundleURL.appending(path: "Contents/Library/LaunchAgents").appending(
      path: name)
    service =
      FileManager.default.fileExists(atPath: plist.path) ? SMAppService.agent(plistName: name) : nil
  }

  init(service: (any LoginService)?) {
    self.service = service
  }

  func perform(_ action: LoginItemAction) -> LoginItemStatus {
    guard let service else { return .unavailable }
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
    case .notFound where action != .setEnabled(true): return .notRegistered
    default: return .unavailable
    }
  }
}
