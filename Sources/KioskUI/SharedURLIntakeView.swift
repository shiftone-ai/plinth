import KioskCore
import KioskLocalization
import KioskPresentation
import KioskRuntimeSupport
import SwiftUI

public struct SharedURLIntakePresentation: ViewModifier {
  let store: RenderPropsStore<SharedURLIntakeProps>
  private var props: SharedURLIntakeProps { store.props }
  let enabled: Bool
  let send: (SharedURLIntent) -> Void
  let unlock: () -> Void
  @Environment(\.locale) private var locale

  public init(
    store: RenderPropsStore<SharedURLIntakeProps>, enabled: Bool = true,
    send: @escaping (SharedURLIntent) -> Void, unlock: @escaping () -> Void
  ) {
    self.store = store
    self.enabled = enabled
    self.send = send
    self.unlock = unlock
  }

  public func body(content: Content) -> some View {
    content
      .safeAreaInset(edge: .top) {
        if enabled && props.presented && props.reviewingExistingDraft {
          HStack {
            Button(L10n.string("Review shared URL", locale: locale)) { send(.resumeReview) }
              .accessibilityIdentifier("shared-url-resume")
            Spacer()
            Button {
              send(.cancel)
            } label: {
              Image(systemName: "xmark").frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(L10n.string("Cancel", locale: locale))
          }
          .padding(.horizontal).background(.bar)
        }
      }
      .sheet(
        isPresented: Binding(
          get: { enabled && props.presented && !props.reviewingExistingDraft },
          set: { if !$0 && props.presented && !props.reviewingExistingDraft { send(.cancel) } })
      ) {
        SharedURLIntakeView(props: props, send: send, unlock: unlock)
          .environment(\.locale, locale)
      }
  }
}

private struct SharedURLIntakeView: View {
  let props: SharedURLIntakeProps
  let send: (SharedURLIntent) -> Void
  let unlock: () -> Void
  @Environment(\.locale) private var locale

  var body: some View {
    NavigationStack {
      Form {
        if let url = props.url {
          Section(L10n.string("Shared URL", locale: locale)) {
            Text(url).font(.callout.monospaced()).lineLimit(6)
              .accessibilityIdentifier("shared-url-value")
            DisclosureGroup(L10n.string("Show full URL", locale: locale)) {
              Text(url).font(.callout.monospaced()).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityIdentifier("shared-url-expand")
          }
        }
        if let failure = props.failure { failureView(failure) }
        if props.working {
          ProgressView().accessibilityIdentifier("shared-url-working")
        } else if props.replacementRequired {
          Text(L10n.string("Another URL is waiting in Plinth. Replace it?", locale: locale))
          Button(L10n.string("Replace pending URL", locale: locale)) { send(.confirmReplacement) }
            .accessibilityIdentifier("shared-url-replace")
        } else if props.url != nil {
          if props.needsAuthentication {
            Button(L10n.string("Administrator unlock", locale: locale), action: unlock)
              .accessibilityIdentifier("shared-url-unlock")
          } else {
            targetSection
            if props.target != nil { itemSection }
          }
        }
      }
      .formStyle(.grouped)
      .navigationTitle(L10n.string("Set This URL in Plinth", locale: locale))
      .confirmationDialog(
        L10n.string("Change the destination device", locale: locale),
        isPresented: Binding(
          get: { props.targetChangePending },
          set: { if !$0 && props.targetChangePending { send(.cancelTargetChange) } }),
        titleVisibility: .visible
      ) {
        Button(L10n.string("Discard shared URL", locale: locale), role: .destructive) {
          send(.confirmTargetChange)
        }
        .accessibilityIdentifier("shared-url-confirm-target-change")
        Button(L10n.string("Cancel", locale: locale), role: .cancel) { send(.cancelTargetChange) }
      } message: {
        Text(
          L10n.string("To change the device, discard this URL and share it again.", locale: locale))
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(L10n.string("Cancel", locale: locale)) { send(.cancel) }
            .accessibilityIdentifier("shared-url-cancel")
        }
      }
      #if os(macOS)
        .frame(minWidth: 460, idealWidth: 520, minHeight: 440, idealHeight: 600)
      #endif
    }
  }

  private var targetSection: some View {
    Section(L10n.string("Device", locale: locale)) {
      Button {
        send(.chooseTarget(.thisDevice))
      } label: {
        HStack {
          Text(L10n.string("This device", locale: locale))
          Spacer()
          if props.target == .thisDevice { Image(systemName: "checkmark") }
        }.frame(minHeight: 44).contentShape(Rectangle())
      }
      .accessibilityIdentifier("shared-url-this-device")
      ForEach(props.targets) { target in
        Button {
          send(.chooseTarget(.otherDevice(target.id)))
        } label: {
          HStack {
            Text(target.name)
            Spacer()
            if props.target == .otherDevice(target.id) { Image(systemName: "checkmark") }
          }.frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityIdentifier("shared-url-device-" + target.id.uuidString)
      }
      if props.target != nil {
        if !props.targetName.isEmpty { Text(props.targetName).font(.headline) }
        if let date = props.updatedAt {
          LabeledContent(L10n.string("Last updated", locale: locale)) {
            Text(date, format: .dateTime.year().month().day().hour().minute().locale(locale))
          }
        }
      }
    }
  }

  private var itemSection: some View {
    Section(L10n.string("Web page", locale: locale)) {
      if props.hasUnsavedDraft {
        Text(L10n.string("Review the unsaved changes before using the shared URL.", locale: locale))
        Button(L10n.string("Review unsaved changes", locale: locale)) { send(.reviewExistingDraft) }
          .accessibilityIdentifier("shared-url-review-draft")
      } else if !props.remoteSettingsReady {
        if let key = props.remoteStatusKey {
          Text(L10n.string(key, locale: locale))
            .accessibilityIdentifier("shared-url-remote-status")
        }
        Button(L10n.string("Read device settings", locale: locale)) { send(.readRemoteSettings) }
          .disabled(!props.canReadRemoteSettings)
          .accessibilityIdentifier("shared-url-read-settings")
      } else if props.items.isEmpty {
        Text(L10n.string("This configuration has no Web page to replace.", locale: locale))
      } else {
        ForEach(props.items) { item in
          VStack(alignment: .leading, spacing: 8) {
            Button {
              send(.chooseItem(item.id))
            } label: {
              HStack(alignment: .top) {
                Text(item.position, format: .number)
                Text(item.url.isEmpty ? L10n.string("New Web page", locale: locale) : item.url)
                  .lineLimit(3)
                Spacer()
                if props.itemID == item.id { Image(systemName: "checkmark") }
              }.frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityIdentifier("shared-url-item-" + item.id.uuidString)
            if !item.url.isEmpty {
              DisclosureGroup(L10n.string("Show full URL", locale: locale)) {
                Text(item.url).font(.callout.monospaced()).textSelection(.enabled)
                  .fixedSize(horizontal: false, vertical: true)
              }
              .accessibilityIdentifier("shared-url-expand-item-" + item.id.uuidString)
            }
          }
        }
        Button(L10n.string("Continue to settings", locale: locale)) { send(.apply) }
          .disabled(!props.canApply)
          .accessibilityIdentifier("shared-url-apply")
      }
    }
  }

  private func failureView(_ failure: SharedURLIntakeFailure) -> some View {
    Text(L10n.string(Presenters.sharedURLFailureKey(failure), locale: locale))
  }
}
