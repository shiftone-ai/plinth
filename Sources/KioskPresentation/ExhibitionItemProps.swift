import Foundation
import KioskCore

public struct ExhibitionItemEditorProps: Identifiable, Equatable, Encodable, Sendable {
  public let item: ExhibitionItem
  public let index: Int
  public let count: Int
  public let durationText: String
  public let validationKeys: [String]
  public var id: UUID { item.id }
}

extension Presenters {
  public static func exhibitionItems(_ draft: ProfileDraft) -> [ExhibitionItemEditorProps] {
    draft.profile.items.enumerated().map { index, item in
      ExhibitionItemEditorProps(
        item: item, index: index, count: draft.profile.items.count,
        durationText: draft.itemDurationTexts[item.id.uuidString] ?? "",
        validationKeys: draft.validationIssues(for: item.id).map {
          itemIssueKey($0, kind: item.kind)
        })
    }
  }

  public static func exhibitionKindKey(_ kind: ExhibitionItem.Kind) -> String {
    switch kind {
    case .web: "Web page"
    case .image: "Image"
    case .video: "Video"
    case .hls: "HLS stream"
    case .html: "HTML document"
    }
  }

  private static func itemIssueKey(_ issue: ExhibitionItemIssue, kind: ExhibitionItem.Kind)
    -> String
  {
    switch issue {
    case .emptyContent: kind == .html ? "Enter HTML" : "Enter a URL"
    case .referenceRejected(let reason):
      switch reason {
      case .httpDisabled: "Use HTTPS or allow HTTP"
      case .urlBlocked: "The URL is blocked by the navigation rules"
      case .invalidProfile: "Check the domain"
      default: "Enter an HTTP or HTTPS URL"
      }
    case .htmlTooLarge: "HTML must be 64 KiB or less in UTF-8"
    case .durationRequired: "Set a display time for every item in a sequence"
    case .invalidDuration: "Enter a display time greater than zero"
    case .videoEndRequired: "Advance videos when playback ends"
    case .unexpectedVideoEnd: "Choose a display duration"
    }
  }
}
