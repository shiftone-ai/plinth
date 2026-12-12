import KioskCore
import KioskRuntime
import Testing

@MainActor
struct ForegroundRecoveryRuntimeTests {
  @Test func lostForegroundIsReclaimedUntilTheLimitAndTheStopIsRecorded() throws {
    let fixture = RuntimeFixture()
    defer { fixture.runtime.stop() }
    try fixture.startExhibiting()
    let runtime = fixture.runtime
    for _ in 1..<ForegroundRecovery.lossLimit {
      runtime.send(.applicationDeactivated, from: .platform)
      #expect(fixture.port.effects.last?.kind == .reactivateApplication)
      #expect(runtime.snapshot.root.mode == .exhibiting)
    }
    let report = runtime.send(.applicationDeactivated, from: .platform)
    let record = DiagnosticRecord(
      event: .applicationDeactivated, report: report, snapshot: runtime.snapshot)
    #expect(record?.kind == .lifecycle)
    #expect(record?.stopReason == .foregroundRepeatedlyLost)
    #expect(runtime.rootProps.props.exhibitionStopReason == .foregroundRepeatedlyLost)
    #expect(runtime.snapshot.root.mode == .safeHold)
  }
}
