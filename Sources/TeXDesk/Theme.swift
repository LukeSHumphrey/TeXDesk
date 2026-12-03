import AppKit
import SwiftUI

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
                  green: CGFloat((hex >> 8) & 0xff) / 255,
                  blue: CGFloat(hex & 0xff) / 255,
                  alpha: alpha)
    }
}

enum PatternKind: String, CaseIterable, Identifiable {
    case plain, dots, grid, diagonal, crosshatch, grain
    var id: String { rawValue }
    var title: String {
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

struct Theme: Identifiable {
    let id: String
    let name: String
    let isDark: Bool?              // nil = follow the system setting
    let editorBackground: NSColor
    let text: NSColor
    let command: NSColor
    let environment: NSColor
    let math: NSColor
    let citation: NSColor
    let comment: NSColor
    let gutterBackground: NSColor
    let gutterText: NSColor
    let selection: NSColor
    let cursor: NSColor
    let sidebar: NSColor?          // nil = standard macOS sidebar
    let panel: NSColor?            // nil = standard window background
    let backdrop: NSColor          // behind the PDF pages
    let backdropInk: NSColor?      // pattern colour; nil = system separator colour
    let pattern: PatternKind

    var colorScheme: ColorScheme? {
        guard let dark = isDark else { return nil }
        return dark ? .dark : .light
    }
}

enum Themes {
    static let all: [Theme] = [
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
    ]

    static func named(_ id: String) -> Theme {
        all.first { $0.id == id } ?? all[0]
    }

    /// The pattern actually used: the theme's own, unless the user picked one in Settings.
    static func pattern(for theme: Theme, override: String) -> PatternKind {
        PatternKind(rawValue: override) ?? theme.pattern
    }

    static func tile(for theme: Theme, override: String) -> NSImage? {
        let kind = pattern(for: theme, override: override)
        guard kind != .plain else { return nil }
        return Patterns.tile(kind, background: theme.backdrop, ink: theme.backdropInk ?? .separatorColor)
    }

    /// AppKit colour for the PDF backdrop (solid or pattern).
    static func backdropColor(for theme: Theme, override: String) -> NSColor {
        guard let tile = tile(for: theme, override: override) else { return theme.backdrop }
        return NSColor(patternImage: tile)
    }
}

/// Generates small seamless tiles for the backdrop patterns.
enum Patterns {
    static func tile(_ kind: PatternKind, background: NSColor, ink: NSColor) -> NSImage {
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
struct BackdropView: View {
    let theme: Theme
    let override: String

    var body: some View {
        if let tile = Themes.tile(for: theme, override: override) {
            Rectangle().fill(ImagePaint(image: Image(nsImage: tile)))
        } else {
            Color(nsColor: theme.backdrop)
        }
    }
}

extension View {
    /// Replaces a list's standard background with a theme colour (when the theme defines one).
    @ViewBuilder func themedListBackground(_ color: NSColor?) -> some View {
        if let c = color {
            self.scrollContentBackground(.hidden).background(Color(nsColor: c))
        } else {
            self
        }
    }
}

// MARK: - Settings UI

struct AppearanceSettings: View {
    @AppStorage("theme") private var themeID = "classic"
    @AppStorage("backdropPattern") private var patternOverride = "theme"

    var body: some View {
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

struct ThemeCard: View {
    let theme: Theme
    let override: String
    let selected: Bool

    var body: some View {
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
