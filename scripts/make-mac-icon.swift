#!/usr/bin/env swift
// Usage (from the repo root): swift scripts/make-mac-icon.swift
//
// The iPad icon is a full-bleed 1024 square. A macOS icon instead floats on a
// transparent canvas at 80.47 % of the side (824/1024) with rounded corners, so this
// script recomposes the artwork into the ten sizes an asset catalog wants. CoreGraphics
// and ImageIO only. Commit the PNGs it writes.

import CoreGraphics
import Foundation
import ImageIO

let repoRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let sourceURL = repoRoot.appendingPathComponent("App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
let outputDir = repoRoot.appendingPathComponent("Mac/Resources/Assets.xcassets/AppIcon.appiconset")

guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
      let artwork = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    fatalError("Cannot read \(sourceURL.path)")
}

/// Artwork side as a fraction of the icon side: 824 of 1024, the macOS grid.
let artworkFraction = 824.0 / 1024.0
/// Corner radius as a fraction of the artwork side.
let cornerFraction = 0.2237

struct Variant {
    let points: Int
    let scale: Int
    var pixels: Int { points * scale }
}

let variants: [Variant] = [
    Variant(points: 16, scale: 1), Variant(points: 16, scale: 2),
    Variant(points: 32, scale: 1), Variant(points: 32, scale: 2),
    Variant(points: 128, scale: 1), Variant(points: 128, scale: 2),
    Variant(points: 256, scale: 1), Variant(points: 256, scale: 2),
    Variant(points: 512, scale: 1), Variant(points: 512, scale: 2),
]

try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

let colourSpace = CGColorSpace(name: CGColorSpace.sRGB)!

for variant in variants {
    let pixels = variant.pixels
    guard let context = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colourSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fatalError("Cannot make a \(pixels) px context")
    }

    // Transparent canvas; everything outside the rounded artwork stays clear.
    context.clear(CGRect(x: 0, y: 0, width: pixels, height: pixels))
    context.interpolationQuality = .high

    let side = CGFloat(pixels) * artworkFraction
    let origin = (CGFloat(pixels) - side) / 2
    let artworkRect = CGRect(x: origin, y: origin, width: side, height: side)
    let radius = side * cornerFraction
    context.addPath(CGPath(roundedRect: artworkRect, cornerWidth: radius, cornerHeight: radius, transform: nil))
    context.clip()
    context.draw(artwork, in: artworkRect)

    guard let image = context.makeImage() else {
        fatalError("Cannot make a \(pixels) px image")
    }

    let name = "icon_\(variant.points)x\(variant.points)\(variant.scale == 2 ? "@2x" : "").png"
    let url = outputDir.appendingPathComponent(name)
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
        fatalError("Cannot write \(url.path)")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        fatalError("Cannot finish \(url.path)")
    }
    print("wrote \(name) (\(pixels) px)")
}

let images = variants.map { variant in
    """
        {
          "filename" : "icon_\(variant.points)x\(variant.points)\(variant.scale == 2 ? "@2x" : "").png",
          "idiom" : "mac",
          "scale" : "\(variant.scale)x",
          "size" : "\(variant.points)x\(variant.points)"
        }
    """
}.joined(separator: ",\n")

let contents = """
{
  "images" : [
\(images)
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}

"""

try contents.write(to: outputDir.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
print("wrote Contents.json")
