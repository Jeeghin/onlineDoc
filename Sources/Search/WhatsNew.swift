import SwiftUI

// What's new, once, after an update.
//
// The first time a newer version opens, a small calm card says how many
// new features and changes and how many fixes it brought, with one button
// to Settings › What's New and a Close (27 Nov 2026: a list of switches
// to decide on was stressful, a reply on X). Every new setting keeps its
// default, so nobody has to decide anything. Closed, it doesn't come back
// for that version. Not after a fresh install: the welcome is for that.
// Every version's notes are in Settings › About › What's New…
//
// Settings › What's New, at the top of its sections, lists the settings
// the last update added or changed, each its live row, and a short line
// for each notable change with no setting; a dot on it until it's opened.
//
// A release edits `releases` (its counts from CHANGELOG, its SettingsIndex
// ids and lines; WhatsNewTests checks them) and `notes` (what it brought).
// `toggles` is the older record of every switch that came off by default,
// version by version; the card no longer shows it.

enum WhatsNew {
    /// A switch the card offers: the same setting as in Settings.
    struct Toggle {
        let title: String
        let detail: String
        /// The version it came in.
        let since: String
        let get: @MainActor (Preferences) -> Bool
        let set: @MainActor (Preferences, Bool) -> Void
        /// Whether it can do anything now: a switch that needs another one
        /// on stays off the card until it is.
        var shown: @MainActor (Preferences) -> Bool = { _ in true }
        /// First on every card while it is off, whatever its version.
        var lead = false
        /// Its row in Settings (SettingsIndex), for What's New's Worth a look.
        var settingsID: String? = nil
    }

    /// A version that has a card.
    struct Release {
        let version: String
        /// Its CHANGELOG section's lines under Added and Changed, and under
        /// Fixed: the card's one sentence (WhatsNewTests holds them to the
        /// CHANGELOG). Nil until the version has its section.
        var changes: Int? = nil
        var fixes: Int? = nil
        /// Settings › What's New: the SettingsIndex rows it added or
        /// changed, each drawn as its live row, in this order.
        var settings: [String] = []
        /// And a short line for each notable change with no setting.
        var lines: [String] = []
        /// What the card and Settings › What's New open with: four to six
        /// things the person will notice, each a symbol, a short title and
        /// one plain sentence (WhatsNewTests holds the count and the symbols).
        var highlights: [Highlight] = []
    }

    /// One thing a release changed, in the user's words.
    struct Highlight: Equatable {
        let symbol: String
        let title: String
        let text: String
    }

    /// Every switch worth meeting, the leading ones first, then oldest
    /// last. The card shows the leading ones still off, this version's, and
    /// the older ones still off. Only switches that are off unless turned
    /// on: the ones on for everyone who never touched them since 25 Nov 2026
    /// (HTTPS first, video keys, smooth wheel, the loading line, unread
    /// counts, swipe back closes, Home tiles, site styles, commands, Capture,
    /// pin folders) left the card then, so turning one off isn't asked about
    /// again.
    static let toggles: [Toggle] = [
        // Leading, in this order (see the top of this file).
        Toggle(title: "Sync with iCloud", detail: "Your tabs, pins and spaces on your iPhone and your other Macs, end-to-end encrypted.",
               since: "1.0.16", get: { _ in ICloudSync.shared.on },
               set: { _, on in on ? ICloudSync.shared.turnOnOrWait() : ICloudSync.shared.turnOff() },
               lead: true, settingsID: "icloud"),
        Toggle(title: "Handoff to your iPhone", detail: "The page in front comes up in your iPhone's and iPad's app switcher.",
               since: "1.0.16", get: { $0.handoff }, set: { $0.handoff = $1 }, lead: true, settingsID: "handoff"),
    ] + (AI.shipped ? [
        Toggle(title: "AI on pages", detail: "Summarize a page or ask about it. Choose where it runs in Settings › AI.",
               since: "1.0.5", get: { $0.ai }, set: { $0.ai = $1 }),
    ] : []) + [
        Toggle(title: "Open pins stay under a folded folder", detail: "Its pages you have open stay listed under its heading, as in Arc, until ⌘W.",
               since: "1.0.30", get: { $0.folderKeepsOpen }, set: { $0.folderKeepsOpen = $1 },
               shown: { $0.sidebar && $0.listsPins }, settingsID: "pins.folderKeepsOpen"),

        Toggle(title: "⌘T opens after current too", detail: "With New tab position on After current, ⌘T's new tab goes right after the tab you're on.",
               since: "1.0.27", get: { $0.newTabAfterCurrent }, set: { $0.newTabAfterCurrent = $1 },
               shown: { $0.newTabPlace == .next }, settingsID: "tabs.newAfterCurrent"),

        Toggle(title: "Window buttons beside the tabs in full screen", detail: "Close and leave full screen without the pointer going to the top.",
               since: "1.0.25", get: { $0.lightsInFullScreen }, set: { $0.lightsInFullScreen = $1 }, settingsID: "window.lightsFullScreen"),

        Toggle(title: "Float the hidden column as a card", detail: "Edge to edge, the column comes out over the page as a rounded card.",
               since: "1.0.25", get: { $0.floatingColumn }, set: { $0.floatingColumn = $1 },
               shown: { $0.sidebar && !$0.cards }, settingsID: "sidebar.floating"),

        Toggle(title: "A slash on a pinned row away from its page", detail: "Icon, /, then the page you're on, as in Arc.",
               since: "1.0.25", get: { $0.pinSlash }, set: { $0.pinSlash = $1 },
               shown: { $0.sidebar && $0.listsPins }, settingsID: "pins.slash"),

        Toggle(title: "Preview every tab on hover", detail: "The card pins show, for any tab in the column too.",
               since: "1.0.25", get: { $0.tabPreviews }, set: { $0.tabPreviews = $1 },
               shown: { $0.sidebar }, settingsID: "tabs.preview"),

        Toggle(title: "Clear keeps the tab you're on", detail: "The first click keeps the tab on screen and any tabs you've picked.",
               since: "1.0.25", get: { $0.clearKeepsFront }, set: { $0.clearKeepsFront = $1 }, settingsID: "tabs.clearKeepsFront"),

        Toggle(title: "⌘T always opens another tab", detail: "Even with an empty new tab already open, as in Safari.",
               since: "1.0.25", get: { $0.newTabEveryTime }, set: { $0.newTabEveryTime = $1 }),

        Toggle(title: "Escape stops a page that is loading", detail: "Once nothing else is up for Escape to put away, as in Safari.",
               since: "1.0.25", get: { $0.escapeStopsLoading }, set: { $0.escapeStopsLoading = $1 }),

        Toggle(title: "Tab highlights each item on a page", detail: "Tab goes to every link too, not only to fields and buttons, as in Safari.",
               since: "1.0.25", get: { $0.tabHighlightsLinks }, set: { $0.tabHighlightsLinks = $1 }),

        Toggle(title: "Cards and addresses saved in 云文档", detail: "Under a checkout's boxes after Touch ID. The security code is never kept.",
               since: "1.0.25", get: { $0.fillsCards }, set: { prefs, on in if !on || CardKeeper.usable { prefs.fillsCards = on } },
               settingsID: "cards.fill"),

        Toggle(title: "Keep media keys on a paused tab", detail: "The play key and AirPods stay with the tab you paused, with 云文档 in the background.",
               since: "1.0.25", get: { $0.keepsMediaKeys }, set: { $0.keepsMediaKeys = $1 }, settingsID: "media.keepKeys"),

        Toggle(title: "Sleep pages that save by themselves", detail: "Google Docs, Sheets and Slides sleep like other tabs, even with something typed in them.",
               since: "1.0.25", get: { $0.sleepsSelfSaving }, set: { $0.sleepsSelfSaving = $1 }),

        Toggle(title: "Close button in the middle of the icon", detail: "With icons only, a big × on the tab you're on as soon as the pointer is over it.",
               since: "1.0.25", get: { $0.iconCrossInMiddle }, set: { $0.iconCrossInMiddle = $1 },
               shown: { $0.sidebar && $0.sideIcons }, settingsID: "sidebar.icons.crossMiddle"),

        Toggle(title: "The address field from any app, in 云文档 too", detail: "Your key brings the same floating field up with 云文档 in front.",
               since: "1.0.25", get: { $0.launcherInSearch }, set: { $0.launcherInSearch = $1 },
               shown: { $0.launcher && $0.launcherKey != nil }, settingsID: "launcher.inSearch"),

        Toggle(title: "Address bar above the page", detail: "With the tabs down a side, the address in a row of its own across the page's top, as in Chrome.",
               since: "1.0.23", get: { $0.addressPlace == .page }, set: { $0.addressPlace = $1 ? .page : .side },
               shown: { $0.addressLine && $0.sidebar }),

        Toggle(title: "Peek into folded folders", detail: "Rest the pointer on a folded pin folder for a list of its pages; a click opens one.",
               since: "1.0.23", get: { $0.pinFolderPeek }, set: { $0.pinFolderPeek = $1 },
               shown: { $0.sidebar && $0.listsPins && $0.pinFolders }),

        Toggle(title: "A pinned row's cross deletes the pin", detail: "The cross takes the pin and its page away in one click; ⇧⌘T brings the page back.",
               since: "1.0.23", get: { $0.pinCrossDeletes }, set: { $0.pinCrossDeletes = $1 },
               shown: { $0.sidebar && $0.listsPins }),

        Toggle(title: "Double-click beside the tabs acts as the title bar", detail: "Zoom, minimise or nothing, as macOS says, instead of a new tab.",
               since: "1.0.23", get: { $0.tabRowDoubleClickLikeTitleBar }, set: { $0.tabRowDoubleClickLikeTitleBar = $1 }),

        Toggle(title: "Loading line along the page's top", detail: "A thin line shows how far a page has loaded.",
               since: "1.0.23", get: { $0.showsLoadingLine }, set: { $0.showsLoadingLine = $1 }),

        Toggle(title: "Site tiles on a new tab", detail: "Small chips of your sites under the address field; add, edit and move them right there.",
               since: "1.0.22", get: { $0.homeTiles }, set: { $0.homeTiles = $1 }),

        Toggle(title: "Screenshots in Downloads", detail: "A screenshot you take shows at the top of the Downloads list, ready to drag onto a page.",
               since: "1.0.22", get: { $0.screenshotsInDownloads }, set: { $0.screenshotsInDownloads = $1 }),

        Toggle(title: "Copy captures only", detail: "Capture… puts the picture on the clipboard and saves no PNG in your downloads folder.",
               since: "1.0.22", get: { $0.copiesCapturesOnly }, set: { $0.copiesCapturesOnly = $1 }),

        Toggle(title: "Move and resize with Hide Elements", detail: "Drag what is outlined to move it, or its right or bottom edge to resize it, kept for the site.",
               since: "1.0.22", get: { $0.hidingShapes }, set: { $0.hidingShapes = $1 }),

        Toggle(title: "Controls over a page in Split View", detail: "A small capsule on the page under the pointer: move it left or right, take it out, or close it.",
               since: "1.0.22", get: { $0.splitControls }, set: { $0.splitControls = $1 }),

        Toggle(title: "Animate downloads", detail: "A new download glides into the downloads button, and a check shows once it's in.",
               since: "1.0.22", get: { $0.animatesDownloads }, set: { $0.animatesDownloads = $1 }),

        Toggle(title: "Double click to rename", detail: "Double-click a tab to rename it, as Rename in its menu does; a click on the tab you're on still edits its address.",
               since: "1.0.22", get: { $0.tabClickRenames }, set: { $0.tabClickRenames = $1 },
               shown: { !$0.iconColumn }),

        Toggle(title: "Backspace goes back", detail: "⌫ goes back a page and ⇧⌫ forward, when you aren't typing in a field.",
               since: "1.0.21", get: { $0.backspaceGoesBack }, set: { $0.backspaceGoesBack = $1 }),

        Toggle(title: "Return takes the top suggestion", detail: "Return goes to the place on top of the field's list as you type, as in Arc's command bar; ↑ lets go of it.",
               since: "1.0.21", get: { $0.returnTakesTop }, set: { $0.returnTakesTop = $1 }),

        Toggle(title: "Links from pins open in a new tab", detail: "A link clicked in a pinned tab opens in a tab of its own, and the pin stays on its page.",
               since: "1.0.20", get: { $0.pinLinksOpenTabs }, set: { $0.pinLinksOpenTabs = $1 }),

        Toggle(title: "Keep the window when its last tab closes", detail: "⌘W on the last, empty tab leaves it there, as in Arc; ⇧⌘W still closes the window.",
               since: "1.0.20", get: { $0.keepWindowAfterLast }, set: { $0.keepWindowAfterLast = $1 }),

        Toggle(title: "Clicking the tab you're on keeps its name", detail: "With the address bar always shown, the address is edited there or with ⌘L.",
               since: "1.0.20", get: { $0.tabClickKeepsName }, set: { $0.tabClickKeepsName = $1 },
               shown: { $0.addressLine && !$0.iconColumn }),

        Toggle(title: "Fade scroll bars", detail: "Thin bars over the page that come up as it scrolls and fade when it stops, even with a mouse.",
               since: "1.0.20", get: { $0.scrollbarsFade }, set: { $0.scrollbarsFade = $1 }),

        Toggle(title: "Bookmarks bar only on new tabs", detail: "The bookmarks bar above a new tab only, gone once a page opens, as in Chrome and Edge.",
               since: "1.0.20", get: { $0.bookmarksNewTabOnly }, set: { $0.bookmarksNewTabOnly = $1 },
               shown: { $0.bookmarksBar && !$0.sideBookmarks }),

        Toggle(title: "Bookmarks bar in the sidebar", detail: "The bookmarks bar at the top of the sidebar, in every space, its folders opening inline.",
               since: "1.0.19", get: { $0.bookmarksInSidebar }, set: { $0.bookmarksInSidebar = $1 }),
        Toggle(title: "The field in the middle of the window", detail: "⌘T's and ⌘L's field centred on the window and higher up, as in Arc.",
               since: "1.0.19", get: { $0.fieldOnWindow }, set: { $0.fieldOnWindow = $1 }),
        Toggle(title: "Touch ID before filling a password", detail: "Touch ID, or your Mac's password, before a saved password goes into a page.",
               since: "1.0.19", get: { $0.asksBeforeFilling }, set: { $0.asksBeforeFilling = $1 }),
        Toggle(title: "Icons only on the bookmarks bar", detail: "Each bookmark its site's icon, its name on hover. Folders keep their names.",
               since: "1.0.19", get: { $0.bookmarksIconsOnly }, set: { $0.bookmarksIconsOnly = $1 },
               shown: { $0.bookmarksBar }),

        Toggle(title: "Sidebar button", detail: "Beside the window's buttons, it hides the sidebar as ⌘S does.",
               since: "1.0.18", get: { $0.foldButton }, set: { $0.foldButton = $1 }),
        Toggle(title: "⌘T finds your open tabs", detail: "As you type in ⌘T's field, a matching open tab or pin comes first.",
               since: "1.0.17", get: { $0.arcTabPopup }, set: { $0.arcTabPopup = $1 },
               shown: { $0.floatingNewTab }),
        Toggle(title: "One button per space", detail: "Every space beside the bookmarks, one click away.",
               since: "1.0.17", get: { $0.spaceButtons }, set: { $0.spaceButtons = $1 },
               shown: { $0.usesSpaces }),

        Toggle(title: "Always show the address bar", detail: "The page's full address stays in sight, to type in.",
               since: "1.0.16", get: { $0.addressLine }, set: { $0.addressLine = $1 }),
        Toggle(title: "Glass window", detail: "The column and the window's edge as frosted glass over your desktop.",
               since: "1.0.16", get: { $0.glass }, set: { $0.glass = $1 }),
        Toggle(title: "Buttons at the top", detail: "The column's bottom buttons beside back, forward and reload.",
               since: "1.0.16", get: { $0.doorsUp }, set: { $0.doorsUp = $1 }),
        Toggle(title: "Ask which space a link opens in", detail: "For links from other apps.",
               since: "1.0.16", get: { $0.asksSpaceForLinks }, set: { $0.asksSpaceForLinks = $1 }),
        Toggle(title: "Dim sleeping tabs", detail: "A tab put to sleep fades until you come back to it.",
               since: "1.0.16", get: { $0.dimsSleepingTabs }, set: { $0.dimsSleepingTabs = $1 }),
        Toggle(title: "High contrast tab text", detail: "Tab titles in full black or white.",
               since: "1.0.16", get: { $0.highContrastText }, set: { $0.highContrastText = $1 }),

        Toggle(title: "⌘1–⌘9 switch spaces", detail: "As in Arc: the tabs move to ⌃1–⌃9.",
               since: "1.0.15", get: { $0.spacesOnCommand }, set: { $0.spacesOnCommand = $1 },
               shown: { $0.usesSpaces }),
        Toggle(title: "Same tabs in every window", detail: "Every window lists the same open tabs, as Arc's sidebar does.",
               since: "1.0.15", get: { $0.mirrorsTabs }, set: { $0.mirrorsTabs = $1 }),
        Toggle(title: "⌥-click a link opens it in Split View", detail: "Beside the page you're reading.",
               since: "1.0.15", get: { $0.optionClickSplits }, set: { $0.optionClickSplits = $1 }),
        Toggle(title: "Slide the column in and out", detail: "An eased slide for ⌘S and the column that hides.",
               since: "1.0.15", get: { $0.slidesColumn }, set: { $0.slidesColumn = $1 }),

        Toggle(title: "Keep the card in full screen", detail: "The page keeps its room and rounded corners when the window fills the screen.",
               since: "1.0.14", get: { $0.cardsInFullScreen }, set: { $0.cardsInFullScreen = $1 },
               shown: { $0.sidebar && $0.cards }),
        Toggle(title: "⌘-click on a pin opens a new tab", detail: "As in Arc, or takes a page that wandered off into the loose tabs.",
               since: "1.0.14", get: { $0.pinCommandOpensTab }, set: { $0.pinCommandOpensTab = $1 }),

        Toggle(title: "Send links to a space", detail: "Links to the sites you choose open in their space, with its sign-ins, as in Arc.",
               since: "1.0.11", get: { $0.sendsLinksToSpaces }, set: { $0.sendsLinksToSpaces = $1 },
               shown: { $0.usesSpaces }),

        Toggle(title: "Profiles in one window", detail: "A space of another profile opens in the same window, with that profile's sign-ins, as in Arc.",
               since: "1.0.9", get: { $0.profilesInOneWindow }, set: { $0.profilesInOneWindow = $1 }),

        Toggle(title: "Close goes back", detail: "Closing the tab you're on takes you to the one you were on before it, as ⌃Tab would.",
               since: "1.0.8", get: { $0.closeGoesBack }, set: { $0.closeGoesBack = $1 }),

        Toggle(title: "Your Apple passwords", detail: "Accounts from Apple's Passwords app under the sign-in field, with a code from your Mac.",
               since: "1.0.7", get: { $0.applePasswords }, set: { $0.applePasswords = $1 }),
        Toggle(title: "Ask before quitting", detail: "⌘Q asks first, so a slip doesn't close every window.",
               since: "1.0.7", get: { $0.confirmsQuit }, set: { $0.confirmsQuit = $1 }),
        Toggle(title: "Tab numbers while ⌘ is held", detail: "See which tab ⌘1–⌘9 goes to.",
               since: "1.0.7", get: { $0.showsTabShortcuts }, set: { $0.showsTabShortcuts = $1 }),
        Toggle(title: "A column of icons only", detail: "The tabs as icons down the side, nothing that grows under the pointer.",
               since: "1.0.7", get: { $0.sideIcons }, set: { $0.sideIcons = $1 }),
        Toggle(title: "Escape twice to leave full screen", detail: "One Escape stays with the page, a second leaves full screen.",
               since: "1.0.7", get: { $0.escapeTwice }, set: { $0.escapeTwice = $1 }),

        Toggle(title: "Suggestions from your search engine", detail: "Searches suggested as you type. What you type is sent to your engine; never from a private tab.",
               since: "1.0.6", get: { $0.engineSuggests }, set: { $0.engineSuggests = $1 }),
        Toggle(title: "Darken light pages", detail: "While 云文档 is dark, pages with no dark look of their own are darkened.",
               since: "1.0.6", get: { $0.darkensPages }, set: { $0.darkensPages = $1 }),
        Toggle(title: "Roomier tabs", detail: "Taller rows, larger titles and bigger pinned squares in the sidebar.",
               since: "1.0.6", get: { $0.roomyTabs }, set: { $0.roomyTabs = $1 }),
        Toggle(title: "New tab in a floating field", detail: "⌘T raises the address field over the page you are on, as in Arc.",
               since: "1.0.6", get: { $0.floatingNewTab }, set: { $0.floatingNewTab = $1 }),

        Toggle(title: "Pinned rows", detail: "Pins as rows with their names, under the squares, as in Arc. Right-click a tab to pin it as a row.",
               since: "1.0.5", get: { $0.listsPins }, set: { $0.listsPins = $1 }),
        Toggle(title: "Start with a fresh window", detail: "Your pinned tabs, tab groups and named tabs, and none of last time's others.",
               since: "1.0.5", get: { $0.startsFresh }, set: { $0.startsFresh = $1 }),

        Toggle(title: "Sidebar on the right", detail: "The tabs down the right edge of the window.",
               since: "1.0.4", get: { $0.sidebar && $0.sidePosition == .right },
               set: { prefs, on in
                   if on { prefs.sidebar = true }
                   prefs.sidePosition = on ? .right : .left
               }),
        Toggle(title: "Videos wait for a click", detail: "Videos don't start by themselves, even without sound.",
               since: "1.0.4", get: { $0.waitsForPlay }, set: { $0.waitsForPlay = $1 }),
        Toggle(title: "Always show the downloads button", detail: "Your downloads one click away, beside the other buttons.",
               since: "1.0.4", get: { $0.alwaysShowsDownloads }, set: { $0.alwaysShowsDownloads = $1 }),

        Toggle(title: "Spaces", detail: "Separate sets of tabs, each with its own sign-ins. ⌃1–⌃9 to switch.",
               since: "1.0.1", get: { $0.usesSpaces }, set: { $0.usesSpaces = $1 }),
        Toggle(title: "A sidebar that hides", detail: "The page takes the whole window; the tabs come out at the edge.",
               since: "1.0.1", get: { $0.sidebar && $0.sideHides },
               set: { prefs, on in
                   if on { prefs.sidebar = true }
                   prefs.sideHides = on
               }),
        Toggle(title: "Bookmarks bar", detail: "Your bookmarks in a row above the page.",
               since: "1.0.2", get: { $0.bookmarksBar }, set: { $0.bookmarksBar = $1 }),
        Toggle(title: "Float the video when you switch apps", detail: "A playing video follows you out into a small window.",
               since: "1.0.2", get: { $0.floatsAway }, set: { prefs, on in if on { prefs.floatOwn = .tabsOrApps } else { prefs.floatsAway = false } }),
        Toggle(title: "Pages at 120 Hz", detail: "Smoother scrolling and animations on screens that can. Uses more battery.",
               since: "1.0.2", get: { $0.fastPages != .never }, set: { $0.fastPages = $1 ? .onPower : .never }),
        Toggle(title: "Scroll with the middle button", detail: "Click the wheel, then move the mouse to scroll, as on Windows.",
               since: "1.0.3", get: { $0.autoScroll }, set: { $0.autoScroll = $1 }),
    ]

    /// Newest first. A release fills in its counts, settings and lines.
    static let releases: [Release] = [
        Release(version: "1.0.30", changes: 69, fixes: 155,
                settings: ["sidebar.arc", "fullscreen.inWindow", "links.peek.mission", "passwords.generate",
                           "address.pageColour", "sidebar.spotify", "tabs.outPinless", "tabs.numberStays",
                           "sidebar.icons.crossEvery", "extensions.atTop", "address.panelBeside", "sites.midi"],
                lines: [
                    "An Arc-style sidebar, off until you turn it on.",
                    "Your own sites in View › Side Panel.",
                    "History › Select removes several pages at once.",
                    "云文档 opens again on macOS 15.0.",
                ],
                highlights: [
                    Highlight(symbol: "sidebar.left", title: "Arc-style sidebar",
                              text: "Off until you turn it on in Settings › Appearance: airier pins, a raised tab and Arc's address pill."),
                    Highlight(symbol: "rectangle.righthalf.inset.filled", title: "Your sites in the side panel",
                              text: "Keep This Page in Side Panel adds the site you're on beside Claude, ChatGPT, Gemini and Perplexity."),
                    Highlight(symbol: "macwindow", title: "Full screen in this window",
                              text: "Off until you turn it on: a video going full screen stays in 云文档的 window, on the desktop you are on, as in Chrome."),
                    Highlight(symbol: "clock.arrow.circlepath", title: "History › Select",
                              text: "Pick several pages, or a range, and remove them together."),
                    Highlight(symbol: "checkmark.shield", title: "Back on macOS 15.0",
                              text: "云文档 opens again on macOS 15.0, and wallet extensions such as MetaMask connect again."),
                    Highlight(symbol: "heart", title: "Thanks",
                              text: "To everyone who wrote in and sent a fix: 155 of them are in this update."),
                ]),
        Release(version: "1.0.29", changes: 0, fixes: 3,
                settings: [],
                lines: [
                    "The bookmarks bar is under the tabs across the top again.",
                    "With only the site in the address bar, the site stays in the middle.",
                ],
                highlights: [
                    Highlight(symbol: "bookmark", title: "Bookmarks bar back in place",
                              text: "With the tabs across the top, the bookmarks bar sits under them again instead of covering them."),
                    Highlight(symbol: "macwindow", title: "In full screen too",
                              text: "The tabs and the window's buttons stay clickable, in a window and in full screen."),
                    Highlight(symbol: "text.aligncenter", title: "The site stays centred",
                              text: "With Show only the site in the address bar, the site no longer slides right or gets cut off."),
                    Highlight(symbol: "heart", title: "Thanks",
                              text: "To everyone who wrote in about the bookmarks bar and sent a fix."),
                ]),
        Release(version: "1.0.28", changes: 5, fixes: 3,
                settings: ["tabs.closeGroupedTabs"],
                lines: [
                    "云文档 opens again on macOS 14 Sonoma.",
                    "⌘Return in ⌘T's field opens exactly what you typed.",
                    "View › Clear Site Data and Reload… clears the site you're on, after asking.",
                    "The + after the last space's button can be turned off.",
                ],
                highlights: [
                    Highlight(symbol: "checkmark.shield", title: "Back on macOS 14",
                              text: "云文档 opens again on macOS 14 Sonoma, where 1.0.25 to 1.0.27 stopped at launch."),
                    Highlight(symbol: "arrow.clockwise", title: "Clear Site Data and Reload",
                              text: "In the View menu: the site's cookies, storage and cache, after asking."),
                    Highlight(symbol: "return", title: "Exactly what you typed",
                              text: "⌘Return in ⌘T's field opens your address or search as typed, in a new tab."),
                    Highlight(symbol: "square.stack", title: "One ⌘W for a group",
                              text: "Off until you turn it on in Settings › Tabs: ⌘W closes grouped tabs in one press."),
                ]),
        Release(version: "1.0.27", changes: 34, fixes: 47,
                settings: ["address.siteOnly", "address.paneToolbars", "address.floatingOnCommand", "address.floatingOnClick",
                           "tabs.newAfterCurrent", "tabs.livePages", "spaces.heading", "spaces.wrap", "motion.snappySpaces",
                           "keys.singleNavigation", "tabs.pullRequestStatus", "markdown.local"],
                lines: [
                    "Split View stacks pages one above the other too, up to four in any mix, as in Arc.",
                    "View › Show Toolbar puts the address above the page.",
                    "A + after the last space's button makes a new space, and a space's sign-ins can change after it is made.",
                    "Auto-play offers Safari's three choices, and pop-unders are refused with Block Ads and Trackers on.",
                    "File › Export History…, and Clear History… for a time range.",
                ],
                highlights: [
                    Highlight(symbol: "rectangle.split.2x2", title: "Split View as in Arc",
                              text: "Drop a tab on a page's top or bottom edge to stack them, up to four pages in any mix."),
                    Highlight(symbol: "menubar.rectangle", title: "An address bar above the page",
                              text: "View › Show Toolbar, with only the site shown and a toolbar on each page of a split if you like."),
                    Highlight(symbol: "play.rectangle", title: "Auto-play as in Safari",
                              text: "Allow All, Stop Media with Sound or Never, in Settings › General."),
                    Highlight(symbol: "hand.raised", title: "No more pop-unders",
                              text: "With Block Ads and Trackers on, a first click no longer opens an ad in a new tab."),
                    Highlight(symbol: "puzzlepiece.extension", title: "Extensions keep up",
                              text: "LastPass and Proton Pass stay signed in, and All sites no longer runs scripts many times over."),
                ]),
        Release(version: "1.0.26", changes: 8, fixes: 16,
                settings: ["spaces.dots", "tabs.sleep.dimWaitingPins"],
                lines: [
                    "Downloads are each profile's own, with a Save to folder for each profile.",
                    "⌥⇧-click a tab in the background to put it to sleep without opening it.",
                    "Drag a space's button along its row to put the spaces in another order.",
                    "Always allow a meeting site to open its app, on the Open app question.",
                    "A ring shows how far a swipe has to go for a new space.",
                ],
                highlights: [
                    Highlight(symbol: "checkmark.shield", title: "No more quitting on macOS 15",
                              text: "Opening, changing or closing tabs no longer quits 云文档 on macOS 15."),
                    Highlight(symbol: "arrow.down.circle", title: "Downloads by profile",
                              text: "Each profile has its own Downloads list and its own Save to folder."),
                    Highlight(symbol: "circle.grid.2x1", title: "Spaces as dots",
                              text: "Other spaces as small dots at the column's foot, and a space's button dragged to reorder."),
                    Highlight(symbol: "moon.zzz", title: "Sleep a tab unopened",
                              text: "⌥⇧-click a tab in the background to put it to sleep."),
                    Highlight(symbol: "puzzlepiece.extension", title: "Extensions keep up",
                              text: "Switching spaces with many pins no longer hangs, and iCloud.com keeps you signed in with Hide My Email."),
                ]),
        Release(version: "1.0.25", changes: 44, fixes: 85,
                settings: ["window.menuBarOver", "window.lightsFullScreen", "sidebar.floating", "tabs.preview",
                           "keys.tabLinks", "swipe.taps", "keys.escapeStops", "tabs.newEveryTime", "tabs.newPrivate",
                           "newtab.high", "tabs.clearKeepsFront", "tabs.keysLeaveOutPins", "pins.slash", "pins.colours",
                           "pins.sameTab", "spaces.spreadPages", "sidebar.icons.crossMiddle", "tabs.liquid.pins",
                           "tabs.sleep.selfSaving", "downloads.icons", "media.keepKeys", "launcher.inSearch",
                           "cards.fill", "passwords.apple.keep", "sites.scripts"],
                lines: [
                    "Drag a word onto the tabs and a new tab searches it with your default engine.",
                    "⌘-click a page in History to open it behind, ⇧⌘-click to open it in front.",
                    "Edit a bookmark's name and address where it is, on the Bookmarks page.",
                    "Close Tabs Above and Below in the Tabs menu, and Window › Keep Window on Top.",
                    "⌘D brings the tab's Back and Forward history along.",
                ],
                highlights: [
                    Highlight(symbol: "arrow.up.left.and.arrow.down.right", title: "Full screen zooms",
                              text: "The window grows into full screen and shrinks back out, in place of the crossfade."),
                    Highlight(symbol: "sidebar.left", title: "A narrower column",
                              text: "Pull the column's edge down to 120 points and the titles stay."),
                    Highlight(symbol: "mic", title: "Calls on their tabs",
                              text: "A camera and a microphone mark a tab in a call; click one to pause it."),
                    Highlight(symbol: "doc.richtext", title: "The whole page as PDF",
                              text: "Pages that scroll inside a box, as bank statements do, export in full."),
                    Highlight(symbol: "puzzlepiece.extension", title: "Extensions stay light",
                              text: "1Password's helper no longer piles up copies, and Some sites no longer takes gigabytes."),
                ]),
        Release(version: "1.0.24", changes: 35, fixes: 70,
                settings: ["tabs.privateWindow", "spaces.spread", "tabs.closeWindowWithPage", "tabs.keysLeaveOutPins",
                           "tabs.dropOnto", "extensions.atAddress", "sidebar.foldStays", "window.squareFolded",
                           "bookmarks.fromMenu", "general.exportBookmarks", "sidebar.narrowIcons"],
                lines: [
                    "Go to a selected address from a page's right-click menu, and Share… for a tab.",
                    "History › Clear… clears the last hour, today, or all of it.",
                    "A small window names the space it opens in, and can send its page to another.",
                    "A × on the ⌃Tab switcher's card, and a red mark on tabs in a call.",
                    "Narrow to icons has its switch back, under Advanced.",
                ],
                highlights: [
                    Highlight(symbol: "eye.slash", title: "Private tabs in their own window",
                              text: "Turn it on in Settings › Tabs, and every private tab goes to one private window."),
                    Highlight(symbol: "rectangle.split.3x1", title: "Every space side by side",
                              text: "A button at the column's foot lays all your spaces out as panels."),
                    Highlight(symbol: "music.note", title: "Music plays on",
                              text: "A song in a tab behind another goes on to the next, and a paused one keeps its place."),
                    Highlight(symbol: "video", title: "Calls keep going",
                              text: "Google Meet no longer freezes when another app covers 云文档."),
                    Highlight(symbol: "xmark.octagon", title: "No crash on ⌘W",
                              text: "Closing tabs that are still loading is safe again."),
                ]),
        Release(version: "1.0.23", changes: 27, fixes: 62,
                settings: ["sidebar.roomy", "fold.loadingLine", "address.place", "pins.folderPeek", "pins.crossDeletes",
                           "tabs.doubleClickTitleBar", "sites.keep", "news.note"],
                lines: [
                    "Find a setting still finds every one, and opens Advanced to show it.",
                    "Taken out: the reading fill in a tab, tabs giving when pressed, Markdown copies in reading mode, hiding the page behind the ⌘T field, a click on a tab editing its address only, and the page bounce.",
                    "Home background keeps Off, Solid colour, Gradient and Image; set to a wall painting or stickers, it is Off now.",
                ],
                highlights: [
                    Highlight(symbol: "slider.horizontal.3", title: "Settings, half as long",
                              text: "Most switches are built in now, and the rare ones wait under Advanced at the foot of each page."),
                    Highlight(symbol: "person.crop.circle.badge.checkmark", title: "Signed in stays signed in",
                              text: "Sites like your bank no longer log you out every time you relaunch 云文档."),
                    Highlight(symbol: "network", title: "Home network names just work",
                              text: "Addresses like umbrel.local, .lan or .home open straight away."),
                    Highlight(symbol: "eye.slash", title: "A cleaner private window",
                              text: "⇧⌘N with no window open starts on one private tab, with no blank tab in front."),
                    Highlight(symbol: "icloud", title: "Big bookmark libraries sync",
                              text: "Thousands of bookmarks, from a Zen or Arc import, now reach your iPhone through iCloud."),
                    Highlight(symbol: "rectangle.topthird.inset.filled", title: "The loading line is a choice",
                              text: "The thin line along the page's top is off again; its switch is in Settings › Appearance."),
                ]),
        Release(version: "1.0.22", changes: 26, fixes: 63,
                settings: ["meet.pip", "home.tiles", "pins.preview", "glyph", "downloads.screenshots",
                           "pages.capture.copyOnly", "hiding.shapes", "split.controls", "motion.downloads",
                           "tabs.clickRenames", "developer.local", "profiles"],
                lines: [
                    "Bring Things Over brings Dia's, Ardia's and Yab's spaces, with their pins and folders.",
                    "File › Export Spaces… saves every space to a file.",
                    "Right-click an address field for Paste and Go.",
                    "A speaker on a pinned square whose page plays sound; a click mutes it.",
                    "Hide Elements: hold ⌥ to hide every element like the one you point at.",
                    "Hundreds of tabs stay light, and 云文档 rests in about 42 MB.",
                ]),
        Release(version: "1.0.21"),
        Release(version: "1.0.20"),
        Release(version: "1.0.19"),
        Release(version: "1.0.18"),
        Release(version: "1.0.17"),
        Release(version: "1.0.16"),
        Release(version: "1.0.15"),
        Release(version: "1.0.14"),
        Release(version: "1.0.13"),
        Release(version: "1.0.12"),
        Release(version: "1.0.11"),
        Release(version: "1.0.10"),
        Release(version: "1.0.9"),
        Release(version: "1.0.8"),
        Release(version: "1.0.7"),
        Release(version: "1.0.6"),
        Release(version: "1.0.5"),
        Release(version: "1.0.4"),
    ]

    /// 云文档自己的版本卡片；界面上显示的更新内容只来自这里，不再展示
    /// 上游 Search 的发布历史。
    static let forkReleases: [Release] = [
        Release(version: "0.4.1", changes: 2,
                settings: ["mouse.gestures"],
                lines: [
                    "全局手势 ↑← 现在向其他 App 发送 ⇧⌘T，支持该快捷键的浏览器类 App 可恢复刚关闭的标签页；不支持的 App 没有反应。",
                    "手势动作新增「自定义快捷键」，可录制任意组合键并发送给当前 App。",
                ],
                highlights: [
                    Highlight(symbol: "arrow.uturn.backward", title: "跨 App 恢复关闭的标签页",
                              text: "在其他浏览器中划 ↑← 会发送 ⇧⌘T，支持该快捷键的 App 都能恢复刚关闭的标签页。"),
                    Highlight(symbol: "globe", title: "浏览器类 App 通用",
                              text: "Safari、Chrome、Edge 等遵循标准快捷键的浏览器都会响应；不支持的 App 不会发生任何事。"),
                    Highlight(symbol: "keyboard", title: "自定义快捷键动作",
                              text: "手势动作新增「自定义快捷键」，可录制任意组合键并发送给当前 App。"),
                    Highlight(symbol: "slider.horizontal.3", title: "最多六个手势",
                              text: "在设置 › 通用 › 鼠标手势里继续添加、删除或恢复默认，最多 6 条规则。"),
                ]),
        Release(version: "0.4", changes: 4,
                settings: ["mouse.gestures"],
                lines: [
                    "更新内容改为云文档自己的版本历史。",
                    "新增 ↑← 手势，用来恢复刚刚关闭的标签页。",
                    "鼠标手势支持自定义，最多 6 个手势，可添加、删除或恢复默认。",
                    "设置 › 关于新增 GitHub 仓库入口，可直接跳到项目主页。",
                ],
                highlights: [
                    Highlight(symbol: "arrow.uturn.backward", title: "恢复关闭的标签页",
                              text: "按住右键划 ↑←，恢复刚刚关闭的标签页；该手势仅在云文档内生效。"),
                    Highlight(symbol: "slider.horizontal.3", title: "自定义鼠标手势",
                              text: "在设置 › 通用 › 鼠标手势里调整方向和动作，最多 6 个手势。"),
                    Highlight(symbol: "clock.arrow.circlepath", title: "云文档自己的更新历史",
                              text: "更新内容只列出云文档的版本记录，不再混入 Search 浏览器的历史。"),
                    Highlight(symbol: "link", title: "GitHub 入口",
                              text: "关于页与设置 › 关于都可以直接打开项目仓库。"),
                ]),
    ]

    /// What a card opened now lists: first the leading switches still off,
    /// then the version's own; under their caption, the earlier ones still
    /// off.
    @MainActor static func rows(for release: Release, prefs: Preferences) -> (leading: [Toggle], own: [Toggle], earlier: [Toggle]) {
        (toggles.filter { $0.lead && !$0.get(prefs) && $0.shown(prefs) },
         toggles.filter { !$0.lead && $0.since == release.version && $0.shown(prefs) },
         toggles.filter { !$0.lead && older($0.since, than: release.version) && !$0.get(prefs) && $0.shown(prefs) })
    }

    /// This version's card, when it has one.
    static var current: Release? { forkReleases.first { $0.version == Updater.version } }

    /// What Settings › What's New shows: 云文档's own newest release.
    static var latest: Release? { forkReleases.first }

    static func latest(for version: String) -> Release? {
        releases.first { !older(version, than: $0.version) } ?? releases.first
    }

    /// The card's one sentence: "26 new features and changes, 63 fixes in
    /// 1.0.22", or plainer while the counts aren't in.
    static func summary(_ release: Release) -> String {
        let parts = [release.changes.map { "\($0) new \($0 == 1 ? "feature or change" : "features and changes")" },
                     release.fixes.map { "\($0) \($0 == 1 ? "fix" : "fixes")" }].compactMap { $0 }
        guard !parts.isEmpty else { return "What's new in \(release.version)" }
        return parts.joined(separator: ", ") + " in \(release.version)"
    }

    /// The rows Settings › What's New lists for a release: its ids, in its
    /// order, that SettingsIndex still has.
    static func items(_ release: Release) -> [SettingsItem] {
        release.settings.compactMap { id in SettingsIndex.items.first { $0.id == id } }
    }

    /// Settings › What's New › Worth a look: the leading switches (Sync with
    /// iCloud, Handoff), on for a new install, as their usual rows for whoever
    /// had Search before and has them off, until they have been seen there
    /// once. No card asks any more (27 Nov 2026).
    static let worthSeenKey = "whatsnew.worth.seen"

    @MainActor static func worthALook(_ prefs: Preferences, _ store: UserDefaults = Store.settings) -> [String] {
        let seen = Set(store.stringArray(forKey: worthSeenKey) ?? [])
        return toggles
            .filter { $0.lead && !$0.get(prefs) && $0.shown(prefs) }
            .compactMap(\.settingsID)
            .filter { !seen.contains($0) && SettingsIndex.item($0) != nil }
    }

    /// Shown once: not offered again, whatever they are left at.
    static func sawWorth(_ ids: [String], _ store: UserDefaults = Store.settings) {
        guard !ids.isEmpty else { return }
        let seen = store.stringArray(forKey: worthSeenKey) ?? []
        store.set(seen + ids.filter { !seen.contains($0) }, forKey: worthSeenKey)
    }

    /// Settings › What's New wears a dot until it's opened once after an
    /// update: set as the card comes (due), never on a fresh install.
    static let dotKey = "whatsnew.dot"

    static func unopened(_ store: UserDefaults = Store.settings) -> Bool {
        guard let latest, let dot = store.string(forKey: dotKey) else { return false }
        return dot == latest.version
    }

    static func opened(_ store: UserDefaults = Store.settings) {
        store.removeObject(forKey: dotKey)
    }

    /// Version strings in order: 1.0.10 after 1.0.9.
    static func older(_ one: String, than other: String) -> Bool {
        let a = one.split(separator: ".").compactMap { Int($0) }
        let b = other.split(separator: ".").compactMap { Int($0) }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x < y }
        }
        return false
    }

    private static let seenKey = "whatsnew.seen"

    /// At launch, once: whether the card is due. Not on a fresh install (the
    /// welcome is up, and this version counts as seen), nor in a test world
    /// unless the bench asks; otherwise once per version that has a card.
    /// With the note switched off (Settings, or the card's own line) the
    /// version still counts as seen and Settings › What's New still gets its
    /// dot, but nothing is shown.
    @MainActor static func due(prefs: Preferences, welcoming: Bool, store: UserDefaults = Store.settings,
                               release: Release? = WhatsNew.current, testing: Bool = Store.testing) -> Bool {
        guard let current = release, !testing else { return false }
        if welcoming {
            store.set(current.version, forKey: seenKey)
            return false
        }
        guard store.string(forKey: seenKey) != current.version else { return false }
        // A card seen since the iPhone block came onto it (1.0.18) already
        // offered it, or the welcome did: not offered again (OptIn.shownKey).
        if let before = store.string(forKey: seenKey), !older(before, than: OptIn.shownSince) { OptIn.markShown(store) }
        store.set(current.version, forKey: seenKey)
        store.set(current.version, forKey: dotKey)
        return prefs.updateNote
    }

    /// Search › What's New… and the About window's button (idea 968): this
    /// version's card again, exactly as after an update, switches and all.
    /// Nothing is marked: the card was already seen once.
    @MainActor static func showAgain(in browser: Browser) {
        guard current != nil else { return }
        browser.newsShowing = true
    }

    // MARK: - every version's notes

    /// What a version brought, for Settings › About › What's New…
    struct Notes {
        let version: String
        let date: String
        /// A sentence or two: what the version is about.
        let headline: String
        let new: [String]
        let better: [String]
        let fixed: [String]
    }

    /// Newest first: 云文档's own version history, not upstream Search's.
    static let notes: [Notes] = [
        Notes(
            version: "0.4.1", date: "2026-12-28",
            headline: "「恢复关闭的标签页」手势支持其他浏览器类 App，并新增自定义快捷键动作。",
            new: [
                "全局手势 ↑← 向其他 App 发送 ⇧⌘T：Safari、Chrome、Edge 等支持该快捷键的浏览器可恢复刚关闭的标签页；不支持的 App（如飞书）不会响应。",
                "手势动作新增「自定义快捷键」，可录制任意组合键并发送给当前 App。",
            ],
            better: [],
            fixed: []
        ),
        Notes(
            version: "0.4", date: "2026-12-28",
            headline: "云文档自己的更新记录、可自定义的鼠标手势，以及关于页的 GitHub 入口。",
            new: [
                "更新内容改为云文档自己的版本历史，不再显示 Search 浏览器的历史记录。",
                "新增 ↑← 手势，用来恢复刚刚关闭的标签页。",
                "鼠标手势支持自定义：最多 6 个手势，每个手势支持 1–2 段方向，可添加、删除或恢复默认。",
                "设置 › 关于新增 GitHub 仓库入口，可直接跳转到项目主页。",
            ],
            better: [],
            fixed: []
        ),
        Notes(
            version: "0.3.1", date: "2026-12-28",
            headline: "刷新手势调整为 ↑↓。",
            new: [
                "刷新改为 ↑↓；单独 ↑ 不再触发刷新。",
            ],
            better: [],
            fixed: []
        ),
        Notes(
            version: "0.3", date: "2026-12-28",
            headline: "新增右键鼠标手势，支持页面内和全局两种作用域。",
            new: [
                "页面内按住右键划线：← 后退、→ 前进、↑↓ 刷新、↓→ / ↓← 关闭标签页。",
                "打开全局手势并授予辅助功能权限后，在其他 App 中也可以使用同一套手势。",
                "手势轨迹颜色和粗细可自定义；普通右键点击仍保留原来的右键菜单。",
            ],
            better: [],
            fixed: []
        ),
        Notes(
            version: "0.2", date: "2026-12-28",
            headline: "新增蓝名单：把指定域名交给指定 App 打开。",
            new: [
                "支持域名到 App 的蓝名单规则，例如 feishu.cn 直接交给飞书打开。",
                "支持子域名匹配、地址栏手动输入、更换/移除目标 App，以及目标未安装时回退到白名单或外部浏览器。",
            ],
            better: [],
            fixed: []
        ),
        Notes(
            version: "0.1", date: "2026-12-25",
            headline: "云文档首个社区分支版本。",
            new: [
                "白名单之外的 http/https 链接与本地 HTML 文件交给外部浏览器打开。",
                "新用户直接使用本机默认设置并跳过欢迎流程；关于页替换为云文档图标。",
                "小窗模式新增「复制页面链接」和「以标签页打开」，并清理路由后留下的空白标签页。",
                "首次启动时自动迁移旧的「在线文档」数据目录。",
            ],
            better: [],
            fixed: []
        ),
    ]
}

/// The card after an update, as simple as it can be (Drice, 28 Nov 2026:
/// it must not list what is new, the details live in Settings › What's
/// New): that Search was updated, one line, and the email box, in plain
/// view, for whoever hasn't left an email yet. Close, and a quiet way to
/// Settings › What's New.
struct WhatsNewCard: View {
    let release: WhatsNew.Release
    let close: () -> Void
    /// Settings › What's New.
    let settings: () -> Void
    /// A link from the card (the privacy page), opened in a tab.
    var open: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// For pictures: the email block's state, and whether it is offered
    /// whatever this Mac remembers.
    var optInStart: OptInForm.Phase = .idle
    var optInEmail = ""
    var optInForced: Bool? = nil
    /// Where "Don't show this after updates" is kept.
    @ObservedObject var prefs: Preferences = Shared.prefs

    /// The words on the card, short on purpose (WhatsNewTests holds them).
    static let title = "云文档 is up to date"
    static let stopLabel = "Don't show this after updates"
    static let lines = ["A few small improvements and fixes.", "New: addresses like umbrel.local now open."]

    /// The email block (OptIn.swift), read once as the card opens: offered
    /// on one card only (OptIn.cardOffers), and kept after an email is
    /// given, for its thanks.
    @State private var offering: Bool?
    @ObservedObject private var reach = OptIn.Reach.shared

    /// Left off while the Mac is offline, where a press could only fail.
    private var showsOptIn: Bool { (optInForced ?? offering ?? OptIn.cardOffers()) && (optInForced != nil || reach.online) }

    var body: some View {
        Plate(BrowserLocalization.text(Self.title), width: 420, close: close) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Self.lines, id: \.self) { line in
                        Text(BrowserLocalization.text(line))
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if showsOptIn {
                    OptInBlock(source: .whatsNew, open: open, start: optInStart, startEmail: optInEmail)
                }
            }
        } foot: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Button(BrowserLocalization.text("See what changed"), action: settings)
                        .buttonStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.muted)
                        .accessibilityLabel(BrowserLocalization.text("See what changed, in Settings"))
                    Spacer()
                    Pill(BrowserLocalization.text("Close"), filled: true, action: close)
                        .keyboardShortcut(.defaultAction)
                        .accessibilityLabel("Close")
                }
                Button { prefs.updateNote.toggle() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: prefs.updateNote ? "square" : "checkmark.square.fill")
                            .font(.system(size: 12))
                        Text(BrowserLocalization.text(Self.stopLabel))
                            .font(.system(size: 11.5))
                    }
                    .foregroundStyle(Palette.muted)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(BrowserLocalization.text(Self.stopLabel))
                .accessibilityValue(prefs.updateNote ? "off" : "on")
                .accessibilityAddTraits(.isButton)
            }
        }
        .onExitCommand(perform: close)
        .onAppear {
            if offering == nil { offering = OptIn.cardOffers() }
            // Seen once is enough: the next version's card leaves it out.
            if optInForced == nil, showsOptIn { OptIn.markShown() }
        }
    }
}

/// The highlights, one per row: a small symbol, a bold title and one
/// sentence. The card and Settings › What's New draw the same list.
struct HighlightList: View {
    let highlights: [WhatsNew.Highlight]

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            ForEach(highlights, id: \.title) { item in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: item.symbol)
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(Palette.muted)
                        .frame(width: 22, height: 22)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(BrowserLocalization.text(item.title))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                        Text(BrowserLocalization.text(item.text))
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(item.title). \(item.text)")
            }
        }
    }
}

/// Every version's notes, newest first: Settings › About › What's New…
struct ReleaseNotesPanel: View {
    let close: () -> Void

    var body: some View {
        Plate(BrowserLocalization.text("What's New"), width: 560, close: close) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    ForEach(WhatsNew.notes, id: \.version) { note in
                        version(note)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            }
            .listHeight(480)
        }
    }

    private func version(_ note: WhatsNew.Notes) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: "云文档 \(note.version)")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                if !note.date.isEmpty {
                    Text(BrowserLocalization.text(note.date))
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.faint)
                }
            }
            Text(BrowserLocalization.text(note.headline))
                .font(.system(size: 13))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            list(BrowserLocalization.text("New"), note.new)
            list(BrowserLocalization.text("Better"), note.better)
            list(BrowserLocalization.text("Fixed"), note.fixed)
        }
    }

    @ViewBuilder
    private func list(_ title: String, _ lines: [String]) -> some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.muted)
                ForEach(lines, id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").foregroundStyle(Palette.faint)
                        Text(BrowserLocalization.text(line))
                            .foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.system(size: 12.5))
                }
            }
        }
    }
}
