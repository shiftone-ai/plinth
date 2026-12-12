import KioskCore

public struct AutomaticOriginProps: Identifiable, Equatable, Encodable, Sendable {
  public let address: String
  public let itemNumbers: [Int]
  public var id: String { address }
}

extension Presenters {
  public static func automaticOrigins(_ profile: KioskProfile?) -> [AutomaticOriginProps] {
    guard let profile, profile.navigation.mode == .allowlist else { return [] }
    var origins: [AutomaticOriginProps] = []
    for (index, item) in profile.items.enumerated() where item.kind != .html {
      guard let origin = Origin(urlString: item.content),
        profile.navigation.evaluate(item.content, automaticallyAllowedOrigin: origin) == .allow
      else { continue }
      let defaultPort = origin.scheme == "https" ? 443 : 80
      let address =
        origin.port == defaultPort
        ? String(origin.urlString.dropLast(":\(origin.port)".count)) : origin.urlString
      if let existing = origins.firstIndex(where: { $0.address == address }) {
        origins[existing] = AutomaticOriginProps(
          address: address, itemNumbers: origins[existing].itemNumbers + [index + 1])
      } else {
        origins.append(AutomaticOriginProps(address: address, itemNumbers: [index + 1]))
      }
    }
    return origins
  }

}
