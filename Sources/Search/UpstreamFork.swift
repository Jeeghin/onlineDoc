import Foundation

/// Provenance of this fork, shown in About and used for fork-wide defaults.
enum UpstreamFork {
    static let version = "0.3.1"
    static let upstreamName = "Search"
    static let upstreamVersion = "1.0.30"
    static let upstreamCommit = "24179990"
    static let note = "基于 Search \(upstreamVersion)（上游提交 \(upstreamCommit)）"
}
