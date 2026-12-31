import Accelerate
import AppKit
import MatchaCore
@preconcurrency import Metal  // its types are not marked Sendable before the macOS 26 SDK
import Synchronization

/// One picture of a word, and where it goes: `rect` is x, y, width and height from the word's
/// centre, in word heights, y down. `density` is texels in one word height.
// a texture is never written to again once a Sprite holds it
struct Sprite: @unchecked Sendable {
	let texture: MTLTexture
	let rect: SIMD4<Float>
	let density: Float
}

/// Everything drawn for one word. Coverage only, except `emoji`, which has its own colours.
struct WordSprites: Sendable {
	var letters, emoji, box, icon: Sprite?

	var bytes: Int { [letters, emoji, box, icon].reduce(0) { $0 + ($1?.texture.allocatedSize ?? 0) } }
}

/// Words are set in one size and scaled on the way to the pixels, so that what is measured is what is drawn.
private let fontSize: CGFloat = 200

/// The bold of each system face the person can choose; a script it lacks comes from the system's own.
func letterFont(_ face: Look.Face) -> CTFont {
	let system = NSFont.systemFont(ofSize: fontSize, weight: .bold)
	let font: NSFont? =
		switch face {
		case .system: system
		case .rounded: system.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: fontSize) }
		case .serif: system.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: fontSize) }
		case .helvetica: NSFont(name: "HelveticaNeue-Bold", size: fontSize)
		case .avenir: NSFont(name: "AvenirNext-Bold", size: fontSize)
		case .futura: NSFont(name: "Futura-Bold", size: fontSize)
		case .didot: NSFont(name: "Didot-Bold", size: fontSize)
		}
	return (font ?? system) as CTFont
}

/// A face and the height of its h in font units, which every word is scaled by.
private struct Lettering {
	let font: CTFont
	let ascender: CGFloat

	init(_ face: Look.Face) {
		let font = letterFont(face)
		var letter: [UniChar] = [UniChar(UInt8(ascii: "h"))]
		var glyph: [CGGlyph] = [0]
		CTFontGetGlyphsForCharacters(font, &letter, &glyph, 1)
		self.font = font
		ascender = CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyph, nil, 1).height
	}

	func typeset(_ text: String) -> CTLine {
		CTLineCreateWithAttributedString(
			NSAttributedString(
				string: text,
				attributes: [.font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true]))
	}

	func width(_ text: String) -> Float { Float(CTLineGetTypographicBounds(typeset(text), nil, nil, nil) / ascender) }

	/// Where the letters of `line` really are, in font units from the baseline.
	func ink(_ line: CTLine, advance: CGFloat) -> CGRect {
		// no paths, as with emoji alone, gives no ink
		let glyphs = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
		return glyphs.isNull || glyphs.isEmpty ? CGRect(x: 0, y: 0, width: advance, height: ascender) : glyphs
	}
}

/// The width of a word drawn so that an h is 1 tall.
@Sendable func wordWidth(_ text: String) -> Float { Lettering(.system).width(text) }

/// The same for another face.
func wordWidth(in face: Look.Face) -> @Sendable (String) -> Float {
	{ Lettering(face).width($0) }
}

/// How far a word's box and letters reach, as `WordRaster` draws them.
func boxReach(_ shape: BoxShape, roundness: CGFloat, face: Look.Face) -> @Sendable (String) -> Reach {
	{ text in
		let lettering = Lettering(face)
		let ascender = lettering.ascender
		let line = lettering.typeset(text)
		let advance = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
		let ink = lettering.ink(line, advance: advance)
		let box = shape.rect(advance: advance, ink: ink.minY...ink.maxY, em: fontSize, roundness: roundness)
		return Reach(
			side: Float(-box.minX / ascender), above: Float(box.maxY / ascender) - 0.5, below: 0.5 - Float(box.minY / ascender),
			under: Float(max(-ink.minY, 0) / ascender))
	}
}

/// Turns words into textures. Safe on any thread.
struct WordRaster: Sendable {
	// with eight words held, these keep the textures under 40 MB
	private static let pixels = 1_600_000.0
	private static let colorPixels = 600_000.0

	let device: MTLDevice
	/// nil for words that never stand on a box.
	let shape: BoxShape?
	let roundness: CGFloat
	var face = Look.Face.system

	/// `height` is the word height in pixels at its largest.
	func sprites(_ text: String, icon: String?, height: CGFloat) -> WordSprites {
		var sprites = WordSprites()
		guard height >= 1 else { return sprites }
		word(text, height: height, into: &sprites)
		if let icon { sprites.icon = symbol(icon, height: height) }
		return sprites
	}

	private func word(_ text: String, height: CGFloat, into sprites: inout WordSprites) {
		let lettering = Lettering(face)
		let ascender = lettering.ascender
		let line = lettering.typeset(text)
		var up: CGFloat = 0
		var down: CGFloat = 0
		let advance = CGFloat(CTLineGetTypographicBounds(line, &up, &down, nil))
		let runs = CTLineGetGlyphRuns(line) as? [CTRun] ?? []
		let colored = runs.map { run in
			let attributes = CTRunGetAttributes(run) as NSDictionary
			// swift-format-ignore: NeverForceUnwrap
			let font = attributes[kCTFontAttributeName as String] as! CTFont
			return CTFontGetSymbolicTraits(font).contains(.traitColorGlyphs)
		}
		let ink = lettering.ink(line, advance: advance)
		let frame = CGRect(x: 0, y: -down, width: advance, height: up + down).union(ink)
		let limit = colored.contains(true) ? Self.colorPixels : Self.pixels
		let scale = fit(frame.size, scale: height / ascender, pad: 0.15 * height, pixels: limit)

		func draw(_ context: CGContext, emoji: Bool) {
			context.setFillColor(gray: 1, alpha: 1)
			context.setShouldSmoothFonts(false)
			context.setShouldSubpixelQuantizeFonts(false)
			for (run, isColored) in zip(runs, colored) where isColored == emoji {
				context.textPosition = .zero
				CTRunDraw(run, context, CFRange())
			}
		}
		if colored.contains(false) {
			sprites.letters = sprite(frame, advance: advance, ascender: ascender, scale: scale, color: false) { draw($0, emoji: false) }
		}
		if colored.contains(true) {
			sprites.emoji = sprite(frame, advance: advance, ascender: ascender, scale: scale, color: true) { draw($0, emoji: true) }
		}
		guard let shape else { return }
		let box = shape.rect(advance: advance, ink: ink.minY...ink.maxY, em: fontSize, roundness: roundness)
		sprites.box = sprite(
			box, advance: advance, ascender: ascender,
			scale: fit(box.size, scale: scale.value, pad: 2, pixels: Self.pixels), color: false
		) { shape.fill($0, in: box, em: fontSize, roundness: roundness) }
	}

	private struct Scale {
		let value: CGFloat
		let pad: CGFloat  // pixels of nothing around the drawing
	}

	private func fit(_ size: CGSize, scale: CGFloat, pad: CGFloat, pixels: Double) -> Scale {
		var scale = scale
		var pad = pad
		let area = (size.width * scale + 2 * pad) * (size.height * scale + 2 * pad)
		let longest = max(size.width, size.height) * scale + 2 * pad
		let shrink = min(1, (pixels / area).squareRoot(), 8192 / longest)
		scale *= shrink
		pad = max((pad * shrink).rounded(.up), 2)
		return Scale(value: scale, pad: pad)
	}

	/// Draws `frame`, in font units from the baseline, into a texture placed around a word `advance` wide.
	private func sprite(
		_ frame: CGRect, advance: CGFloat, ascender: CGFloat, scale: Scale, color: Bool, draw: (CGContext) -> Void
	) -> Sprite? {
		let width = Int((frame.width * scale.value + 2 * scale.pad).rounded(.up))
		let height = Int((frame.height * scale.value + 2 * scale.pad).rounded(.up))
		let info = color ? CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue : 0
		guard width > 0, height > 0, let space = color ? CGColorSpace(name: CGColorSpace.sRGB) : CGColorSpaceCreateDeviceGray(),
			let context = CGContext(
				data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info)
		else { return nil }
		context.translateBy(x: scale.pad, y: scale.pad)
		context.scaleBy(x: scale.value, y: scale.value)
		context.translateBy(x: -frame.minX, y: -frame.minY)
		draw(context)
		guard let data = context.data,
			let texture = texture(data, width: width, height: height, row: context.bytesPerRow, color: color)
		else { return nil }
		// word space: centred on the advance, halfway up an h, y down
		let unit = ascender * scale.value
		let left = (frame.minX - advance / 2) * scale.value - scale.pad
		let top = (ascender / 2 - frame.minY) * scale.value + scale.pad - CGFloat(height)
		return Sprite(
			texture: texture, rect: SIMD4(Float(left / unit), Float(top / unit), Float(CGFloat(width) / unit), Float(CGFloat(height) / unit)),
			density: Float(unit))
	}

	/// An SF Symbol whose ink is `height` on its longer side, as heavy as the letters.
	private func symbol(_ name: String, height: CGFloat) -> Sprite? {
		let configuration = NSImage.SymbolConfiguration(pointSize: fontSize, weight: .bold)
		guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration),
			image.size.width > 0, image.size.height > 0
		else { return nil }
		// the image is a little larger than its ink, and 512 pixels is as large as an icon gets
		let scale = min(1.15 * height, 512) / max(image.size.width, image.size.height)
		let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
		let pad = max((0.1 * height).rounded(.up), 2)
		let width = Int((size.width + 2 * pad).rounded(.up))
		let rows = Int((size.height + 2 * pad).rounded(.up))
		// a symbol only draws into a context with colour; its alpha is the coverage
		guard let space = CGColorSpace(name: CGColorSpace.sRGB),
			let context = CGContext(
				data: nil, width: width, height: rows, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
				bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
			let data = context.data?.bindMemory(to: UInt8.self, capacity: width * rows * 4)
		else { return nil }
		NSGraphicsContext.saveGraphicsState()
		NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
		image.draw(in: CGRect(origin: CGPoint(x: pad, y: pad), size: size))
		NSGraphicsContext.restoreGraphicsState()

		var coverage = (0..<width * rows).map { data[$0 * 4 + 3] }
		var (left, right, top, bottom) = (width, -1, rows, -1)
		for y in 0..<rows {
			for x in 0..<width where coverage[y * width + x] > 8 {
				(left, right) = (min(left, x), max(right, x))
				(top, bottom) = (min(top, y), max(bottom, y))
			}
		}
		guard right >= left, let texture = texture(&coverage, width: width, height: rows, row: width, color: false) else { return nil }
		let unit = Float(max(right - left, bottom - top) + 1)
		return Sprite(
			texture: texture,
			rect: SIMD4(-Float(left + right + 1) / 2, -Float(top + bottom + 1) / 2, Float(width), Float(rows)) / unit, density: unit)
	}

	private func texture(_ data: UnsafeMutableRawPointer, width: Int, height: Int, row: Int, color: Bool) -> MTLTexture? {
		let descriptor = MTLTextureDescriptor.texture2DDescriptor(
			pixelFormat: color ? .bgra8Unorm : .r8Unorm, width: width, height: height, mipmapped: true)
		guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
		texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: data, bytesPerRow: row)
		// made here, because on the graphics processor these cost 80 MB for as long as words keep coming
		var picture = vImage_Buffer(data: data, height: UInt(height), width: UInt(width), rowBytes: row)
		let channels = color ? 4 : 1
		// each size is made from the one before, so they lie one after the other
		var room = [UInt8](repeating: 0, count: (1..<texture.mipmapLevelCount).reduce(0) { $0 + max(width >> $1, 1) * max(height >> $1, 1) } * channels)
		room.withUnsafeMutableBytes { room in
			guard var next = room.baseAddress else { return }
			for level in 1..<texture.mipmapLevelCount {
				let (columns, rows) = (max(width >> level, 1), max(height >> level, 1))
				var half = vImage_Buffer(data: next, height: UInt(rows), width: UInt(columns), rowBytes: columns * channels)
				_ = color ? vImageScale_ARGB8888(&picture, &half, nil, 0) : vImageScale_Planar8(&picture, &half, nil, 0)
				texture.replace(
					region: MTLRegionMake2D(0, 0, columns, rows), mipmapLevel: level, withBytes: next, bytesPerRow: half.rowBytes)
				next += rows * half.rowBytes
				picture = half
			}
		}
		return texture
	}
}

/// The textures of the words on stage and of the few that come next.
final class WordTextures: Sendable {
	private struct State {
		var made: [Int: WordSprites] = [:]
		var asked: Set<Int> = []
	}
	private let state = Mutex(State())
	private let queue = DispatchQueue(label: "words", qos: .userInteractive, attributes: .concurrent)

	var bytes: Int { state.withLock { $0.made.values.reduce(0) { $0 + $1.bytes } } }

	/// Drops every other word, asks for the missing ones in the order given, and returns what is
	/// ready. A frame never waits; `wait` is for pictures made off screen.
	func keep(_ ids: [Int], wait: Bool = false, make: @escaping @Sendable (Int) -> WordSprites) -> [Int: WordSprites] {
		let wanted = Set(ids)
		let missing = state.withLock { state in
			state.made = state.made.filter { wanted.contains($0.key) }
			state.asked.formIntersection(wanted)
			return ids.filter { state.made[$0] == nil && (wait || state.asked.insert($0).inserted) }
		}
		for id in missing {
			let work = { @Sendable [self] in
				// dropped again before its turn came
				if !wait && state.withLock({ !$0.asked.contains(id) }) { return }
				let sprites = make(id)
				state.withLock { state in
					if wait || state.asked.remove(id) != nil { state.made[id] = sprites }
				}
			}
			if wait { work() } else { queue.async(execute: work) }
		}
		return state.withLock { $0.made }
	}
}
