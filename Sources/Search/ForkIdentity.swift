import Foundation

/// Identity and network switches for this community fork.
///
/// The fork keeps upstream Search's browser engine and features, but it must
/// not talk to Office Commun's update feed, email list, or beta programme.
enum ForkIdentity {
    static let isFork = true
    static let repository = URL(string: "https://github.com/Jeeghin/onlineDoc")!
    static let issues = URL(string: "https://github.com/Jeeghin/onlineDoc/issues")!

    /// The upstream updater installs Office Commun-signed Search builds.
    /// A fork signed here must never replace itself with those.
    static let updatesEnabled = false

    /// Email collection / iPhone beta prompts send data to searchbrowser.app.
    static let optInEnabled = false
}
