// Writes the disk image's background: design/dmg/background.png and background@2x.png.
//
//     xcrun swift design/dmg/make-background.swift
//
// dmgbuild merges the pair into one HiDPI TIFF (scripts/dmg-settings.py). Finder pins the picture
// to the top left of the window's content, which is the window minus its 32 pt title bar, so the
// last 32 pt of the canvas are bleed and stay empty. Coordinates are points from the top left,
// like dmgbuild's icon_locations: change a position here and there together.
import AppKit

let canvas = CGSize(width: 640, height: 400)
let appIcon = CGPoint(x: 180, y: 196) // icon centres, as in scripts/dmg-settings.py
let applications = CGPoint(x: 460, y: 196)
let headlineY = 68.0

// The cube from design/icon/make-icon.swift, on its 1024-point canvas: its top corner, the x of
// its two sides, its centre and its bottom corner, and the stroke that rounds the faces' corners.
let cube = (top: 214.0, left: 252.2, right: 771.8, centreX: 512.0, centreY: 514.0, bottom: 814.0)
let cornerStroke = 26.0
let shoulder = (cube.top + cube.centreY) / 2
let hip = shoulder + (cube.bottom - cube.centreY)
let topFace = [CGPoint(x: cube.centreX, y: cube.top), CGPoint(x: cube.right, y: shoulder),
               CGPoint(x: cube.centreX, y: cube.centreY), CGPoint(x: cube.left, y: shoulder)]
let leftFace = [CGPoint(x: cube.left, y: shoulder), CGPoint(x: cube.centreX, y: cube.centreY),
                CGPoint(x: cube.centreX, y: cube.bottom), CGPoint(x: cube.left, y: hip)]
let rightFace = [CGPoint(x: cube.centreX, y: cube.centreY), CGPoint(x: cube.right, y: shoulder),
                 CGPoint(x: cube.right, y: hip), CGPoint(x: cube.centreX, y: cube.bottom)]
let inset = topFace.map { CGPoint(x: cube.centreX + ($0.x - cube.centreX) / 2, y: shoulder + ($0.y - shoulder) / 2) }
// The cube's full extent on the icon's canvas, rounded corners included.
let extent = CGRect(x: cube.left, y: cube.top, width: cube.right - cube.left, height: cube.bottom - cube.top)
    .insetBy(dx: -cornerStroke / 2, dy: -cornerStroke / 2)

func color(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

// The icon's square runs from teal through blue to indigo. On this light page the cube's sides
// take the dark icon's full colours, quickUschovna's teal and BetterTab's indigo: the light
// icon's pale ones would fade into the page.
let teal = color(0x34C3B0), blue = color(0x3E8FD8), indigo = color(0x5856D6)
let faces = (top: (color(0xFFFFFF), color(0xFFFFFF)), left: (color(0x45D3BF), color(0x1F9C8C)),
             right: (color(0x807EF2), color(0x4B48C4)), inset: (color(0xD6E2F3), color(0xF6F9FF)))
let ink = NSColor(srgbRed: 0.09, green: 0.13, blue: 0.24, alpha: 1)

func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
    let font = NSFont.systemFont(ofSize: size, weight: weight)
    return font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? font
}

func cubeWidth(height: CGFloat) -> CGFloat { height * extent.width / extent.height }

// A cube `height` tall with its top left at `origin`: a white top with its inset, a teal side and
// an indigo one, as make-icon.swift's reference draws them, over one soft shadow.
func drawCube(origin: CGPoint, height: CGFloat, in ctx: CGContext) {
    let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
    // A face: filled, then stroked with the same paint to round its corners. The gradient runs
    // down the face's own height.
    func face(_ points: [CGPoint], _ colors: (NSColor, NSColor), rounded: Bool) {
        let path = CGMutablePath()
        path.addLines(between: points)
        path.closeSubpath()
        var clips: [CGPath] = [path]
        if rounded {
            clips.append(path.copy(strokingWithWidth: cornerStroke, lineCap: .round, lineJoin: .round, miterLimit: 10))
        }
        let gradient = CGGradient(colorsSpace: rgb, colors: [colors.0.cgColor, colors.1.cgColor] as CFArray,
                                  locations: [0, 1])!
        let ys = points.map(\.y)
        for clip in clips {
            ctx.saveGState()
            ctx.addPath(clip)
            ctx.clip()
            ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: ys.min()!), end: CGPoint(x: 0, y: ys.max()!),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            ctx.restoreGState()
        }
    }

    ctx.saveGState()
    // A shadow's offset and blur are in device pixels, y up, whatever the transform: scale them,
    // and point the offset down.
    let scale = hypot(ctx.ctm.a, ctx.ctm.b)
    ctx.setShadow(offset: CGSize(width: 0, height: -height * 0.08 * scale), blur: height * 0.30 * scale,
                  color: indigo.withAlphaComponent(0.30).cgColor)
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    // From here on, the icon's own coordinates.
    ctx.translateBy(x: origin.x, y: origin.y)
    ctx.scaleBy(x: height / extent.height, y: height / extent.height)
    ctx.translateBy(x: -extent.minX, y: -extent.minY)
    face(topFace, faces.top, rounded: true)
    face(leftFace, faces.left, rounded: true)
    face(rightFace, faces.right, rounded: true)
    face(inset, faces.inset, rounded: false)
    ctx.endTransparencyLayer()
    ctx.restoreGState()
}

// Cubes drifting at the edges at different depths: (centre, height, degrees of tilt, opacity).
let drifting: [(CGPoint, CGFloat, CGFloat, CGFloat)] = [
    (CGPoint(x: 62, y: 74), 46, -12, 0.55),
    (CGPoint(x: 32, y: 198), 26, 16, 0.30),
    (CGPoint(x: 90, y: 316), 34, 8, 0.40),
    (CGPoint(x: 580, y: 66), 40, 14, 0.50),
    (CGPoint(x: 610, y: 188), 24, -18, 0.28),
    (CGPoint(x: 560, y: 312), 32, -8, 0.38),
]

func draw(in ctx: CGContext) {
    let rgb = CGColorSpace(name: CGColorSpace.sRGB)!

    // A cool white, turning a little blue towards the bottom, with a blue glow behind the icons.
    let wash = CGGradient(colorsSpace: rgb, colors: [
        CGColor(srgbRed: 0.988, green: 0.994, blue: 1.0, alpha: 1),
        CGColor(srgbRed: 0.922, green: 0.953, blue: 0.992, alpha: 1),
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(wash, start: .zero, end: CGPoint(x: 0, y: canvas.height), options: [])
    let glow = CGGradient(colorsSpace: rgb, colors: [
        blue.withAlphaComponent(0.13).cgColor, blue.withAlphaComponent(0).cgColor,
    ] as CFArray, locations: [0, 1])!
    let middle = CGPoint(x: canvas.width / 2, y: appIcon.y)
    ctx.drawRadialGradient(glow, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: 300, options: [])

    // A faint dot grid that fades out towards the middle, so the icons sit on a clean field.
    ctx.saveGState()
    for x in stride(from: 8.0, to: canvas.width, by: 16) {
        for y in stride(from: 8.0, to: canvas.height, by: 16) {
            let d = hypot((x - middle.x) / 320, (y - middle.y) / 200)
            let alpha = max(0, min(1, (d - 0.55) / 0.6)) * 0.16
            guard alpha > 0.005 else { continue }
            ctx.setFillColor(blue.withAlphaComponent(alpha).cgColor)
            ctx.fillEllipse(in: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
        }
    }
    ctx.restoreGState()

    for (centre, height, tilt, opacity) in drifting {
        ctx.saveGState()
        ctx.setAlpha(opacity)
        ctx.translateBy(x: centre.x, y: centre.y)
        ctx.rotate(by: tilt * .pi / 180)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        drawCube(origin: CGPoint(x: -cubeWidth(height: height) / 2, y: -height / 2), height: height, in: ctx)
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    // The headline: "Drag. Drop." and then the cube, the app itself.
    let words = NSAttributedString(string: "Drag. Drop.", attributes: [
        .font: rounded(30, .bold), .foregroundColor: ink, .kern: -0.3,
    ])
    let cubeHeight = 40.0, gap = 14.0
    let width = words.size().width + gap + cubeWidth(height: cubeHeight)
    let x = (canvas.width - width) / 2
    words.draw(at: CGPoint(x: x, y: headlineY - words.size().height / 2))
    drawCube(origin: CGPoint(x: x + words.size().width + gap, y: headlineY - cubeHeight / 2 - 1),
             height: cubeHeight, in: ctx)

    // The arrow: a hop from the app that lands level at Applications, dots growing into a chevron
    // and turning from teal to indigo on the way, as the icon's square does.
    let from = CGPoint(x: appIcon.x + 84, y: appIcon.y), to = CGPoint(x: applications.x - 80, y: applications.y)
    let rise = CGPoint(x: from.x + 36, y: from.y - 36), land = CGPoint(x: to.x - 46, y: to.y)
    func point(_ t: CGFloat) -> CGPoint {
        let u = 1 - t
        let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
        return CGPoint(x: a * from.x + b * rise.x + c * land.x + d * to.x,
                       y: a * from.y + b * rise.y + c * land.y + d * to.y)
    }
    let dots = 10
    for i in 0..<dots {
        let t = 0.84 * CGFloat(i) / CGFloat(dots - 1)
        let p = point(t), r = 1.5 + 1.8 * t
        let shade = teal.blended(withFraction: t / 0.84, of: indigo)!
        ctx.setFillColor(shade.withAlphaComponent(0.22 + 0.78 * t).cgColor)
        ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
    }
    ctx.move(to: CGPoint(x: to.x - 9, y: to.y - 10))
    ctx.addLine(to: to)
    ctx.addLine(to: CGPoint(x: to.x - 9, y: to.y + 10))
    ctx.setStrokeColor(indigo.cgColor)
    ctx.setLineWidth(4.5)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.strokePath()
}

func render(scale: CGFloat, to url: URL) throws {
    let ctx = CGContext(data: nil, width: Int(canvas.width * scale), height: Int(canvas.height * scale),
                        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // Flip to top-left points, like Finder's.
    ctx.translateBy(x: 0, y: canvas.height * scale)
    ctx.scaleBy(x: scale, y: -scale)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    draw(in: ctx)
    NSGraphicsContext.current = nil
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    rep.size = canvas // 72 dpi at 1x, 144 at 2x, which tiffutil needs to pair them
    try rep.representation(using: .png, properties: [:])!.write(to: url)
    print("wrote \(url.path)")
}

let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
try render(scale: 1, to: folder.appendingPathComponent("background.png"))
try render(scale: 2, to: folder.appendingPathComponent("background@2x.png"))
