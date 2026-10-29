import Foundation
import KioskCore
import KioskPresentation

public enum SharedURLIntentEventMapper {
  public static func event(for intent: SharedURLIntent) -> Event {
    switch intent {
    case .cancel: .sharedURLCancelled
    case .confirmReplacement: .sharedURLReplacementConfirmed
    case .chooseTarget(let target): .sharedURLTargetSelected(target)
    case .confirmTargetChange: .sharedURLTargetChangeConfirmed
    case .cancelTargetChange: .sharedURLTargetChangeCancelled
    case .chooseItem(let id): .sharedURLItemSelected(id)
    case .readRemoteSettings: .sharedURLRemoteStatusRequested(UUID())
    case .reviewExistingDraft: .sharedURLExistingDraftReviewRequested
    case .resumeReview: .sharedURLReviewResumed
    case .apply: .sharedURLApplyRequested
    }
  }
}
