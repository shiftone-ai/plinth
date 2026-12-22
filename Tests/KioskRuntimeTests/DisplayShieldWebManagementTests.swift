import AppKit
import KioskCore
import KioskLocalization
import KioskPresentation
import KioskRuntimeSupport
import Testing

@testable import KioskMacApp

@MainActor
struct DisplayShieldWebManagementTests {
  @Test func accessibilityChildrenExposeQRAndAddressDetailsWithDistinctFrames() throws {
    var state = RootState()
    state.mode = .safeHold
    state.savedProfile = KioskProfile(
      startURL: "https://example.com", navigation: .init(rules: []),
      webAdministrationEnabled: true)
    state.webServerRunning = true
    state.webServerURL = "http://192.0.2.10:47623/"

    let store = RenderPropsStore(Presenters.root(state))
    let language = LanguagePreference(storageNamespace: "Plinth.Tests.\(UUID().uuidString)")
    language.select(.english)
    let view = DisplayShieldWebManagementView(
      rootView: DisplayShieldWebManagement(root: store, language: language))
    view.frame = NSRect(x: 0, y: 0, width: 300, height: 280)

    let children = try #require(view.accessibilityChildren() as? [NSAccessibilityElement])
    let byIdentifier = Dictionary(
      uniqueKeysWithValues: children.map { ($0.accessibilityIdentifier(), $0) })

    let qrCode = try #require(byIdentifier["web-management-qr"])
    #expect(qrCode.accessibilityRole() == .image)
    #expect(qrCode.accessibilityLabel() == "Web management QR code")
    #expect(qrCode.accessibilityValue() as? String == "http://192.0.2.10:47623/")

    let ipAddress = try #require(byIdentifier["web-management-ip-address"])
    #expect(ipAddress.accessibilityLabel() == "IP address")
    #expect(ipAddress.accessibilityValue() as? String == "192.0.2.10")

    let port = try #require(byIdentifier["web-management-port"])
    #expect(port.accessibilityLabel() == "Port")
    #expect(port.accessibilityValue() as? String == "47623")

    let url = try #require(byIdentifier["web-management-url"])
    #expect(url.accessibilityValue() as? String == "http://192.0.2.10:47623/")

    let frames = [
      qrCode.accessibilityFrameInParentSpace(),
      ipAddress.accessibilityFrameInParentSpace(),
      port.accessibilityFrameInParentSpace(),
      url.accessibilityFrameInParentSpace(),
    ]
    for frame in frames {
      #expect(frame.width > 0)
      #expect(frame.height > 0)
      #expect(view.bounds.contains(frame))
    }
    #expect(frames[0].minY >= frames[1].maxY)
    #expect(frames[1].minY >= frames[2].maxY)
    #expect(frames[2].minY >= frames[3].maxY)

    state.webServerURL = nil
    store.apply(Presenters.root(state))
    #expect(view.accessibilityChildren()?.isEmpty == true)
  }
}
