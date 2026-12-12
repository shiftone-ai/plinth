import KioskLocalization
import KioskPresentation
import KioskRuntimeSupport
import SwiftUI

struct SharedURLShareView: View {
  let store: RenderPropsStore<SharedURLTransferProps>
  let replace: () -> Void
  let accept: () -> Void
  let cancel: () -> Void
  @Environment(\.locale) private var locale

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          if let url = store.props.url {
            Text(url).font(.callout.monospaced()).lineLimit(6)
              .accessibilityIdentifier("share-extension-url")
            DisclosureGroup(L10n.string("Show full URL", locale: locale)) {
              Text(url).font(.callout.monospaced()).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityIdentifier("share-extension-expand")
          }
          if let failure = store.props.failure {
            Text(L10n.string(Presenters.sharedURLFailureKey(failure), locale: locale))
              .accessibilityIdentifier("share-extension-error")
          } else if store.props.working {
            ProgressView().accessibilityIdentifier("share-extension-working")
          } else if store.props.replacementRequired {
            Text(L10n.string("Another URL is waiting in Plinth. Replace it?", locale: locale))
            Button(L10n.string("Replace pending URL", locale: locale), action: replace)
              .buttonStyle(.borderedProminent).controlSize(.large)
              .accessibilityIdentifier("share-extension-replace")
          } else if store.props.ready {
            Text(
              L10n.string("Open Plinth within five minutes and choose a device.", locale: locale)
            )
            .accessibilityIdentifier("share-extension-ready")
          } else {
            ProgressView()
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(24)
      }
      .navigationTitle(L10n.string("Set This URL in Plinth", locale: locale))
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(L10n.string("Cancel", locale: locale), action: cancel)
            .accessibilityIdentifier("share-extension-cancel")
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(L10n.string("Done", locale: locale), action: accept).disabled(!store.props.ready)
            .accessibilityIdentifier("share-extension-done")
        }
      }
    }
  }
}
