#!/usr/bin/env swift
// Draws the app icon, a stage light over a box of lyrics, and writes it as an .icns.
//   scripts/make-icon.swift <out.icns>
import AppKit

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
	CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}
let matcha = (r: CGFloat(0.66), g: CGFloat(0.83), b: CGFloat(0.44))
let cream = color(0.96, 0.91, 0.78)

/// One picture, `pixels` wide, drawn on a 1024 grid with y going up.
func draw(_ pixels: Int) -> Data {
	let context = CGContext(
		data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
		space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
	context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
	// a few pixels hold the lamp, the beam and the box, and nothing finer
	let isSmall = pixels <= 32

	func gradient(_ colors: [CGColor], _ stops: [CGFloat]) -> CGGradient {
		CGGradient(colorsSpace: context.colorSpace, colors: colors as CFArray, locations: stops)!
	}
	func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
		CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
	}
	func polygon(_ points: [(CGFloat, CGFloat)]) {
		context.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
		context.closePath()
	}

	// the tile every Mac icon stands on: 824 of 1024, with room around it for its shadow
	let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
	let outline = rounded(tile, 186)
	context.saveGState()
	context.setShadow(offset: CGSize(width: 0, height: -CGFloat(pixels) * 0.01), blur: CGFloat(pixels) * 0.022, color: color(0, 0, 0, 0.35))
	context.addPath(outline)
	context.setFillColor(color(0.05, 0.06, 0.05))
	context.fillPath()
	context.restoreGState()
	context.addPath(outline)
	context.clip()
	context.drawLinearGradient(
		gradient([color(0.12, 0.14, 0.12), color(0.02, 0.025, 0.02)], [0, 1]), start: CGPoint(x: 512, y: tile.maxY),
		end: CGPoint(x: 512, y: tile.minY), options: [])

	// the light around the screen: bright at the edge, fading inwards
	if !isSmall {
		// the shadow of a frame around the tile falls into it
		context.saveGState()
		context.setShadow(offset: .zero, blur: CGFloat(pixels) * 0.075, color: color(matcha.r, matcha.g, matcha.b))
		for _ in 0..<2 {
			context.addRect(tile.insetBy(dx: -200, dy: -200))
			context.addPath(outline)
			context.setFillColor(color(matcha.r, matcha.g, matcha.b))
			context.fillPath(using: .evenOdd)
		}
		context.restoreGState()
	}

	// the beam, from the lens down to the box
	context.saveGState()
	// it ends behind the box, inside the box's width
	polygon([(430, 690), (594, 690), (772, 384), (252, 384)])
	context.clip()
	context.drawLinearGradient(
		gradient([color(0.96, 0.91, 0.78, isSmall ? 0.75 : 0.55), color(matcha.r, matcha.g, matcha.b, isSmall ? 0.25 : 0.08)], [0, 1]),
		start: CGPoint(x: 512, y: 690), end: CGPoint(x: 512, y: 420), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
	context.restoreGState()

	// the lamp: its arm, its body and its lens
	context.setFillColor(color(0.62, 0.65, 0.62))
	context.fill(CGRect(x: 492, y: 828, width: 40, height: 96))
	context.setFillColor(color(0.83, 0.85, 0.82))
	polygon([(440, 848), (584, 848), (622, 694), (402, 694)])
	context.fillPath()
	context.setFillColor(cream)
	context.fillEllipse(in: CGRect(x: 402, y: 658, width: 220, height: 70))

	// the lyric box with a sung word in it
	let box = isSmall ? CGRect(x: 172, y: 196, width: 680, height: 300) : CGRect(x: 212, y: 250, width: 600, height: 250)
	context.saveGState()
	context.setShadow(offset: .zero, blur: CGFloat(pixels) * 0.06, color: color(matcha.r, matcha.g, matcha.b, 0.7))
	context.addPath(rounded(box, box.height * 0.3))
	context.setFillColor(color(matcha.r, matcha.g, matcha.b))
	context.fillPath()
	context.restoreGState()

	let ink = color(0.06, 0.08, 0.04)
	if isSmall {
		// two bars where the letters would be a smudge
		context.setFillColor(ink)
		for bar in [CGRect(x: 262, y: 304, width: 210, height: 84), CGRect(x: 552, y: 304, width: 210, height: 84)] {
			context.addPath(rounded(bar, 24))
		}
		context.fillPath()
	} else {
		let word = NSAttributedString(
			string: "라라", attributes: [.font: NSFont.systemFont(ofSize: 180, weight: .heavy), .foregroundColor: NSColor(cgColor: ink)!])
		let line = CTLineCreateWithAttributedString(word)
		let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
		context.textPosition = CGPoint(x: box.midX - bounds.midX, y: box.midY - bounds.midY)
		CTLineDraw(line, context)
		// the line before and the line after, waiting in the dark
		context.setFillColor(color(1, 1, 1, 0.22))
		context.addPath(rounded(CGRect(x: 330, y: 172, width: 364, height: 30), 15))
		context.fillPath()
	}

	return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

guard CommandLine.arguments.count == 2 else {
	FileHandle.standardError.write(Data("usage: scripts/make-icon.swift <out.icns>\n".utf8))
	exit(1)
}
let out = URL(fileURLWithPath: CommandLine.arguments[1])
let set = FileManager.default.temporaryDirectory.appendingPathComponent("MatchaMusic-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: set) }
for points in [16, 32, 128, 256, 512] {
	try draw(points).write(to: set.appendingPathComponent("icon_\(points)x\(points).png"))
	try draw(points * 2).write(to: set.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
let iconutil = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"), arguments: ["-c", "icns", "-o", out.path, set.path])
iconutil.waitUntilExit()
exit(iconutil.terminationStatus)
