import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Routing for 「云文档」:
// 1. Blue list (domain -> a specific app) wins: the matching link is handed
//    directly to that app and never becomes a tab in this app.
// 2. Allowlisted domains stay inside this app.
// 3. Every other http/https link and local HTML file goes to the chosen
//    external browser (default: Safari) by explicit bundle identifier — never
//    via bare NSWorkspace.shared.open(url), which would loop back into this
//    app if it is the system default browser.

@MainActor
final class ExternalBrowserRouter: ObservableObject {
    static let shared = ExternalBrowserRouter()

    nonisolated static let enabledKey = "externalRouter.enabled"
    nonisolated static let domainsKey = "externalRouter.domains"
    nonisolated static let browserBundleIDKey = "externalRouter.browserBundleID"
    nonisolated static let routeManualInputKey = "externalRouter.routeManualInput"
    nonisolated static let appRulesKey = "externalRouter.appRules"

    nonisolated static let defaultDomains = ["feishu.cn", "mp.weixin.qq.com", "docs.qq.com", "gemini.google.com", "deepseek.com"]
    nonisolated static let defaultBrowserBundleID = "com.apple.Safari"
    nonisolated static let defaultBrowserFallbackName = "Safari"

    struct Config: Codable, Equatable {
        var version: Int = 1
        var enabled: Bool
        var allowedDomains: [String]
        var externalBrowserBundleID: String
        var routeManualInput: Bool
        var appRules: [String: String]?
    }

    struct BrowserChoice: Identifiable, Equatable {
        let id: String // bundle identifier
        let name: String
        let path: URL
    }

    struct AppRule: Identifiable, Equatable {
        let domain: String
        let bundleID: String
        var id: String { domain }
    }

    private let store: UserDefaults
    private let openExternalHook: ((URL, String) -> Bool)?
    private let resolveAppHook: ((String) -> URL?)?
    private var lastBlueHandoff: (key: String, bundleID: String, at: TimeInterval)?
    private static let blueLoopWindow: TimeInterval = 3

    @Published var enabled: Bool {
        didSet { store.set(enabled, forKey: Self.enabledKey) }
    }

    @Published var allowedDomains: [String] {
        didSet {
            let cleaned = Self.normalizeList(allowedDomains)
            if cleaned != allowedDomains {
                allowedDomains = cleaned
                return
            }
            store.set(cleaned, forKey: Self.domainsKey)
        }
    }

    @Published var browserBundleID: String {
        didSet {
            let trimmed = browserBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed != browserBundleID {
                browserBundleID = trimmed
                return
            }
            store.set(trimmed, forKey: Self.browserBundleIDKey)
        }
    }

    @Published var routeManualInput: Bool {
        didSet { store.set(routeManualInput, forKey: Self.routeManualInputKey) }
    }

    /// Domain -> target app bundle identifier. Blue list entries take priority
    /// over the in-app allowlist and the external browser.
    @Published var appRules: [String: String] {
        didSet {
            let cleaned = Self.normalizeRules(appRules)
            if cleaned != appRules {
                appRules = cleaned
                return
            }
            store.set(cleaned, forKey: Self.appRulesKey)
        }
    }

    init(store: UserDefaults = Store.settings,
         openExternalHook: ((URL, String) -> Bool)? = nil,
         resolveAppHook: ((String) -> URL?)? = nil) {
        self.store = store
        self.openExternalHook = openExternalHook
        self.resolveAppHook = resolveAppHook

        if store.object(forKey: Self.enabledKey) == nil {
            self.enabled = true
        } else {
            self.enabled = store.bool(forKey: Self.enabledKey)
        }

        if let saved = store.stringArray(forKey: Self.domainsKey) {
            self.allowedDomains = Self.normalizeList(saved)
        } else {
            self.allowedDomains = Self.defaultDomains
        }

        if let savedBrowser = store.string(forKey: Self.browserBundleIDKey),
           !savedBrowser.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.browserBundleID = savedBrowser.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            self.browserBundleID = Self.defaultBrowserBundleID
        }

        if store.object(forKey: Self.routeManualInputKey) == nil {
            self.routeManualInput = true
        } else {
            self.routeManualInput = store.bool(forKey: Self.routeManualInputKey)
        }

        if let savedRules = store.dictionary(forKey: Self.appRulesKey) as? [String: String] {
            self.appRules = Self.normalizeRules(savedRules)
        } else {
            self.appRules = [:]
        }

        // Blue list wins on conflict; keep the two lists disjoint by exact domain.
        let blueDomains = Set(appRules.keys)
        if allowedDomains.contains(where: { blueDomains.contains($0) }) {
            allowedDomains.removeAll { blueDomains.contains($0) }
        }
    }

    // MARK: - Domain normalization & matching

    /// Normalizes a single user-typed domain or URL into a host pattern.
    /// Examples:
    /// - "feishu.cn" -> "feishu.cn"
    /// - "*.docs.qq.com" -> "docs.qq.com"
    /// - "https://www.Feishu.cn/drive/me" -> "feishu.cn"
    /// - "docs.qq.com:443" -> "docs.qq.com"
    /// Returns nil for empty or invalid entries.
    nonisolated static func normalizeDomain(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // Strip common surrounding quotes / trailing punctuation pasted from chats or JSON.
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: "\"'`,;；，()[]{}<>"))
        guard !text.isEmpty else { return nil }
        if text.hasPrefix("*.") { text.removeFirst(2) }
        if text.hasPrefix(".") { text.removeFirst() }
        guard !text.isEmpty else { return nil }

        let candidate = text.contains("://") ? text : "https://" + text
        guard let components = URLComponents(string: candidate), var host = components.host else {
            return nil
        }
        host = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("*.") { host.removeFirst(2) }
        if host.hasPrefix("www."), host.dropFirst(4).contains(".") {
            host.removeFirst(4)
        }

        guard !host.isEmpty, host.count <= 253,
              host.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "." || $0 == ":" })
        else { return nil }

        if host.contains(":") { return host }
        guard host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ !$0.isEmpty }),
              host.contains(".") || host == "localhost"
        else { return nil }
        return host
    }

    /// Parses one or many domains from pasted text (newlines, spaces, commas,
    /// Chinese commas, semicolons).
    nonisolated static func parseDomains(from rawText: String) -> [String] {
        let separators = CharacterSet.whitespacesAndNewlines
            .union(CharacterSet(charactersIn: ",，;；|"))
        let pieces = rawText.components(separatedBy: separators)
        return normalizeList(pieces)
    }

    nonisolated static func normalizeList(_ list: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in list {
            guard let domain = normalizeDomain(item), seen.insert(domain).inserted else { continue }
            result.append(domain)
        }
        return result
    }

    nonisolated static func normalizeRules(_ raw: [String: String]) -> [String: String] {
        var result: [String: String] = [:]
        for (key, value) in raw {
            guard let domain = normalizeDomain(key) else { continue }
            let bundleID = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !bundleID.isEmpty else { continue }
            result[domain] = bundleID
        }
        return result
    }

    /// True if `url` is an http/https URL whose host matches one of `domains`
    /// (exact match or strict subdomain match — blocks `not-feishu.cn` and
    /// `feishu.cn.evil.com`).
    nonisolated static func isAllowed(_ url: URL, domains: [String]) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              var host = url.host?.lowercased(), !host.isEmpty else {
            return false
        }
        while host.hasSuffix(".") { host.removeLast() }
        host = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if host.isEmpty { return false }

        for raw in domains {
            guard let domain = normalizeDomain(raw) else { continue }
            if host == domain { return true }
            if !host.contains(":"), host.hasSuffix("." + domain) { return true }
        }
        return false
    }

    nonisolated static func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            return false
        }
        return true
    }

    /// A local HTML file (.html, .htm, .xhtml) opened from Finder, dropped
    /// on the app or reached from a page. It follows the same rule as a
    /// non-allowlisted web address: hand it to the chosen external browser.
    nonisolated static func isLocalHTML(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        return ["html", "htm", "xhtml"].contains(url.pathExtension.lowercased())
    }

    // MARK: - Blue list resolution

    var appRuleList: [AppRule] {
        appRules.map { AppRule(domain: $0.key, bundleID: $0.value) }
            .sorted { $0.domain.localizedStandardCompare($1.domain) == .orderedAscending }
    }

    func resolvedAppURL(for bundleID: String) -> URL? {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != Bundle.main.bundleIdentifier else { return nil }
        if let resolveAppHook { return resolveAppHook(trimmed) }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: trimmed)
    }

    func appIcon(for bundleID: String) -> NSImage? {
        guard let appURL = resolvedAppURL(for: bundleID) else { return nil }
        return NSWorkspace.shared.icon(forFile: appURL.path)
    }

    func appDisplayName(for bundleID: String) -> String {
        if let appURL = resolvedAppURL(for: bundleID) {
            return FileManager.default.displayName(atPath: appURL.path)
                .replacingOccurrences(of: ".app", with: "")
        }
        return bundleID
    }

    func isAppAvailable(_ bundleID: String) -> Bool {
        resolvedAppURL(for: bundleID) != nil
    }

    /// Most specific matching blue-list rule whose target app is installed.
    private func resolvedBlueTarget(for url: URL) -> (domain: String, bundleID: String, appURL: URL)? {
        guard enabled, Self.isWebURL(url) else { return nil }
        var candidates: [(domain: String, bundleID: String)] = []
        for (domain, rawBundle) in appRules {
            let bundleID = rawBundle.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !bundleID.isEmpty, Self.isAllowed(url, domains: [domain]) else { continue }
            candidates.append((domain, bundleID))
        }
        candidates.sort { $0.domain.count > $1.domain.count }
        for candidate in candidates {
            if let appURL = resolvedAppURL(for: candidate.bundleID) {
                return (candidate.domain, candidate.bundleID, appURL)
            }
        }
        return nil
    }

    private func loopKey(_ url: URL) -> String {
        var host = url.host?.lowercased() ?? ""
        while host.hasSuffix(".") { host.removeLast() }
        return host
    }

    private func isRecentBlueHandoff(_ url: URL) -> Bool {
        guard let last = lastBlueHandoff else { return false }
        let elapsed = ProcessInfo.processInfo.systemUptime - last.at
        return last.key == loopKey(url) && elapsed < Self.blueLoopWindow
    }

    private func rememberBlueHandoff(_ url: URL, bundleID: String) {
        lastBlueHandoff = (loopKey(url), bundleID, ProcessInfo.processInfo.systemUptime)
    }

    /// Whether a navigation/link to `url` must be sent out of this app
    /// (to its blue-list app, the external browser, or both).
    func shouldRouteExternally(_ url: URL, isManualInput: Bool = false) -> Bool {
        guard enabled else { return false }
        let isWeb = Self.isWebURL(url)
        if isWeb, resolvedBlueTarget(for: url) != nil {
            if isManualInput {
                // Manual address-bar input always follows the blue list.
                lastBlueHandoff = nil
                return true
            }
            if !isRecentBlueHandoff(url) { return true }
            // The target app bounced the same link straight back: ignore the
            // blue rule briefly so the two apps cannot ping-pong.
        }
        if isManualInput && !routeManualInput { return false }
        if Self.isLocalHTML(url) { return true }
        guard isWeb else { return false }
        return !Self.isAllowed(url, domains: allowedDomains)
    }

    // MARK: - Domain mutations

    @discardableResult
    func addDomains(from rawText: String) -> Int {
        let parsed = Self.parseDomains(from: rawText)
        var added = 0
        var next = allowedDomains
        for domain in parsed where !next.contains(domain) {
            next.append(domain)
            added += 1
        }
        if added > 0 { allowedDomains = next }
        // Adding a domain to the allowlist moves it out of any exact blue rule.
        let movedBlue = parsed.filter { appRules[$0] != nil }
        if !movedBlue.isEmpty {
            var rules = appRules
            for domain in movedBlue { rules.removeValue(forKey: domain) }
            appRules = rules
        }
        return added
    }

    func removeDomain(_ domain: String) {
        allowedDomains.removeAll { $0 == domain }
    }

    @discardableResult
    func addAppRules(from rawText: String, bundleID: String) -> Int {
        let parsed = Self.parseDomains(from: rawText)
        let id = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !parsed.isEmpty, !id.isEmpty else { return 0 }
        var rules = appRules
        for domain in parsed { rules[domain] = id }
        appRules = rules
        allowedDomains.removeAll { parsed.contains($0) }
        return parsed.count
    }

    func setAppBundle(_ bundleID: String, for domain: String) {
        guard let normalized = Self.normalizeDomain(domain) else { return }
        let id = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return }
        var rules = appRules
        rules[normalized] = id
        appRules = rules
    }

    func removeAppRule(_ domain: String) {
        var rules = appRules
        rules.removeValue(forKey: domain)
        appRules = rules
    }

    func resetToDefaults() {
        appRules = [:]
        allowedDomains = Self.defaultDomains
        browserBundleID = Self.defaultBrowserBundleID
        routeManualInput = true
    }

    // MARK: - Import / Export

    func currentConfig() -> Config {
        Config(
            version: 1,
            enabled: enabled,
            allowedDomains: allowedDomains,
            externalBrowserBundleID: browserBundleID,
            routeManualInput: routeManualInput,
            appRules: appRules.isEmpty ? nil : appRules
        )
    }

    func exportJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(currentConfig())
    }

    /// Imports either a full `Config` JSON object or a simple JSON string array
    /// of domains (e.g. `["feishu.cn", "docs.qq.com"]`).
    @discardableResult
    func importJSON(_ data: Data) throws -> Config {
        let decoder = JSONDecoder()
        if let decoded = try? decoder.decode(Config.self, from: data) {
            let normalized = Self.normalizeList(decoded.allowedDomains)
            let normalizedRules = Self.normalizeRules(decoded.appRules ?? [:])
            enabled = decoded.enabled
            appRules = normalizedRules
            allowedDomains = normalized.filter { normalizedRules[$0] == nil }
            let trimmedBrowser = decoded.externalBrowserBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedBrowser.isEmpty { browserBundleID = trimmedBrowser }
            routeManualInput = decoded.routeManualInput
            return currentConfig()
        }
        if let domainArray = try? decoder.decode([String].self, from: data) {
            let normalized = Self.normalizeList(domainArray)
            guard !normalized.isEmpty else {
                throw ImportError.noValidDomains
            }
            var rules = appRules
            for domain in normalized { rules.removeValue(forKey: domain) }
            appRules = rules
            allowedDomains = normalized
            return currentConfig()
        }
        throw ImportError.invalidFormat
    }

    enum ImportError: LocalizedError {
        case invalidFormat
        case noValidDomains

        var errorDescription: String? {
            switch self {
            case .invalidFormat: return "配置文件格式无法识别，请选择导出的 JSON 文件或域名数组 JSON。"
            case .noValidDomains: return "文件中没有找到有效的域名。"
            }
        }
    }

    // MARK: - External browser discovery & launching (no self-loop, no focus steal)

    static func installedBrowsers() -> [BrowserChoice] {
        var choices = InstalledBrowsers.all().map {
            BrowserChoice(id: $0.id, name: $0.name, path: $0.path)
        }

        // Ensure the default browser appears even if LaunchServices didn't list it.
        if !choices.contains(where: { $0.id == defaultBrowserBundleID }),
           let fallbackURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: defaultBrowserBundleID) {
            choices.append(BrowserChoice(id: defaultBrowserBundleID, name: defaultBrowserFallbackName, path: fallbackURL))
        }

        return choices.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var targetBrowserDisplayName: String {
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: browserBundleID) {
            return FileManager.default.displayName(atPath: appURL.path).replacingOccurrences(of: ".app", with: "")
        }
        if browserBundleID == Self.defaultBrowserBundleID { return Self.defaultBrowserFallbackName }
        return browserBundleID
    }

    var openMenuLabel: String {
        "在 \(targetBrowserDisplayName) 中打开"
    }

    /// Resolves the target external browser URL safely (never returns this app).
    private func resolveExternalBrowserURL() -> (bundleID: String, url: URL)? {
        let selfID = Bundle.main.bundleIdentifier
        if !browserBundleID.isEmpty,
           browserBundleID != selfID,
           let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: browserBundleID) {
            return (browserBundleID, appURL)
        }
        if let first = Self.installedBrowsers().first {
            return (first.id, first.path)
        }
        return nil
    }

    /// Opens an http/https URL in its blue-list app when one matches and is
    /// installed; otherwise in the configured external browser. Local HTML
    /// files always go to the external browser. NEVER uses bare
    /// `NSWorkspace.shared.open(url)` (which would loop back if this app is
    /// the system default browser).
    @discardableResult
    func openExternally(_ url: URL, ignoringBlueList: Bool = false) -> Bool {
        guard Self.isWebURL(url) || Self.isLocalHTML(url) else { return false }

        var blueTarget: (bundleID: String, appURL: URL)?
        if !ignoringBlueList, Self.isWebURL(url), !isRecentBlueHandoff(url),
           let match = resolvedBlueTarget(for: url) {
            blueTarget = (match.bundleID, match.appURL)
        }
        let targetBundleID = blueTarget?.bundleID ?? browserBundleID
        if blueTarget != nil {
            rememberBlueHandoff(url, bundleID: targetBundleID)
        }

        if let openExternalHook {
            return openExternalHook(url, targetBundleID)
        }

        if Store.testing || getenv("SEARCH_PROBE") != nil {
            Browser.handedOff.append("external-router: \(url.absoluteString) -> \(targetBundleID)")
            return true
        }

        if let blueTarget {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            configuration.addsToRecentItems = false
            NSWorkspace.shared.open([url], withApplicationAt: blueTarget.appURL, configuration: configuration) { _, _ in }
            return true
        }

        guard let target = resolveExternalBrowserURL() else {
            return false
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.addsToRecentItems = false
        NSWorkspace.shared.open([url], withApplicationAt: target.url, configuration: configuration) { _, _ in }
        return true
    }

    /// Opens `https://<domain>/` with the app assigned to that blue-list rule.
    @discardableResult
    func testAppRule(_ domain: String) -> Bool {
        guard let bundleID = appRules[domain],
              let appURL = resolvedAppURL(for: bundleID),
              let url = URL(string: "https://\(domain)/") else { return false }
        if Store.testing || getenv("SEARCH_PROBE") != nil {
            Browser.handedOff.append("external-router: \(url.absoluteString) -> \(bundleID)")
            return true
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.addsToRecentItems = false
        NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: configuration) { _, _ in }
        return true
    }

    // MARK: - File panels

    func presentExportPanel(status: @escaping (String) -> Void) {
        do {
            let data = try exportJSON()
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.canCreateDirectories = true
            panel.nameFieldStringValue = "云文档-路由配置.json"
            panel.title = "导出路由配置"
            guard panel.runModal() == .OK, let dest = panel.url else { return }
            try data.write(to: dest, options: .atomic)
            status("已导出配置（\(allowedDomains.count) 个白名单域名，\(appRules.count) 条蓝名单）")
        } catch {
            status("导出失败：\(error.localizedDescription)")
        }
    }

    func presentImportPanel(status: @escaping (String) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.title = "导入路由配置"
        guard panel.runModal() == .OK, let source = panel.url else { return }
        do {
            let data = try Data(contentsOf: source)
            let config = try importJSON(data)
            status("已导入配置（\(config.allowedDomains.count) 个白名单域名，\(config.appRules?.count ?? 0) 条蓝名单）")
        } catch {
            status("导入失败：\(error.localizedDescription)")
        }
    }
}

// MARK: - Settings UI

struct ExternalBrowserRouterSettings: View {
    @ObservedObject var router: ExternalBrowserRouter
    @State private var inputText = ""
    @State private var appInputText = ""
    @State private var statusText: String?
    @State private var browsers: [ExternalBrowserRouter.BrowserChoice] = ExternalBrowserRouter.installedBrowsers()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rule()
            Line("外部浏览器", "未命中蓝名单且不在白名单内的 http/https 链接将直接交给该浏览器") {
                Picker("外部浏览器", selection: $router.browserBundleID) {
                    ForEach(browsers) { app in
                        Text(app.name).tag(app.id)
                    }
                    if !browsers.contains(where: { $0.id == router.browserBundleID }) {
                        Text(router.targetBrowserDisplayName).tag(router.browserBundleID)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
                Pill("选择其他应用…") { chooseBrowser() }
            }

            Rule()
            Line("地址栏输入也遵循白名单", "关闭后，仅拦截外部唤起与页面跳转，手动输入可在当前窗口打开（蓝名单域名除外）") {
                Switch(on: $router.routeManualInput)
            }

            Rule()
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("蓝名单（指定 App 打开）")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Text("\(router.appRules.count) 条")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                }

                if router.appRules.isEmpty {
                    Text("当前没有蓝名单。添加后，匹配域名的链接会直接交给指定 App，不在「云文档」内打开。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .padding(.vertical, 4)
                } else {
                    ForEach(router.appRuleList) { rule in
                        HStack(spacing: 8) {
                            Text(rule.domain)
                                .font(.system(size: 12.5, design: .monospaced))
                                .foregroundStyle(Palette.ink)
                            Spacer()
                            if let icon = router.appIcon(for: rule.bundleID) {
                                Image(nsImage: icon)
                                    .resizable()
                                    .interpolation(.high)
                                    .frame(width: 16, height: 16)
                            }
                            Text(router.appDisplayName(for: rule.bundleID))
                                .font(.system(size: 12))
                                .foregroundStyle(router.isAppAvailable(rule.bundleID) ? Palette.ink : Palette.muted)
                                .lineLimit(1)
                            Pill("测试") { testBlueRule(rule) }
                            Pill("更换") { chooseBlueApp(for: rule.domain) }
                            Pill("移除") {
                                router.removeAppRule(rule.domain)
                                statusText = "已移除蓝名单 \(rule.domain)"
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                HStack(spacing: 8) {
                    TextField("输入域名，如 feishu.cn（支持逗号/换行批量）", text: $appInputText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Palette.wash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .onSubmit { chooseBlueApp() }
                    Pill("选择应用并添加") { chooseBlueApp() }
                        .disabled(ExternalBrowserRouter.parseDomains(from: appInputText).isEmpty)
                        .opacity(ExternalBrowserRouter.parseDomains(from: appInputText).isEmpty ? 0.5 : 1)
                }

                Text("说明：蓝名单优先于白名单和外部浏览器，支持子域名匹配。同一域名加入蓝名单后会从白名单移出；地址栏手动输入同样生效。目标 App 未安装时会自动回退；若 App 不接收链接并交回默认浏览器，短时间内不会重复跳转。")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Rule()
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("允许在「云文档」内打开的域名")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Text("\(router.allowedDomains.count) 个")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                }

                if router.allowedDomains.isEmpty {
                    Text("当前白名单为空，所有网页链接都会跳转至外部浏览器。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .padding(.vertical, 4)
                } else {
                    ForEach(router.allowedDomains, id: \.self) { domain in
                        HStack(spacing: 8) {
                            Text(domain)
                                .font(.system(size: 12.5, design: .monospaced))
                                .foregroundStyle(Palette.ink)
                            Text("含 *.\(domain)")
                                .font(.system(size: 11))
                                .foregroundStyle(Palette.muted)
                            Spacer()
                            Pill("移除") {
                                router.removeDomain(domain)
                                statusText = "已移除 \(domain)"
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                HStack(spacing: 8) {
                    TextField("输入或粘贴域名，如 docs.qq.com（支持逗号/换行批量）", text: $inputText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Palette.wash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .onSubmit(addFromField)
                    Pill("添加", action: addFromField)
                        .disabled(ExternalBrowserRouter.parseDomains(from: inputText).isEmpty)
                        .opacity(ExternalBrowserRouter.parseDomains(from: inputText).isEmpty ? 0.5 : 1)
                }

                HStack(spacing: 8) {
                    Pill("从剪贴板批量添加") { pasteFromClipboard() }
                    Pill("导入 JSON…") { router.presentImportPanel { statusText = $0 } }
                    Pill("导出 JSON…") { router.presentExportPanel { statusText = $0 } }
                    Spacer()
                    Pill("恢复默认") {
                        router.resetToDefaults()
                        statusText = "已恢复默认配置"
                    }
                }

                if let statusText {
                    Text(statusText)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                }

                Text("说明：仅匹配 http/https 主框架跳转，会自动忽略图片/脚本等子资源；feishu.cn 会同时匹配 my.feishu.cn，但不会误匹配 not-feishu.cn 或 feishu.cn.evil.com。蓝名单优先于白名单和外部浏览器。本地 HTML 文件交给外部浏览器打开。")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .onAppear { browsers = ExternalBrowserRouter.installedBrowsers() }
    }

    private func chooseBrowser() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.message = "选择用于打开外部链接的浏览器应用（.app）"
        panel.prompt = "选择"
        guard panel.runModal() == .OK, let appURL = panel.url,
              let id = Bundle(url: appURL)?.bundleIdentifier, !id.isEmpty else { return }
        if !browsers.contains(where: { $0.id == id }) {
            let name = FileManager.default.displayName(atPath: appURL.path)
                .replacingOccurrences(of: ".app", with: "")
            browsers.append(ExternalBrowserRouter.BrowserChoice(id: id, name: name, path: appURL))
            browsers.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        router.browserBundleID = id
    }

    private func chooseBlueApp(for existingDomain: String? = nil) {
        let domains = ExternalBrowserRouter.parseDomains(from: existingDomain ?? appInputText)
        guard !domains.isEmpty else {
            statusText = "请先输入有效域名"
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.message = "选择用于打开 \(domains.joined(separator: "、")) 的应用（.app）"
        panel.prompt = "选择"
        guard panel.runModal() == .OK else { return }
        guard let appURL = panel.url,
              let bundleID = Bundle(url: appURL)?.bundleIdentifier, !bundleID.isEmpty else {
            statusText = "该应用缺少 Bundle ID，无法添加"
            return
        }
        if let existingDomain {
            router.setAppBundle(bundleID, for: existingDomain)
            statusText = "已将 \(existingDomain) 改为用 \(router.appDisplayName(for: bundleID)) 打开"
            return
        }
        let whitelistOverlap = domains.filter { router.allowedDomains.contains($0) }
        let count = router.addAppRules(from: domains.joined(separator: "\n"), bundleID: bundleID)
        let appName = router.appDisplayName(for: bundleID)
        appInputText = ""
        if whitelistOverlap.isEmpty {
            statusText = "已添加 \(count) 条蓝名单：\(domains.joined(separator: "、")) → \(appName)"
        } else {
            statusText = "已添加 \(count) 条蓝名单：\(domains.joined(separator: "、")) → \(appName)（已从白名单移出 \(whitelistOverlap.count) 个）"
        }
    }

    private func testBlueRule(_ rule: ExternalBrowserRouter.AppRule) {
        let name = router.appDisplayName(for: rule.bundleID)
        if router.testAppRule(rule.domain) {
            statusText = "已尝试用 \(name) 打开 https://\(rule.domain)/"
        } else {
            statusText = "未找到 \(name)，无法测试"
        }
    }

    private func addFromField() {
        let parsed = ExternalBrowserRouter.parseDomains(from: inputText)
        let movedBlue = parsed.filter { router.appRules[$0] != nil }.count
        let added = router.addDomains(from: inputText)
        let parsedCount = parsed.count
        if added > 0 {
            statusText = movedBlue > 0
                ? "已添加 \(added) 个域名（\(movedBlue) 个已从蓝名单移出）"
                : "已添加 \(added) 个域名"
            inputText = ""
        } else if parsedCount > 0 {
            statusText = "这些域名已在白名单中"
            inputText = ""
        } else {
            statusText = "未识别到有效域名"
        }
    }

    private func pasteFromClipboard() {
        guard let content = NSPasteboard.general.string(forType: .string), !content.isEmpty else {
            statusText = "剪贴板中没有文本"
            return
        }
        // Support pasting either JSON array/config or plain multi-line/comma-separated text.
        if let data = content.data(using: .utf8),
           let array = try? JSONDecoder().decode([String].self, from: data) {
            let added = router.addDomains(from: array.joined(separator: "\n"))
            statusText = added > 0 ? "已从剪贴板导入 \(added) 个域名" : "剪贴板中的域名已在白名单中"
            return
        }
        let added = router.addDomains(from: content)
        statusText = added > 0 ? "已从剪贴板添加 \(added) 个域名" : "未新增域名（可能为空或已存在）"
    }
}
