import KioskLocalization

#if os(iOS)
  import KioskCore
  import KioskPresentation
  import KioskRuntime
  import KioskRuntimeSupport
  import KioskUI
  import SwiftUI
  import UIKit

  struct MobileRootView: View {
    let root: RenderPropsStore<RootProps>
    let settings: RenderPropsStore<SettingsProps>
    let remote: RenderPropsStore<RemoteManagementProps>
    let sharedURL: RenderPropsStore<SharedURLIntakeProps>
    let unlock: RenderPropsStore<UnlockProps>
    let web: RenderPropsStore<WebSurfaceProps>
    let host: UIView
    let language: LanguagePreference
    let selectLanguage: (InterfaceLanguage) -> Void
    let exhibitionWindow: Bool
    let displayOnly: Bool
    let pointerSetupGuidance: String
    let settingsIntent: (SettingsIntent) -> Void
    let unlockIntent: (UnlockIntent) -> Void
    let rootIntent: (RootIntent) -> Void
    let sharedURLIntent: (SharedURLIntent) -> Void
    let externalControl: (ExternalWebControl, UInt64) -> Void
    let externalTrackpadInput: (MobileTrackpadGesture, UInt64) -> Void
    private var locale: Locale { language.locale }

    var body: some View {
      ZStack {
        if exhibitionWindow {
          Color.black.ignoresSafeArea()
          if root.props.mode == .paused {
            Label(L10n.string("Exhibition paused", locale: locale), systemImage: "pause.circle")
              .foregroundStyle(.white)
              .accessibilityIdentifier("exhibition-paused")
          }
          if root.props.exhibitionDestination == .externalDisplay && root.props.mode == .exhibiting
            && root.props.externalDisplayOnly == displayOnly
          {
            MobileExternalSurface(rotation: root.props.externalDisplayRotation) {
              PassiveMobileWebHost(host: host).allowsHitTesting(web.props.acceptsInput)
                .overlay {
                  if displayOnly, let point = root.props.externalPointer {
                    GeometryReader { geometry in
                      Image(systemName: "cursorarrow")
                        .foregroundStyle(.white).shadow(color: .black, radius: 1)
                        .position(
                          x: point.x * geometry.size.width, y: point.y * geometry.size.height)
                    }.allowsHitTesting(false).accessibilityHidden(true)
                  }
                }
            }
          } else if root.props.mode == .administration && !displayOnly {
            Label(
              L10n.string("Move this window to the external display", locale: locale),
              systemImage: "display"
            )
            .foregroundStyle(.white)
          }
        } else if root.props.exhibitionDestination == .externalDisplay
          && [.exhibiting, .enteringKiosk].contains(root.props.mode)
        {
          Color.black.ignoresSafeArea()
          if root.props.externalDisplayOnly {
            PassiveExternalControl(
              enabled: web.props.acceptsInput, allowsDrag: root.props.externalAllowsDrag,
              pointerCaptured: root.props.externalPointerLocked,
              inputMode: root.props.externalInputMode,
              generation: web.props.generation,
              sendTrackpad: externalTrackpadInput
            ) {
              externalControl($0, web.props.generation)
            }.ignoresSafeArea()
          }
          Image(systemName: "display").foregroundStyle(.white)
            .accessibilityLabel(L10n.string("Exhibiting", locale: locale))
            .accessibilityIdentifier("external-exhibition-active")
            .allowsHitTesting(false)
        } else {
          KioskRootView(
            root: root, settings: settings, remote: remote, unlock: unlock, web: web,
            host: PassiveMobileWebHost(host: host),
            language: language, selectLanguage: selectLanguage,
            settingsIntent: settingsIntent, unlockIntent: unlockIntent,
            pointerSetupGuidance: pointerSetupGuidance)
        }
      }
      .environment(\.locale, language.locale)
      .modifier(
        SharedURLIntakePresentation(
          store: sharedURL, enabled: !exhibitionWindow && !displayOnly,
          send: sharedURLIntent, unlock: { rootIntent(.unlock) })
      )
      .overlay(alignment: .topTrailing) {
        if !exhibitionWindow && root.props.administrationAvailable
          && !root.props.showsAdministration && !root.props.showsUnlock
        {
          PassiveAdministratorEntry(locale: locale) { rootIntent(.unlock) }
            .frame(width: 44, height: 44)
            .background(.regularMaterial, in: Circle())
            .padding()
            .accessibilityIdentifier("request-unlock")
        }
      }
      .overlay(alignment: .topLeading) {
        if !exhibitionWindow && !displayOnly,
          root.props.exhibitionDestination == .externalDisplay,
          [.exhibiting, .paused, .safeHold].contains(root.props.mode),
          let url = root.props.webServerURL
        {
          VStack(spacing: 8) {
            Text(L10n.string("Web management", locale: locale))
              .font(.caption.weight(.semibold))
            WebManagementQRCode(url: url, size: 168)
          }
          .foregroundStyle(.black)
          .padding(12)
          .background(.white, in: RoundedRectangle(cornerRadius: 14))
          .padding()
        }
      }
    }
  }

  final class AdministratorEntryButton: UIButton {}

  private struct PassiveAdministratorEntry: UIViewRepresentable {
    let locale: Locale
    let send: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(send: send) }
    func makeUIView(context: Context) -> AdministratorEntryButton {
      let button = AdministratorEntryButton(type: .system)
      button.setImage(UIImage(systemName: "lock"), for: .normal)
      button.tintColor = .label
      button.accessibilityIdentifier = "request-unlock"
      button.addTarget(
        context.coordinator, action: #selector(Coordinator.request), for: .touchUpInside)
      return button
    }
    func updateUIView(_ button: AdministratorEntryButton, context: Context) {
      context.coordinator.send = send
      button.accessibilityLabel = L10n.string("Administrator unlock", locale: locale)
    }
    @MainActor final class Coordinator: NSObject {
      var send: () -> Void
      init(send: @escaping () -> Void) { self.send = send }
      @objc func request() { send() }
    }
  }

  private struct PassiveMobileWebHost: UIViewRepresentable {
    let host: UIView
    func makeUIView(context: Context) -> UIView { host }
    func updateUIView(_ uiView: UIView, context: Context) {}
  }
#endif
