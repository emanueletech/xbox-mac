// Draws the app icon (1024 px) into icon.png in the current folder: swiftc icon.swift -o mkicon && ./mkicon
import AppKit

let S: CGFloat = 1024
let img = NSImage(size: NSSize(width: S, height: S))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

func grad(_ c: [NSColor], _ rect: NSRect, angle: CGFloat) { NSGradient(colors: c)!.draw(in: rect, angle: angle) }
func hex(_ h: UInt32) -> NSColor { NSColor(srgbRed: CGFloat((h >> 16) & 255) / 255, green: CGFloat((h >> 8) & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1) }

// Background: macOS-style squircle
let bg = NSRect(x: 100, y: 100, width: 824, height: 824)
let bgPath = NSBezierPath(roundedRect: bg, xRadius: 186, yRadius: 186)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.45).cgColor)
hex(0x15161c).setFill(); bgPath.fill()
ctx.restoreGState()
ctx.saveGState(); bgPath.addClip()
grad([hex(0x2b2d3a), hex(0x101116)], bg, angle: -90)
// coloured glows behind the monitor
for (c, x) in [(hex(0x2fd45a), CGFloat(300)), (hex(0x5b8cff), CGFloat(724))] {
  let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [c.withAlphaComponent(0.40).cgColor, c.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
  ctx.drawRadialGradient(g, startCenter: CGPoint(x: x, y: 560), startRadius: 0, endCenter: CGPoint(x: x, y: 560), endRadius: 380, options: [])
}
ctx.restoreGState()

// Stand
let stand = NSBezierPath()
stand.move(to: NSPoint(x: 472, y: 400)); stand.line(to: NSPoint(x: 552, y: 400))
stand.line(to: NSPoint(x: 572, y: 300)); stand.line(to: NSPoint(x: 452, y: 300)); stand.close()
ctx.saveGState(); stand.addClip(); grad([hex(0x9a9eaa), hex(0x4a4d57)], NSRect(x: 452, y: 300, width: 120, height: 100), angle: -90); ctx.restoreGState()
let base = NSBezierPath(roundedRect: NSRect(x: 372, y: 276, width: 280, height: 30), xRadius: 15, yRadius: 15)
ctx.saveGState(); base.addClip(); grad([hex(0xb4b8c4), hex(0x6a6e7a)], NSRect(x: 372, y: 276, width: 280, height: 30), angle: -90); ctx.restoreGState()

// Ultrawide monitor
let mon = NSRect(x: 150, y: 400, width: 724, height: 330)
let monPath = NSBezierPath(roundedRect: mon, xRadius: 34, yRadius: 34)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: NSColor.black.withAlphaComponent(0.6).cgColor)
hex(0x050507).setFill(); monPath.fill()
ctx.restoreGState()

let scr = mon.insetBy(dx: 16, dy: 16)
let scrPath = NSBezierPath(roundedRect: scr, xRadius: 20, yRadius: 20)
ctx.saveGState(); scrPath.addClip()
let gap: CGFloat = 5
let left = NSRect(x: scr.minX, y: scr.minY, width: scr.width / 2 - gap / 2, height: scr.height)
let right = NSRect(x: scr.midX + gap / 2, y: scr.minY, width: scr.width / 2 - gap / 2, height: scr.height)
grad([hex(0x0e7a2a), hex(0x35d862)], left, angle: 55)
grad([hex(0x2f6bff), hex(0x9a5cff)], right, angle: 55)
// reflection
grad([NSColor.white.withAlphaComponent(0.20), NSColor.white.withAlphaComponent(0)], NSRect(x: scr.minX, y: scr.midY, width: scr.width, height: scr.height / 2), angle: -90)
ctx.restoreGState()

// Symbols
func symbol(_ name: String, in r: NSRect, size: CGFloat, dy: CGFloat = 0) {
  let cfg = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold).applying(.init(paletteColors: [.white]))
  guard let s = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) else { return }
  let sz = s.size
  ctx.saveGState()
  ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 10, color: NSColor.black.withAlphaComponent(0.35).cgColor)
  s.draw(in: NSRect(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2 + dy, width: sz.width, height: sz.height))
  ctx.restoreGState()
}
symbol("gamecontroller.fill", in: left, size: 150)
symbol("apple.logo", in: right, size: 170, dy: 6)

img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out)
rep.draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024))
NSGraphicsContext.restoreGraphicsState()
try! out.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "icon.png"))
