import KioskCore
import KioskLocalization
import KioskPresentation
import SwiftUI

struct ExhibitionItemsEditor: View {
  let items: [ExhibitionItemEditorProps]
  var identifierPrefix = ""
  let send: (ProfileDraftEdit) -> Void
  @Environment(\.locale) private var locale

  var body: some View {
    Section(L10n.string("Exhibition items", locale: locale)) {
      ForEach(items) { props in
        ExhibitionItemEditor(props: props, identifierPrefix: identifierPrefix, send: send)
      }
      Menu {
        ForEach(ExhibitionItem.Kind.allCases, id: \.self) { kind in
          Button(L10n.string(Presenters.exhibitionKindKey(kind), locale: locale)) {
            send(.addItem(ExhibitionItem(kind: kind, content: "")))
          }
        }
      } label: {
        Label(L10n.string("Add item", locale: locale), systemImage: "plus")
          .frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(.rect)
      }
      .accessibilityIdentifier(identifierPrefix + "add-exhibition-item")
    }
  }
}

private struct ExhibitionItemEditor: View {
  let props: ExhibitionItemEditorProps
  let identifierPrefix: String
  let send: (ProfileDraftEdit) -> Void
  @Environment(\.locale) private var locale
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @FocusState private var focusedField: Field?
  private enum Field: Hashable { case content, duration }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      let layout =
        dynamicTypeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        : AnyLayout(HStackLayout())
      layout {
        HStack {
          Text(verbatim: String(props.index + 1)).monospacedDigit().foregroundStyle(.secondary)
          Text(L10n.string(Presenters.exhibitionKindKey(props.item.kind), locale: locale)).font(
            .headline)
        }
        .fixedSize(horizontal: false, vertical: true)
        if !dynamicTypeSize.isAccessibilitySize {
          Spacer()
        }
        HStack {
          Button {
            send(.moveItem(props.id, toIndex: props.index - 1))
          } label: {
            Label(L10n.string("Move item up", locale: locale), systemImage: "chevron.up")
              .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
          }
          .disabled(props.index == 0)
          .accessibilityIdentifier(identifierPrefix + "move-item-up-\(props.id)")
          Button {
            send(.moveItem(props.id, toIndex: props.index + 1))
          } label: {
            Label(L10n.string("Move item down", locale: locale), systemImage: "chevron.down")
              .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
          }
          .disabled(props.index == props.count - 1)
          .accessibilityIdentifier(identifierPrefix + "move-item-down-\(props.id)")
          Button(role: .destructive) {
            send(.removeItem(props.id))
          } label: {
            Label(L10n.string("Remove item", locale: locale), systemImage: "trash")
              .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
          }
          .accessibilityIdentifier(identifierPrefix + "remove-item-\(props.id)")
        }
      }
      .labelStyle(.iconOnly)
      .buttonStyle(.borderless)
      Picker(
        L10n.string("Content type", locale: locale),
        selection: Binding(
          get: { props.item.kind }, set: { send(.itemKind(props.id, $0)) })
      ) {
        ForEach(ExhibitionItem.Kind.allCases, id: \.self) { kind in
          Text(L10n.string(Presenters.exhibitionKindKey(kind), locale: locale)).tag(kind)
        }
      }
      .accessibilityIdentifier(identifierPrefix + "item-kind-\(props.id)")
      contentInput
      if props.item.kind == .video {
        Toggle(
          L10n.string("Limit playback time", locale: locale),
          isOn: Binding(
            get: { props.item.advance.duration != nil },
            set: { send(.itemAdvance(props.id, .videoEnd(maximumDuration: $0 ? 5 : nil))) })
        )
        .accessibilityIdentifier(identifierPrefix + "item-limit-\(props.id)")
      } else {
        Picker(
          L10n.string("Advance", locale: locale),
          selection: Binding(
            get: { props.item.advance != .stay },
            set: { send(.itemAdvance(props.id, $0 ? .after(seconds: 5) : .stay)) })
        ) {
          Text(L10n.string("Keep displaying", locale: locale)).tag(false).disabled(props.count > 1)
          Text(L10n.string("After a duration", locale: locale)).tag(true)
        }
        .accessibilityIdentifier(identifierPrefix + "item-advance-\(props.id)")
      }
      if props.item.advance.duration != nil {
        #if os(iOS)
          Text(
            L10n.string(
              props.item.kind == .video ? "Maximum seconds" : "Display seconds", locale: locale)
          )
          .font(.caption).foregroundStyle(.primary)
        #endif
        #if os(iOS)
          MobileTextInput(
            content: props.durationText,
            label: L10n.string(
              props.item.kind == .video ? "Maximum seconds" : "Display seconds", locale: locale),
            identifier: identifierPrefix + "item-duration-\(props.id)",
            keyboardType: .numbersAndPunctuation
          ) { send(.itemDurationText(props.id, $0)) }
        #else
          TextField(
            L10n.string(
              props.item.kind == .video ? "Maximum seconds" : "Display seconds", locale: locale),
            text: Binding(
              get: { props.durationText }, set: { send(.itemDurationText(props.id, $0)) })
          )
          .focused($focusedField, equals: .duration)
          .submitLabel(.done)
          .onSubmit { focusedField = nil }
          .accessibilityIdentifier(identifierPrefix + "item-duration-\(props.id)")
        #endif
      }
      ForEach(Array(props.validationKeys.enumerated()), id: \.offset) { _, key in
        Label {
          Text(L10n.string(key, locale: locale)).foregroundStyle(.primary)
        } icon: {
          Image(systemName: "exclamationmark.circle").foregroundStyle(.red)
        }
        .font(.caption)
      }
    }
    .padding(.vertical, 6)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(identifierPrefix + "exhibition-item-\(props.id)")
  }

  @ViewBuilder
  private var contentInput: some View {
    if props.item.kind == .html {
      Text(L10n.string("HTML document", locale: locale)).font(.caption).foregroundStyle(.primary)
      #if os(iOS)
        MobileHTMLDocumentEditor(
          content: props.item.content,
          label: L10n.string("HTML document", locale: locale),
          identifier: identifierPrefix + "item-content-\(props.id)"
        ) { send(.itemContent(props.id, $0)) }
        .frame(height: 160)
      #else
        TextEditor(
          text: Binding(get: { props.item.content }, set: { send(.itemContent(props.id, $0)) })
        )
        .font(.body.monospaced())
        .frame(minHeight: 120)
        .autocorrectionDisabled()
        .accessibilityLabel(L10n.string("HTML document", locale: locale))
        .accessibilityIdentifier(identifierPrefix + "item-content-\(props.id)")
      #endif
      Label(
        L10n.string("External resources are blocked", locale: locale), systemImage: "network.slash"
      )
      .font(.caption).foregroundStyle(.primary)
    } else {
      #if os(iOS)
        MobileTextInput(
          content: props.item.content, label: L10n.string("Content URL", locale: locale),
          identifier: contentIdentifier, keyboardType: .URL
        ) { send(.itemContent(props.id, $0)) }
      #else
        TextField(
          L10n.string("Content URL", locale: locale),
          text: Binding(
            get: { props.item.content }, set: { send(.itemContent(props.id, $0)) })
        )
        .focused($focusedField, equals: .content)
        .submitLabel(.done)
        .onSubmit { focusedField = nil }
        .textContentType(.URL)
        .accessibilityIdentifier(
          contentIdentifier
        )
      #endif
    }
  }

  private var contentIdentifier: String {
    identifierPrefix
      + (props.index == 0 && props.item.kind == .web ? "start-url" : "item-content-\(props.id)")
  }
}
