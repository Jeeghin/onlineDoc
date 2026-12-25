import AppKit
import SwiftUI
import UniformTypeIdentifiers

// External browser allowlist router for 「云文档」.
//
// Keeps navigation inside this app only for configured domains (default:
// feishu.cn, mp.weixin.qq.com and docs.qq.com with their subdomains). Every
// other http/https link is handed directly to the chosen external browser
// (default: Safari)
// by explicit bundle identifier — never via bare NSWorkspace.shared.open(url),
// which would loop back into this app if it is the system default browser.

@MainActor
final class ExternalBrowserRouter: ObservableObject {
    static let shared = ExternalBrowserRouter()

    nonisolated static let enabledKey = "externalRouter.enabled"
    nonisolated static let domainsKey = "externalRouter.domains"
    nonisolated static let browserBundleIDKey = "externalRouter.browserBundleID"
    nonisolated static let routeManualInputKey = "externalRouter.routeManualInput"

    nonisolated static let defaultDomains = ["feishu.cn", "mp.weixin.qq.com", "docs.qq.com", "gemini.google.com", "deepseek.com"]
    nonisolated static let defaultBrowserBundleID = "com.apple.Safari"
    nonisolated static let defaultBrowserFallbackName = "Safari"

    struct Config: Codable, Equatable {
        var version: Int = 1
        var enabled: Bool
        var allowedDomains: [String]
        var externalBrowserBundleID: String
        var routeManualInput: Bool
    }

    struct BrowserChoice: Identifiable, Equatable {
        let id: String // bundle identifier
        let name: String
        let path: URL
    }

    private let store: UserDefaults
    private let openExternalHook: ((URL, String) -> Bool)?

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

    init(store: UserDefaults = Store.settings, openExternalHook: ((URL, String) -> Bool)? = nil) {
        self.store = store
        self.openExternalHook = openExternalHook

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

    /// Whether a navigation/link to `url` must be sent to the external browser.
    func shouldRouteExternally(_ url: URL, isManualInput: Bool = false) -> Bool {
        guard enabled else { return false }
        if isManualInput && !routeManualInput { return false }
        if Self.isLocalHTML(url) { return true }
        guard Self.isWebURL(url) else { return false }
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
        return added
    }

    func removeDomain(_ domain: String) {
        allowedDomains.removeAll { $0 == domain }
    }

    func resetToDefaults() {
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
            routeManualInput: routeManualInput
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
            enabled = decoded.enabled
            allowedDomains = normalized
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

    /// Opens an http/https URL directly in the configured external browser.
    /// Does NOT activate this app and NEVER uses bare `NSWorkspace.shared.open(url)`
    /// (which would loop back if this app is set as the system default browser).
    @discardableResult
    func openExternally(_ url: URL) -> Bool {
        guard Self.isWebURL(url) || Self.isLocalHTML(url) else { return false }

        if let openExternalHook {
            return openExternalHook(url, browserBundleID)
        }

        if Store.testing || getenv("SEARCH_PROBE") != nil {
            Browser.handedOff.append("external-router: \(url.absoluteString) -> \(browserBundleID)")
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

    // MARK: - File panels

    func presentExportPanel(status: @escaping (String) -> Void) {
        do {
            let data = try exportJSON()
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.canCreateDirectories = true
            panel.nameFieldStringValue = "云文档-白名单配置.json"
            panel.title = "导出白名单配置"
            guard panel.runModal() == .OK, let dest = panel.url else { return }
            try data.write(to: dest, options: .atomic)
            status("已导出配置（\(allowedDomains.count) 个域名）")
        } catch {
            status("导出失败：\(error.localizedDescription)")
        }
    }

    func presentImportPanel(status: @escaping (String) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.title = "导入白名单配置"
        guard panel.runModal() == .OK, let source = panel.url else { return }
        do {
            let data = try Data(contentsOf: source)
            let config = try importJSON(data)
            status("已导入 \(config.allowedDomains.count) 个域名")
        } catch {
            status("导入失败：\(error.localizedDescription)")
        }
    }
}

// MARK: - Settings UI

struct ExternalBrowserRouterSettings: View {
    @ObservedObject var router: ExternalBrowserRouter
    @State private var inputText = ""
    @State private var statusText: String?
    @State private var browsers: [ExternalBrowserRouter.BrowserChoice] = ExternalBrowserRouter.installedBrowsers()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rule()
            Line("外部浏览器", "非白名单的 http/https 链接将直接交给该浏览器，不抢占前台") {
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
            Line("地址栏输入也遵循白名单", "关闭后，仅拦截外部唤起与页面跳转，手动输入可在当前窗口打开") {
                Switch(on: $router.routeManualInput)
            }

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

                Text("说明：仅匹配 http/https 主框架跳转，会自动忽略图片/脚本等子资源；feishu.cn 会同时匹配 my.feishu.cn，但不会误匹配 not-feishu.cn 或 feishu.cn.evil.com。本地 HTML 文件也会交给外部浏览器打开。")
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

    private func addFromField() {
        let added = router.addDomains(from: inputText)
        let parsedCount = ExternalBrowserRouter.parseDomains(from: inputText).count
        if added > 0 {
            statusText = "已添加 \(added) 个域名"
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
