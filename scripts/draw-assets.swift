import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count >= 3 else {
    fputs("Usage: draw-assets.swift <app-icon-png> <menu-icon-pdf> [ios-icon-png] [favicon-svg]\n", stderr)
    exit(1)
}

let iconOut = URL(fileURLWithPath: args[1])
let menuOut = URL(fileURLWithPath: args[2])

// Single source of truth: flat warm-paper palette matching JuxuHeroIconView & hero-light.svg
private let paperRGB: (CGFloat, CGFloat, CGFloat) = (0.95, 0.94, 0.91) // #F2F0E8
private let inkRGB: (CGFloat, CGFloat, CGFloat) = (0.11, 0.12, 0.15)   // #1C1F26
private let vermilionRGB: (CGFloat, CGFloat, CGFloat) = (0.86, 0.27, 0.21) // #DC4535
private let macBorderAlpha: CGFloat = 0.12
private let glyphInsetFraction: CGFloat = 0.15

func continuousSquirclePath(in rect: CGRect, radius: CGFloat) -> CGPath {
    if radius <= 0 {
        return CGPath(rect: rect, transform: nil)
    }
    let p = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    let path = CGMutablePath()
    var points = [NSPoint](repeating: .zero, count: 3)
    for i in 0..<p.elementCount {
        let type = p.element(at: i, associatedPoints: &points)
        switch type {
        case .moveTo: path.move(to: points[0])
        case .lineTo: path.addLine(to: points[0])
        case .curveTo, .cubicCurveTo: path.addCurve(to: points[2], control1: points[0], control2: points[1])
        case .quadraticCurveTo: path.addQuadCurve(to: points[1], control: points[0])
        case .closePath: path.closeSubpath()
        @unknown default: break
        }
    }
    return path
}

func drawNibEmblem(in ctx: CGContext, rect: CGRect, primary: CGColor, accent: CGColor, isMenu: Bool) {
    ctx.saveGState()
    ctx.translateBy(x: rect.minX, y: rect.minY)
    ctx.scaleBy(x: rect.width / 100.0, y: rect.height / 100.0)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    let nib = CGMutablePath()
    nib.move(to: CGPoint(x: 50, y: 86))
    nib.addLine(to: CGPoint(x: 78, y: 46))
    nib.addLine(to: CGPoint(x: 68, y: 22))
    nib.addLine(to: CGPoint(x: 32, y: 22))
    nib.addLine(to: CGPoint(x: 22, y: 46))
    nib.closeSubpath()

    if isMenu {
        // Outer rounded-square keycap matching Apple native input method menu icons
        let framePath = continuousSquirclePath(in: CGRect(x: 6, y: 9, width: 88, height: 82), radius: 20)
        ctx.addPath(framePath)
        ctx.setStrokeColor(primary)
        ctx.setLineWidth(7.5)
        ctx.strokePath()

        // Pure-vector even-odd nib silhouette with hollow ink slit & breather eye (no blend modes in PDF)
        let nibCutout = CGMutablePath()
        nibCutout.move(to: CGPoint(x: 50, y: 74))
        nibCutout.addLine(to: CGPoint(x: 70, y: 46))
        nibCutout.addLine(to: CGPoint(x: 63, y: 26))
        nibCutout.addLine(to: CGPoint(x: 37, y: 26))
        nibCutout.addLine(to: CGPoint(x: 30, y: 46))
        nibCutout.closeSubpath()

        // Inner slit + breather circle as non-overlapping subpaths for clean even-odd cutout
        nibCutout.addPath(continuousSquirclePath(in: CGRect(x: 47.2, y: 53.0, width: 5.6, height: 15.0), radius: 2.0))
        nibCutout.addEllipse(in: CGRect(x: 43.5, y: 39.0, width: 13.0, height: 13.0))

        ctx.addPath(nibCutout)
        ctx.setFillColor(primary)
        ctx.fillPath(using: .evenOdd)
    } else {
        ctx.addPath(nib)
        ctx.setFillColor(primary)
        ctx.fillPath()

        // Vermilion ink slit & breather eye
        ctx.setStrokeColor(accent)
        ctx.setLineWidth(4.5)
        ctx.move(to: CGPoint(x: 50, y: 85))
        ctx.addLine(to: CGPoint(x: 50, y: 51))
        ctx.strokePath()

        ctx.setFillColor(accent)
        ctx.fillEllipse(in: CGRect(x: 43.5, y: 41.5, width: 13, height: 13))

        // Base collar bar
        ctx.setFillColor(primary)
        ctx.addPath(continuousSquirclePath(in: CGRect(x: 30, y: 11, width: 40, height: 7), radius: 3.5))
        ctx.fillPath()
    }

    ctx.restoreGState()
}

// Pure flat icon (zero gradients, zero drop shadows, zero specular rims).
// iOS supplies its own mask, so emit an opaque full-bleed 24-bit RGB tile (color_type=2).
func renderIcon(to output: URL, forIOS: Bool) throws {
    let size = 1024
    let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = forIOS ? CGImageAlphaInfo.noneSkipLast.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: size * 4,
        space: cs,
        bitmapInfo: bitmapInfo
    ) else {
        throw NSError(domain: "draw-assets", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to create CGContext"])
    }

    let paper = CGColor(red: paperRGB.0, green: paperRGB.1, blue: paperRGB.2, alpha: 1.0)
    let ink = CGColor(red: inkRGB.0, green: inkRGB.1, blue: inkRGB.2, alpha: 1.0)
    let vermilion = CGColor(red: vermilionRGB.0, green: vermilionRGB.1, blue: vermilionRGB.2, alpha: 1.0)

    // Apple HIG macOS grid: 824x824 squircle inside 1024x1024 canvas
    let rect = forIOS ? CGRect(x: 0, y: 0, width: size, height: size) : CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = continuousSquirclePath(in: rect, radius: forIOS ? 0 : rect.width * 0.225)

    ctx.addPath(shape)
    ctx.setFillColor(paper)
    ctx.fillPath()

    let glyphRect = rect.insetBy(dx: rect.width * glyphInsetFraction, dy: rect.height * glyphInsetFraction)
    drawNibEmblem(in: ctx, rect: glyphRect, primary: ink, accent: vermilion, isMenu: false)

    // Subtle hairline edge for macOS only so the flat paper tile remains crisp on light surfaces
    if !forIOS {
        let bw: CGFloat = 4.0
        let borderRect = rect.insetBy(dx: bw * 0.5, dy: bw * 0.5)
        ctx.addPath(continuousSquirclePath(in: borderRect, radius: borderRect.width * 0.225))
        ctx.setStrokeColor(CGColor(red: inkRGB.0, green: inkRGB.1, blue: inkRGB.2, alpha: macBorderAlpha))
        ctx.setLineWidth(bw)
        ctx.strokePath()
    }

    guard let img = ctx.makeImage() else {
        throw NSError(domain: "draw-assets", code: 4, userInfo: [NSLocalizedDescriptionKey: "Failed to create CGImage"])
    }
    guard let dest = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "draw-assets", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to create PNG destination"])
    }
    let props: CFDictionary = forIOS ? [kCGImagePropertyHasAlpha: false] as CFDictionary : [:] as CFDictionary
    CGImageDestinationAddImage(dest, img, props)
    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "draw-assets", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to finalize PNG"])
    }
}

func renderFaviconSVG(to output: URL) throws {
    // 64x64 rounded flat tile matching the exact macOS/iOS nib geometry & palette
    // Emblem sits inside inset 15% box => scale = 0.70 * 64 / 100 = 0.448, offset = 9.6
    let svg = """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
      <rect x="0.5" y="0.5" width="63" height="63" rx="14" fill="#F2F0E8" stroke="#1C1F26" stroke-opacity="0.12" stroke-width="1"/>
      <g transform="translate(9.6, 9.6) scale(0.448)">
        <path d="M50 14 L78 54 L68 78 L32 78 L22 54 Z" fill="#1C1F26"/>
        <line x1="50" y1="15" x2="50" y2="49" stroke="#DC4535" stroke-width="4.5" stroke-linecap="round"/>
        <circle cx="50" cy="52" r="6.5" fill="#DC4535"/>
        <rect x="30" y="82" width="40" height="7" rx="3.5" fill="#1C1F26"/>
      </g>
    </svg>
    """
    try svg.write(to: output, atomically: true, encoding: .utf8)
}

try renderIcon(to: iconOut, forIOS: false)
if args.count > 3 { try renderIcon(to: URL(fileURLWithPath: args[3]), forIOS: true) }
if args.count > 4 { try renderFaviconSVG(to: URL(fileURLWithPath: args[4])) }

// 2. Render 18x18 Vector Template PDF for macOS Menu Bar
do {
    final class MenuIconView: NSView {
        override func draw(_ dirtyRect: NSRect) {
            guard let ctx = NSGraphicsContext.current?.cgContext else { return }
            drawNibEmblem(
                in: ctx,
                rect: bounds,
                primary: NSColor.black.cgColor,
                accent: NSColor.black.cgColor,
                isMenu: true
            )
        }
    }
    let v = MenuIconView(frame: NSRect(x: 0, y: 0, width: 18, height: 18))
    let pdf = v.dataWithPDF(inside: v.bounds)
    try pdf.write(to: menuOut)
}
