import KioskCore

extension Presenters {
  public static func sharedURLFailureKey(_ failure: SharedURLIntakeFailure) -> String {
    switch failure {
    case .storage: "The shared URL could not be transferred. Share it again."
    case .expired, .input(.expired): "The shared URL expired. Share it again."
    case .accessChanged: "Access denied"
    case .input(.missingURL): "No URL was provided."
    case .input(.multipleURLs): "Share one URL at a time."
    case .input(.tooLong): "The shared URL is too long."
    case .input(.invalidURL), .input(.invalidRecord): "Enter an HTTP or HTTPS URL"
    }
  }
}
