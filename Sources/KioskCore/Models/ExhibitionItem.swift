import Foundation

public struct ExhibitionItem: Identifiable, Codable, Equatable, Sendable {
  public enum Kind: String, Codable, CaseIterable, Sendable {
    case web, image, video, hls, html
  }

  public static let maximumHTMLBytes = 64 * 1024

  public let id: UUID
  public var kind: Kind
  public var content: String
  public var advance: ExhibitionAdvance

  public init(
    id: UUID = UUID(), kind: Kind, content: String, advance: ExhibitionAdvance? = nil
  ) {
    self.id = id
    self.kind = kind
    self.content = content
    self.advance = advance ?? (kind == .video ? .videoEnd(maximumDuration: nil) : .stay)
  }

  public var loadTimeout: Double? {
    switch kind {
    case .image, .hls: 60
    case .video: 300
    case .web, .html: nil
    }
  }

  /// Only this Web item's origin is implicitly allowed while visitors follow links.
  public func evaluateNavigation(
    _ url: String, policy: NavigationPolicy, enforceOriginRules: Bool = true
  ) -> NavigationDecision {
    policy.evaluate(
      url, enforceOriginRules: enforceOriginRules,
      automaticallyAllowedOrigin: kind == .web ? Origin(urlString: content) : nil)
  }

  public func validationIssues(
    navigation: NavigationPolicy, requiresTimedAdvance: Bool
  ) -> [ExhibitionItemIssue] {
    var issues: [ExhibitionItemIssue] = []
    if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      issues.append(.emptyContent)
    } else if kind == .html {
      if content.utf8.count > Self.maximumHTMLBytes { issues.append(.htmlTooLarge) }
    } else {
      // An explicitly configured reference is an entry point, just like the old start URL.
      // This allowance is never added to another item's Web navigation policy.
      let decision = navigation.evaluate(
        content, automaticallyAllowedOrigin: Origin(urlString: content))
      if case .cancel(let reason) = decision { issues.append(.referenceRejected(reason)) }
    }
    switch advance {
    case .stay:
      if kind == .video { issues.append(.videoEndRequired) }
      if requiresTimedAdvance { issues.append(.durationRequired) }
    case .after(let seconds):
      if kind == .video { issues.append(.videoEndRequired) }
      if !seconds.isFinite || seconds <= 0 { issues.append(.invalidDuration) }
    case .videoEnd(let maximumDuration):
      if kind != .video { issues.append(.unexpectedVideoEnd) }
      if let maximumDuration, !maximumDuration.isFinite || maximumDuration <= 0 {
        issues.append(.invalidDuration)
      }
    }
    return issues
  }
}

public enum ExhibitionItemIssue: Equatable, Sendable {
  case emptyContent
  case referenceRejected(RejectionReason)
  case htmlTooLarge
  case durationRequired
  case invalidDuration
  case videoEndRequired
  case unexpectedVideoEnd
}

public enum ExhibitionAdvance: Equatable, Codable, Sendable {
  case stay
  case after(seconds: Double)
  case videoEnd(maximumDuration: Double?)

  public var duration: Double? {
    switch self {
    case .stay: nil
    case .after(let seconds): seconds
    case .videoEnd(let maximumDuration): maximumDuration
    }
  }

  private enum Kind: String, Codable { case stay, after, videoEnd }
  private enum CodingKeys: String, CodingKey { case kind, seconds }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    switch try values.decode(Kind.self, forKey: .kind) {
    case .stay:
      guard !values.contains(.seconds) else {
        throw DecodingError.dataCorruptedError(
          forKey: .seconds, in: values, debugDescription: "A stay condition has no duration")
      }
      self = .stay
    case .after:
      self = .after(seconds: try values.decode(Double.self, forKey: .seconds))
    case .videoEnd:
      self = .videoEnd(maximumDuration: try values.decodeIfPresent(Double.self, forKey: .seconds))
    }
  }

  public func encode(to encoder: any Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .stay:
      try values.encode(Kind.stay, forKey: .kind)
    case .after(let seconds):
      try values.encode(Kind.after, forKey: .kind)
      try values.encode(seconds, forKey: .seconds)
    case .videoEnd(let maximumDuration):
      try values.encode(Kind.videoEnd, forKey: .kind)
      try values.encodeIfPresent(maximumDuration, forKey: .seconds)
    }
  }
}
