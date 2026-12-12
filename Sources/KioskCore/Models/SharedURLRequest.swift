import Foundation

public enum SharedURLInputFailure: Error, Equatable, Sendable {
  case missingURL, multipleURLs, invalidURL, tooLong, expired, invalidRecord
}

public struct SharedURLRequest: Codable, Equatable, Sendable {
  public static let lifetime: TimeInterval = 300
  public static let maximumURLBytes = 64 * 1024
  public let id: UUID
  public let url: String
  public let receivedAt: Date
  public let expiresAt: Date

  public init(urls: [String], at date: Date, id: UUID = UUID()) throws {
    if let failure = Self.inputCountFailure(urls.count) { throw failure }
    try Self.validate(urls[0])
    guard date.timeIntervalSince1970.isFinite else { throw SharedURLInputFailure.invalidRecord }
    self.id = id
    url = urls[0]
    receivedAt = date
    expiresAt = date.addingTimeInterval(Self.lifetime)
  }

  public static func inputCountFailure(_ count: Int) -> SharedURLInputFailure? {
    switch count {
    case 0: .missingURL
    case 1: nil
    default: .multipleURLs
    }
  }

  public func remainingLifetime(at date: Date) -> TimeInterval {
    guard date >= receivedAt else { return 0 }
    return max(0, expiresAt.timeIntervalSince(date))
  }

  private static func validate(_ value: String) throws {
    guard value.utf8.count <= maximumURLBytes else { throw SharedURLInputFailure.tooLong }
    let policy = NavigationPolicy(rules: [], allowsHTTP: true)
    guard policy.evaluate(value, automaticallyAllowedOrigin: Origin(urlString: value)) == .allow
    else { throw SharedURLInputFailure.invalidURL }
  }

  private enum CodingKeys: String, CodingKey { case version, id, url, receivedAt, expiresAt }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    guard try values.decode(Int.self, forKey: .version) == 1 else {
      throw SharedURLInputFailure.invalidRecord
    }
    id = try values.decode(UUID.self, forKey: .id)
    url = try values.decode(String.self, forKey: .url)
    receivedAt = try values.decode(Date.self, forKey: .receivedAt)
    expiresAt = try values.decode(Date.self, forKey: .expiresAt)
    try Self.validate(url)
    let lifetime = expiresAt.timeIntervalSince(receivedAt)
    guard receivedAt.timeIntervalSince1970.isFinite, lifetime.isFinite,
      lifetime > 0, lifetime <= Self.lifetime
    else { throw SharedURLInputFailure.invalidRecord }
  }

  public func encode(to encoder: any Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(1, forKey: .version)
    try values.encode(id, forKey: .id)
    try values.encode(url, forKey: .url)
    try values.encode(receivedAt, forKey: .receivedAt)
    try values.encode(expiresAt, forKey: .expiresAt)
  }
}

public enum SharedURLStageResult: Equatable, Sendable {
  case stored(SharedURLRequest)
  case replacementRequired(SharedURLRequest)
}

public enum SharedURLSubmissionResult: Equatable, Sendable {
  case accepted
  case rejected(SharedURLInputFailure)
  case unavailable
}
