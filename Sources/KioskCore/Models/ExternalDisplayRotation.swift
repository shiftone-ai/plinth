public enum ExternalDisplayRotation: Int, Codable, CaseIterable, Sendable {
  case standard = 0
  case clockwise = 90
  case upsideDown = 180
  case counterclockwise = 270

  public var swapsDimensions: Bool { self == .clockwise || self == .counterclockwise }

  /// Converts a visual movement on the external screen to its unrotated Web viewport.
  public func contentDelta(dx: Double, dy: Double) -> (dx: Double, dy: Double) {
    switch self {
    case .standard: (dx, dy)
    case .clockwise: (dy, -dx)
    case .upsideDown: (-dx, -dy)
    case .counterclockwise: (-dy, dx)
    }
  }
}
