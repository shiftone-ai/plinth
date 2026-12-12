#if os(watchOS)
  import KioskCore
  import KioskLocalization
  import KioskPresentation
  import SwiftUI

  public struct WatchRootView: View {
    private let props: WatchProps
    private let send: (WatchClientEvent) -> Void
    @Environment(\.locale) private var locale
    public init(props: WatchProps, send: @escaping (WatchClientEvent) -> Void) {
      self.props = props
      self.send = send
    }
    public var body: some View {
      NavigationStack {
        List {
          if let warning = props.warningKey, props.selectedName == nil {
            WatchWarningLabel(text: L10n.string(warning, locale: locale))
          }
          if let name = props.selectedName {
            Section {
              VStack(alignment: .leading, spacing: 6) {
                Text(name).font(.headline).accessibilityIdentifier("watch-selected-name")
                if let key = props.stateKey {
                  Text(L10n.string(key, locale: locale)).font(.title3.bold())
                    .accessibilityIdentifier("watch-exhibition-state")
                }
                if let date = props.reportedAt {
                  Text(
                    date,
                    format: .dateTime.month(.twoDigits).day(.twoDigits).hour().minute().locale(
                      locale)
                  )
                  .font(.caption).foregroundStyle(.secondary)
                  .accessibilityLabel(
                    L10n.string("Last updated", locale: locale) + ": "
                      + date.formatted(.dateTime.month().day().hour().minute().locale(locale)))
                }
              }
              ForEach(props.operations, id: \.self) { kind in
                Button(
                  L10n.string(actionKey(kind), locale: locale),
                  role: kind == .stop ? .destructive : nil
                ) {
                  send(kind == .resume ? .perform(kind) : .review(kind))
                }
                .disabled(!props.enabledOperations.contains(kind))
                .accessibilityIdentifier("watch-\(kind.rawValue)")
              }
              if let key = props.progressKey, key != props.warningKey {
                Text(L10n.string(key, locale: locale)).font(.footnote)
                  .accessibilityIdentifier("watch-command-progress")
              }
              if let warning = props.warningKey {
                WatchWarningLabel(text: L10n.string(warning, locale: locale))
              }
            }
          } else {
            if props.devices.isEmpty && !props.waiting {
              Label(L10n.string("Approval required on iPhone", locale: locale), systemImage: "lock")
                .font(.footnote)
            }
            ForEach(props.devices) { device in
              Button(device.name) { send(.selected(device.id)) }
                .disabled(!props.canRefresh)
                .accessibilityIdentifier("watch-device-\(device.id.uuidString)")
            }
          }
          if props.waiting && props.selectedID == nil {
            ProgressView(L10n.string("Updating devices", locale: locale))
          }
        }
        .navigationTitle("Plinth")
        .toolbar {
          if props.selectedID != nil {
            ToolbarItem(placement: .topBarLeading) {
              Button(L10n.string("Back to devices", locale: locale), systemImage: "chevron.left") {
                send(.selected(nil))
              }
              .labelStyle(.iconOnly).accessibilityIdentifier("watch-back")
            }
          }
          ToolbarItem(placement: .topBarTrailing) {
            Button(L10n.string("Refresh status", locale: locale), systemImage: "arrow.clockwise") {
              send(.refresh)
            }
            .labelStyle(.iconOnly).disabled(!props.canRefresh)
            .accessibilityIdentifier("watch-refresh")
          }
        }
        .confirmationDialog(
          reviewTitle,
          isPresented: Binding(
            get: { props.review != nil }, set: { if !$0 { send(.cancelReview) } }),
          titleVisibility: .visible
        ) {
          if let kind = props.review {
            Button(
              L10n.string(actionKey(kind), locale: locale), role: kind == .stop ? .destructive : nil
            ) {
              send(.perform(kind))
            }
            .accessibilityIdentifier("watch-confirm-\(kind.rawValue)")
          }
        }
      }
    }
    private var reviewTitle: String {
      String(
        format: L10n.string(
          props.review == .stop ? "Stop exhibition on %@?" : "Restart exhibition on %@?",
          locale: locale), props.selectedName ?? "")
    }
    private func actionKey(_ kind: WatchRequestKind) -> String {
      switch kind {
      case .restart: "Restart exhibition"
      case .stop: "Stop exhibition"
      case .resume: "Resume exhibition"
      case .select, .refresh: "Refresh status"
      }
    }
  }

  private struct WatchWarningLabel: View {
    let text: String
    var body: some View {
      Label(text, systemImage: "exclamationmark.triangle")
        .font(.footnote).foregroundStyle(.secondary)
        .accessibilityIdentifier("watch-warning")
    }
  }
#endif
