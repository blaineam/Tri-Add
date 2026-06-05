#!/usr/bin/env swift
// Render cohesive Game Center achievement icons: an SF Symbol on a brand
// gradient, 1024×1024 PNG, one per achievement vendorIdentifier. Output → /tmp/triadd-ach/<id>.png
import AppKit

func c(_ r: Double, _ g: Double, _ b: Double) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }

struct Spec { let id: String; let symbol: String; let a: NSColor; let b: NSColor }

let specs: [Spec] = [
    // Legacy (refreshed to match the relaunch)
    .init(id: "FirstMovie",         symbol: "play.fill",           a: c(0.20,0.70,1.0), b: c(0.10,0.30,0.85)),
    .init(id: "ConstantColor",      symbol: "calendar",            a: c(0.30,0.80,0.70), b: c(0.10,0.45,0.55)),
    .init(id: "perfect10",          symbol: "checkmark.seal.fill", a: c(0.40,0.85,0.45), b: c(0.10,0.55,0.35)),
    .init(id: "ColorBlind",         symbol: "eye.slash.fill",      a: c(0.55,0.55,0.60), b: c(0.25,0.25,0.32)),
    .init(id: "Designer",           symbol: "pencil.and.outline",  a: c(0.95,0.55,0.30), b: c(0.70,0.25,0.20)),
    .init(id: "SpectrumSpecialist", symbol: "rainbow",             a: c(0.85,0.35,0.90), b: c(0.30,0.30,0.85)),
    .init(id: "ExtraLife",          symbol: "heart.fill",          a: c(1.0,0.45,0.55), b: c(0.80,0.15,0.30)),
    .init(id: "ColortheWorld",      symbol: "globe",               a: c(0.30,0.75,1.0), b: c(0.15,0.40,0.80)),
    // New
    .init(id: "triadd.subtractive.first",   symbol: "paintbrush.fill",            a: c(0.65,0.45,0.95), b: c(0.35,0.20,0.70)),
    .init(id: "triadd.subtractive.master",  symbol: "paintbrush.pointed.fill",    a: c(0.55,0.30,0.90), b: c(0.25,0.12,0.55)),
    .init(id: "triadd.inversion.first",     symbol: "arrow.triangle.2.circlepath", a: c(0.55,0.45,0.95), b: c(0.30,0.25,0.80)),
    .init(id: "triadd.inversion.survivor",  symbol: "shield.fill",                a: c(0.40,0.50,0.95), b: c(0.20,0.25,0.70)),
    .init(id: "triadd.difficulty.high",     symbol: "flame.fill",                 a: c(1.0,0.55,0.20), b: c(0.85,0.25,0.10)),
    .init(id: "triadd.difficulty.max",      symbol: "crown.fill",                 a: c(1.0,0.80,0.25), b: c(0.90,0.45,0.10)),
    .init(id: "triadd.coop.complete",       symbol: "person.2.fill",              a: c(0.30,0.85,0.70), b: c(0.10,0.55,0.50)),
    .init(id: "triadd.multiplayer.win",     symbol: "trophy.fill",                a: c(1.0,0.82,0.30), b: c(0.85,0.55,0.10)),
    .init(id: "triadd.multiplayer.tenwins", symbol: "rosette",                    a: c(1.0,0.75,0.30), b: c(0.80,0.40,0.15)),
    .init(id: "triadd.streak.perfect10",    symbol: "star.fill",                  a: c(0.40,0.90,1.0), b: c(0.15,0.55,0.90)),
]

let px = 1024
let dir = "/tmp/triadd-ach"
try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)

func whiteSymbol(_ name: String, box: CGFloat) -> NSImage? {
    let cfg = NSImage.SymbolConfiguration(pointSize: box, weight: .bold)
    guard let s = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) else { return nil }
    let img = NSImage(size: s.size)
    img.lockFocus()
    s.isTemplate = true
    s.draw(in: NSRect(origin: .zero, size: s.size))
    NSColor.white.set()
    NSRect(origin: .zero, size: s.size).fill(using: .sourceAtop)
    img.unlockFocus()
    return img
}

for spec in specs {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                              bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                              isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let full = NSRect(x: 0, y: 0, width: px, height: px)
    NSGradient(colors: [spec.a, spec.b])!.draw(in: full, angle: -90)
    // soft top highlight
    NSGradient(colors: [NSColor(white: 1, alpha: 0.18), NSColor(white: 1, alpha: 0)])!
        .draw(in: full, angle: -90)
    if let sym = whiteSymbol(spec.symbol, box: 460) {
        let target: CGFloat = 540
        let sw = sym.size.width, sh = sym.size.height
        let scale = min(target / sw, target / sh)
        let dw = sw * scale, dh = sh * scale
        let rect = NSRect(x: (CGFloat(px) - dw) / 2, y: (CGFloat(px) - dh) / 2, width: dw, height: dh)
        let sh2 = NSShadow(); sh2.shadowColor = NSColor(white: 0, alpha: 0.35)
        sh2.shadowBlurRadius = 24; sh2.shadowOffset = NSSize(width: 0, height: -8)
        sh2.set()
        sym.draw(in: rect)
    }
    NSGraphicsContext.restoreGraphicsState()
    let png = rep.representation(using: .png, properties: [:])!
    try! png.write(to: URL(fileURLWithPath: "\(dir)/\(spec.id).png"))
    print("wrote \(spec.id).png")
}
print("done → \(dir)")
