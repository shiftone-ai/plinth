import Darwin
import Foundation

public final class ApplicationInstance {
  private let descriptor: Int32

  public init?(lockFile: URL) throws {
    try FileManager.default.createDirectory(
      at: lockFile.deletingLastPathComponent(), withIntermediateDirectories: true)
    descriptor = open(lockFile.path, O_CREAT | O_RDWR | O_CLOEXEC | O_EXLOCK | O_NONBLOCK, 0o600)
    if descriptor == -1 {
      if errno == EWOULDBLOCK { return nil }
      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
  }

  deinit { close(descriptor) }
}
