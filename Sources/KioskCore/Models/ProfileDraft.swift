import Foundation

public struct ProfileDraft: Equatable, Encodable, Sendable {
  public var profile: KioskProfile
  public var idleTimeoutText: String
  public var rules: [OriginRuleDraft]
  public var itemDurationTexts: [String: String]
  public var macOutput: MacOutputSettings { profile.macOutput ?? .init() }
  public var externalDisplayRotation: ExternalDisplayRotation {
    profile.externalDisplayRotation ?? .standard
  }

  public init(profile: KioskProfile) {
    self.profile = profile
    self.idleTimeoutText = String(profile.idleTimeout)
    self.rules = profile.navigation.rules.map {
      OriginRuleDraft(
        id: $0.id, address: $0.inputAddress, includeSubdomains: $0.includeSubdomains)
    }
    self.itemDurationTexts = profile.items.reduce(into: [:]) { result, item in
      result[item.id.uuidString] = item.advance.duration.map { String($0) } ?? ""
    }
  }

  public mutating func apply(_ edit: ProfileDraftEdit) -> Bool {
    switch edit {
    case .startURL(let value):
      guard let item = profile.singleWebItem else { return false }
      return profile.replaceWebURL(value, itemID: item.id)
    case .itemContent(let id, let value):
      guard let index = profile.items.firstIndex(where: { $0.id == id }) else { return false }
      profile.items[index].content = value
    case .itemKind(let id, let kind):
      guard let index = profile.items.firstIndex(where: { $0.id == id }) else { return false }
      let previous = profile.items[index].advance
      profile.items[index].kind = kind
      if kind == .video {
        profile.items[index].advance = .videoEnd(maximumDuration: previous.duration)
      } else if case .videoEnd(let maximum) = previous {
        profile.items[index].advance = maximum.map { .after(seconds: $0) } ?? .stay
      }
      enableSequenceAdvance()
    case .itemAdvance(let id, let advance):
      guard let index = profile.items.firstIndex(where: { $0.id == id }) else { return false }
      guard profile.items.count == 1 || advance != .stay else { return false }
      profile.items[index].advance = advance
      itemDurationTexts[id.uuidString] = advance.duration.map { String($0) } ?? ""
    case .itemDurationText(let id, let value):
      guard profile.items.contains(where: { $0.id == id }) else { return false }
      itemDurationTexts[id.uuidString] = value
    case .addItem(let item):
      guard !profile.items.contains(where: { $0.id == item.id }) else { return false }
      profile.items.append(item)
      itemDurationTexts[item.id.uuidString] = item.advance.duration.map { String($0) } ?? ""
      enableSequenceAdvance()
    case .removeItem(let id):
      guard let index = profile.items.firstIndex(where: { $0.id == id }) else { return false }
      profile.items.remove(at: index)
      itemDurationTexts.removeValue(forKey: id.uuidString)
    case .moveItem(let id, let destination):
      guard let index = profile.items.firstIndex(where: { $0.id == id }),
        profile.items.indices.contains(destination)
      else { return false }
      let item = profile.items.remove(at: index)
      profile.items.insert(item, at: destination)
    case .navigationMode(let value): profile.navigation.mode = value
    case .allowsHTTP(let value): profile.navigation.allowsHTTP = value
    case .webAdministrationEnabled(let value): profile.webAdministrationEnabled = value
    case .webAdministrationScope(let value): profile.webAdministrationScope = value
    case .allowsAudioAutoplay(let value): profile.interaction.allowsAudioAutoplay = value
    case .allowsScroll(let value): profile.interaction.allowsScroll = value
    case .allowsDrag(let value): profile.interaction.allowsDrag = value
    case .allowsCameraAndMicrophone(let value): profile.allowsCameraAndMicrophone = value
    case .launchesAtLogin(let value): profile.launchesAtLogin = value
    case .returnsToFront(let value): profile.returnsToFront = value
    case .idleTimeoutText(let value): idleTimeoutText = value
    case .resetMode(let value): profile.resetMode = value
    case .exhibitionDestination(let value): profile.exhibitionDestination = value
    case .externalInputMode(let value): profile.externalInputMode = value
    case .externalDisplayMode(let value): profile.externalDisplayMode = value
    case .externalDisplayRotation(let value): profile.externalDisplayRotation = value
    case .macOutputMode(let value):
      var settings = macOutput
      settings.mode = value
      profile.macOutput = settings
    case .macDisplayID(let value):
      var settings = macOutput
      settings.displayID = value
      profile.macOutput = settings
    case .originAddress(let id, let value):
      guard let index = rules.firstIndex(where: { $0.id == id }) else { return false }
      rules[index].address = value
      rules[index].includeSubdomains = false
    }
    return true
  }

  private mutating func enableSequenceAdvance() {
    guard profile.items.count > 1 else { return }
    for index in profile.items.indices
    where profile.items[index].kind != .video && profile.items[index].advance == .stay {
      profile.items[index].advance = .after(seconds: 5)
      itemDurationTexts[profile.items[index].id.uuidString] = "5"
    }
  }

  public var validatedProfile: KioskProfile? {
    guard validationIssues.isEmpty else { return nil }
    return resolvedProfile
  }

  public var validationIssues: [ProfileIssue] {
    let value = resolvedProfile
    var issues = value.validationIssues
    if value.navigation.rules.count != rules.count && !issues.contains(.invalidNavigationRules) {
      issues.append(.invalidNavigationRules)
    }
    return issues
  }

  public func validationIssues(for itemID: UUID) -> [ExhibitionItemIssue] {
    let value = resolvedProfile
    guard let item = value.items.first(where: { $0.id == itemID }) else { return [] }
    return item.validationIssues(
      navigation: value.navigation, requiresTimedAdvance: value.items.count > 1)
  }

  private var resolvedProfile: KioskProfile {
    var value = profile
    value.idleTimeout = Double(idleTimeoutText) ?? .nan
    value.navigation.rules = rules.compactMap(\.rule)
    for index in value.items.indices {
      let item = value.items[index]
      let seconds = Double(itemDurationTexts[item.id.uuidString] ?? "") ?? .nan
      switch item.advance {
      case .stay: break
      case .after: value.items[index].advance = .after(seconds: seconds)
      case .videoEnd(let maximum):
        if maximum != nil { value.items[index].advance = .videoEnd(maximumDuration: seconds) }
      }
    }
    return value
  }
}

public enum ProfileDraftEdit: Equatable, Sendable {
  case startURL(String)
  case itemContent(UUID, String)
  case itemKind(UUID, ExhibitionItem.Kind)
  case itemAdvance(UUID, ExhibitionAdvance)
  case itemDurationText(UUID, String)
  case addItem(ExhibitionItem)
  case removeItem(UUID)
  case moveItem(UUID, toIndex: Int)
  case navigationMode(NavigationPolicy.Mode)
  case allowsHTTP(Bool)
  case webAdministrationEnabled(Bool)
  case webAdministrationScope(WebAdministrationScope)
  case allowsAudioAutoplay(Bool)
  case allowsScroll(Bool)
  case allowsDrag(Bool)
  case allowsCameraAndMicrophone(Bool)
  case launchesAtLogin(Bool)
  case returnsToFront(Bool)
  case idleTimeoutText(String)
  case resetMode(ResetMode)
  case exhibitionDestination(ExhibitionDestination?)
  case externalInputMode(ExternalInputMode)
  case externalDisplayMode(ExternalDisplayMode?)
  case externalDisplayRotation(ExternalDisplayRotation?)
  case macOutputMode(MacOutputSettings.Mode)
  case macDisplayID(String?)
  case originAddress(UInt64, String)
}

public struct OriginRuleDraft: Equatable, Encodable, Sendable, Identifiable {
  public let id: UInt64
  public var address: String
  public var includeSubdomains: Bool
  public init(id: UInt64, address: String, includeSubdomains: Bool = false) {
    self.id = id
    self.address = address
    self.includeSubdomains = includeSubdomains
  }
  public var rule: OriginRule? {
    var value = address.trimmingCharacters(in: .whitespacesAndNewlines)
    if !value.contains("://") { value = "https://" + value }
    guard let separator = value.range(of: "://") else { return nil }
    var authority = String(value[separator.upperBound...])
    let wildcard = authority.hasPrefix("*.")
    if wildcard { authority = String(authority.dropFirst(2)) }
    guard !authority.contains("*"),
      let origin = Origin(urlString: String(value[..<separator.upperBound]) + authority),
      !wildcard || origin.supportsSubdomains
    else { return nil }
    return OriginRule(id: id, origin: origin, includeSubdomains: wildcard || includeSubdomains)
  }
}
