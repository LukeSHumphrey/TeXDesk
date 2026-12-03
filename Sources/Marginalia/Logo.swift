import SwiftUI
import AppKit
import ScholarCore

/// Marginalia's logo: highlighted lines held by TeXDesk's brace. The same artwork as
/// Icon/Marginalia.svg, drawn in code so it is sharp at any size.
struct LogoMark: View {
    var size: CGFloat = 22

    var body: some View {
        Canvas { context, canvasSize in
            context.withCGContext { cg in
                LogoArtwork.draw(in: cg, size: canvasSize.width)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Marginalia")
    }
}

enum LogoArtwork {
    // The icon's 1024-point artwork; the rounded square spans 100…924.
    private static let origin: CGFloat = 100
    private static let side: CGFloat = 824

    private static let background = NSColor(hex: 0x1C1D22).cgColor
    private static let purple = NSColor(hex: 0xC792EA).cgColor
    private static let amber = NSColor(hex: 0xF7B267).cgColor
    private static let plainLine = NSColor(hex: 0x4C505B).cgColor
    private static let markedLine = NSColor(hex: 0x8A5A20).cgColor

    /// TeXDesk's opening brace, in its own 355 × 1000 coordinate space.
    private static let braceData = "M355 989C355 979 349 979 339 978C260 973 223 928 214 892C211 881 211 879 211 844V694C211 664 211 613 209 603C196 537 132 511 93 500C211 466 211 395 211 367V187C211 115 211 93 235 68C253 50 276 26 346 22C351 21 355 17 355 11C355 0 347 0 335 0C235 0 146 51 144 123V306C144 400 144 416 118 444C104 458 77 485 14 489C7 489 0 490 0 500C0 510 6 510 16 511C59 514 144 535 144 635V833C144 891 144 925 196 962C239 992 304 1000 335 1000C347 1000 355 1000 355 989Z"
    private static let brace = SVGPath.parse(braceData)

    /// Draws the rounded square and its contents into a size × size box (y pointing down).
    static func draw(in cg: CGContext, size: CGFloat) {
        let k = size / side
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
            CGRect(x: (x - origin) * k, y: (y - origin) * k, width: w * k, height: h * k)
        }
        func fillRounded(_ r: CGRect, radius: CGFloat, _ color: CGColor) {
            let radius = min(radius, r.width / 2, r.height / 2)
            cg.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil))
            cg.setFillColor(color)
            cg.fillPath()
        }

        fillRounded(CGRect(x: 0, y: 0, width: size, height: size), radius: 185 * k, background)

        // The brace: translate(196 322) scale(0.38), filled and stroked so its thin parts stay visible.
        var transform = CGAffineTransform(translationX: (196 - origin) * k, y: (322 - origin) * k)
            .scaledBy(x: 0.38 * k, y: 0.38 * k)
        if let scaled = brace.copy(using: &transform) {
            cg.addPath(scaled)
            cg.setFillColor(purple)
            cg.fillPath()
            cg.addPath(scaled)
            cg.setStrokeColor(purple)
            cg.setLineWidth(14 * 0.38 * k)
            cg.setLineJoin(.round)
            cg.strokePath()
        }

        fillRounded(rect(324, 436, 470, 152), radius: 14 * k, amber)
        let lines: [(CGFloat, CGFloat, CGColor)] = [
            (360, 430, plainLine), (466, 400, markedLine), (536, 440, markedLine), (642, 300, plainLine),
        ]
        for (y, width, color) in lines {
            fillRounded(rect(352, y, width, 22), radius: 11 * k, color)
        }
    }

    /// The full icon, with the same margins as the .icns, for the Dock when the app runs from Xcode.
    static func appIcon(size: CGFloat = 512) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: true) { bounds in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            let inset = bounds.width * origin / 1024
            cg.translateBy(x: inset, y: inset)
            draw(in: cg, size: bounds.width * side / 1024)
            return true
        }
    }
}

/// Reads the absolute M, L, H, V, C and Z commands of an SVG path.
enum SVGPath {
    static func parse(_ d: String) -> CGPath {
        var tokens: [String] = []
        var number = ""
        func flush() {
            if !number.isEmpty { tokens.append(number); number = "" }
        }
        for ch in d {
            if ch.isLetter {
                flush()
                tokens.append(String(ch))
            } else if ch == "-" {
                flush()
                number.append(ch)
            } else if ch.isNumber || ch == "." {
                number.append(ch)
            } else {
                flush()
            }
        }
        flush()

        let path = CGMutablePath()
        var index = 0
        var command: Character = "M"
        var current = CGPoint.zero
        func next() -> CGFloat {
            defer { index += 1 }
            return index < tokens.count ? CGFloat(Double(tokens[index]) ?? 0) : 0
        }
        while index < tokens.count {
            if let first = tokens[index].first, first.isLetter {
                command = first
                index += 1
                if command == "Z" || command == "z" {
                    path.closeSubpath()
                    continue
                }
            }
            switch command {
            case "M":
                current = CGPoint(x: next(), y: next())
                path.move(to: current)
                command = "L"
            case "L":
                current = CGPoint(x: next(), y: next())
                path.addLine(to: current)
            case "H":
                current.x = next()
                path.addLine(to: current)
            case "V":
                current.y = next()
                path.addLine(to: current)
            case "C":
                let control1 = CGPoint(x: next(), y: next())
                let control2 = CGPoint(x: next(), y: next())
                current = CGPoint(x: next(), y: next())
                path.addCurve(to: current, control1: control1, control2: control2)
            default:
                index += 1
            }
        }
        return path
    }
}
