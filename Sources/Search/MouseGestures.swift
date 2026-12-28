import AppKit
import ApplicationServices
import Combine
import SwiftUI

// Mouse gestures for 「云文档」.
//
// One recognizer (MouseGestureRecognizer) feeds two scopes:
//   • in-app: right-button drags over a page in 云文档, no permission needed;
//   • global: a CGEventTap intercepts right-button drags in any app, which
//     needs Accessibility permission and is off until asked for in Settings.
//
// The trail is always drawn in a non-activating borderless panel over all
// screens, so it works in the page and over other apps without stealing focus.

// MARK: - Trail overlay

@MainActor
private final class MouseGestureTrailView: NSView {
    var points: [CGPoint] = [] {
        didSet { needsDisplay = true }
    }
    var strokeColor: NSColor = .systemBlue {
        didSet { needsDisplay = true }
    }
    var strokeWidth: CGFloat = 4 {
        didSet { needsDisplay = true }
    }

    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard points.count > 1 else { return }
        let path = NSBezierPath()
        path.move(to: points[0])
        for point in points.dropFirst() {
            path.line(to: point)
        }
        path.lineCapStyle = .round
        path.lineJoinStyle = .round

        let resolved = strokeColor.usingColorSpace(.sRGB) ?? strokeColor
        let luminance = 0.299 * resolved.redComponent + 0.587 * resolved.greenComponent + 0.114 * resolved.blueComponent
        let contrast = luminance > 0.68
            ? NSColor.black.withAlphaComponent(0.35)
            : NSColor.white.withAlphaComponent(0.58)

        contrast.setStroke()
        path.lineWidth = strokeWidth + 3
        path.stroke()

        strokeColor.setStroke()
        path.lineWidth = strokeWidth
        path.stroke()
    }
}

@MainActor
private final class MouseGestureOverlayWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class MouseGestureOverlay {
    static let shared = MouseGestureOverlay()

    private var panel: MouseGestureOverlayWindow?
    private let trailView = MouseGestureTrailView()
    private var visible = false

    private init() {}

    func begin() {
        trailView.points = []
    }

    func update(screenPoints: [CGPoint], color: NSColor, width: CGFloat) {
        let panel = panel ?? makePanel()
        let viewPoints = screenPoints.map { point -> CGPoint in
            let windowPoint = panel.convertPoint(fromScreen: point)
            return trailView.convert(windowPoint, from: nil)
        }
        trailView.strokeColor = color
        trailView.strokeWidth = max(1, width)
        trailView.points = viewPoints
        if !visible {
            panel.orderFrontRegardless()
            visible = true
        }
    }

    func finish() {
        visible = false
        trailView.points = []
        panel?.orderOut(nil)
    }

    private func makePanel() -> MouseGestureOverlayWindow {
        let screens = NSScreen.screens
        let frame = screens.dropFirst().reduce(screens.first?.frame ?? .zero) { $0.union($1.frame) }
        let panel = MouseGestureOverlayWindow(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.level = .screenSaver
        trailView.frame = CGRect(origin: .zero, size: frame.size)
        trailView.autoresizingMask = [.width, .height]
        panel.contentView = trailView
        self.panel = panel
        return panel
    }
}

// MARK: - Runtime (shared by both scopes)

@MainActor
final class MouseGestureRuntime {
    static let shared = MouseGestureRuntime()

    enum Source {
        case inApp(PageView)
        case global
    }

    enum EndResult {
        /// Moved less than the activation threshold: an ordinary right-click.
        case click
        /// A gesture was made; the associated action ran if it mapped to one.
        case gesture(MouseGestureAction?)
    }

    private struct Session {
        var recognizer: MouseGestureRecognizer
        let source: Source
        var path: [CGPoint]
    }

    private var session: Session?

    private init() {}

    var isTracking: Bool { session != nil }

    var isTrackingGlobal: Bool {
        guard let session else { return false }
        if case .global = session.source { return true }
        return false
    }

    func begin(at point: CGPoint, source: Source) {
        if session != nil { cancel() }
        var recognizer = MouseGestureRecognizer()
        recognizer.begin(at: point)
        session = Session(recognizer: recognizer, source: source, path: [point])
        MouseGestureOverlay.shared.begin()
    }

    func move(to point: CGPoint) {
        guard var current = session else { return }
        current.path.append(point)
        let active = current.recognizer.move(to: point)
        session = current
        guard active else { return }
        let prefs = Shared.prefs
        let color = NSColor(mouseGestureHex: prefs.mouseGestureColor) ?? .systemBlue
        let width = CGFloat(prefs.mouseGestureWidth)
        MouseGestureOverlay.shared.update(screenPoints: current.path, color: color, width: width)
    }

    func end(at point: CGPoint) -> EndResult {
        guard var current = session else { return .click }
        current.path.append(point)
        _ = current.recognizer.move(to: point)
        let active = current.recognizer.isActive
        let binding = current.recognizer.finishRule(using: Shared.prefs.mouseGestureBindings)
        let source = current.source
        session = nil
        MouseGestureOverlay.shared.finish()
        guard active else { return .click }
        if let binding { perform(binding, source: source) }
        return .gesture(binding?.action)
    }

    func cancel() {
        session = nil
        MouseGestureOverlay.shared.finish()
    }

    /// Turns a screen location from an AppKit event into the Cocoa global
    /// coordinates the recognizer and overlay use.
    static func screenPoint(for event: NSEvent) -> CGPoint {
        if let window = event.window {
            return window.convertPoint(toScreen: event.locationInWindow)
        }
        return NSEvent.mouseLocation
    }

    private func perform(_ binding: MouseGestureBinding, source: Source) {
        if binding.action == .customShortcut {
            if let shortcut = binding.shortcut {
                Self.postKey(keyCode: shortcut.keyCode, flags: shortcut.eventFlags)
            }
            return
        }
        let action = binding.action
        switch source {
        case .inApp(let page):
            _ = page.performMouseGesture(action)
        case .global:
            if Self.performInDocsIfFrontmost(action) { return }
            Self.postGlobalShortcut(action)
        }
    }

    /// When 云文档 itself is frontmost, act on its browser directly instead
    /// of sending it a synthetic ⌘-key (which is more reliable during a tap).
    private static func performInDocsIfFrontmost(_ action: MouseGestureAction) -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.bundleIdentifier == Bundle.main.bundleIdentifier,
              NSApp.isActive else { return false }

        if let little = LittleWindow.owning(NSApp.keyWindow) {
            switch action {
            case .back: little.tab.back()
            case .forward: little.tab.forward()
            case .reload: little.tab.reload()
            case .closeTab: little.close()
            case .reopenClosedTab: little.reopenClosedTab()
            case .customShortcut: return false
            }
            return true
        }

        guard let browser = Browsers.browser(for: NSApp.keyWindow) ?? Browsers.front else { return false }
        switch action {
        case .back: browser.back()
        case .forward: browser.forward()
        case .reload: browser.reload()
        case .closeTab: browser.closeFront()
        case .reopenClosedTab: browser.reopen()
        case .customShortcut: return false
        }
        return true
    }

    /// Sends the standard macOS shortcuts to whatever app is in front:
    /// ⌘[ back, ⌘] forward, ⌘R reload, ⌘W close tab/window, ⇧⌘T reopen
    /// closed tab. Apps that don't know a shortcut simply ignore it.
    private static func postGlobalShortcut(_ action: MouseGestureAction) {
        let keyCode: CGKeyCode
        var flags: CGEventFlags = .maskCommand
        switch action {
        case .back: keyCode = 33      // [
        case .forward: keyCode = 30   // ]
        case .reload: keyCode = 15    // R
        case .closeTab: keyCode = 13  // W
        case .reopenClosedTab:
            keyCode = 17              // T
            flags.insert(.maskShift)
        case .customShortcut: return
        }
        postKey(keyCode: keyCode, flags: flags)
    }

    private static func postKey(keyCode: CGKeyCode, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else { return }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}

private extension MouseGestureShortcut {
    var eventFlags: CGEventFlags {
        var flags: CGEventFlags = []
        if command { flags.insert(.maskCommand) }
        if shift { flags.insert(.maskShift) }
        if option { flags.insert(.maskAlternate) }
        if control { flags.insert(.maskControl) }
        return flags
    }
}

// MARK: - Global event tap

@MainActor
final class GlobalMouseGestureTap: ObservableObject {
    static let shared = GlobalMouseGestureTap()

    @Published private(set) var isRunning = false
    @Published private(set) var startFailed = false

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var engaged = false
    private var originalFlags: CGEventFlags = []
    private var observers: [NSObjectProtocol] = []

    private static let syntheticMarker: Int64 = 0x4D47_0001

    private init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        })
        // A window coming or going decides whether global gestures are kept
        // alive: closing the last window stops the tap (no background
        // resident); opening a window again starts it back up if asked for.
        observers.append(center.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        })
        observers.append(center.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.refresh() }
            }
        })
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    /// Starts or stops the tap to match the preferences, Accessibility trust
    /// and whether any 云文档 window is open. Safe to call often.
    func refresh() {
        let hasWindow = Browsers.all.contains { $0.window?.isVisible == true } || !LittleWindow.all.isEmpty
        let wanted = !Store.testing && hasWindow
            && Shared.prefs.mouseGesturesEnabled && Shared.prefs.mouseGesturesGlobal
        if wanted && AXIsProcessTrusted() {
            start()
        } else {
            stop()
        }
    }

    private func start() {
        if isRunning {
            startFailed = false
            return
        }
        let mask = (CGEventMask(1) << CGEventType.rightMouseDown.rawValue)
            | (CGEventMask(1) << CGEventType.rightMouseDragged.rawValue)
            | (CGEventMask(1) << CGEventType.rightMouseUp.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let tap = Unmanaged<GlobalMouseGestureTap>.fromOpaque(userInfo).takeUnretainedValue()
            return MainActor.assumeIsolated {
                tap.handle(type: type, event: event)
            }
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            startFailed = true
            isRunning = false
            return
        }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            startFailed = true
            isRunning = false
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.runLoopSource = source
        isRunning = true
        startFailed = false
    }

    private func stop() {
        if engaged {
            engaged = false
            MouseGestureRuntime.shared.cancel()
        }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
            CFRunLoopSourceInvalidate(runLoopSource)
        }
        tap = nil
        runLoopSource = nil
        if isRunning { isRunning = false }
        startFailed = false
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)

        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            if engaged {
                engaged = false
                MouseGestureRuntime.shared.cancel()
            }
            return pass
        }

        // Our own replayed right-click, so a normal click never taps itself.
        if event.getIntegerValueField(.eventSourceUserData) == Self.syntheticMarker {
            return pass
        }

        guard isRunning, !Store.testing,
              Shared.prefs.mouseGesturesEnabled, Shared.prefs.mouseGesturesGlobal else { return pass }

        switch type {
        case .rightMouseDown:
            let modifiers = event.flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift])
            if !modifiers.isEmpty { return pass }
            let point = Self.cocoaPoint(fromCG: event.location)
            originalFlags = event.flags
            engaged = true
            MouseGestureRuntime.shared.begin(at: point, source: .global)
            return nil
        case .rightMouseDragged:
            guard engaged else { return pass }
            MouseGestureRuntime.shared.move(to: Self.cocoaPoint(fromCG: event.location))
            return nil
        case .rightMouseUp:
            guard engaged else { return pass }
            engaged = false
            let point = Self.cocoaPoint(fromCG: event.location)
            let result = MouseGestureRuntime.shared.end(at: point)
            if case .click = result {
                replayRightClick(at: point, flags: originalFlags)
            }
            return nil
        default:
            return pass
        }
    }

    private func replayRightClick(at point: CGPoint, flags: CGEventFlags) {
        let location = Self.cgPoint(fromCocoa: point)
        let source = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(mouseEventSource: source, mouseType: .rightMouseDown,
                                 mouseCursorPosition: location, mouseButton: .right),
              let up = CGEvent(mouseEventSource: source, mouseType: .rightMouseUp,
                               mouseCursorPosition: location, mouseButton: .right) else { return }
        for event in [down, up] {
            event.setIntegerValueField(.eventSourceUserData, value: Self.syntheticMarker)
            event.flags = flags
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    /// CGEvent locations have their origin at the top-left of the main
    /// display; Cocoa screen coordinates have it at the bottom-left.
    private static func cocoaPoint(fromCG point: CGPoint) -> CGPoint {
        let height = CGDisplayBounds(CGMainDisplayID()).height
        return CGPoint(x: point.x, y: height - point.y)
    }

    private static func cgPoint(fromCocoa point: CGPoint) -> CGPoint {
        let height = CGDisplayBounds(CGMainDisplayID()).height
        return CGPoint(x: point.x, y: height - point.y)
    }
}

// MARK: - Settings UI

struct MouseGesturesSettings: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject private var globalTap = GlobalMouseGestureTap.shared
    @State private var trusted = AXIsProcessTrusted()
    @State private var recordingRule: UUID?
    @State private var shortcutMonitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rule()
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("手势映射")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Palette.ink)
                    Spacer(minLength: 0)
                    Text("\(prefs.mouseGestureBindings.count)/\(MouseGestureBindings.maxCount)")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.muted)
                }
                Text("按住鼠标右键拖动；普通右键点击仍会打开菜单。最多 6 个手势，每个手势支持 1–2 段方向。")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(Array(prefs.mouseGestureBindings.enumerated()), id: \.element.id) { index, _ in
                    gestureRuleRow(index)
                }
                HStack(spacing: 8) {
                    if prefs.mouseGestureBindings.count < MouseGestureBindings.maxCount {
                        Pill("添加手势") { addGestureRule() }
                    }
                    if !MouseGestureBindings.sameMapping(prefs.mouseGestureBindings, MouseGestureBindings.defaultRules) {
                        Pill("恢复默认") {
                            prefs.mouseGestureBindings = MouseGestureBindings.defaultRules
                        }
                    }
                }
                Text("全局手势下，内置动作会向当前 App 发送标准快捷键：⌘[ 后退、⌘] 前进、⌘R 刷新、⌘W 关闭、⇧⌘T 恢复关闭的标签页；支持这些快捷键的 App 会响应，不支持的 App 则没有反应。选「自定义快捷键」可录制任意组合键并发送给当前 App。")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Rule()
            Line("全局手势（其他 App 也可用）", "开启后可在其他 App 中按住右键划线；需要「辅助功能」权限，不随登录自动启动") {
                Switch(on: Binding(
                    get: { prefs.mouseGesturesGlobal },
                    set: { setGlobal($0) }
                ))
            }
            if prefs.mouseGesturesGlobal {
                globalStatus
            }

            Rule()
            Line("轨迹颜色", "划线时显示的手势轨迹颜色") {
                ColorPicker("轨迹颜色", selection: colorBinding, supportsOpacity: false)
                    .labelsHidden()
            }

            Rule()
            Line("轨迹粗细", "手势轨迹的线条宽度（2–12 pt）") {
                HStack(spacing: 8) {
                    Slider(value: widthBinding, in: 2...12, step: 1)
                        .controlSize(.small)
                        .frame(width: 140)
                    Text("\(Int(prefs.mouseGestureWidth.rounded())) pt")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .frame(width: 34, alignment: .trailing)
                }
            }
        }
        .onAppear {
            trusted = AXIsProcessTrusted()
            GlobalMouseGestureTap.shared.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            trusted = AXIsProcessTrusted()
            GlobalMouseGestureTap.shared.refresh()
        }
        .onDisappear { stopRecording() }
    }

    @ViewBuilder
    private var globalStatus: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !trusted {
                Text("尚未授予「辅助功能」权限。请在“系统设置 › 隐私与安全性 › 辅助功能”中开启「云文档」，返回后会自动生效。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Pill("请求权限") { requestAccessibility() }
                    Pill("打开系统设置") { openAccessibilitySettings() }
                }
            } else if globalTap.startFailed {
                Text("辅助功能权限已授权，但全局手势启动失败。请重试，或重启云文档。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Pill("重试") { GlobalMouseGestureTap.shared.refresh() }
            } else if !globalTap.isRunning {
                Text("正在等待全局手势启动…")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.muted)
                Pill("重试") { GlobalMouseGestureTap.shared.refresh() }
            } else {
                Text("全局手势已启用：其他 App 中按住右键划线即可执行对应操作。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private func gestureRuleRow(_ index: Int) -> some View {
        let rule = prefs.mouseGestureBindings.indices.contains(index) ? prefs.mouseGestureBindings[index] : nil
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Picker("手势", selection: strokeBinding(index)) {
                    ForEach(MouseGestureBindings.presetStrokes, id: \.self) { directions in
                        Text(MouseGestureBindings.strokeText(directions))
                            .tag(directions)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 72)

                Picker("操作", selection: actionBinding(index)) {
                    ForEach(MouseGestureAction.allCases, id: \.self) { action in
                        Text(action.title)
                            .tag(action)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 170, alignment: .leading)

                Spacer(minLength: 0)

                Button {
                    removeGestureRule(at: index)
                } label: {
                    Image(systemName: "minus.circle")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.muted)
                }
                .buttonStyle(.plain)
                .help("删除这个手势")
            }
            if let rule, rule.action == .customShortcut {
                HStack(spacing: 6) {
                    Text("发送快捷键：")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.muted)
                    Pill(recordingRule == rule.id ? "请按快捷键…" : (rule.shortcut?.display ?? "录制快捷键")) {
                        if recordingRule == rule.id {
                            stopRecording()
                        } else {
                            startRecording(for: rule.id)
                        }
                    }
                    if recordingRule == rule.id {
                        Text("按 Esc 取消")
                            .font(.system(size: 11))
                            .foregroundStyle(Palette.faint)
                    } else if rule.shortcut == nil {
                        Text("尚未录制")
                            .font(.system(size: 11))
                            .foregroundStyle(Palette.faint)
                    } else {
                        Text("点击重新录制")
                            .font(.system(size: 11))
                            .foregroundStyle(Palette.faint)
                    }
                }
                .padding(.leading, 2)
            }
        }
    }

    private func startRecording(for id: UUID) {
        stopRecording()
        recordingRule = id
        shortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            if event.keyCode == 53 { // Esc cancels.
                DispatchQueue.main.async { stopRecording() }
                return nil
            }
            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            guard !flags.isEmpty,
                  let chars = event.charactersIgnoringModifiers?.uppercased(),
                  chars.count == 1 else { return nil }
            let shortcut = MouseGestureShortcut(
                keyCode: event.keyCode,
                key: String(chars),
                command: flags.contains(.command),
                shift: flags.contains(.shift),
                option: flags.contains(.option),
                control: flags.contains(.control)
            )
            DispatchQueue.main.async {
                assignShortcut(shortcut, to: id)
                stopRecording()
            }
            return nil
        }
    }

    private func stopRecording() {
        if let monitor = shortcutMonitor {
            NSEvent.removeMonitor(monitor)
            shortcutMonitor = nil
        }
        recordingRule = nil
    }

    private func assignShortcut(_ shortcut: MouseGestureShortcut, to id: UUID) {
        var rules = prefs.mouseGestureBindings
        guard let index = rules.firstIndex(where: { $0.id == id }) else { return }
        rules[index].shortcut = shortcut
        prefs.mouseGestureBindings = MouseGestureBindings.sanitize(rules)
    }

    private func strokeBinding(_ index: Int) -> Binding<[MouseGestureDirection]> {
        Binding(
            get: {
                prefs.mouseGestureBindings.indices.contains(index)
                    ? prefs.mouseGestureBindings[index].directions
                    : []
            },
            set: { newDirections in
                var rules = prefs.mouseGestureBindings
                guard rules.indices.contains(index) else { return }
                let oldDirections = rules[index].directions
                if let other = rules.firstIndex(where: {
                    $0.id != rules[index].id && $0.directions == newDirections
                }) {
                    // A chosen stroke already in use swaps places with this row.
                    rules[other].directions = oldDirections
                }
                rules[index].directions = newDirections
                prefs.mouseGestureBindings = MouseGestureBindings.sanitize(rules)
            }
        )
    }

    private func actionBinding(_ index: Int) -> Binding<MouseGestureAction> {
        Binding(
            get: {
                prefs.mouseGestureBindings.indices.contains(index)
                    ? prefs.mouseGestureBindings[index].action
                    : .back
            },
            set: { newAction in
                var rules = prefs.mouseGestureBindings
                guard rules.indices.contains(index) else { return }
                rules[index].action = newAction
                prefs.mouseGestureBindings = MouseGestureBindings.sanitize(rules)
            }
        )
    }

    private func addGestureRule() {
        var rules = prefs.mouseGestureBindings
        guard rules.count < MouseGestureBindings.maxCount else { return }
        let used = Set(rules.map(\.directions))
        let stroke = MouseGestureBindings.presetStrokes.first { !used.contains($0) } ?? [.up, .left]
        rules.append(MouseGestureBinding(action: .back, directions: stroke))
        prefs.mouseGestureBindings = MouseGestureBindings.sanitize(rules)
    }

    private func removeGestureRule(at index: Int) {
        var rules = prefs.mouseGestureBindings
        guard rules.indices.contains(index) else { return }
        rules.remove(at: index)
        prefs.mouseGestureBindings = MouseGestureBindings.sanitize(rules)
    }

    private var colorBinding: Binding<Color> {
        Binding(
            get: {
                Color(nsColor: NSColor(mouseGestureHex: prefs.mouseGestureColor) ?? .systemBlue)
            },
            set: { color in
                let resolved = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(color)
                prefs.mouseGestureColor = resolved.mouseGestureHexString
            }
        )
    }

    private var widthBinding: Binding<Double> {
        Binding(
            get: { prefs.mouseGestureWidth },
            set: { prefs.mouseGestureWidth = min(12, max(2, $0.rounded())) }
        )
    }

    private func setGlobal(_ on: Bool) {
        prefs.mouseGesturesGlobal = on
        if on {
            _ = AXIsProcessTrustedWithOptions([
                kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
            ] as CFDictionary)
        }
        trusted = AXIsProcessTrusted()
        GlobalMouseGestureTap.shared.refresh()
    }

    private func requestAccessibility() {
        _ = AXIsProcessTrustedWithOptions([
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
        ] as CFDictionary)
        trusted = AXIsProcessTrusted()
        GlobalMouseGestureTap.shared.refresh()
    }

    private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Colors

private extension NSColor {
    convenience init?(mouseGestureHex hex: String) {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }

    var mouseGestureHexString: String {
        guard let srgb = usingColorSpace(.sRGB) else { return "#0A84FF" }
        let r = Int((min(max(srgb.redComponent, 0), 1) * 255).rounded())
        let g = Int((min(max(srgb.greenComponent, 0), 1) * 255).rounded())
        let b = Int((min(max(srgb.blueComponent, 0), 1) * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
