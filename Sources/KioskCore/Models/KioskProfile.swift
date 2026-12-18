import Foundation

public struct KioskProfile: Equatable, Codable, Sendable {
  public var schemaVersion: Int
  public var revision: UInt64
  public var items: [ExhibitionItem]
  public var navigation: NavigationPolicy
  public var interaction: InteractionPolicy
  public var idleTimeout: Double
  public var resetMode: ResetMode
  public var recovery: RecoveryPolicy
  public var exhibitionDestination: ExhibitionDestination?
  public var externalInputMode: ExternalInputMode
  public var macOutput: MacOutputSettings?
  public var externalDisplayMode: ExternalDisplayMode?
  public var externalDisplayRotation: ExternalDisplayRotation?
  public var webAdministrationEnabled: Bool
  public var webAdministrationScope: WebAdministrationScope
  public var allowsCameraAndMicrophone: Bool
  public var launchesAtLogin: Bool
  public var returnsToFront: Bool

  public init(
    schemaVersion: Int = 2, revision: UInt64 = 1, items: [ExhibitionItem],
    navigation: NavigationPolicy, interaction: InteractionPolicy = .init(),
    idleTimeout: Double = 120, resetMode: ResetMode = .newVisitorSession,
    recovery: RecoveryPolicy = .init(), exhibitionDestination: ExhibitionDestination? = nil,
    externalInputMode: ExternalInputMode = .legacy,
    macOutput: MacOutputSettings? = nil, externalDisplayMode: ExternalDisplayMode? = nil,
    externalDisplayRotation: ExternalDisplayRotation? = nil,
    webAdministrationEnabled: Bool = false,
    webAdministrationScope: WebAdministrationScope = .localNetwork,
    allowsCameraAndMicrophone: Bool = false,
    launchesAtLogin: Bool = false,
    returnsToFront: Bool = true
  ) {
    self.schemaVersion = schemaVersion
    self.revision = revision
    self.items = items
    self.navigation = navigation
    self.interaction = interaction
    self.idleTimeout = idleTimeout
    self.resetMode = resetMode
    self.recovery = recovery
    self.exhibitionDestination = exhibitionDestination
    self.externalInputMode = externalInputMode
    self.macOutput = macOutput
    self.externalDisplayMode = externalDisplayMode
    self.externalDisplayRotation = externalDisplayRotation
    self.webAdministrationEnabled = webAdministrationEnabled
    self.webAdministrationScope = webAdministrationScope
    self.allowsCameraAndMicrophone = allowsCameraAndMicrophone
    self.launchesAtLogin = launchesAtLogin
    self.returnsToFront = returnsToFront
  }

  public init(
    schemaVersion: Int = 2, revision: UInt64 = 1, startURL: String,
    navigation: NavigationPolicy, interaction: InteractionPolicy = .init(),
    idleTimeout: Double = 120, resetMode: ResetMode = .newVisitorSession,
    recovery: RecoveryPolicy = .init(), exhibitionDestination: ExhibitionDestination? = nil,
    externalInputMode: ExternalInputMode = .legacy,
    macOutput: MacOutputSettings? = nil, externalDisplayMode: ExternalDisplayMode? = nil,
    externalDisplayRotation: ExternalDisplayRotation? = nil,
    webAdministrationEnabled: Bool = false,
    webAdministrationScope: WebAdministrationScope = .localNetwork
  ) {
    self.init(
      schemaVersion: schemaVersion, revision: revision,
      items: [Self.initialWebItem(startURL)], navigation: navigation, interaction: interaction,
      idleTimeout: idleTimeout, resetMode: resetMode, recovery: recovery,
      exhibitionDestination: exhibitionDestination, externalInputMode: externalInputMode,
      macOutput: macOutput, externalDisplayMode: externalDisplayMode,
      externalDisplayRotation: externalDisplayRotation,
      webAdministrationEnabled: webAdministrationEnabled,
      webAdministrationScope: webAdministrationScope)
  }

  // Item identity is scoped to its profile. The initial item also has a stable identity when
  // repeatedly reading a version 1 profile or catalog that did not store an identifier.
  static func initialWebItem(_ url: String) -> ExhibitionItem {
    ExhibitionItem(
      id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1)),
      kind: .web, content: url, advance: .stay)
  }

  public var singleWebItem: ExhibitionItem? {
    items.count == 1 && items[0].kind == .web ? items[0] : nil
  }

  /// A one-URL operation must select an item when the profile contains a sequence.
  public var startURL: String { singleWebItem?.content ?? "" }

  public func hasSameWebAdministrationSettings(as saved: KioskProfile?) -> Bool {
    webAdministrationEnabled == (saved?.webAdministrationEnabled ?? false)
      && webAdministrationScope == (saved?.webAdministrationScope ?? .localNetwork)
  }

  @discardableResult
  public mutating func replaceWebURL(_ url: String, itemID: UUID) -> Bool {
    guard let index = items.firstIndex(where: { $0.id == itemID }), items[index].kind == .web
    else { return false }
    items[index].content = url
    return true
  }

  private enum CodingKeys: String, CodingKey {
    case schemaVersion, revision, startURL, items, navigation, interaction, idleTimeout, resetMode
    case recovery, exhibitionDestination, externalInputMode, macOutput, externalDisplayMode,
      externalDisplayRotation
    case webAdministrationEnabled, allowsCameraAndMicrophone, launchesAtLogin, returnsToFront
    case webAdministrationScope
  }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    let version = try values.decode(Int.self, forKey: .schemaVersion)
    let items: [ExhibitionItem]
    switch version {
    case 1:
      items = [Self.initialWebItem(try values.decode(String.self, forKey: .startURL))]
    case 2:
      items = try values.decode([ExhibitionItem].self, forKey: .items)
    default:
      throw DecodingError.dataCorruptedError(
        forKey: .schemaVersion, in: values, debugDescription: "Unsupported profile schema")
    }
    self.init(
      revision: try values.decode(UInt64.self, forKey: .revision),
      items: items,
      navigation: try values.decode(NavigationPolicy.self, forKey: .navigation),
      interaction: try values.decode(InteractionPolicy.self, forKey: .interaction),
      idleTimeout: try values.decode(Double.self, forKey: .idleTimeout),
      resetMode: try values.decode(ResetMode.self, forKey: .resetMode),
      recovery: try values.decode(RecoveryPolicy.self, forKey: .recovery),
      exhibitionDestination: try values.decodeIfPresent(
        ExhibitionDestination.self, forKey: .exhibitionDestination),
      externalInputMode: try values.decodeIfPresent(
        ExternalInputMode.self, forKey: .externalInputMode) ?? .legacy,
      macOutput: try values.decodeIfPresent(MacOutputSettings.self, forKey: .macOutput),
      externalDisplayMode: try values.decodeIfPresent(
        ExternalDisplayMode.self, forKey: .externalDisplayMode),
      externalDisplayRotation: try values.decodeIfPresent(
        ExternalDisplayRotation.self, forKey: .externalDisplayRotation),
      webAdministrationEnabled: try values.decodeIfPresent(
        Bool.self, forKey: .webAdministrationEnabled) ?? false,
      webAdministrationScope: try values.decodeIfPresent(
        WebAdministrationScope.self, forKey: .webAdministrationScope) ?? .localNetwork,
      allowsCameraAndMicrophone: try values.decodeIfPresent(
        Bool.self, forKey: .allowsCameraAndMicrophone) ?? false,
      launchesAtLogin: try values.decodeIfPresent(Bool.self, forKey: .launchesAtLogin) ?? false,
      returnsToFront: try values.decodeIfPresent(Bool.self, forKey: .returnsToFront) ?? true)
  }

  public func encode(to encoder: any Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(schemaVersion, forKey: .schemaVersion)
    try values.encode(revision, forKey: .revision)
    try values.encode(items, forKey: .items)
    try values.encode(navigation, forKey: .navigation)
    try values.encode(interaction, forKey: .interaction)
    try values.encode(idleTimeout, forKey: .idleTimeout)
    try values.encode(resetMode, forKey: .resetMode)
    try values.encode(recovery, forKey: .recovery)
    try values.encodeIfPresent(exhibitionDestination, forKey: .exhibitionDestination)
    try values.encode(externalInputMode, forKey: .externalInputMode)
    try values.encodeIfPresent(macOutput, forKey: .macOutput)
    try values.encodeIfPresent(externalDisplayMode, forKey: .externalDisplayMode)
    try values.encodeIfPresent(externalDisplayRotation, forKey: .externalDisplayRotation)
    try values.encode(webAdministrationEnabled, forKey: .webAdministrationEnabled)
    try values.encode(webAdministrationScope, forKey: .webAdministrationScope)
    try values.encode(allowsCameraAndMicrophone, forKey: .allowsCameraAndMicrophone)
    try values.encode(launchesAtLogin, forKey: .launchesAtLogin)
    try values.encode(returnsToFront, forKey: .returnsToFront)
  }

  public var automaticallyAllowedOrigin: Origin? {
    navigation.mode == .allowlist ? Origin(urlString: startURL) : nil
  }

  public func evaluateNavigation(_ url: String, enforceOriginRules: Bool = true)
    -> NavigationDecision
  {
    navigation.evaluate(
      url, enforceOriginRules: enforceOriginRules,
      automaticallyAllowedOrigin: automaticallyAllowedOrigin)
  }

  public var validationIssues: [ProfileIssue] {
    var issues: [ProfileIssue] = []
    if schemaVersion != 2 { issues.append(.unsupportedSchema) }
    if revision == 0 { issues.append(.invalidRevision) }
    if !navigation.hasValidRules { issues.append(.invalidNavigationRules) }
    let itemIssues = items.flatMap {
      $0.validationIssues(navigation: navigation, requiresTimedAdvance: items.count > 1)
    }
    let hasInvalidIdentity = items.isEmpty || Set(items.map(\.id)).count != items.count
    let hasInvalidReference = itemIssues.contains {
      switch $0 {
      case .emptyContent, .referenceRejected: true
      default: false
      }
    }
    if singleWebItem != nil && hasInvalidReference { issues.append(.homeNotAllowed) }
    if hasInvalidIdentity || !itemIssues.isEmpty && !(singleWebItem != nil && hasInvalidReference) {
      issues.append(.invalidSequence)
    }
    if !idleTimeout.isFinite || idleTimeout <= 0 { issues.append(.invalidIdleTimeout) }
    if externalDisplayMode?.isValid == false { issues.append(.invalidDisplayMode) }
    if recovery.maximumAttempts < 0 || !recovery.delay.isFinite || recovery.delay <= 0 {
      issues.append(.invalidRecoveryPolicy)
    }
    return issues
  }
}

public enum ProfileIssue: String, Codable, Equatable, Sendable {
  case unsupportedSchema, invalidRevision, invalidNavigationRules, homeNotAllowed,
    invalidIdleTimeout, invalidRecoveryPolicy, invalidDisplayMode, invalidSequence
}

public enum ResetMode: String, Codable, Sendable {
  case retainWebsiteData, newVisitorSession
}

public struct RecoveryPolicy: Equatable, Codable, Sendable {
  public var maximumAttempts: Int
  public var delay: Double
  public init(maximumAttempts: Int = 3, delay: Double = 2) {
    self.maximumAttempts = maximumAttempts
    self.delay = delay
  }
}

public enum ExhibitionDestination: String, Codable, Sendable { case device, externalDisplay }
public enum ExternalInputMode: String, Codable, Sendable { case legacy, deviceTrackpad }
