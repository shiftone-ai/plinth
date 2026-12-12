import Foundation

/// The portable part of a saved profile. Device credentials and local preferences never enter it.
public struct CatalogSnapshot: Equatable, Codable, Sendable {
  public let items: [ExhibitionItem]
  public var startURL: String { profile(revision: 1).startURL }
  public let navigation: NavigationPolicy
  public let interaction: InteractionPolicy
  public let idleTimeout: Double
  public let resetMode: ResetMode
  public let recovery: RecoveryPolicy
  public let exhibitionDestination: ExhibitionDestination?
  public let externalInputMode: ExternalInputMode?
  public let macOutput: MacOutputSettings?
  public let externalDisplayMode: ExternalDisplayMode?
  public let externalDisplayRotation: ExternalDisplayRotation?

  public init?(_ profile: KioskProfile) {
    guard profile.validationIssues.isEmpty else { return nil }
    items = profile.items
    navigation = profile.navigation
    interaction = profile.interaction
    idleTimeout = profile.idleTimeout
    resetMode = profile.resetMode
    recovery = profile.recovery
    exhibitionDestination = profile.exhibitionDestination
    externalInputMode = profile.externalInputMode
    macOutput = profile.macOutput
    externalDisplayMode = profile.externalDisplayMode
    externalDisplayRotation = profile.externalDisplayRotation
  }

  public func profile(revision: UInt64) -> KioskProfile {
    KioskProfile(
      revision: revision, items: items, navigation: navigation,
      interaction: interaction, idleTimeout: idleTimeout, resetMode: resetMode,
      recovery: recovery, exhibitionDestination: exhibitionDestination,
      externalInputMode: externalInputMode ?? .legacy, macOutput: macOutput,
      externalDisplayMode: externalDisplayMode,
      externalDisplayRotation: externalDisplayRotation)
  }

  public var isValid: Bool { profile(revision: 1).validationIssues.isEmpty }

  private enum CodingKeys: String, CodingKey {
    case items, startURL, navigation, interaction, idleTimeout, resetMode, recovery,
      exhibitionDestination, externalInputMode, macOutput, externalDisplayMode,
      externalDisplayRotation
  }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    if values.contains(.items) {
      items = try values.decode([ExhibitionItem].self, forKey: .items)
    } else {
      items = [KioskProfile.initialWebItem(try values.decode(String.self, forKey: .startURL))]
    }
    navigation = try values.decode(NavigationPolicy.self, forKey: .navigation)
    interaction = try values.decode(InteractionPolicy.self, forKey: .interaction)
    idleTimeout = try values.decode(Double.self, forKey: .idleTimeout)
    resetMode = try values.decode(ResetMode.self, forKey: .resetMode)
    recovery = try values.decode(RecoveryPolicy.self, forKey: .recovery)
    exhibitionDestination = try values.decodeIfPresent(
      ExhibitionDestination.self, forKey: .exhibitionDestination)
    externalInputMode = try values.decodeIfPresent(
      ExternalInputMode.self, forKey: .externalInputMode)
    macOutput = try values.decodeIfPresent(MacOutputSettings.self, forKey: .macOutput)
    externalDisplayMode = try values.decodeIfPresent(
      ExternalDisplayMode.self, forKey: .externalDisplayMode)
    externalDisplayRotation = try values.decodeIfPresent(
      ExternalDisplayRotation.self, forKey: .externalDisplayRotation)
  }

  public func encode(to encoder: any Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(items, forKey: .items)
    try values.encode(navigation, forKey: .navigation)
    try values.encode(interaction, forKey: .interaction)
    try values.encode(idleTimeout, forKey: .idleTimeout)
    try values.encode(resetMode, forKey: .resetMode)
    try values.encode(recovery, forKey: .recovery)
    try values.encodeIfPresent(exhibitionDestination, forKey: .exhibitionDestination)
    try values.encodeIfPresent(externalInputMode, forKey: .externalInputMode)
    try values.encodeIfPresent(macOutput, forKey: .macOutput)
    try values.encodeIfPresent(externalDisplayMode, forKey: .externalDisplayMode)
    try values.encodeIfPresent(externalDisplayRotation, forKey: .externalDisplayRotation)
  }
}
