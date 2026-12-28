import CoreGraphics
import Foundation

/// A direction a right-button stroke can take. Coordinates are Cocoa screen
/// coordinates (y grows upward), so `.up` is a stroke toward the top of the
/// screen.
enum MouseGestureDirection: String, CaseIterable {
    case left = "L"
    case right = "R"
    case up = "U"
    case down = "D"
}

/// What a recognized mouse gesture asks the browser or the frontmost app to do.
enum MouseGestureAction: String, CaseIterable {
    case back
    case forward
    case reload
    case closeTab

    var title: String {
        switch self {
        case .back: return "后退"
        case .forward: return "前进"
        case .reload: return "刷新"
        case .closeTab: return "关闭标签页"
        }
    }

    /// The gesture strokes that trigger this action, written for Settings.
    var strokeHint: String {
        switch self {
        case .back: return "←"
        case .forward: return "→"
        case .reload: return "↑↓"
        case .closeTab: return "↓→ / ↓←"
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

    /// Ends a stroke and returns the action it maps to, if any.
    mutating func finish() -> MouseGestureAction? {
        guard isActive else { return nil }
        return Self.action(for: directions)
    }

    /// The action each stroke sequence maps to.
    ///
    /// `←` back, `→` forward, `↑↓` reload, and `↓→` / `↓←` close the tab.
    /// Nothing else fires, so a stray stroke never closes or navigates a page.
    static func action(for directions: [MouseGestureDirection]) -> MouseGestureAction? {
        switch directions {
        case [.left]: return .back
        case [.right]: return .forward
        case [.up, .down]: return .reload
        case [.down, .right], [.down, .left]: return .closeTab
        default: return nil
        }
    }

    private static func direction(dx: CGFloat, dy: CGFloat) -> MouseGestureDirection {
        if abs(dx) >= abs(dy) {
            return dx >= 0 ? .right : .left
        }
        return dy >= 0 ? .up : .down
    }
}
