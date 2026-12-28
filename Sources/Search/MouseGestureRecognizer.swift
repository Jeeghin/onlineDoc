import CoreGraphics
import Foundation

/// A direction a right-button stroke can take. Coordinates are Cocoa screen
/// coordinates (y grows upward), so `.up` is a stroke toward the top of the
/// screen.
enum MouseGestureDirection: String, CaseIterable, Codable, Hashable {
    case left = "L"
    case right = "R"
    case up = "U"
    case down = "D"

    var symbol: String {
        switch self {
        case .left: return "←"
        case .right: return "→"
        case .up: return "↑"
        case .down: return "↓"
        }
    }
}

/// What a recognized mouse gesture asks the browser or the frontmost app to do.
enum MouseGestureAction: String, CaseIterable, Codable, Hashable {
    case back
    case forward
    case reload
    case closeTab
    case reopenClosedTab
    case customShortcut

    var title: String {
        switch self {
        case .back: return "后退"
        case .forward: return "前进"
        case .reload: return "刷新"
        case .closeTab: return "关闭标签页"
        case .reopenClosedTab: return "恢复关闭的标签页"
        case .customShortcut: return "自定义快捷键"
        }
    }

    /// The gesture strokes that trigger this action, written for Settings.
    var strokeHint: String {
        switch self {
        case .back: return "←"
        case .forward: return "→"
        case .reload: return "↑↓"
        case .closeTab: return "↓→ / ↓←"
        case .reopenClosedTab: return "↑←"
        case .customShortcut: return "自定义"
        }
    }
}

/// A keyboard shortcut sent to the app in front, for a gesture action that
/// is not one of the built-in browser actions.
struct MouseGestureShortcut: Codable, Equatable, Hashable {
    var keyCode: UInt16
    var key: String
    var command = true
    var shift = false
    var option = false
    var control = false

    /// How the shortcut reads in Settings, e.g. ⇧⌘T.
    var display: String {
        (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + (command ? "⌘" : "") + key.uppercased()
    }
}

/// One editable gesture rule: a direction sequence and the action it runs.
struct MouseGestureBinding: Codable, Equatable, Identifiable {
    var id: UUID
    var action: MouseGestureAction
    var directions: [MouseGestureDirection]
    /// Only used when `action == .customShortcut`.
    var shortcut: MouseGestureShortcut?

    init(id: UUID = UUID(), action: MouseGestureAction,
         directions: [MouseGestureDirection], shortcut: MouseGestureShortcut? = nil) {
        self.id = id
        self.action = action
        self.directions = directions
        self.shortcut = shortcut
    }
}

/// The gesture rules, their defaults and the preset strokes the settings
/// picker offers. A person may keep up to six rules.
enum MouseGestureBindings {
    static let maxCount = 6
    static let maxDirections = 2

    static let defaultRules: [MouseGestureBinding] = [
        MouseGestureBinding(action: .back, directions: [.left]),
        MouseGestureBinding(action: .forward, directions: [.right]),
        MouseGestureBinding(action: .reload, directions: [.up, .down]),
        MouseGestureBinding(action: .closeTab, directions: [.down, .right]),
        MouseGestureBinding(action: .closeTab, directions: [.down, .left]),
        MouseGestureBinding(action: .reopenClosedTab, directions: [.up, .left]),
    ]

    /// One- and two-direction strokes, the common ones first.
    static let presetStrokes: [[MouseGestureDirection]] = {
        var strokes: [[MouseGestureDirection]] = MouseGestureDirection.allCases.map { [$0] }
        let common: [[MouseGestureDirection]] = [
            [.up, .down], [.down, .up],
            [.up, .left], [.up, .right],
            [.down, .left], [.down, .right],
            [.left, .right], [.right, .left],
        ]
        for stroke in common where !strokes.contains(stroke) { strokes.append(stroke) }
        for first in MouseGestureDirection.allCases {
            for second in MouseGestureDirection.allCases {
                let stroke = [first, second]
                if !strokes.contains(stroke) { strokes.append(stroke) }
            }
        }
        return strokes
    }()

    static func strokeText(_ directions: [MouseGestureDirection]) -> String {
        directions.map(\.symbol).joined()
    }

    static func decode(_ raw: String) -> [MouseGestureBinding] {
        guard !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let rules = try? JSONDecoder().decode([MouseGestureBinding].self, from: data) else {
            return defaultRules
        }
        return sanitize(rules)
    }

    static func encode(_ rules: [MouseGestureBinding]) -> String {
        guard let data = try? JSONEncoder().encode(sanitize(rules)),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }

    /// Drops empty/overlong rules and duplicate strokes, and caps the list
    /// at six. Keeps the order, so the first rule for a stroke wins.
    static func sanitize(_ rules: [MouseGestureBinding]) -> [MouseGestureBinding] {
        var result: [MouseGestureBinding] = []
        for rule in rules {
            guard result.count < maxCount else { break }
            guard (1...maxDirections).contains(rule.directions.count) else { continue }
            guard !result.contains(where: { $0.directions == rule.directions }) else { continue }
            result.append(rule)
        }
        return result
    }

    static func rule(for directions: [MouseGestureDirection], rules: [MouseGestureBinding]) -> MouseGestureBinding? {
        rules.first { $0.directions == directions }
    }

    static func action(for directions: [MouseGestureDirection], rules: [MouseGestureBinding]) -> MouseGestureAction? {
        rule(for: directions, rules: rules)?.action
    }

    /// Compare only what the rules do, not the identity UUIDs.
    static func sameMapping(_ lhs: [MouseGestureBinding], _ rhs: [MouseGestureBinding]) -> Bool {
        lhs.count == rhs.count && zip(lhs, rhs).allSatisfy {
            $0.action == $1.action && $0.directions == $1.directions
        }
    }
}

/// Recognizes a right-button drag as a short sequence of directions.
///
/// The same recognizer feeds both scopes: the page in 云文档 and the global
/// event tap. It starts recording on mouse-down, only calls the stroke a
/// gesture after a small movement threshold (so an ordinary right-click keeps
/// opening the context menu), and turns the path into directions in steps so
/// hand jitter does not produce extra turns.
struct MouseGestureRecognizer {
    struct Configuration {
        /// Movement from the right-click point before this is a gesture at all.
        var activationDistance: CGFloat = 18
        /// Movement in one direction before it is recorded as a stroke.
        var segmentDistance: CGFloat = 30
        /// Longest direction sequence considered (more than two is only for
        /// canceling an accidental stroke cleanly).
        var maxDirections: Int = 3
    }

    let configuration: Configuration
    private(set) var isActive = false
    private(set) var directions: [MouseGestureDirection] = []
    private var startPoint: CGPoint?
    private var anchorPoint: CGPoint?
    private var lastPoint: CGPoint?
    private(set) var totalTravel: CGFloat = 0

    init(configuration: Configuration = Configuration()) {
        self.configuration = configuration
    }

    mutating func begin(at point: CGPoint) {
        startPoint = point
        anchorPoint = point
        lastPoint = point
        isActive = false
        directions = []
        totalTravel = 0
    }

    /// Feeds a new pointer location. Returns whether the movement has become
    /// a gesture (and should draw its trail / swallow the context menu).
    @discardableResult
    mutating func move(to point: CGPoint) -> Bool {
        guard let startPoint, let anchorPoint, let lastPoint else { return false }
        totalTravel += hypot(point.x - lastPoint.x, point.y - lastPoint.y)
        self.lastPoint = point

        if !isActive {
            guard hypot(point.x - startPoint.x, point.y - startPoint.y) >= configuration.activationDistance else {
                return false
            }
            isActive = true
        }

        let dx = point.x - anchorPoint.x
        let dy = point.y - anchorPoint.y
        guard hypot(dx, dy) >= configuration.segmentDistance else { return isActive }

        let direction = Self.direction(dx: dx, dy: dy)
        if directions.count < configuration.maxDirections, directions.last != direction {
            directions.append(direction)
        }
        self.anchorPoint = point
        return true
    }

    /// Ends a stroke and returns the action its rule maps to, if any.
    mutating func finish(using rules: [MouseGestureBinding] = MouseGestureBindings.defaultRules) -> MouseGestureAction? {
        finishRule(using: rules)?.action
    }

    /// Ends a stroke and returns the whole rule, including a custom shortcut.
    mutating func finishRule(using rules: [MouseGestureBinding] = MouseGestureBindings.defaultRules) -> MouseGestureBinding? {
        guard isActive else { return nil }
        return MouseGestureBindings.rule(for: directions, rules: rules)
    }

    /// The action each stroke sequence maps to under the built-in defaults.
    /// Custom rules are resolved by `MouseGestureBindings.action(for:rules:)`.
    static func action(for directions: [MouseGestureDirection]) -> MouseGestureAction? {
        MouseGestureBindings.action(for: directions, rules: MouseGestureBindings.defaultRules)
    }

    private static func direction(dx: CGFloat, dy: CGFloat) -> MouseGestureDirection {
        if abs(dx) >= abs(dy) {
            return dx >= 0 ? .right : .left
        }
        return dy >= 0 ? .up : .down
    }
}
