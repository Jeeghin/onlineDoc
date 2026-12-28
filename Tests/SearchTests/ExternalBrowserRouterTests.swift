import Foundation
import Testing
@testable import Search

@MainActor
struct ExternalBrowserRouterTests {
    private func makeRouter() -> (ExternalBrowserRouter, UserDefaults, String) {
        let suite = "com.officecommun.search.router-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let router = ExternalBrowserRouter(store: defaults, openExternalHook: { _, _ in true })
        return (router, defaults, suite)
    }

    @Test func defaultAllowlistMatchesFeishuAndBlocksSpoofs() {
        let (router, defaults, suite) = makeRouter()
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(router.enabled == true)
        #expect(router.allowedDomains == ["feishu.cn", "mp.weixin.qq.com", "docs.qq.com", "gemini.google.com", "deepseek.com"])
        #expect(router.browserBundleID == "com.apple.Safari")

        #expect(router.shouldRouteExternally(URL(string: "https://feishu.cn")!) == false)
        #expect(router.shouldRouteExternally(URL(string: "https://my.feishu.cn/drive/me/")!) == false)
        #expect(router.shouldRouteExternally(URL(string: "https://a.b.feishu.cn/docx/123")!) == false)
        #expect(router.shouldRouteExternally(URL(string: "https://FEISHU.CN/wiki/abc")!) == false)

        // Spoofed / look-alike domains must route externally.
        #expect(router.shouldRouteExternally(URL(string: "https://not-feishu.cn")!) == true)
        #expect(router.shouldRouteExternally(URL(string: "https://evilfeishu.cn")!) == true)
        #expect(router.shouldRouteExternally(URL(string: "https://feishu.cn.evil.com/doc")!) == true)
        #expect(router.shouldRouteExternally(URL(string: "https://mp.weixin.qq.com/s/abc")!) == false)
        #expect(router.shouldRouteExternally(URL(string: "https://docs.qq.com/doc/xyz")!) == false)
        #expect(router.shouldRouteExternally(URL(string: "https://gemini.google.com/app/1")!) == false)
        #expect(router.shouldRouteExternally(URL(string: "https://chat.deepseek.com/")!) == false)
        #expect(router.shouldRouteExternally(URL(string: "https://github.com/driceroland/Search")!) == true)
    }

    @Test func ignoresNonHTTPSchemes() {
        let (router, defaults, suite) = makeRouter()
        defer { defaults.removePersistentDomain(forName: suite) }

        for raw in [
            "about:blank",
            "data:text/html,hi",
            "blob:https://github.com/abc",
            "file:///tmp/report.pdf",
            "feishu://open",
            "lark://msg",
            "mailto:test@example.com",
            "chrome-extension://abc/options.html",
        ] {
            let url = URL(string: raw)!
            #expect(router.shouldRouteExternally(url) == false)
        }
    }

    @Test func localHTMLFilesRouteExternally() {
        let (router, defaults, suite) = makeRouter()
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(router.shouldRouteExternally(URL(fileURLWithPath: "/tmp/test.html")) == true)
        #expect(router.shouldRouteExternally(URL(fileURLWithPath: "/tmp/test.HTM")) == true)
        #expect(router.shouldRouteExternally(URL(fileURLWithPath: "/tmp/test.xhtml")) == true)
        #expect(router.shouldRouteExternally(URL(fileURLWithPath: "/tmp/report.pdf")) == false)

        router.routeManualInput = false
        #expect(router.shouldRouteExternally(URL(fileURLWithPath: "/tmp/test.html"), isManualInput: true) == false)
        #expect(router.shouldRouteExternally(URL(fileURLWithPath: "/tmp/test.html"), isManualInput: false) == true)
    }

    @Test func supportsBatchPasteNormalizationAndTencentDocs() {
        let (router, defaults, suite) = makeRouter()
        defer { defaults.removePersistentDomain(forName: suite) }

        let added = router.addDomains(from: """
            *.docs.qq.com, https://www.kdocs.cn/latest；
            feishu.cn
            https://shimo.im/desktop/
            not a domain!
            docs.qq.com
        """)
        #expect(added == 2)
        #expect(router.allowedDomains == ["feishu.cn", "mp.weixin.qq.com", "docs.qq.com", "gemini.google.com", "deepseek.com", "kdocs.cn", "shimo.im"])

        #expect(router.shouldRouteExternally(URL(string: "https://docs.qq.com/sheet/123")!) == false)
        #expect(router.shouldRouteExternally(URL(string: "https://sub.docs.qq.com/doc")!) == false)
        #expect(router.shouldRouteExternally(URL(string: "https://qq.com")!) == true)
        #expect(router.shouldRouteExternally(URL(string: "https://kdocs.cn/l/xyz")!) == false)
        #expect(router.shouldRouteExternally(URL(string: "https://shimo.im/docs/1")!) == false)
    }

    @Test func disabledAndManualInputFlagsWork() {
        let (router, defaults, suite) = makeRouter()
        defer { defaults.removePersistentDomain(forName: suite) }

        let external = URL(string: "https://example.com")!
        #expect(router.shouldRouteExternally(external, isManualInput: true) == true)
        router.routeManualInput = false
        #expect(router.shouldRouteExternally(external, isManualInput: true) == false)
        #expect(router.shouldRouteExternally(external, isManualInput: false) == true)

        router.enabled = false
        #expect(router.shouldRouteExternally(external, isManualInput: false) == false)
    }

    @Test func exportAndImportRoundTripAndPlainArrayImport() throws {
        let (router, defaults, suite) = makeRouter()
        defer { defaults.removePersistentDomain(forName: suite) }

        router.addDomains(from: "notion.so")
        router.addAppRules(from: "example.com", bundleID: "com.example.BlueApp")
        router.browserBundleID = "com.google.Chrome"
        router.routeManualInput = false
        let exported = try router.exportJSON()

        let (other, otherDefaults, otherSuite) = makeRouter()
        defer { otherDefaults.removePersistentDomain(forName: otherSuite) }
        try other.importJSON(exported)
        #expect(other.allowedDomains == ["feishu.cn", "mp.weixin.qq.com", "docs.qq.com", "gemini.google.com", "deepseek.com", "notion.so"])
        #expect(other.appRules == ["example.com": "com.example.BlueApp"])
        #expect(other.browserBundleID == "com.google.Chrome")
        #expect(other.routeManualInput == false)

        let plainArray = Data(#"["https://www.Feishu.cn/a", "*.docs.qq.com", "docs.qq.com"]"#.utf8)
        try other.importJSON(plainArray)
        #expect(other.allowedDomains == ["feishu.cn", "docs.qq.com"])
    }

    @Test func openExternallyCallsHookAndNeverOpensInvalidScheme() {
        var opened: [(URL, String)] = []
        let suite = "com.officecommun.search.router-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let router = ExternalBrowserRouter(store: defaults, openExternalHook: { url, bundleID in
            opened.append((url, bundleID))
            return true
        })

        let webURL = URL(string: "https://github.com")!
        #expect(router.openExternally(webURL) == true)
        #expect(opened.count == 1)
        #expect(opened[0].0 == webURL)
        #expect(opened[0].1 == "com.apple.Safari")

        #expect(router.openExternally(URL(string: "file:///etc/passwd")!) == false)
        #expect(opened.count == 1)

        let htmlURL = URL(fileURLWithPath: "/tmp/local-page.html")
        #expect(router.openExternally(htmlURL) == true)
        #expect(opened.count == 2)
        #expect(opened[1].0 == htmlURL)
        #expect(opened[1].1 == "com.apple.Safari")
    }

    @Test func blueListWinsOverWhitelistAndAppliesToManualInput() {
        let suite = "com.officecommun.search.router-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let blueID = "com.example.BlueApp"
        let router = ExternalBrowserRouter(
            store: defaults,
            openExternalHook: { _, _ in true },
            resolveAppHook: { $0 == blueID ? URL(fileURLWithPath: "/Applications/BlueApp.app") : nil }
        )

        #expect(router.addAppRules(from: "feishu.cn", bundleID: blueID) == 1)
        #expect(router.allowedDomains.contains("feishu.cn") == false)
        #expect(router.shouldRouteExternally(URL(string: "https://my.feishu.cn/docx/1")!) == true)
        #expect(router.shouldRouteExternally(URL(string: "https://feishu.cn")!) == true)
        // Adding the domain back to the whitelist removes the conflicting blue rule.
        #expect(router.addDomains(from: "feishu.cn") == 1)
        #expect(router.appRules["feishu.cn"] == nil)
        #expect(router.shouldRouteExternally(URL(string: "https://feishu.cn")!) == false)
    }

    @Test func blueListHandsOffToSpecificAppAndGuardsLoops() {
        var opened: [(URL, String)] = []
        let suite = "com.officecommun.search.router-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let blueID = "com.example.BlueApp"
        let router = ExternalBrowserRouter(
            store: defaults,
            openExternalHook: { url, bundleID in
                opened.append((url, bundleID))
                return true
            },
            resolveAppHook: { $0 == blueID ? URL(fileURLWithPath: "/Applications/BlueApp.app") : nil }
        )

        #expect(router.addAppRules(from: "feishu.cn, docs.feishu.cn", bundleID: blueID) == 2)
        let doc = URL(string: "https://docs.feishu.cn/docx/abc")!
        #expect(router.shouldRouteExternally(doc) == true)
        #expect(router.openExternally(doc) == true)
        #expect(opened.last?.1 == blueID)

        // The app bounces the same URL straight back: hand it to the external browser instead of ping-ponging.
        #expect(router.shouldRouteExternally(doc) == true)
        #expect(router.openExternally(doc) == true)
        #expect(opened.last?.1 == "com.apple.Safari")

        // The guard covers the whole host briefly, then manual input still follows the blue list.
        let other = URL(string: "https://docs.feishu.cn/docx/other")!
        #expect(router.shouldRouteExternally(other) == true)
        #expect(router.openExternally(other) == true)
        #expect(opened.last?.1 == "com.apple.Safari")
        #expect(router.shouldRouteExternally(other, isManualInput: true) == true)
        #expect(router.openExternally(other) == true)
        #expect(opened.last?.1 == blueID)
    }

    @Test func blueListFallsBackWhenAppIsMissingAndManualInputStillApplies() {
        let suite = "com.officecommun.search.router-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let blueID = "com.example.BlueApp"
        let router = ExternalBrowserRouter(
            store: defaults,
            openExternalHook: { _, _ in true },
            resolveAppHook: { $0 == blueID ? URL(fileURLWithPath: "/Applications/BlueApp.app") : nil }
        )

        // Specific blue rule with a missing app falls through to the parent whitelist.
        router.addAppRules(from: "docs.feishu.cn", bundleID: "com.example.Missing")
        #expect(router.shouldRouteExternally(URL(string: "https://docs.feishu.cn/docx/1")!) == false)

        // A blue rule still routes manually typed URLs when manual whitelist routing is off.
        router.addAppRules(from: "feishu.cn", bundleID: blueID)
        router.routeManualInput = false
        #expect(router.shouldRouteExternally(URL(string: "https://feishu.cn/"), isManualInput: true) == true)
    }
}
