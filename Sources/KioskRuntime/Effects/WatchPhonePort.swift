import Foundation
import KioskCore

@MainActor
public protocol WatchPhonePort: AnyObject {
  func start(operation: OperationToken) -> AsyncStream<Event>
  func publish(_ snapshot: WatchPhoneSnapshot)
  func reply(receiptID: UUID, _ reply: WatchPhoneReply)
  func stop()
}
