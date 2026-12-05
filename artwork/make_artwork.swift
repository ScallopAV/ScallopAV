import AppKit
// Makes the white surround transparent (flood fill from the edges), crops to the artwork and fades it.
// Usage: swift make_artwork.swift Artwork.jpg Artwork.png
let a = CommandLine.arguments
let opacity = 0.25
let img = NSImage(contentsOfFile: a[1])!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
let w = img.width, h = img.height
var px = [UInt8](repeating: 0, count: w*h*4)
let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w*4,
  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
var seen = [Bool](repeating: false, count: w*h), stack: [Int] = []
func visit(_ i: Int) { if !seen[i] && min(px[i*4], px[i*4+1], px[i*4+2]) >= 238 { seen[i] = true; stack.append(i) } }
for x in 0..<w { visit(x); visit((h-1)*w+x) }
for y in 0..<h { visit(y*w); visit(y*w+w-1) }
while let i = stack.popLast() {
  let x = i % w, y = i / w
  if x > 0 { visit(i-1) }; if x < w-1 { visit(i+1) }; if y > 0 { visit(i-w) }; if y < h-1 { visit(i+w) }
}
var x0 = w, x1 = 0, y0 = h, y1 = 0
for i in 0..<w*h {
  if seen[i] { for c in 0..<4 { px[i*4+c] = 0 } }
  else { x0 = min(x0, i%w); x1 = max(x1, i%w); y0 = min(y0, i/w); y1 = max(y1, i/w) }
}
for i in 0..<px.count { px[i] = UInt8(Double(px[i]) * opacity) }  // premultiplied, so scale all channels
let out = ctx.makeImage()!.cropping(to: CGRect(x: x0, y: y0, width: x1-x0+1, height: y1-y0+1))!
try! NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
print(out.width, out.height)
