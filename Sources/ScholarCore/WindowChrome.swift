import AppKit
import SwiftUI

/// Paints the window's title bar / toolbar with the theme colour, including in full screen,
/// where macOS moves the toolbar into a separate window that SwiftUI's toolbarBackground doesn't reach.
public struct WindowChromeAccessor: NSViewRepresentable {
    public let color: NSColor?   // nil = standard macOS look
    /// Reports how far the full-screen toolbar overlaps the content (0 when windowed).
    public var onToolbarOverlap: ((CGFloat) -> Void)?

    public init(color: NSColor?, onToolbarOverlap: ((CGFloat) -> Void)? = nil) {
        self.color = color
        self.onToolbarOverlap = onToolbarOverlap
    }

    public func makeNSView(context: Context) -> ChromeView {
        let v = ChromeView()
        v.color = color
        v.onToolbarOverlap = onToolbarOverlap
        return v
    }

    public func updateNSView(_ v: ChromeView, context: Context) {
        v.color = color
        v.onToolbarOverlap = onToolbarOverlap
        v.apply()
    }

    public final class ChromeView: NSView {
        var color: NSColor?
        var onToolbarOverlap: ((CGFloat) -> Void)?
        private var lastOverlap: CGFloat = -1
        private var observers: [NSObjectProtocol] = []

        deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }

        override public func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach { NotificationCenter.default.removeObserver($0) }
            observers = []
            guard let w = window else { return }
            let names: [Notification.Name] = [
                NSWindow.willEnterFullScreenNotification, NSWindow.didEnterFullScreenNotification,
                NSWindow.willExitFullScreenNotification, NSWindow.didExitFullScreenNotification,
                NSWindow.didBecomeKeyNotification,
            ]
            for name in names {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: w, queue: .main) { [weak self] _ in
                    self?.apply()
                    // The full-screen toolbar window is set up during the transition; style it again once it settles.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self?.apply() }
                })
            }
            DispatchQueue.main.async { [weak self] in self?.apply() }
        }

        func apply() {
            guard let w = window else { return }
            w.titlebarAppearsTransparent = color != nil
            w.backgroundColor = color ?? .windowBackgroundColor
            // The traffic-light buttons live in the title bar view, in both windowed and full-screen modes.
            guard let titlebar = w.standardWindowButton(.closeButton)?.superview else { return }
            Self.paint(titlebar, color: color)
            if let container = titlebar.superview { Self.paint(container, color: color) }
            if let toolbarWindow = titlebar.window, toolbarWindow !== w {
                toolbarWindow.backgroundColor = color ?? .windowBackgroundColor
            }
            reportOverlap(window: w, titlebar: titlebar)
        }

        /// In full screen the toolbar lives in its own window. Compare its bottom edge with the top of
        /// the area macOS reserves for content; any difference is how much content is hidden under it.
        private func reportOverlap(window w: NSWindow, titlebar: NSView) {
            var overlap: CGFloat = 0
            if w.styleMask.contains(.fullScreen), let tw = titlebar.window, tw !== w {
                let contentTop = w.frame.minY + w.contentLayoutRect.maxY      // screen coordinates, y up
                let toolbarBottom = tw.frame.minY
                overlap = max(0, min(80, (contentTop - toolbarBottom).rounded()))
            }
            guard overlap != lastOverlap else { return }
            lastOverlap = overlap
            let report = onToolbarOverlap
            DispatchQueue.main.async { report?(overlap) }
        }

        private static func paint(_ view: NSView, color: NSColor?) {
            view.wantsLayer = true
            view.layer?.backgroundColor = color?.cgColor
            // Hide the translucent blur so the colour shows; restore it for the standard look.
            for sub in view.subviews where sub is NSVisualEffectView {
                sub.isHidden = color != nil
            }
        }
    }
}
