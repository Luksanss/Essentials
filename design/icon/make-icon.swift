// Writes Essentials/AppIcon.icon, the app icon: the menu-bar cube drawn solid, its top inset like a
// keycap, on a square that runs from teal to indigo.
//
//     xcrun swift design/icon/make-icon.swift [output.icon]
//     xcrun swift design/icon/make-icon.swift --reference <folder>
//
// The icon is an Icon Composer document: icon.json plus one SVG per layer. Xcode's actool turns it
// into Assets.car and AppIcon.icns, with the light, dark, tinted and clear looks.
//
// With --reference it instead draws the design itself (design/prototype/AppIcon.dc.html, as the
// spec sheet shows it) with CoreGraphics, to <folder>/reference-light.png and reference-dark.png,
// to hold next to what Icon Composer renders. Both come from the numbers below.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: The design's numbers (the spec sheet's § The app icon, on a 1024 grid, y down)

typealias Point = (x: Double, y: Double)

// The cube, seen from above: its top corner, the x of its two sides, its centre and its bottom
// corner. The faces' other corners follow from these (the sides are as tall as top to centre).
let cube = (top: 214.0, left: 252.2, right: 771.8, centreX: 512.0, centreY: 514.0, bottom: 814.0)
let shoulder = (cube.top + cube.centreY) / 2 // 364: where the top face meets the two sides
let hip = shoulder + (cube.bottom - cube.centreY) // 664: the sides' lower outer corners

let topFace: [Point] = [(cube.centreX, cube.top), (cube.right, shoulder), (cube.centreX, cube.centreY), (cube.left, shoulder)]
let leftFace: [Point] = [(cube.left, shoulder), (cube.centreX, cube.centreY), (cube.centreX, cube.bottom), (cube.left, hip)]
let rightFace: [Point] = [(cube.centreX, cube.centreY), (cube.right, shoulder), (cube.right, hip), (cube.centreX, cube.bottom)]
// The inset is the top face at half size about its own centre, with sharp corners.
let inset: [Point] = topFace.map { (cube.centreX + ($0.x - cube.centreX) / 2, shoulder + ($0.y - shoulder) / 2) }
// The design rounds the three faces' corners by stroking each with a line this wide in its own
// colour, so every face is half of it bigger all round, and neighbours overlap by that much.
let cornerStroke = 26.0
// The design's shadow under the cube: 20 down, blurred by 24 (an SVG standard deviation).
let shadow = (y: 20.0, blur: 24.0)

/// One look's colours: the design's light and dark palettes.
struct Palette {
    var background: [(at: Double, hex: String)] // top left to bottom right
    var top: String
    var left: (String, String) // top to bottom
    var right: (String, String)
    var inset: (String, String)
    var shadow: Double // black, this opaque
    var gloss: Double // the design's own glass: white fading out over the top 45 %
    var rim: Double // and a white line, 6 wide, round the square
}

let light = Palette(
    background: [(0, "34C3B0"), (0.55, "3E8FD8"), (1, "5856D6")],
    top: "FFFFFF", left: ("EAF8F6", "CDEBE7"), right: ("DCDDF8", "BDC0EF"), inset: ("D6E2F3", "F6F9FF"),
    shadow: 0.22, gloss: 0.22, rim: 0.45)
let dark = Palette(
    background: [(0, "3B3E47"), (0.55, "2A2C33"), (1, "1B1C20")],
    top: "F2F3F7", left: ("45D3BF", "1F9C8C"), right: ("807EF2", "4B48C4"), inset: ("C6C9D3", "FFFFFF"),
    shadow: 0.5, gloss: 0.1, rim: 0.16)

// MARK: Geometry

func n(_ v: Double) -> String {
    let rounded = (v * 100).rounded() / 100
    return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
}

func polygon(_ points: [Point]) -> String {
    "M" + points.map { "\(n($0.x)),\(n($0.y))" }.joined(separator: " L") + " Z"
}

/// A convex polygon grown by `r` on every side, with round corners: the outline of the polygon
/// filled and then stroked `2 r` wide with round joins. A filled shape, not a stroke: actool fills
/// a layer's paths, and a stroked path would lose its width.
func grown(_ points: [Point], by r: Double) -> String {
    let count = points.count
    var area = 0.0
    for i in 0..<count {
        let a = points[i], b = points[(i + 1) % count]
        area += a.x * b.y - b.x * a.y
    }
    // With y down, a positive area is clockwise on screen, and the outside is to the left.
    let sign = area > 0 ? 1.0 : -1.0
    let normals: [Point] = (0..<count).map { i in
        let a = points[i], b = points[(i + 1) % count]
        let length = hypot(b.x - a.x, b.y - a.y)
        return (sign * (b.y - a.y) / length * r, -sign * (b.x - a.x) / length * r)
    }
    let arc = "A\(n(r)),\(n(r)) 0 0 \(area > 0 ? 1 : 0)"
    var path = ""
    for i in 0..<count {
        let a = points[i], b = points[(i + 1) % count]
        let normal = normals[i], next = normals[(i + 1) % count]
        path += i == 0 ? "M\(n(a.x + normal.x)),\(n(a.y + normal.y))" : ""
        path += " L\(n(b.x + normal.x)),\(n(b.y + normal.y)) \(arc) \(n(b.x + next.x)),\(n(b.y + next.y))"
    }
    return path + " Z"
}

// MARK: The reference drawing

func color(_ hex: String, alpha: Double = 1) -> CGColor {
    let value = UInt32(hex, radix: 16) ?? 0
    return CGColor(
        srgbRed: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
        blue: Double(value & 0xFF) / 255, alpha: alpha)
}

func cgPath(_ points: [Point]) -> CGPath {
    let path = CGMutablePath()
    path.addLines(between: points.map { CGPoint(x: $0.x, y: $0.y) })
    path.closeSubpath()
    return path
}

/// The design's rounded square, `inset` in from the canvas edge.
func square(inset i: Double) -> CGPath {
    let path = CGMutablePath()
    let lo = i, hi = 1024 - i
    path.move(to: CGPoint(x: lo, y: 230))
    path.addCurve(to: CGPoint(x: 230, y: lo), control1: CGPoint(x: lo, y: 60 + i), control2: CGPoint(x: 60 + i, y: lo))
    path.addLine(to: CGPoint(x: 794, y: lo))
    path.addCurve(to: CGPoint(x: hi, y: 230), control1: CGPoint(x: 964 - i, y: lo), control2: CGPoint(x: hi, y: 60 + i))
    path.addLine(to: CGPoint(x: hi, y: 794))
    path.addCurve(to: CGPoint(x: 794, y: hi), control1: CGPoint(x: hi, y: 964 - i), control2: CGPoint(x: 964 - i, y: hi))
    path.addLine(to: CGPoint(x: 230, y: hi))
    path.addCurve(to: CGPoint(x: lo, y: 794), control1: CGPoint(x: 60 + i, y: hi), control2: CGPoint(x: lo, y: 964 - i))
    path.closeSubpath()
    return path
}

/// Draws the design as the prototype's SVG does, layer by layer.
func reference(_ palette: Palette, pixels: Int) throws -> Data {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
              data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw CocoaError(.featureUnsupported) }
    let scale = Double(pixels) / 1024
    // The SVG's coordinates: y down.
    context.translateBy(x: 0, y: Double(pixels))
    context.scaleBy(x: scale, y: -scale)

    /// Fills `clip` with a gradient running from `from` to `to`, continued past both ends.
    func fill(_ clip: [CGPath], _ stops: [(at: Double, color: CGColor)], from: CGPoint, to: CGPoint) {
        guard let gradient = CGGradient(
            colorsSpace: space, colors: stops.map(\.color) as CFArray, locations: stops.map { CGFloat($0.at) })
        else { return }
        for path in clip {
            context.saveGState()
            context.addPath(path)
            context.clip()
            context.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            context.restoreGState()
        }
    }
    /// A face: filled, then stroked with the same paint to round its corners. The gradient runs
    /// down the face's own height, as the SVG's does.
    func face(_ points: [Point], _ colors: (String, String), rounded: Bool) {
        let path = cgPath(points)
        var clip = [path]
        if rounded {
            clip.append(path.copy(strokingWithWidth: cornerStroke, lineCap: .round, lineJoin: .round, miterLimit: 10))
        }
        let ys = points.map(\.y)
        fill(clip, [(0, color(colors.0)), (1, color(colors.1))],
             from: CGPoint(x: 0, y: ys.min() ?? 0), to: CGPoint(x: 0, y: ys.max() ?? 0))
    }

    let plate = square(inset: 0)
    fill([plate], palette.background.map { ($0.at, color($0.hex)) }, from: .zero, to: CGPoint(x: 1024, y: 1024))
    fill([plate], [(0, color("FFFFFF", alpha: palette.gloss)), (0.45, color("FFFFFF", alpha: 0))],
         from: .zero, to: CGPoint(x: 0, y: 1024))
    context.addPath(square(inset: 3))
    context.setStrokeColor(color("FFFFFF", alpha: palette.rim))
    context.setLineWidth(6)
    context.strokePath()

    // One shadow under the whole cube. CoreGraphics takes the offset in pixels, y up, and a blur
    // of about twice the SVG's standard deviation.
    context.saveGState()
    context.setShadow(
        offset: CGSize(width: 0, height: -shadow.y * scale), blur: shadow.blur * 2 * scale,
        color: color("000000", alpha: palette.shadow))
    context.beginTransparencyLayer(auxiliaryInfo: nil)
    face(topFace, (palette.top, palette.top), rounded: true)
    face(leftFace, palette.left, rounded: true)
    face(rightFace, palette.right, rounded: true)
    face(inset, palette.inset, rounded: false)
    context.endTransparencyLayer()
    context.restoreGState()

    let data = NSMutableData()
    guard let image = context.makeImage(),
          let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
    else { throw CocoaError(.featureUnsupported) }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    return data as Data
}

// MARK: The Icon Composer document

func svg(_ contents: String) -> String {
    """
    <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
      \(contents)
    </svg>

    """
}

/// A layer's shape. White, because the layer's fill in icon.json colours it.
func shape(_ path: String) -> String {
    svg("<path fill=\"#FFFFFF\" d=\"\(path)\"/>")
}

/// The whole canvas in the background's three colours, top left to bottom right. The gradient is
/// the SVG's own, which Icon Composer keeps when icon.json gives the layer no fill.
func backdrop(_ palette: Palette) -> String {
    let stops = palette.background.map { "<stop offset=\"\(n($0.at))\" stop-color=\"#\($0.hex)\"/>" }
    return svg("""
    <defs>
        <linearGradient id="background" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="1024" y2="1024">
          \(stops.joined(separator: "\n      "))
        </linearGradient>
      </defs>
      <path fill="url(#background)" d="M0,0 H1024 V1024 H0 Z"/>
    """)
}

/// A colour as icon.json writes it.
func srgb(_ hex: String) -> String {
    let value = UInt32(hex, radix: 16) ?? 0
    let parts = [16, 8, 0].map { String(format: "%.5f", Double((value >> $0) & 0xFF) / 255) }
    return "extended-srgb:\(parts.joined(separator: ",")),1.00000"
}

func solid(_ hex: String) -> Any {
    ["solid": srgb(hex)]
}

/// A gradient from top to bottom. icon.json's gradients have exactly two colours. On a layer one
/// runs between two points of the layer's own bounding box (0 to 1 each way, y down), which is
/// how the design's faces are shaded; on the icon's background Icon Composer always runs it from
/// the top edge to the bottom one, whatever the points say.
func gradient(_ colors: (String, String)) -> Any {
    [
        "linear-gradient": [srgb(colors.0), srgb(colors.1)],
        "orientation": ["start": ["x": 0.5, "y": 0], "stop": ["x": 0.5, "y": 1]],
    ] as [String: Any]
}

/// A value for the default look and another for dark.
func looks(_ light: Any, dark: Any) -> [[String: Any]] {
    [["value": light], ["appearance": "dark", "value": dark]]
}

func layer(_ name: String, glass: Bool = false, fill: [[String: Any]]) -> [String: Any] {
    ["name": name, "image-name": "\(name).svg", "glass": glass, "fill-specializations": fill]
}

/// A group with its shadow, and without glass's bright rim (specular): the only glass in the icon
/// is the layer that casts the shadow, and it's out of sight.
func group(_ name: String, _ layers: [[String: Any]], shadow: String, opacity: Double = 0.5) -> [String: Any] {
    [
        "name": name, "layers": layers, "specular": false,
        "shadow": ["kind": shadow, "opacity": opacity], "translucency": ["enabled": false, "value": 0.5],
    ]
}

// The cube's outline: the six outer corners, without the rounding.
let outline: [Point] = [topFace[0], topFace[1], rightFace[2], rightFace[3], leftFace[3], leftFace[0]]
let svgs = [
    "inset": shape(polygon(inset)),
    "right": shape(grown(rightFace, by: cornerStroke / 2)),
    "left": shape(grown(leftFace, by: cornerStroke / 2)),
    "top": shape(grown(topFace, by: cornerStroke / 2)),
    "silhouette": shape(polygon(outline)),
    "backdrop": backdrop(light),
    "backdrop-dark": backdrop(dark),
]

// The first group, and the first layer in a group, is drawn on top.
let icon: [String: Any] = [
    // What the system builds the tinted and clear looks on, and what lies under the backdrop in
    // the other two: the background's first and last colours, top to bottom.
    "fill-specializations": looks(
        gradient((light.background[0].hex, light.background[2].hex)),
        dark: gradient((dark.background[0].hex, dark.background[2].hex))),
    "groups": [
        // The cube as the design stacks it: the right face over the left one over the top, and the
        // inset over them all. Flat colour, not glass: glass would draw a bright rim round every
        // face, and the design has none.
        group("Cube", [
            layer("inset", fill: looks(gradient(light.inset), dark: gradient(dark.inset))),
            layer("right", fill: looks(gradient(light.right), dark: gradient(dark.right))),
            layer("left", fill: looks(gradient(light.left), dark: gradient(dark.left))),
            layer("top", fill: looks(solid(light.top), dark: solid(dark.top))),
        ], shadow: "none"),
        // The design's one soft shadow under the whole cube. Icon Composer gives a shadow only to
        // glass, and one per layer, so three glass faces would cast three that pile up where they
        // meet. So this layer casts it: the cube's outline as one piece of glass, out of sight
        // under the faces (they're bigger by the rounding), in the background's middle colour so
        // that not even its edge shows. The shadow is the system's own, at full strength, which
        // comes out close to the design's in light mode and a little fainter in dark.
        group("Shadow", [
            layer("silhouette", glass: true, fill: looks(solid(light.background[1].hex), dark: solid(dark.background[1].hex))),
        ], shadow: "neutral", opacity: 1),
        // The background as the design has it, on the diagonal and through three colours, neither
        // of which the icon's own fill can do. Only in the default and dark looks: in the tinted
        // and clear ones a layer this size would turn into a sheet of glass over the whole icon,
        // so there it's hidden and the system's background shows.
        group("Backdrop", [
            [
                "name": "backdrop", "glass": false,
                "image-name-specializations": looks("backdrop.svg", dark: "backdrop-dark.svg"),
                "hidden-specializations": [["value": false], ["appearance": "tinted", "value": true]],
            ],
        ], shadow: "none"),
    ],
    "supported-platforms": ["squares": ["macOS"]],
]

// MARK: Writing

let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let arguments = Array(CommandLine.arguments.dropFirst())

if arguments.first == "--reference" {
    guard arguments.count == 2 else {
        FileHandle.standardError.write(Data("usage: make-icon.swift --reference <folder>\n".utf8))
        exit(2)
    }
    let folder = URL(fileURLWithPath: arguments[1], isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for (name, palette) in [("light", light), ("dark", dark)] {
        let file = folder.appendingPathComponent("reference-\(name).png")
        try reference(palette, pixels: 1024).write(to: file)
        print("wrote \(file.path)")
    }
} else {
    let output = arguments.first.map { URL(fileURLWithPath: $0) } ?? repo.appendingPathComponent("Essentials/AppIcon.icon")
    precondition(output.pathExtension == "icon", "the output must be a .icon bundle, since it is replaced")
    let assets = output.appendingPathComponent("Assets")
    try? FileManager.default.removeItem(at: output)
    try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
    for (name, contents) in svgs {
        try contents.write(to: assets.appendingPathComponent("\(name).svg"), atomically: true, encoding: .utf8)
    }
    let json = try JSONSerialization.data(withJSONObject: icon, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    try (json + Data("\n".utf8)).write(to: output.appendingPathComponent("icon.json"))
    print("wrote \(output.path)")
}
