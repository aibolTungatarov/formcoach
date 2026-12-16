#!/usr/bin/env swift
// Draws the app icon: a squatting skeleton as the app sees it, with the knee angle highlighted.
//   swift scripts/make-icon.swift
import AppKit

let side = 1024
enum Variant: String, CaseIterable { case light, dark, tinted }

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

// Joints of a deep squat seen from the side, y down.
let head = CGPoint(x: 588, y: 232), shoulder = CGPoint(x: 520, y: 372), hip = CGPoint(x: 322, y: 606)
let knee = CGPoint(x: 648, y: 618), ankle = CGPoint(x: 520, y: 836), toe = CGPoint(x: 668, y: 836)
let elbow = CGPoint(x: 676, y: 424), wrist = CGPoint(x: 826, y: 392)

func draw(_ variant: Variant) -> CGImage {
    let context = CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        // App Store icons must not have an alpha channel.
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    context.translateBy(x: 0, y: CGFloat(side))
    context.scaleBy(x: 1, y: -1)

    let background: [CGColor] = switch variant {
    case .light: [color(0x3D7BFF), color(0x1636B8)]
    case .dark: [color(0x16204A), color(0x070A18)]
    case .tinted: [color(0x1C1C1C), color(0x000000)]
    }
    let bone = variant == .dark ? color(0x7FA6FF) : color(0xFFFFFF)
    let accent = variant == .tinted ? color(0xFFFFFF) : color(0xB8FF5C)
    let gradient = CGGradient(colorsSpace: nil, colors: background as CFArray, locations: nil)!
    context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: side), options: [])

    context.setLineCap(.round)
    context.setLineJoin(.round)

    // The measured angle between thigh and shin.
    func angle(to point: CGPoint) -> CGFloat { atan2(point.y - knee.y, point.x - knee.x) }
    context.move(to: knee)
    context.addArc(center: knee, radius: 168, startAngle: angle(to: ankle), endAngle: angle(to: hip), clockwise: false)
    context.closePath()
    context.setFillColor(accent.copy(alpha: 0.3)!)
    context.fillPath()

    context.setStrokeColor(bone)
    context.setLineWidth(52)
    for chain in [[shoulder, hip, knee, ankle, toe], [shoulder, elbow, wrist]] {
        context.addLines(between: chain)
        context.strokePath()
    }
    context.setFillColor(bone)
    context.fillEllipse(in: CGRect(x: head.x - 78, y: head.y - 78, width: 156, height: 156))

    // Joints: a hole in the bone, and a bright marker on the knee.
    for joint in [shoulder, hip, ankle, elbow] {
        context.setFillColor(bone)
        context.fillEllipse(in: CGRect(x: joint.x - 42, y: joint.y - 42, width: 84, height: 84))
        context.setFillColor(background[variant == .light ? 1 : 0])
        context.fillEllipse(in: CGRect(x: joint.x - 20, y: joint.y - 20, width: 40, height: 40))
    }
    context.setFillColor(background[1])
    context.fillEllipse(in: CGRect(x: knee.x - 70, y: knee.y - 70, width: 140, height: 140))
    context.setFillColor(accent)
    context.fillEllipse(in: CGRect(x: knee.x - 52, y: knee.y - 52, width: 104, height: 104))
    return context.makeImage()!
}

func write(_ image: CGImage, to path: String) throws {
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(filePath: path))
}

func writeJSON(_ object: Any, to path: String) throws {
    try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]).write(to: URL(filePath: path))
}

let info: [String: Any] = ["author": "xcode", "version": 1]
let phone = "App/Resources/Assets.xcassets/AppIcon.appiconset"
for variant in Variant.allCases { try write(draw(variant), to: "\(phone)/icon-\(variant.rawValue).png") }
try writeJSON(["info": info, "images": Variant.allCases.map { variant in
    var entry: [String: Any] = ["idiom": "universal", "platform": "ios", "size": "1024x1024", "filename": "icon-\(variant.rawValue).png"]
    if variant != .light { entry["appearances"] = [["appearance": "luminosity", "value": variant.rawValue]] }
    return entry
}], to: "\(phone)/Contents.json")

let watch = "Watch/Assets.xcassets"
try FileManager.default.createDirectory(atPath: "\(watch)/AppIcon.appiconset", withIntermediateDirectories: true)
try write(draw(.light), to: "\(watch)/AppIcon.appiconset/icon.png")
try writeJSON(["info": info], to: "\(watch)/Contents.json")
try writeJSON(["info": info, "images": [["idiom": "universal", "platform": "watchos", "size": "1024x1024", "filename": "icon.png"]]], to: "\(watch)/AppIcon.appiconset/Contents.json")
