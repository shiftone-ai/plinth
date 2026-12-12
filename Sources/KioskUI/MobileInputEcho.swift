#if os(iOS)
  /// UIKit owns unfinished input; immutable render props acknowledge it without replaying older text.
  final class MobileInputEcho {
    private var rendered: String
    private var pending: [String] = []

    init(_ value: String) { rendered = value }

    func edited(_ value: String) -> Bool {
      guard value != (pending.last ?? rendered) else { return false }
      pending.append(value)
      return true
    }

    func valueToRender(_ value: String, current: String) -> String? {
      if let echo = pending.lastIndex(of: value) {
        pending.removeFirst(echo + 1)
        rendered = value
        if !pending.isEmpty { return nil }
      } else {
        guard value != rendered else { return nil }
        rendered = value
        pending.removeAll()
      }
      return current == value ? nil : value
    }

    func clear() {
      rendered = ""
      pending.removeAll()
    }
  }
#endif
