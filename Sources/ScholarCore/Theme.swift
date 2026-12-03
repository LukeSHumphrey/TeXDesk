import AppKit
import SwiftUI

extension NSColor {
    public convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
                  green: CGFloat((hex >> 8) & 0xff) / 255,
                  blue: CGFloat(hex & 0xff) / 255,
                  alpha: alpha)
    }
}

public enum PatternKind: String, CaseIterable, Identifiable {
    case plain, dots, grid, diagonal, crosshatch, grain
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .plain: return "Plain"
        case .dots: return "Dots"
        case .grid: return "Graph grid"
        case .diagonal: return "Diagonal lines"
        case .crosshatch: return "Crosshatch"
        case .grain: return "Paper grain"
        }
    }
}

public struct Theme: Identifiable {
    public let id: String
    public let name: String
    public let isDark: Bool?              // nil = follow the system setting
    public let editorBackground: NSColor
    public let text: NSColor
    public let command: NSColor
    public let environment: NSColor
    public let math: NSColor
    public let citation: NSColor
    public let comment: NSColor
    public let gutterBackground: NSColor
    public let gutterText: NSColor
    public let selection: NSColor
    public let cursor: NSColor
    public let sidebar: NSColor?          // nil = standard macOS sidebar
    public let panel: NSColor?            // nil = standard window background
    public let backdrop: NSColor          // behind the PDF pages
    public let backdropInk: NSColor?      // pattern colour; nil = system separator colour
    public let pattern: PatternKind

    public var colorScheme: ColorScheme? {
        guard let dark = isDark else { return nil }
        return dark ? .dark : .light
    }
}

public enum Themes {
    public static let all: [Theme] = [
        Theme(id: "classic", name: "Classic", isDark: nil,
              editorBackground: .textBackgroundColor, text: .textColor,
              command: .systemBlue, environment: .systemPurple, math: .systemTeal,
              citation: .systemOrange, comment: .systemGray,
              gutterBackground: .controlBackgroundColor, gutterText: .secondaryLabelColor,
              selection: .selectedTextBackgroundColor, cursor: .textColor,
              sidebar: nil, panel: nil,
              backdrop: .underPageBackgroundColor, backdropInk: nil, pattern: .plain),

        Theme(id: "paper", name: "Paper", isDark: false,
              editorBackground: NSColor(hex: 0xFBF7EE), text: NSColor(hex: 0x3B3A36),
              command: NSColor(hex: 0x1F5F99), environment: NSColor(hex: 0x7A4FA0), math: NSColor(hex: 0x2E7D5B),
              citation: NSColor(hex: 0xB0601A), comment: NSColor(hex: 0x9A958A),
              gutterBackground: NSColor(hex: 0xF3EEE2), gutterText: NSColor(hex: 0xA8A294),
              selection: NSColor(hex: 0xE9DFC4), cursor: NSColor(hex: 0x3B3A36),
              sidebar: NSColor(hex: 0xF5F0E4), panel: NSColor(hex: 0xF5F0E4),
              backdrop: NSColor(hex: 0xE8E1D3), backdropInk: NSColor(hex: 0xC9BFAA), pattern: .dots),

        Theme(id: "graph", name: "Graph", isDark: false,
              editorBackground: NSColor(hex: 0xFFFFFF), text: NSColor(hex: 0x1D2733),
              command: NSColor(hex: 0x1F6FD1), environment: NSColor(hex: 0x6B4BC8), math: NSColor(hex: 0x0E8A72),
              citation: NSColor(hex: 0xC2571A), comment: NSColor(hex: 0x8C96A3),
              gutterBackground: NSColor(hex: 0xF4F7FB), gutterText: NSColor(hex: 0x9AA6B5),
              selection: NSColor(hex: 0xD6E6FA), cursor: NSColor(hex: 0x1D2733),
              sidebar: NSColor(hex: 0xF4F7FB), panel: NSColor(hex: 0xF4F7FB),
              backdrop: NSColor(hex: 0xEEF3F9), backdropInk: NSColor(hex: 0xC7D6EA), pattern: .grid),

        Theme(id: "blueprint", name: "Blueprint", isDark: true,
              editorBackground: NSColor(hex: 0x0F2A4A), text: NSColor(hex: 0xE4EEF9),
              command: NSColor(hex: 0x7CC4FF), environment: NSColor(hex: 0xC3A6FF), math: NSColor(hex: 0x7FE0C2),
              citation: NSColor(hex: 0xFFC27A), comment: NSColor(hex: 0x6F8BAA),
              gutterBackground: NSColor(hex: 0x0C2340), gutterText: NSColor(hex: 0x5E7C9E),
              selection: NSColor(hex: 0x23507F), cursor: NSColor(hex: 0xFFFFFF),
              sidebar: NSColor(hex: 0x0C2340), panel: NSColor(hex: 0x0C2340),
              backdrop: NSColor(hex: 0x1A4A7A), backdropInk: NSColor(hex: 0x3A6EA5), pattern: .grid),

        Theme(id: "midnight", name: "Midnight", isDark: true,
              editorBackground: NSColor(hex: 0x1C1D22), text: NSColor(hex: 0xDADBE0),
              command: NSColor(hex: 0x82AAFF), environment: NSColor(hex: 0xC792EA), math: NSColor(hex: 0xC3E88D),
              citation: NSColor(hex: 0xF7B267), comment: NSColor(hex: 0x6B6F7B),
              gutterBackground: NSColor(hex: 0x18191D), gutterText: NSColor(hex: 0x4C505B),
              selection: NSColor(hex: 0x343846), cursor: NSColor(hex: 0xFFFFFF),
              sidebar: NSColor(hex: 0x18191D), panel: NSColor(hex: 0x18191D),
              backdrop: NSColor(hex: 0x26272D), backdropInk: NSColor(hex: 0x30323A), pattern: .diagonal),

        Theme(id: "solarized-light", name: "Solarized Light", isDark: false,
              editorBackground: NSColor(hex: 0xFDF6E3), text: NSColor(hex: 0x657B83),
              command: NSColor(hex: 0x268BD2), environment: NSColor(hex: 0x6C71C4), math: NSColor(hex: 0x2AA198),
              citation: NSColor(hex: 0xCB4B16), comment: NSColor(hex: 0x93A1A1),
              gutterBackground: NSColor(hex: 0xEEE8D5), gutterText: NSColor(hex: 0x93A1A1),
              selection: NSColor(hex: 0xE4DDC8), cursor: NSColor(hex: 0x586E75),
              sidebar: NSColor(hex: 0xEEE8D5), panel: NSColor(hex: 0xEEE8D5),
              backdrop: NSColor(hex: 0xEEE8D5), backdropInk: NSColor(hex: 0xDDD6C1), pattern: .crosshatch),

        Theme(id: "solarized-dark", name: "Solarized Dark", isDark: true,
              editorBackground: NSColor(hex: 0x002B36), text: NSColor(hex: 0x839496),
              command: NSColor(hex: 0x268BD2), environment: NSColor(hex: 0x6C71C4), math: NSColor(hex: 0x2AA198),
              citation: NSColor(hex: 0xCB4B16), comment: NSColor(hex: 0x586E75),
              gutterBackground: NSColor(hex: 0x073642), gutterText: NSColor(hex: 0x586E75),
              selection: NSColor(hex: 0x0A4A5A), cursor: NSColor(hex: 0x93A1A1),
              sidebar: NSColor(hex: 0x073642), panel: NSColor(hex: 0x073642),
              backdrop: NSColor(hex: 0x073642), backdropInk: NSColor(hex: 0x0D4553), pattern: .crosshatch),

        Theme(id: "gruvbox-dark", name: "Gruvbox Dark", isDark: true,
              editorBackground: NSColor(hex: 0x282828), text: NSColor(hex: 0xEBDBB2),
              command: NSColor(hex: 0x83A598), environment: NSColor(hex: 0xD3869B), math: NSColor(hex: 0xB8BB26),
              citation: NSColor(hex: 0xFE8019), comment: NSColor(hex: 0x928374),
              gutterBackground: NSColor(hex: 0x1D2021), gutterText: NSColor(hex: 0x665C54),
              selection: NSColor(hex: 0x504945), cursor: NSColor(hex: 0xEBDBB2),
              sidebar: NSColor(hex: 0x1D2021), panel: NSColor(hex: 0x1D2021),
              backdrop: NSColor(hex: 0x32302F), backdropInk: NSColor(hex: 0x45403D), pattern: .grain),

        Theme(id: "gruvbox-light", name: "Gruvbox Light", isDark: false,
              editorBackground: NSColor(hex: 0xFBF1C7), text: NSColor(hex: 0x3C3836),
              command: NSColor(hex: 0x076678), environment: NSColor(hex: 0x8F3F71), math: NSColor(hex: 0x79740E),
              citation: NSColor(hex: 0xAF3A03), comment: NSColor(hex: 0x928374),
              gutterBackground: NSColor(hex: 0xF2E5BC), gutterText: NSColor(hex: 0xBDAE93),
              selection: NSColor(hex: 0xEBDBB2), cursor: NSColor(hex: 0x3C3836),
              sidebar: NSColor(hex: 0xF2E5BC), panel: NSColor(hex: 0xF2E5BC),
              backdrop: NSColor(hex: 0xEBDBB2), backdropInk: NSColor(hex: 0xD5C4A1), pattern: .dots),

        Theme(id: "tokyo-night", name: "Tokyo Night", isDark: true,
              editorBackground: NSColor(hex: 0x1A1B26), text: NSColor(hex: 0xC0CAF5),
              command: NSColor(hex: 0x7AA2F7), environment: NSColor(hex: 0xBB9AF7), math: NSColor(hex: 0x9ECE6A),
              citation: NSColor(hex: 0xFF9E64), comment: NSColor(hex: 0x565F89),
              gutterBackground: NSColor(hex: 0x16161E), gutterText: NSColor(hex: 0x3B4261),
              selection: NSColor(hex: 0x283457), cursor: NSColor(hex: 0xC0CAF5),
              sidebar: NSColor(hex: 0x16161E), panel: NSColor(hex: 0x16161E),
              backdrop: NSColor(hex: 0x24283B), backdropInk: NSColor(hex: 0x2F3549), pattern: .grid),

        Theme(id: "oxford", name: "Oxford", isDark: true,
              editorBackground: NSColor(hex: 0x14213D), text: NSColor(hex: 0xE77E7E),
              command: NSColor(hex: 0xE200E6), environment: NSColor(hex: 0xBB69F2), math: NSColor(hex: 0x00C70D),
              citation: NSColor(hex: 0xE72604), comment: NSColor(hex: 0x578CE8),
              gutterBackground: NSColor(hex: 0x071840), gutterText: NSColor(hex: 0x3E5A8C),
              selection: NSColor(hex: 0x25365E), cursor: NSColor(hex: 0xF0F0F0),
              sidebar: NSColor(hex: 0x071840), panel: NSColor(hex: 0x071840),
              backdrop: NSColor(hex: 0x15326F), backdropInk: NSColor(hex: 0x24478C), pattern: .crosshatch),

        Theme(id: "crimson", name: "Crimson", isDark: true,
              editorBackground: NSColor(hex: 0x2A1416), text: NSColor(hex: 0xF1DEDC),
              command: NSColor(hex: 0x7FB6E0), environment: NSColor(hex: 0xE79BC4), math: NSColor(hex: 0xE6C27A),
              citation: NSColor(hex: 0xFF7A59), comment: NSColor(hex: 0x9A7072),
              gutterBackground: NSColor(hex: 0x220F11), gutterText: NSColor(hex: 0x6E4A4C),
              selection: NSColor(hex: 0x4A2226), cursor: NSColor(hex: 0xF1DEDC),
              sidebar: NSColor(hex: 0x220F11), panel: NSColor(hex: 0x220F11),
              backdrop: NSColor(hex: 0x3A1C1F), backdropInk: NSColor(hex: 0x52292D), pattern: .diagonal),
    ]

    public static func named(_ id: String) -> Theme {
        all.first { $0.id == id } ?? all[0]
    }

    /// The pattern actually used: the theme's own, unless the user picked one in Settings.
    public static func pattern(for theme: Theme, override: String) -> PatternKind {
        PatternKind(rawValue: override) ?? theme.pattern
    }

    public static func tile(for theme: Theme, override: String) -> NSImage? {
        let kind = pattern(for: theme, override: override)
        guard kind != .plain else { return nil }
        return Patterns.tile(kind, background: theme.backdrop, ink: theme.backdropInk ?? .separatorColor)
    }

    /// Light or dark controls to suit the theme (nil follows the system setting).
    public static func applyAppearance(_ theme: Theme) {
        switch theme.isDark {
        case .some(true): NSApp.appearance = NSAppearance(named: .darkAqua)
        case .some(false): NSApp.appearance = NSAppearance(named: .aqua)
        case .none: NSApp.appearance = nil
        }
    }

    /// AppKit colour for the PDF backdrop (solid or pattern).
    public static func backdropColor(for theme: Theme, override: String) -> NSColor {
        guard let tile = tile(for: theme, override: override) else { return theme.backdrop }
        return NSColor(patternImage: tile)
    }
}

/// Generates small seamless tiles for the backdrop patterns.
public enum Patterns {
    public static func tile(_ kind: PatternKind, background: NSColor, ink: NSColor) -> NSImage {
        let side: CGFloat
        switch kind {
        case .grid: side = 100
        case .grain: side = 96
        case .dots: side = 14
        default: side = 12
        }
        return NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            background.setFill()
            rect.fill()
            switch kind {
            case .plain:
                break
            case .dots:
                ink.setFill()
                NSBezierPath(ovalIn: NSRect(x: side / 2 - 1.2, y: side / 2 - 1.2, width: 2.4, height: 2.4)).fill()
            case .grid:
                let minor = NSBezierPath()
                minor.lineWidth = 0.5
                for i in stride(from: 10.0, to: Double(side), by: 10.0) {
                    let p = CGFloat(i)
                    minor.move(to: NSPoint(x: p, y: 0)); minor.line(to: NSPoint(x: p, y: side))
                    minor.move(to: NSPoint(x: 0, y: p)); minor.line(to: NSPoint(x: side, y: p))
                }
                ink.withAlphaComponent(0.55).setStroke()
                minor.stroke()
                let major = NSBezierPath()
                major.lineWidth = 1
                major.move(to: NSPoint(x: 0.5, y: 0)); major.line(to: NSPoint(x: 0.5, y: side))
                major.move(to: NSPoint(x: 0, y: 0.5)); major.line(to: NSPoint(x: side, y: 0.5))
                ink.setStroke()
                major.stroke()
            case .diagonal, .crosshatch:
                let path = NSBezierPath()
                path.lineWidth = 1
                for offset in [-side, 0, side] {
                    path.move(to: NSPoint(x: offset, y: 0)); path.line(to: NSPoint(x: offset + side, y: side))
                    if kind == .crosshatch {
                        path.move(to: NSPoint(x: offset, y: side)); path.line(to: NSPoint(x: offset + side, y: 0))
                    }
                }
                ink.setStroke()
                path.stroke()
            case .grain:
                // Deterministic speckle so the tile looks the same every time it is drawn.
                var seed: UInt32 = 0x9E3779B9
                func next() -> CGFloat {
                    seed = seed &* 1_664_525 &+ 1_013_904_223
                    return CGFloat(seed >> 8) / CGFloat(1 << 24)
                }
                for _ in 0..<420 {
                    let x = next() * side
                    let y = next() * side
                    let a = 0.15 + next() * 0.45
                    ink.withAlphaComponent(a).setFill()
                    NSRect(x: x, y: y, width: 1, height: 1).fill()
                }
            }
            return true
        }
    }
}

/// SwiftUI view that paints a theme's backdrop (used where there is no PDF yet).
public struct BackdropView: View {
    public let theme: Theme
    public let override: String

    public init(theme: Theme, override: String) {
        self.theme = theme
        self.override = override
    }

    public var body: some View {
        if let tile = Themes.tile(for: theme, override: override) {
            Rectangle().fill(ImagePaint(image: Image(nsImage: tile)))
        } else {
            Color(nsColor: theme.backdrop)
        }
    }
}

extension View {
    /// Replaces a list's standard background with a theme colour (when the theme defines one).
    @ViewBuilder public func themedListBackground(_ color: NSColor?) -> some View {
        if let c = color {
            self.scrollContentBackground(.hidden).background(Color(nsColor: c))
        } else {
            self
        }
    }
}

// MARK: - Settings UI

public struct AppearanceSettings: View {
    @AppStorage("theme") private var themeID = "classic"
    @AppStorage("backdropPattern") private var patternOverride = "theme"

    public init() {}

    public var body: some View {
        Form {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
                ForEach(Themes.all) { theme in
                    ThemeCard(theme: theme, override: patternOverride, selected: theme.id == themeID)
                        .onTapGesture { themeID = theme.id }
                }
            }
            .padding(.bottom, 8)
            Picker("Background pattern", selection: $patternOverride) {
                Text("Theme default").tag("theme")
                Divider()
                ForEach(PatternKind.allCases) { Text($0.title).tag($0.rawValue) }
            }
        }
        .padding()
    }
}

public struct ThemeCard: View {
    public let theme: Theme
    public let override: String
    public let selected: Bool

    public init(theme: Theme, override: String, selected: Bool) {
        self.theme = theme
        self.override = override
        self.selected = selected
    }

    public var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    (Text("\\section").foregroundColor(Color(nsColor: theme.command))
                     + Text("{Intro}").foregroundColor(Color(nsColor: theme.text)))
                    (Text("Text ").foregroundColor(Color(nsColor: theme.text))
                     + Text("$x^2$").foregroundColor(Color(nsColor: theme.math)))
                    Text("\\cite{kipf}").foregroundColor(Color(nsColor: theme.citation))
                    Text("% note").foregroundColor(Color(nsColor: theme.comment))
                }
                .font(.system(size: 9, design: .monospaced))
                .padding(6)
                .frame(width: 84, height: 66, alignment: .topLeading)
                .background(Color(nsColor: theme.editorBackground))

                ZStack {
                    BackdropView(theme: theme, override: override)
                    Rectangle()
                        .fill(Color.white)
                        .frame(width: 30, height: 42)
                        .shadow(color: .black.opacity(0.15), radius: 1, y: 1)
                }
                .frame(width: 56, height: 66)
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(selected ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: selected ? 2.5 : 1)
            )
            Text(theme.name).font(.caption)
        }
        .contentShape(Rectangle())
    }
}
