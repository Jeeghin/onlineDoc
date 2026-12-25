import AppKit

// From macOS 27 AppKit decides whether a menu item's image shows, and
// typically hides it, unless the item asks for it (NSMenuItem.h,
// preferredImageVisibility). Search's own menus whose pictures say which
// row is which — a site's icon, a space's icon — ask for theirs; plain
// symbols in ordinary menus are left to AppKit (idea 1644).
extension NSMenuItem {
    /// Its image shown whatever AppKit would choose. Nothing before macOS 27.
    func showImageAlways() {
        guard #available(macOS 27, *) else { return }
        let selector = NSSelectorFromString("setPreferredImageVisibility:")
        guard responds(to: selector) else { return }
        typealias Setter = @convention(c) (AnyObject, Selector, Int) -> Void
        unsafeBitCast(method(for: selector), to: Setter.self)(self, selector, 1) // NSMenuItemImageVisibilityVisible
    }

    /// Whether the menu draws its image: it has one, and, from macOS 27,
    /// asked for it to show. For the bench and the tests.
    var drawsImage: Bool {
        guard image != nil else { return false }
        guard #available(macOS 27, *) else { return true }
        let selector = NSSelectorFromString("preferredImageVisibility")
        guard responds(to: selector) else { return true }
        typealias Getter = @convention(c) (AnyObject, Selector) -> Int
        return unsafeBitCast(method(for: selector), to: Getter.self)(self, selector) == 1
    }
}
