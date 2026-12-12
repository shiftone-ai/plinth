import Foundation
import KioskCore
import Testing

struct SharedURLLifecycleTests {
  enum Change: CaseIterable, Sendable {
    case selectedDevice, removedDevice, account, confirmedSharedURLTargetChange
  }

  @Test(arguments: Change.allCases)
  func changingTheRemoteSelectionOrAuthorizationDiscardsTheCandidate(change: Change) throws {
    let targetID = UUID()
    let otherID = UUID()
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let key = Data(repeating: 1, count: 32)
    let request = try SharedURLRequest(urls: ["https://example.com/shared"], at: date)
    let grant = RemotePeerGrant(
      id: targetID, name: "Gallery", accountIdentifier: "fixture",
      signingPublicKey: key, agreementPublicKey: key, approvedAt: date)
    let session = OperationToken(owner: .cloudRemote, operationID: 1)
    var state = RootState()
    state.mode = .administration
    state.savedProfile = try fixtureProfile()
    state.sharedURL.request = request
    state.sharedURL.deadline = 300
    state.sharedURL.target = .otherDevice(targetID)
    state.remote.installation = RemoteInstallation(id: UUID(), approvedTargets: [targetID: grant])
    state.remote.accountIdentifier = "fixture"
    state.remote.sessionOperation = session
    state.remote.selectedDeviceID = targetID
    state.remote.selectedTab = .otherDevices
    state.remote.devices = [targetID, otherID].map {
      RemoteDevice(
        id: $0, name: "Gallery", platform: .mac, updatedAt: date,
        signingPublicKey: key, agreementPublicKey: key)
    }
    let event: Event
    let source: NodeID
    switch change {
    case .selectedDevice:
      event = .remoteDeviceSelected(otherID)
      source = .settings
    case .removedDevice:
      event = .remoteDirectoryChanged(session, "fixture", [])
      source = .cloudRemote
    case .account:
      event = .remoteAccountAvailabilityChanged
      source = .platform
    case .confirmedSharedURLTargetChange:
      event = .sharedURLTargetSelected(.thisDevice)
      source = .settings
    }
    var transition = try #require(
      handled(RootMediator.reduce(state, envelope(event, source: source, id: 10))))
    if change == .confirmedSharedURLTargetChange {
      #expect(transition.state.sharedURL.request == request)
      #expect(transition.state.sharedURL.targetChangePending)
      #expect(transition.effects.isEmpty)
      let cancelled = try #require(
        handled(
          RootMediator.reduce(
            transition.state, envelope(.sharedURLTargetChangeCancelled, source: .settings, id: 11)))
      )
      #expect(cancelled.state.sharedURL.request == request)
      #expect(!cancelled.state.sharedURL.targetChangePending)
      let proposed = try #require(
        handled(RootMediator.reduce(cancelled.state, envelope(event, source: .settings, id: 12))))
      transition = try #require(
        handled(
          RootMediator.reduce(
            proposed.state, envelope(.sharedURLTargetChangeConfirmed, source: .settings, id: 13))))
    }
    #expect(transition.state.sharedURL.request == nil)
    #expect(transition.state.sharedURL.cleanupIDs == [request.id])
    #expect(transition.effects.contains { $0.kind == .removeSharedURL(request.id) })
    #expect(transition.state.savedProfile == state.savedProfile)
    #expect(transition.state.remote.editing == nil)
    if change == .removedDevice || change == .account {
      #expect(transition.state.sharedURL.failure == .accessChanged)
    }
  }
}
