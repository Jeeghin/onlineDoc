import Foundation

/// Defaults for a fresh 「云文档」 install, taken from the maintainer's own
/// 云文档 settings so a new user starts with the same tabs, routing and
/// appearance instead of upstream Search's defaults.
///
/// Only genuine preferences are copied here. Device ids, window frames,
/// last-opened settings page, update timestamps and per-site privacy
/// choices stay per user.
enum ForkDefaults {
    static let appliedKey = "fork.defaults.applied"

    static let values: [String: Any] = [
        // Window / appearance
        "address.pageColour": true,
        "address.shown": false,
        "address.siteOnly": false,
        "bookmarks.bar": false,
        "downloads.button": false,
        "downloads.speed": true,
        "home.theme": "off",
        "motion.snappySpaces": true,
        "sidebar": false,
        "sidebar.settled": true,
        "tabs.address": false,
        "tabs.clearKeepsFront": true,
        "tabs.compact": true,
        "tabs.copySelectedAddresses": false,
        "tabs.doubleClickTitleBar": true,
        "tabs.highContrast": true,
        "tabs.liquid": false,
        "tabs.liquid.pins": true,
        "tabs.outPinless": false,
        "tabs.sleep.dim": true,
        "toolbar.left": false,
        "window.glass": true,
        "window.glass.dark": 0.0,
        "window.glass.pages": false,
        "window.glass.style": "liquid",

        // Features and links
        "agents": false,
        "handoff": true,
        "icloud.default": "new",
        "icloud.sync": true,
        "links.little": true,
        "links.little.tabs": true,
        "links.peek.mission": true,
        "passkeys": false,
        "sidepanel.width": 640.0,
        "spaces.commandNumbers": false,

        // 云文档 routing defaults
        "externalRouter.enabled": true,
        "externalRouter.domains": ["feishu.cn", "mp.weixin.qq.com", "docs.qq.com", "gemini.google.com", "deepseek.com"],
        "externalRouter.browserBundleID": "com.apple.Safari",
        "externalRouter.routeManualInput": true,

        // Mouse gestures: in-app on, global off until the user grants
        // Accessibility and turns it on; trail blue, 4 pt.
        "mouseGestures.enabled": true,
        "mouseGestures.global": false,
        "mouseGestures.color": "#0A84FF",
        "mouseGestures.width": 4.0,

        // The fork opens straight into the browser: no welcome, no update card.
        "welcomed": true,
        "whatsnew.seen": UpstreamFork.version,
    ]

    /// Seeds a brand-new preferences domain once. Existing users keep their
    /// current preferences untouched.
    static func seedIfNeeded(into store: UserDefaults, bundleID: String?) {
        guard !store.bool(forKey: appliedKey) else { return }
        defer { store.set(true, forKey: appliedKey) }

        let domain = bundleID.flatMap { store.persistentDomain(forName: $0) } ?? [:]
        let hasUserPreferences = domain.keys.contains { key in
            !key.hasPrefix("NS") && !key.hasPrefix("Web") && !key.hasPrefix("Apple")
                && !key.hasPrefix("com.apple") && key != "carried" && key != "carried.onlinedocs"
                && key != appliedKey
        }
        guard !hasUserPreferences else { return }
        for (key, value) in values { store.set(value, forKey: key) }
    }
}
