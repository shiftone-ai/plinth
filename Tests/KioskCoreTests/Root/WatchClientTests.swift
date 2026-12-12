import Foundation
import KioskCore
import Testing

struct WatchClientTests {
  private let now = Date(timeIntervalSince1970: 1_700_000_000)
  private let target = UUID()
  private let other = UUID()
  private let selection = UUID()
  private let session = UUID()
  private let observation = OperationToken(owner: .watchConnectivity, operationID: 1)

  @Test func aCachedListCannotBeSelectedBeforeThePhoneAnswersTheInitialRefresh() throws {
    var state = fixture()
    state.selectedID = nil
    let opened = reduce(state, .activeChanged(true))
    #expect(opened.state.pendingRequest?.targetID == nil)
    let tapped = reduce(opened.state, .selected(target), sequence: 11)
    #expect(tapped.state.selectedID == nil)
    #expect(tapped.state.pendingRequest == opened.state.pendingRequest)
    #expect(tapped.effects.isEmpty)
  }

  @Test func manualRefreshReestablishesTheSelectionAfterThePhoneRestarts() throws {
    var state = fixture()
    state.failure = .phoneUnavailable
    let refreshed = reduce(state, .refresh)
    #expect(refreshed.state.pendingRequest?.kind == .select)
    #expect(refreshed.state.pendingRequest?.targetID == target)
    #expect(refreshed.state.pendingRequest?.kind.exhibitionAction == nil)
  }

  @Test func phoneStartupDoesNotDiscardTheSelectedTargetBeforeItsDirectoryIsReady() throws {
    let selecting = reduce(fixture(), .selected(other))
    let request = try #require(selecting.state.pendingRequest)
    let operation = try #require(selecting.state.requestOperation)
    var loading = try #require(selecting.state.snapshot)
    loading.revision += 1
    loading.devices = []
    loading.cloudAvailable = false
    loading.status = nil
    loading.progress = nil
    let waiting = reduce(selecting.state, .context(observation, loading), sequence: 11)
    #expect(waiting.state.selectedID == other)
    #expect(waiting.state.selectedStatus == nil)
    #expect(!waiting.state.canPerform(.stop))
    var ready = try #require(selecting.state.snapshot)
    ready.revision += 2
    ready.selectionID = request.selectionID
    ready.targetID = other
    ready.progress = .init(requestID: request.id, kind: .select, phase: .processed)
    let received = reduce(
      waiting.state,
      .reply(operation, requestID: request.id, .accepted(requestID: request.id, snapshot: ready)),
      sequence: 12)
    #expect(received.state.selectedID == other)
    #expect(received.state.selectedStatus?.mode == .exhibiting)
    #expect(received.state.canPerform(.stop))
  }

  @Test func finishingForegroundRefreshKeepsTheFreshnessClockRunning() throws {
    var state = fixture()
    state.active = false
    let opened = reduce(state, .activeChanged(true))
    let request = try #require(opened.state.pendingRequest)
    let requestOperation = try #require(opened.state.requestOperation)
    let tick = try #require(opened.state.tickOperation)
    var snapshot = try #require(opened.state.snapshot)
    snapshot.revision += 1
    snapshot.progress = WatchCommandProgress(
      requestID: request.id, kind: .select, phase: .processed)
    let completed = reduce(
      opened.state,
      .reply(
        requestOperation, requestID: request.id,
        .accepted(requestID: request.id, snapshot: snapshot)),
      sequence: 11)
    #expect(completed.state.pendingRequest == nil)
    #expect(!completed.effects.contains { $0.kind == .cancel(tick) })
    let stale = WatchClientMediator.reduce(
      completed.state, .tick(tick), now: now.addingTimeInterval(120), sequence: 12)
    #expect(!stale.state.canPerform(.stop))
    #expect(stale.state.tickOperation != tick)
  }

  @Test func restartAndStopRequireConfirmationOfTheSelectedTarget() throws {
    let state = fixture()
    #expect(reduce(state, .perform(.restart)).effects.isEmpty)
    let review = reduce(state, .review(.restart))
    #expect(review.state.review == .restart)
    let confirmed = reduce(review.state, .perform(.restart), sequence: 11)
    let request = try #require(confirmed.state.pendingRequest)
    #expect(request.kind == .restart)
    #expect(request.targetID == target)
    #expect(request.selectionID == selection)
    #expect(reduce(confirmed.state, .perform(.stop)).effects.isEmpty)
  }

  @Test func unreachablePhoneDoesNotQueueAnOperationAndReconnectOnlyReadsStatus() throws {
    var state = fixture()
    state.reachable = false
    state.review = .stop
    #expect(reduce(state, .perform(.stop)).effects.isEmpty)
    let reconnected = reduce(state, .connectionChanged(observation, active: true, reachable: true))
    #expect(reconnected.state.pendingRequest?.kind == .select)
    #expect(reconnected.state.pendingRequest?.kind.exhibitionAction == nil)
  }

  @Test func phoneAcknowledgmentDoesNotMeanTheExhibitionHasCompleted() throws {
    let reviewed = reduce(fixture(), .review(.stop))
    let sent = reduce(reviewed.state, .perform(.stop), sequence: 11)
    let request = try #require(sent.state.pendingRequest)
    let operation = try #require(sent.state.requestOperation)
    var snapshot = try #require(sent.state.snapshot)
    snapshot.revision += 1
    snapshot.progress = WatchCommandProgress(requestID: request.id, kind: .stop, phase: .requested)
    let acknowledged = reduce(
      sent.state,
      .reply(
        operation, requestID: request.id, .accepted(requestID: request.id, snapshot: snapshot)),
      sequence: 12)
    #expect(acknowledged.state.pendingRequest == request)
    #expect(acknowledged.state.deadlineOperation != nil)
    #expect(!acknowledged.state.canPerform(.stop))
    let timedOut = WatchClientMediator.reduce(
      acknowledged.state,
      .deadline(operation, requestID: request.id), now: now.addingTimeInterval(31), sequence: 13)
    #expect(timedOut.state.failure == .resultUnknown)
    #expect(timedOut.state.pendingRequest == nil)
    #expect(timedOut.state.canRefresh)
    #expect(
      !timedOut.effects.contains {
        if case .send = $0.kind { return true }
        return false
      })
  }

  @Test func processedContextCanArriveBeforeTheAcknowledgment() throws {
    let reviewed = reduce(fixture(), .review(.restart))
    let sent = reduce(reviewed.state, .perform(.restart), sequence: 11)
    let request = try #require(sent.state.pendingRequest)
    let operation = try #require(sent.state.requestOperation)
    var processed = try #require(sent.state.snapshot)
    processed.revision += 1
    processed.progress = WatchCommandProgress(
      requestID: request.id, kind: .restart, phase: .processed)
    let completed = reduce(sent.state, .context(observation, processed), sequence: 12)
    #expect(completed.state.pendingRequest == nil)
    #expect(completed.state.selectedProgress?.phase == .processed)
    var old = processed
    old.revision -= 1
    old.progress?.phase = .requested
    let late = reduce(
      completed.state,
      .reply(operation, requestID: request.id, .accepted(requestID: request.id, snapshot: old)),
      sequence: 13)
    #expect(late.state == completed.state)
  }

  @Test func changingTargetsHidesOldResultsAndRevocationClearsTheConfirmation() throws {
    let selected = reduce(fixture(), .selected(other))
    #expect(selected.state.selectedStatus == nil)
    #expect(selected.state.selectedProgress == nil)
    var revoked = try #require(fixture().snapshot)
    revoked.revision += 1
    revoked.devices = []
    var reviewing = fixture()
    reviewing.review = .stop
    let result = reduce(reviewing, .context(observation, revoked))
    #expect(result.state.selectedID == nil)
    #expect(result.state.review == nil)
    #expect(result.state.selectedStatus == nil)
  }

  @Test func staleStatusAndAnUnavailableCloudDisableExhibitionControls() {
    var state = fixture()
    #expect(state.canPerform(.stop))
    state.now = now.addingTimeInterval(120)
    #expect(!state.canPerform(.stop))
    state.now = now
    state.snapshot?.cloudAvailable = false
    #expect(!state.canPerform(.stop))
    #expect(state.canRefresh)
  }

  private func reduce(
    _ state: WatchClientState, _ event: WatchClientEvent, sequence: UInt64 = 10
  ) -> WatchClientTransition {
    WatchClientMediator.reduce(state, event, now: now, sequence: sequence)
  }
  private func fixture() -> WatchClientState {
    var state = WatchClientState()
    state.active = true
    state.connectionActive = true
    state.reachable = true
    state.observation = observation
    state.selectionID = selection
    state.selectedID = target
    state.now = now
    state.snapshot = WatchPhoneSnapshot(
      sessionID: session, revision: 1,
      devices: [WatchDevice(id: target, name: "Gallery"), WatchDevice(id: other, name: "Lobby")],
      cloudAvailable: true, selectionID: selection, targetID: target,
      status: WatchExhibitionStatus(mode: .exhibiting, reportedAt: now),
      progress: WatchCommandProgress(requestID: UUID(), kind: .refresh, phase: .processed))
    return state
  }
}
