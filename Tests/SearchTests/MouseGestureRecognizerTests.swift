import CoreGraphics
import Testing
@testable import Search

struct MouseGestureRecognizerTests {
    private func run(_ points: [CGPoint]) -> (active: Bool, directions: [MouseGestureDirection], action: MouseGestureAction?) {
        var recognizer = MouseGestureRecognizer()
        recognizer.begin(at: points[0])
        for point in points.dropFirst() { _ = recognizer.move(to: point) }
        return (recognizer.isActive, recognizer.directions, recognizer.finish())
    }

    @Test func smallMovementStaysARightClick() {
        let still = run([CGPoint(x: 100, y: 100), CGPoint(x: 100, y: 100)])
        #expect(!still.active && still.directions.isEmpty && still.action == nil)
        let jitter = run([CGPoint(x: 100, y: 100), CGPoint(x: 110, y: 100)])
        #expect(!jitter.active && jitter.directions.isEmpty && jitter.action == nil)
    }

    @Test func directionsMapToPageActions() {
        let left = run([CGPoint(x: 100, y: 100), CGPoint(x: 60, y: 100)])
        #expect(left.directions == [.left] && left.action == .back)
        let right = run([CGPoint(x: 100, y: 100), CGPoint(x: 140, y: 100)])
        #expect(right.directions == [.right] && right.action == .forward)
        let up = run([CGPoint(x: 100, y: 100), CGPoint(x: 100, y: 140)])
        #expect(up.directions == [.up] && up.action == nil)
        let upDown = run([CGPoint(x: 100, y: 100), CGPoint(x: 100, y: 140), CGPoint(x: 100, y: 90)])
        #expect(upDown.directions == [.up, .down] && upDown.action == .reload)
        let upLeft = run([CGPoint(x: 100, y: 100), CGPoint(x: 100, y: 140), CGPoint(x: 60, y: 140)])
        #expect(upLeft.directions == [.up, .left] && upLeft.action == .reopenClosedTab)
    }

    @Test func customBindingAndSixRuleLimitWork() {
        var rules = MouseGestureBindings.defaultRules
        #expect(rules.count == 6)
        rules[0] = MouseGestureBinding(action: .reload, directions: [.left])
        var custom = MouseGestureRecognizer()
        custom.begin(at: CGPoint(x: 100, y: 100))
        _ = custom.move(to: CGPoint(x: 60, y: 100))
        #expect(custom.finish(using: rules) == .reload)

        var extra = rules
        extra.append(MouseGestureBinding(action: .back, directions: [.right, .left]))
        #expect(MouseGestureBindings.sanitize(extra).count == 6)

        var shortcutRules = rules
        shortcutRules[0] = MouseGestureBinding(
            action: .customShortcut,
            directions: [.left],
            shortcut: MouseGestureShortcut(keyCode: 17, key: "T", command: true, shift: true)
        )
        var shortcut = MouseGestureRecognizer()
        shortcut.begin(at: CGPoint(x: 100, y: 100))
        _ = shortcut.move(to: CGPoint(x: 60, y: 100))
        let rule = shortcut.finishRule(using: shortcutRules)
        #expect(rule?.action == .customShortcut && rule?.shortcut?.display == "⇧⌘T")
    }

    @Test func downThenSideClosesTabAndDownAloneDoesNothing() {
        let downRight = run([CGPoint(x: 100, y: 300), CGPoint(x: 100, y: 260), CGPoint(x: 140, y: 260)])
        #expect(downRight.directions == [.down, .right] && downRight.action == .closeTab)
        let downLeft = run([CGPoint(x: 100, y: 300), CGPoint(x: 100, y: 260), CGPoint(x: 60, y: 260)])
        #expect(downLeft.directions == [.down, .left] && downLeft.action == .closeTab)
        let downOnly = run([CGPoint(x: 100, y: 300), CGPoint(x: 100, y: 260)])
        #expect(downOnly.directions == [.down] && downOnly.action == nil)
    }

    @Test func oppositeStrokeIsIgnored() {
        let leftRight = run([CGPoint(x: 100, y: 100), CGPoint(x: 60, y: 100), CGPoint(x: 100, y: 100)])
        #expect(leftRight.directions == [.left, .right] && leftRight.action == nil)
    }
}
