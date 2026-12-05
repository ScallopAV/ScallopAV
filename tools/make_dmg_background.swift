// Draws the installer window background: the title at the top, an arrow from ScallopAV (left)
// to Applications (right) in the middle, and a note at the bottom.
// Usage: swift make_dmg_background.swift out.png SCALE
// The icons themselves are placed by make_dmg.sh at (170, 215) and (470, 215) from the top left.
import AppKit
let a = CommandLine.arguments
let scale = Int(a[2])!, W = 640, H = 400
let blue = NSColor(srgbRed: 0.29, green: 0.47, blue: 0.61, alpha: 1)
let slate = NSColor(srgbRed: 0.33, green: 0.40, blue: 0.47, alpha: 1)

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W*scale, pixelsHigh: H*scale, bitsPerSample: 8,
  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: W, height: H)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current!.imageInterpolation = .high

// Background: white at the top, fading to a pale shell blue at the bottom.
NSGradient(starting: NSColor(srgbRed: 0.99, green: 0.995, blue: 1, alpha: 1),
           ending: NSColor(srgbRed: 0.89, green: 0.93, blue: 0.97, alpha: 1))!
  .draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: -90)

// Header: the title, centred, with the instruction below. (The app icon already shows the clam.)
let titleAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 36, weight: .bold), .foregroundColor: blue]
let title = NSAttributedString(string: "ScallopAV", attributes: titleAttrs)
title.draw(at: NSPoint(x: (CGFloat(W) - title.size().width) / 2, y: 308))

let centred = NSMutableParagraphStyle(); centred.alignment = .center
("Drag ScallopAV to Applications to install" as NSString).draw(in: NSRect(x: 0, y: 266, width: W, height: 22),
  withAttributes: [.font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: slate, .paragraphStyle: centred])

// Arrow pointing right, between the icons (centres at x 170 and 470, 215 from the top).
let arrow = NSBezierPath()
let y: CGFloat = 185   // 215 from the top, where make_dmg.sh centres the icons
arrow.move(to: NSPoint(x: 385, y: y))
for p in [(347, y+30), (347, y+11), (255, y+11), (255, y-11), (347, y-11), (347, y-30)] {
  arrow.line(to: NSPoint(x: CGFloat(p.0), y: p.1))
}
arrow.close(); blue.setFill(); arrow.fill()

// Footer note.
("Free and open source. ScallopAV uses ClamAV and offers to install it when you first open it." as NSString)
  .draw(in: NSRect(x: 0, y: 26, width: W, height: 18),
        withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: slate, .paragraphStyle: centred])

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[1]))
