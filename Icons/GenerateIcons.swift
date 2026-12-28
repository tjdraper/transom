import AppKit
import CoreGraphics
import Foundation

// Draws every Transom icon from one geometry: the Icon Composer layers in Transom.icon,
// the Linux app's SVG and PNGs, and the one-color mark.
//
// Run from the repository root:
// swift Icons/GenerateIcons.swift

let icons = URL(fileURLWithPath: #filePath).deletingLastPathComponent()

let canvas = CGRect(x: 0, y: 0, width: 1024, height: 1024)
let centerX: CGFloat = 512
// Shapes that leave the icon run past its edge, so the system's mask ends them, not the drawing.
let pastEdge: CGFloat = 1064

let barTop: CGFloat = 436
let barBottom: CGFloat = 508
let barHalfWidth: CGFloat = 376
let wallSplit = (barTop + barBottom) / 2

let archCenterY: CGFloat = 450
let archRadius: CGFloat = 316
let frameWidth: CGFloat = 52
let glazingBarWidth: CGFloat = 40
let hubRadius: CGFloat = 80
let paneEdges: [CGFloat] = [180, 120, 60, 0]
// Panes and the room reach under the frame, so no background shows between them.
let underlap: CGFloat = 20

let white = "rgb(255,255,255)"
let orange = "rgb(240,112,32)"
let green = "rgb(61,200,114)"
let blue = "rgb(74,144,217)"
let room = "rgb(38,40,46)"
let accents = [orange, green, blue]

let wallLight = "rgb(22,122,128)"
let floorLight = "rgb(224,184,124)"
let wallDark = "rgb(8,44,48)"
let floorDark = "rgb(66,36,16)"

// Freedesktop icons carry their own shape; this matches the rounding of a Mac icon's corners.
let linuxCornerRadius: CGFloat = 225
let linuxPNGSizes = [16, 24, 32, 48, 64, 128, 256, 512]

func rectangle(_ left: CGFloat, _ top: CGFloat, _ right: CGFloat, _ bottom: CGFloat, radius: CGFloat = 0) -> CGPath {
    CGPath(roundedRect: CGRect(x: left, y: top, width: right - left, height: bottom - top),
           cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func point(degrees: CGFloat, radius: CGFloat) -> CGPoint {
    let angle = degrees * .pi / 180
    return CGPoint(x: centerX + cos(angle) * radius, y: archCenterY - sin(angle) * radius)
}

func archSector(from start: CGFloat, to end: CGFloat, inner: CGFloat, outer: CGFloat) -> CGPath {
    let center = CGPoint(x: centerX, y: archCenterY)
    let path = CGMutablePath()
    path.addArc(center: center, radius: outer, startAngle: -end * .pi / 180, endAngle: -start * .pi / 180, clockwise: true)
    if inner > 0 {
        path.addArc(center: center, radius: inner, startAngle: -start * .pi / 180, endAngle: -end * .pi / 180,
                    clockwise: false)
    } else {
        path.addLine(to: center)
    }
    path.closeSubpath()
    return path
}

// Icon Composer shapes glass from the filled area of each path, so the frame is one filled
// outline rather than strokes.
func doorFrame(bottom: CGFloat, footRadius: CGFloat) -> CGPath {
    let left = centerX - archRadius
    let right = centerX + archRadius
    var frame = archSector(from: 180, to: 0, inner: archRadius - frameWidth, outer: archRadius)
        .union(archSector(from: 180, to: 0, inner: 0, outer: hubRadius))
        .union(rectangle(centerX - barHalfWidth, barTop, centerX + barHalfWidth, barBottom,
                         radius: (barBottom - barTop) / 2))
        .union(rectangle(left, barTop, left + frameWidth, bottom, radius: footRadius))
        .union(rectangle(right - frameWidth, barTop, right, bottom, radius: footRadius))
    for degrees in paneEdges.dropFirst().dropLast() {
        let glazingBar = CGMutablePath()
        glazingBar.move(to: point(degrees: degrees, radius: 0))
        glazingBar.addLine(to: point(degrees: degrees, radius: archRadius - frameWidth / 2))
        frame = frame.union(glazingBar.copy(strokingWithWidth: glazingBarWidth, lineCap: .butt, lineJoin: .miter,
                                            miterLimit: 10))
    }
    return frame
}

let frame = doorFrame(bottom: pastEdge, footRadius: 0)

let panes = zip(paneEdges, paneEdges.dropFirst()).map { start, end in
    archSector(from: start, to: end, inner: hubRadius - underlap, outer: archRadius - frameWidth + underlap)
}

let openRoom = rectangle(centerX - archRadius + frameWidth - underlap, barBottom - underlap,
                         centerX + archRadius - frameWidth + underlap, pastEdge)

let codeLines = [
    rectangle(304, 566, 556, 646, radius: 40),
    rectangle(384, 690, 720, 770, radius: 40),
    rectangle(384, 814, 626, 894, radius: 40),
]

func pathData(_ path: CGPath) -> String {
    func text(_ p: CGPoint) -> String { String(format: "%.2f %.2f", p.x, p.y) }
    var parts: [String] = []
    path.applyWithBlock { element in
        let points = element.pointee.points
        switch element.pointee.type {
        case .moveToPoint: parts.append("M\(text(points[0]))")
        case .addLineToPoint: parts.append("L\(text(points[0]))")
        case .addQuadCurveToPoint: parts.append("Q\(text(points[0])) \(text(points[1]))")
        case .addCurveToPoint: parts.append("C\(text(points[0])) \(text(points[1])) \(text(points[2]))")
        case .closeSubpath: parts.append("Z")
        @unknown default: break
        }
    }
    return parts.joined(separator: " ")
}

func shape(_ path: CGPath, _ color: String) -> String {
    "<path d=\"\(pathData(path))\" style=\"fill:\(color);fill-rule:evenodd;\"/>"
}

func shapes(_ paths: [CGPath], _ colors: [String]) -> String {
    zip(paths, colors).map { shape($0, $1) }.joined(separator: "\n")
}

func write(_ contents: Data, _ relativePath: String) {
    let url = icons.appendingPathComponent(relativePath)
    try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! contents.write(to: url)
    print("Wrote Icons/\(relativePath)")
}

func writeLayer(_ name: String, _ body: String) {
    write(Data("""
    <?xml version="1.0" encoding="UTF-8" standalone="no"?>
    <svg width="100%" height="100%" viewBox="0 0 1024 1024" version="1.1" xmlns="http://www.w3.org/2000/svg">
    \(body)
    </svg>

    """.utf8), "Transom.icon/Assets/\(name).svg")
}

func background(wall: String, floor: String) -> String {
    shapes([rectangle(0, 0, 1024, 1024), rectangle(0, wallSplit, 1024, 1024)], [wall, floor])
}

writeLayer("background-light", background(wall: wallLight, floor: floorLight))
writeLayer("background-dark", background(wall: wallDark, floor: floorDark))
writeLayer("room", shape(openRoom, room))
writeLayer("panes", shapes(panes, accents))
writeLayer("frame", shape(frame, white))
writeLayer("code", shapes(codeLines, accents))

func glassGroup(_ name: String, layers: [String], translucency: Double) -> [String: Any] {
    [
        "name": name,
        "blur-material": 1,
        "layers": layers.map { ["glass": true, "image-name": "\($0).svg", "name": $0] },
        "shadow": ["kind": "neutral", "opacity": 1],
        "specular": true,
        "translucency": ["enabled": true, "value": translucency],
    ]
}

let backgroundGroup: [String: Any] = [
    "name": "background",
    "blend-mode": "normal",
    "blur-material": NSNull(),
    "layers": [
        [
            "glass": true,
            "image-name": "background-light.svg",
            "name": "background-light",
            "opacity-specializations": [
                ["appearance": "dark", "value": 0],
                ["appearance": "tinted", "value": 1],
            ],
        ],
        ["image-name": "background-dark.svg", "name": "background-dark"],
    ],
    "lighting": "individual",
    "shadow": ["kind": "neutral", "opacity": 0.5],
    "specular": true,
    "translucency": ["enabled": false, "value": 0.5],
]

// The fill is hidden behind the background, but the dark appearance colors the frame with it.
// Xcode refuses an icon with more than four groups.
let document: [String: Any] = [
    "fill": ["automatic-gradient": "display-p3:0.30000,0.70000,0.70000,1.00000"],
    "groups": [
        glassGroup("code", layers: ["code"], translucency: 0),
        glassGroup("frame", layers: ["frame"], translucency: 0.3),
        glassGroup("openings", layers: ["panes", "room"], translucency: 0),
        backgroundGroup,
    ],
    "supported-platforms": ["circles": ["watchOS"], "squares": "shared"],
]
write(try! JSONSerialization.data(withJSONObject: document, options: [.prettyPrinted, .sortedKeys]) + Data("\n".utf8),
      "Transom.icon/icon.json")

// Qt's SVG renderer ignores clipPath, so every shape is cut to the rounded square itself.
let square = CGPath(roundedRect: canvas, cornerWidth: linuxCornerRadius, cornerHeight: linuxCornerRadius, transform: nil)
let linuxSVG = Data("""
<?xml version="1.0" encoding="UTF-8"?>
<!-- Generated by Icons/GenerateIcons.swift; edit the script, not this file. -->
<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
\(shape(square, wallLight))
\(shape(rectangle(0, wallSplit, 1024, 1024).intersection(square), floorLight))
\(shape(openRoom.intersection(square), room))
\(shapes(panes, accents))
\(shape(frame.intersection(square), white))
\(shapes(codeLines, accents))
</svg>

""".utf8)
write(linuxSVG, "Linux/transom.svg")

// A template image takes its color from wherever it's shown, so the mark is one black shape,
// and stands on its own feet since nothing masks it.
let mark = codeLines.reduce(doorFrame(bottom: 950, footRadius: 16)) { $0.union($1) }
let markBox = mark.boundingBoxOfPath.integral
write(Data("""
<?xml version="1.0" encoding="UTF-8"?>
<!-- Generated by Icons/GenerateIcons.swift; edit the script, not this file. -->
<svg xmlns="http://www.w3.org/2000/svg" viewBox="\(Int(markBox.minX)) \(Int(markBox.minY)) \(Int(markBox.width)) \(Int(markBox.height))">
\(shape(mark, "#000"))
</svg>

""".utf8), "TransomMark.svg")

guard let linuxImage = NSImage(data: linuxSVG) else { fatalError("Couldn't read the Linux SVG") }
for size in linuxPNGSizes {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                  bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGraphicsContext.current?.imageInterpolation = .high
    linuxImage.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
    NSGraphicsContext.restoreGraphicsState()
    write(bitmap.representation(using: .png, properties: [:])!, "Linux/\(size)x\(size)/transom.png")
}
