// Builds an .iconset folder from artwork with a transparent background.
// Usage: swift make_icon.swift artwork.png out.iconset
import AppKit
let a = CommandLine.arguments
let art = NSImage(contentsOfFile: a[1])!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
try! FileManager.default.createDirectory(atPath: a[2], withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let px = size * scale
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    let f = Double(px) * 0.92 / Double(max(art.width, art.height))
    let w = Double(art.width) * f, h = Double(art.height) * f
    ctx.draw(art, in: CGRect(x: (Double(px) - w) / 2, y: (Double(px) - h) / 2, width: w, height: h))
    let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
    try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
      .write(to: URL(fileURLWithPath: a[2] + "/" + name))
  }
}
