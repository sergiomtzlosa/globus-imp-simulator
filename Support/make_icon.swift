#!/usr/bin/env swift
// Renders the Globus IMP Simulator app icon at 1024x1024 and writes PNG.
// Usage: swift Support/make_icon.swift <output.png> <earth_texture.jpg>
import AppKit
import CoreGraphics

let args = CommandLine.arguments
let outPath = args.count > 1 ? args[1] : "Support/AppIconSource.png"
let earthPath = args.count > 2 ? args[2] : "Resources/Textures/earth_day.jpg"

let S: CGFloat = 1024
let img = NSImage(size: NSSize(width: S, height: S))
img.lockFocus()
guard let ctx = NSGraphicsContext.current?.cgContext else { exit(1) }
ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    return NSColor(srgbRed: r/255.0, green: g/255.0, blue: b/255.0, alpha: a)
}

// MARK: - Rounded-square background (macOS icon grid: 824x824 at 1024, r=185)
let bgRect = NSRect(x: 100, y: 100, width: 824, height: 824)
let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: 185, yRadius: 185)

// Outer soft shadow
ctx.saveGState()
let shadow = NSShadow()
shadow.shadowColor = NSColor(white: 0, alpha: 0.65)
shadow.shadowBlurRadius = 42
shadow.shadowOffset = NSSize(width: 0, height: -18)
shadow.set()
rgb(6, 8, 12).setFill()
bgPath.fill()
ctx.restoreGState()

// Background gradient: deep space blue-black
ctx.saveGState()
bgPath.addClip()
let bgGrad = NSGradient(colorsAndLocations:
    (rgb(24, 33, 46), 0.0),
    (rgb(12, 17, 26), 0.55),
    (rgb(4, 6, 10), 1.0))!
bgGrad.draw(in: bgRect, angle: 90)

// Faint star field (deterministic)
var seed: UInt32 = 0x1234ABCD
func rnd() -> CGFloat {
    seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
    return CGFloat(seed & 0xFFFFFF) / CGFloat(0x1000000)
}
for _ in 0..<220 {
    let x = rnd() * S, y = rnd() * S
    let r = 0.4 + rnd() * 1.5
    let a = 0.05 + rnd() * 0.30
    rgb(220, 230, 255, a).setFill()
    NSBezierPath(ovalIn: NSRect(x: x, y: y, width: r, height: r)).fill()
}
ctx.restoreGState()

// Inner edge light
let edge = NSBezierPath(roundedRect: bgRect.insetBy(dx: 1, dy: 1), xRadius: 184, yRadius: 184)
rgb(120, 150, 190, 0.22).setStroke()
edge.lineWidth = 3
edge.stroke()

// MARK: - Instrument faceplate
let plateRect = NSRect(x: 190, y: 178, width: 644, height: 668)
let platePath = NSBezierPath(roundedRect: plateRect, xRadius: 78, yRadius: 78)

ctx.saveGState()
let plateShadow = NSShadow()
plateShadow.shadowColor = NSColor(white: 0, alpha: 0.75)
plateShadow.shadowBlurRadius = 30
plateShadow.shadowOffset = NSSize(width: 0, height: -12)
plateShadow.set()
rgb(38, 40, 44).setFill()
platePath.fill()
ctx.restoreGState()

ctx.saveGState()
platePath.addClip()
let plateGrad = NSGradient(colorsAndLocations:
    (rgb(92, 96, 102), 0.0),
    (rgb(58, 61, 66), 0.35),
    (rgb(30, 32, 36), 0.75),
    (rgb(20, 21, 24), 1.0))!
plateGrad.draw(in: plateRect, angle: 92)

// Brushed-metal strokes
for i in 0..<240 {
    let y = plateRect.minY + rnd() * plateRect.height
    let a = 0.02 + rnd() * 0.05
    let light = i % 2 == 0
    rgb(light ? 235 : 0, light ? 235 : 0, light ? 240 : 0, a).setStroke()
    let p = NSBezierPath()
    p.move(to: NSPoint(x: plateRect.minX, y: y))
    p.line(to: NSPoint(x: plateRect.maxX, y: y + (rnd() - 0.5) * 4))
    p.lineWidth = 0.8
    p.stroke()
}

// Vignette
let vig = NSGradient(colorsAndLocations:
    (NSColor(white: 0, alpha: 0.0), 0.5),
    (NSColor(white: 0, alpha: 0.45), 1.0))!
vig.draw(in: NSBezierPath(ovalIn: plateRect.insetBy(dx: -80, dy: -80)), relativeCenterPosition: .zero)
ctx.restoreGState()

// Panel seam
let seam = NSBezierPath(roundedRect: plateRect.insetBy(dx: 20, dy: 20), xRadius: 60, yRadius: 60)
rgb(0, 0, 0, 0.55).setStroke()
seam.lineWidth = 3
seam.stroke()

// Corner screws
for (sx, sy) in [(plateRect.minX + 38, plateRect.maxY - 38),
                 (plateRect.maxX - 38, plateRect.maxY - 38),
                 (plateRect.minX + 38, plateRect.minY + 38),
                 (plateRect.maxX - 38, plateRect.minY + 38)] {
    let r: CGFloat = 17
    let screw = NSBezierPath(ovalIn: NSRect(x: sx - r, y: sy - r, width: r*2, height: r*2))
    let g = NSGradient(colorsAndLocations:
        (rgb(150, 154, 160), 0.0),
        (rgb(66, 69, 74), 0.55),
        (rgb(108, 112, 118), 1.0))!
    g.draw(in: screw, relativeCenterPosition: NSPoint(x: -0.4, y: 0.4))
    rgb(0, 0, 0, 0.7).setStroke()
    screw.lineWidth = 2.5
    screw.stroke()
    let slot = NSBezierPath()
    slot.move(to: NSPoint(x: sx - 10, y: sy + 4))
    slot.line(to: NSPoint(x: sx + 10, y: sy - 4))
    slot.lineWidth = 4
    slot.stroke()
}

// MARK: - Globe assembly
let gc = NSPoint(x: 512, y: 590)
let R: CGFloat = 238
let bezelR = R + 34

// Bezel shadow
ctx.saveGState()
let bs = NSShadow()
bs.shadowColor = NSColor(white: 0, alpha: 0.8)
bs.shadowBlurRadius = 26
bs.shadowOffset = NSSize(width: 0, height: -10)
bs.set()
rgb(30, 30, 32).setFill()
NSBezierPath(ovalIn: NSRect(x: gc.x - bezelR, y: gc.y - bezelR, width: bezelR*2, height: bezelR*2)).fill()
ctx.restoreGState()

// Brass bezel
let bezelRect = NSRect(x: gc.x - bezelR, y: gc.y - bezelR, width: bezelR*2, height: bezelR*2)
let bezel = NSBezierPath(ovalIn: bezelRect)
let bezelGrad = NSGradient(colorsAndLocations:
    (rgb(244, 206, 138), 0.0),
    (rgb(176, 132, 62), 0.30),
    (rgb(96, 68, 28), 0.62),
    (rgb(212, 172, 100), 0.88),
    (rgb(120, 86, 38), 1.0))!
bezelGrad.draw(in: bezel, relativeCenterPosition: NSPoint(x: -0.35, y: 0.42))

// Bezel ticks
for i in 0..<72 {
    let a = CGFloat(i) * .pi / 36
    let major = i % 6 == 0
    let r0 = bezelR - (major ? 20 : 12)
    let r1 = bezelR - 5
    let p = NSBezierPath()
    p.move(to: NSPoint(x: gc.x + cos(a)*r0, y: gc.y + sin(a)*r0))
    p.line(to: NSPoint(x: gc.x + cos(a)*r1, y: gc.y + sin(a)*r1))
    p.lineWidth = major ? 3.5 : 1.8
    rgb(52, 36, 14, 0.85).setStroke()
    p.stroke()
}

// Inner ring
rgb(12, 13, 16).setFill()
NSBezierPath(ovalIn: NSRect(x: gc.x - R - 7, y: gc.y - R - 7, width: (R+7)*2, height: (R+7)*2)).fill()

// Earth texture inside the globe
ctx.saveGState()
NSBezierPath(ovalIn: NSRect(x: gc.x - R, y: gc.y - R, width: R*2, height: R*2)).addClip()
if let earth = NSImage(contentsOfFile: earthPath) {
    earth.draw(in: NSRect(x: gc.x - R, y: gc.y - R, width: R*2, height: R*2),
               from: NSRect(origin: .zero, size: earth.size),
               operation: .sourceOver, fraction: 1.0)
}
// Day/night-ish shading: highlight upper-left, dark lower-right
let globeShade = NSGradient(colorsAndLocations:
    (NSColor(white: 1, alpha: 0.30), 0.0),
    (NSColor(white: 1, alpha: 0.0), 0.45),
    (NSColor(white: 0, alpha: 0.10), 0.72),
    (NSColor(white: 0, alpha: 0.55), 1.0))!
globeShade.draw(in: NSBezierPath(ovalIn: NSRect(x: gc.x - R, y: gc.y - R, width: R*2, height: R*2)),
                relativeCenterPosition: NSPoint(x: -0.45, y: 0.45))
// Atmosphere rim
let rim = NSBezierPath(ovalIn: NSRect(x: gc.x - R, y: gc.y - R, width: R*2, height: R*2))
rgb(80, 160, 255, 0.55).setStroke()
rim.lineWidth = 10
rim.stroke()
// Inner rim glow
let rim2 = NSBezierPath(ovalIn: NSRect(x: gc.x - R + 8, y: gc.y - R + 8, width: (R-8)*2, height: (R-8)*2))
rgb(160, 210, 255, 0.22).setStroke()
rim2.lineWidth = 5
rim2.stroke()
ctx.restoreGState()

// Glass dome: highlight arc and reflection band
ctx.saveGState()
NSBezierPath(ovalIn: NSRect(x: gc.x - R, y: gc.y - R, width: R*2, height: R*2)).addClip()
let hi = NSBezierPath(ovalIn: NSRect(x: gc.x - R*0.92, y: gc.y + R*0.05, width: R*1.25, height: R*1.0))
NSGradient(colorsAndLocations:
    (NSColor(white: 1, alpha: 0.34), 0.0),
    (NSColor(white: 1, alpha: 0.02), 0.7),
    (NSColor(white: 1, alpha: 0.0), 1.0))!.draw(in: hi, relativeCenterPosition: .zero)
let band = NSBezierPath()
band.move(to: NSPoint(x: gc.x - R*0.95, y: gc.y - R*0.10))
band.line(to: NSPoint(x: gc.x - R*0.48, y: gc.y - R*0.98))
band.line(to: NSPoint(x: gc.x - R*0.10, y: gc.y - R*0.98))
band.line(to: NSPoint(x: gc.x - R*0.58, y: gc.y - R*0.10))
band.close()
NSColor(white: 1, alpha: 0.09).setFill()
band.fill()
ctx.restoreGState()

// Fixed red crosshair
let cross = NSBezierPath()
let arm = R * 0.24
cross.move(to: NSPoint(x: gc.x - arm, y: gc.y))
cross.line(to: NSPoint(x: gc.x + arm, y: gc.y))
cross.move(to: NSPoint(x: gc.x, y: gc.y - arm))
cross.line(to: NSPoint(x: gc.x, y: gc.y + arm))
cross.lineWidth = 6
cross.lineCapStyle = .round
rgb(255, 62, 40).setStroke()
cross.stroke()
let dot = NSBezierPath(ovalIn: NSRect(x: gc.x - 6, y: gc.y - 6, width: 12, height: 12))
rgb(255, 92, 60).setFill()
dot.fill()

// MARK: - Engraved title plate
let titleRect = NSRect(x: 292, y: 238, width: 440, height: 104)
let titlePath = NSBezierPath(roundedRect: titleRect, xRadius: 16, yRadius: 16)
NSGradient(colorsAndLocations:
    (rgb(64, 68, 74), 0.0),
    (rgb(34, 36, 40), 1.0))!.draw(in: titlePath, angle: 90)
rgb(0, 0, 0, 0.8).setStroke()
titlePath.lineWidth = 2.5
titlePath.stroke()

let titleShadow = NSShadow()
titleShadow.shadowColor = NSColor(white: 0, alpha: 0.9)
titleShadow.shadowBlurRadius = 1
titleShadow.shadowOffset = NSSize(width: 0, height: -2)
titleShadow.set()

let titleStyle = NSMutableParagraphStyle()
titleStyle.alignment = .center
let title = NSAttributedString(string: "ГЛОБУС", attributes: [
    .font: NSFont.systemFont(ofSize: 52, weight: .bold),
    .foregroundColor: rgb(226, 230, 236),
    .kern: 10,
    .paragraphStyle: titleStyle,
])
title.draw(in: NSRect(x: titleRect.minX, y: titleRect.minY + 34, width: titleRect.width, height: 64))

let sub = NSAttributedString(string: "ИМП · 1961", attributes: [
    .font: NSFont.systemFont(ofSize: 21, weight: .semibold),
    .foregroundColor: rgb(196, 168, 110),
    .kern: 5,
    .paragraphStyle: titleStyle,
])
sub.draw(in: NSRect(x: titleRect.minX, y: titleRect.minY + 10, width: titleRect.width, height: 30))

img.unlockFocus()

guard let tiff = img.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write("Failed to encode PNG\n".data(using: .utf8)!)
    exit(1)
}
try png.write(to: URL(fileURLWithPath: outPath))
print("Wrote \(outPath) (\(rep.pixelsWide)x\(rep.pixelsHigh))")
