import SwiftUI
import AppKit

/// Two panes with a divider you can drag, used instead of HSplitView / VSplitView.
/// Those keep resetting their sizes when the views inside them update, and their divider is a
/// one-point target. Here the divider is a few points wide, shows the resize cursor, follows the
/// pointer exactly, and the split is kept as a fraction in user defaults under `key`.
/// When the space is too small for both minimum sizes, the panes share it in proportion.
/// Double-click the divider to go back to the default split.
public struct SplitPane<First: View, Second: View>: View {
    public enum Direction { case horizontal, vertical }

    private let direction: Direction
    private let key: String
    private let defaultFraction: Double
    private let minFirst: CGFloat
    private let minSecond: CGFloat
    private let showSecond: Bool
    private let first: First
    private let second: Second
    private let stored: AppStorage<Double>
    /// The split while dragging; saved when the drag ends.
    private let live = State<CGFloat?>(initialValue: nil)
    private let hovering = State<Bool>(initialValue: false)
    private let cursorPushed = State<Bool>(initialValue: false)

    public static var thickness: CGFloat { 6 }

    /// - Parameters:
    ///   - direction: `.horizontal` puts the panes side by side, `.vertical` one above the other.
    ///   - key: user-defaults key for the divider position.
    ///   - defaultFraction: share of the space the first pane gets at first.
    ///   - showSecond: false hides the second pane and the divider; the first pane keeps its identity.
    public init(_ direction: Direction, key: String, defaultFraction: Double = 0.5,
                minFirst: CGFloat = 200, minSecond: CGFloat = 200, showSecond: Bool = true,
                @ViewBuilder first: () -> First, @ViewBuilder second: () -> Second) {
        self.direction = direction
        self.key = key
        self.defaultFraction = defaultFraction
        self.minFirst = minFirst
        self.minSecond = minSecond
        self.showSecond = showSecond
        self.first = first()
        self.second = second()
        self.stored = AppStorage(wrappedValue: defaultFraction, key)
    }

    private var horizontal: Bool { direction == .horizontal }
    private var spaceName: String { "SplitPane." + key }

    public var body: some View {
        GeometryReader { geo in
            let total = horizontal ? geo.size.width : geo.size.height
            let size = showSecond ? firstSize(total) : total
            if horizontal {
                HStack(spacing: 0) {
                    first.frame(width: size).frame(maxHeight: .infinity).clipped()
                    if showSecond {
                        handle(total: total)
                        second.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                    }
                }
            } else {
                VStack(spacing: 0) {
                    first.frame(height: size).frame(maxWidth: .infinity).clipped()
                    if showSecond {
                        handle(total: total)
                        second.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                    }
                }
            }
        }
        .coordinateSpace(name: spaceName)
    }

    /// Size of the first pane for the given total length, kept within the minimum sizes.
    private func firstSize(_ total: CGFloat) -> CGFloat {
        let available = max(0, total - Self.thickness)
        let fraction = min(1, max(0, live.wrappedValue ?? CGFloat(stored.wrappedValue)))
        if minFirst + minSecond >= available {
            // Not room for both minimums: share the space in proportion to them.
            return (available * minFirst / max(1, minFirst + minSecond)).rounded()
        }
        return min(max(fraction * available, minFirst), available - minSecond).rounded()
    }

    private func handle(total: CGFloat) -> some View {
        let available = max(1, total - Self.thickness)
        return ZStack {
            Color.clear
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(width: horizontal ? 1 : nil, height: horizontal ? nil : 1)
        }
        .frame(width: horizontal ? Self.thickness : nil, height: horizontal ? nil : Self.thickness)
        .contentShape(Rectangle())
        .onHover { inside in
            hovering.wrappedValue = inside
            if inside {
                pushCursor()
            } else if live.wrappedValue == nil {
                popCursor()
            }
        }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .named(spaceName))
                .onChanged { value in
                    // Use the pointer's position in the whole split, not the translation:
                    // the divider moves during the drag, so a translation measured on it would jitter.
                    let position = (horizontal ? value.location.x : value.location.y) - Self.thickness / 2
                    live.wrappedValue = min(1, max(0, position / available))
                    pushCursor()
                }
                .onEnded { _ in
                    if live.wrappedValue != nil {
                        // Save what is actually shown, so a later drag starts from there.
                        stored.wrappedValue = Double(firstSize(total) / available)
                    }
                    live.wrappedValue = nil
                    if !hovering.wrappedValue { popCursor() }
                }
        )
        .simultaneousGesture(TapGesture(count: 2).onEnded { stored.wrappedValue = defaultFraction })
    }

    private func pushCursor() {
        guard !cursorPushed.wrappedValue else { return }
        (horizontal ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push()
        cursorPushed.wrappedValue = true
    }

    private func popCursor() {
        guard cursorPushed.wrappedValue else { return }
        NSCursor.pop()
        cursorPushed.wrappedValue = false
    }
}
