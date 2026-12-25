import AppKit

/// A browser app installed on this Mac, found through LaunchServices and the
/// usual application folders. Shared by the external-browser router and the
/// "Open in Another Browser" menus.
struct InstalledBrowserApp: Identifiable, Equatable {
    let id: String
    let name: String
    let path: URL
}

@MainActor
enum InstalledBrowsers {
    /// Browsers that LaunchServices may not know about yet (never opened once),
    /// or that live outside the folders scanned below.
    private static let knownBundleIDs: [String] = [
        "com.apple.Safari",
        "com.google.Chrome",
        "com.google.Chrome.canary",
        "com.microsoft.edgemac",
        "company.thebrowser.Browser",
        "org.mozilla.firefox",
        "com.brave.Browser",
        "com.operasoftware.Opera",
        "com.vivaldi.Vivaldi",
        "org.chromium.Chromium",
        "app.zen-browser.zen",
        "com.kagi.kagimacOS",
        "ai.perplexity.comet",
        "com.duckduckgo.macos.browser",
    ]

    static func all() -> [InstalledBrowserApp] {
        let probe = URL(string: "https://example.com")!
        var candidates = NSWorkspace.shared.urlsForApplications(toOpen: probe)

        for id in knownBundleIDs {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                candidates.append(url)
            }
        }

        for root in searchRoots {
            guard let apps = try? FileManager.default.contentsOfDirectory(
                at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
            ) else { continue }
            for app in apps where app.pathExtension.lowercased() == "app" && declaresWebHandler(app) {
                candidates.append(app)
            }
        }

        let selfID = Bundle.main.bundleIdentifier
        var seen = Set<String>()
        var found: [InstalledBrowserApp] = []

        for url in candidates {
            let path = url.standardizedFileURL.path
            // Skip helper apps embedded inside another app bundle
            // (for example another app's private browser helper).
            if path.lowercased().contains(".app/contents/") { continue }
            guard let bundle = Bundle(url: url),
                  let id = bundle.bundleIdentifier,
                  !id.isEmpty,
                  id != selfID,
                  seen.insert(id).inserted else { continue }
            let name = FileManager.default.displayName(atPath: url.path)
                .replacingOccurrences(of: ".app", with: "")
            found.append(InstalledBrowserApp(id: id, name: name, path: url))
        }

        return found.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private static var searchRoots: [URL] {
        var roots: [URL] = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/Applications/Setapp", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
        ]
        let home = FileManager.default.homeDirectoryForCurrentUser
        roots.append(home.appendingPathComponent("Applications", isDirectory: true))
        roots.append(home.appendingPathComponent("Applications/Setapp", isDirectory: true))
        return roots
    }

    private static func declaresWebHandler(_ app: URL) -> Bool {
        guard let info = Bundle(url: app)?.infoDictionary else { return false }
        let types = info["CFBundleURLTypes"] as? [[String: Any]] ?? []
        let schemes = Set(types.flatMap {
            ($0["CFBundleURLSchemes"] as? [String] ?? []).map { $0.lowercased() }
        })
        return schemes.contains("http") && schemes.contains("https")
    }
}
