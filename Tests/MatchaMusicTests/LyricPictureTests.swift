import AppKit
import MatchaCore
import Testing

@testable import MatchaMusic

// Pictures, strips and films of the lyrics, drawn off screen by the renderer the view uses:
//   MATCHA_PICTURES=<folder> swift test -c release --filter Pictures
// The films need ffmpeg.

private let folder = ProcessInfo.processInfo.environment["MATCHA_PICTURES"]
private let sizes = [CGSize(width: 3456, height: 2234), CGSize(width: 3840, height: 2160)]

/// Made-up words from (text, seconds sung, seconds of rest before it).
private func song(_ parts: [(String, Double, Double)]) -> [Word] {
	var time = 0.0
	return parts.map { text, length, rest in
		time += rest
		defer { time += length }
		return Word(text: text, start: time, end: time + length)
	}
}

private let english = song([
	("keep", 0.34, 0.5), ("your", 0.22, 0), ("light,", 0.62, 0), ("and", 0.14, 0), ("the", 0.14, 0), ("midnight", 1.2, 0),
	("rain", 0.36, 0.1), ("falls", 0.42, 0),
])
private let korean = song([
	("밤하늘", 0.5, 0.5), ("아래", 0.3, 0), ("너의", 0.4, 0), ("목소리가", 0.9, 0), ("또", 0.2, 0), ("사랑해", 1.1, 0),
])
private let japanese = song([("君の", 0.3, 0.5), ("声が", 0.6, 0), ("夜空に", 0.5, 0), ("響いて", 0.4, 0), ("いる", 0.9, 0)])
private let long = song([("so", 0.3, 0.5), ("very", 0.3, 0), ("antidisestablishmentarianismantidisestab", 1.6, 0)])

/// The film: two lines in English, one in Korean, sung as fast as songs usually are.
private let film = song([
	("I", 0.2, 0.3), ("keep", 0.36, 0), ("your", 0.24, 0), ("light,", 0.7, 0), ("and", 0.2, 0.15), ("the", 0.18, 0),
	("midnight", 1.0, 0), ("rain", 0.55, 0), ("오늘", 0.35, 0.3), ("밤도", 0.4, 0), ("너의", 0.3, 0), ("목소리가", 0.85, 0),
	("별빛처럼", 0.75, 0), ("쏟아져", 0.9, 0), ("home", 0.3, 0.2), ("again", 0.9, 0),
])

/// Long enough for a sky to gather.
private let gathered = song([
	("we", 0.3, 0.5), ("walked", 0.4, 0), ("until", 0.35, 0), ("the", 0.2, 0), ("pavement", 0.55, 0), ("cooled", 0.9, 0),
	("and", 0.2, 0.25), ("counted", 0.4, 0), ("every", 0.35, 0), ("window", 0.4, 0), ("light", 0.5, 0), ("along", 0.3, 0),
	("the", 0.2, 0), ("way", 0.4, 0),
])
private let gatheredKorean = song([
	("골목", 0.4, 0.5), ("끝에", 0.35, 0), ("켜진", 0.35, 0), ("작은", 0.3, 0), ("등불", 0.55, 0), ("하나", 0.4, 0),
	("너의", 0.35, 0.25), ("외투를", 0.5, 0), ("의자에", 0.4, 0), ("걸어", 0.3, 0), ("두고", 0.35, 0), ("밤새", 1.1, 0),
])

private func albumColors(_ background: SIMD3<Float>, _ shape: SIMD3<Float>) throws -> [SIMD3<Float>] {
	let data = try #require(DemoPlayer.cover(of: .init("0", "t", background: background, shape: shape)))
	let image = try #require(NSBitmapImageRep(data: data)?.cgImage)
	let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
	let context = try #require(
		CGContext(
			data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 32 * 4, space: space,
			bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
	context.draw(image, in: CGRect(x: 0, y: 0, width: 32, height: 32))
	return pickColors(Array(UnsafeRawBufferPointer(start: context.data, count: 32 * 32 * 4)))
}

private func covers() throws -> [String: [SIMD3<Float>]] {
	[
		"berry": try albumColors([0.86, 0.08, 0.36], [1, 0.55, 0.68]),
		"lanterns": try albumColors([0.96, 0.52, 0.06], [0.08, 0.32, 0.92]),
		"grey": try albumColors([0.32, 0.32, 0.33], [0.68, 0.68, 0.66]),
		"light": try albumColors([0.98, 0.93, 0.62], [1, 1, 0.96]),
		"blue": try albumColors([0.05, 0.08, 0.75], [0.1, 0.1, 0.4]),
	]
}

private func scene(_ words: [Word], _ kind: LyricStyleKind, _ size: CGSize, _ colors: [SIMD3<Float>], shape: BoxShape = .plain)
	throws -> LyricScene
{
	var look = Look()
	look.shape = shape
	return LyricScene(
		LyricSong(words: words, genre: "pop", seed: 11), colors: colors, kind: kind, area: pictureArea(kind, size),
		size: size, look: look, reduceMotion: false, renderer: try #require(LyricRenderer()))
}

/// A frame over black, as the stage shows it.
private func image(_ scene: LyricScene, at time: Double, into texture: MTLTexture) throws -> CGImage {
	let picture = try render(scene, scene.style.layout(at: time), at: time, into: texture)
	let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
	let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
	let provider = try #require(CGDataProvider(data: Data(picture.pixels) as CFData))
	return try #require(
		CGImage(
			width: picture.width, height: picture.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: picture.width * 4,
			space: space, bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
}

private func save(_ image: CGImage, _ name: String) throws {
	let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
	try png.write(to: URL(fileURLWithPath: folder!).appendingPathComponent(name + ".png"))
}

/// Crops of several frames in a grid, each with its label.
private func sheet(_ cells: [(String, CGImage)], columns: Int, cell: CGSize, name: String) throws {
	let rows = (cells.count + columns - 1) / columns
	let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
	let context = try #require(
		CGContext(
			data: nil, width: Int(cell.width) * columns, height: Int(cell.height) * rows, bitsPerComponent: 8, bytesPerRow: 0,
			space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
	context.setFillColor(gray: 0.35, alpha: 1)
	context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
	context.interpolationQuality = .high
	for (n, (label, image)) in cells.enumerated() {
		let origin = CGPoint(x: CGFloat(n % columns) * cell.width, y: CGFloat(rows - 1 - n / columns) * cell.height)
		context.draw(image, in: CGRect(origin: origin, size: cell).insetBy(dx: 2, dy: 2))
		context.textPosition = CGPoint(x: origin.x + 12, y: origin.y + 12)
		let text = NSAttributedString(
			string: label, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 22, weight: .bold), .foregroundColor: NSColor.white])
		CTLineDraw(CTLineCreateWithAttributedString(text), context)
	}
	let whole = try #require(context.makeImage())
	try save(whole, name)
}

/// In heights of the picture; the constellation gets the very rectangle of the stage.
private func pictureArea(_ kind: LyricStyleKind, _ size: CGSize) -> CGRect {
	guard kind == .constellation else { return lyricArea(size.width / size.height) }
	return StageLayout(.lyrics, size: size).lyrics.applying(CGAffineTransform(scaleX: 1 / size.height, y: 1 / size.height))
}

private func areaPixels(_ kind: LyricStyleKind, _ size: CGSize) -> CGRect {
	let area = pictureArea(kind, size)
	return CGRect(
		x: area.minX * size.height, y: area.minY * size.height, width: area.width * size.height, height: area.height * size.height
	).insetBy(dx: -20, dy: -20).integral
}

@Test(.enabled(if: folder != nil)) func lyricPictures() throws {
	try FileManager.default.createDirectory(atPath: folder!, withIntermediateDirectories: true)
	let covers = try covers()
	for size in sizes {
		let texture = try target(size, try #require(LyricRenderer()))
		for kind in LyricStyleKind.allCases {
			// each: the words, the cover, and the word whose landing is pictured
			let cases: [(String, [Word], String, Int)] = [
				("english", english, "berry", 5), ("english-three", english, "berry", 2), ("korean", korean, "lanterns", 5),
				("japanese", japanese, "berry", 4), ("long-word", long, "berry", 2), ("grey-cover", english, "grey", 5),
				("light-cover", english, "light", 5), ("blue-cover", english, "blue", 5),
			]
			let skies: [(String, [Word], String, Int)] = [
				("sky", gathered, "berry", 11), ("sky-korean", gatheredKorean, "lanterns", 11), ("sky-grey-cover", gathered, "grey", 11),
				("sky-light-cover", gathered, "light", 11), ("sky-blue-cover", gathered, "blue", 11),
			]
			for (name, words, cover, word) in cases + (kind == .constellation ? skies : []) {
				let shown = try scene(words, kind, size, covers[cover]!)
				try save(try image(shown, at: words[word].start + 0.3, into: texture), "\(kind)-\(name)-\(Int(size.width))")
			}
		}
	}

	let size = sizes[0]
	let texture = try target(size, try #require(LyricRenderer()))
	for kind in LyricStyleKind.allCases {
		var cells: [(String, CGImage)] = []
		for shape in BoxShape.allCases where kind != .constellation {
			let words = song([("so", 0.3, 0.5), ("very", 0.3, 0), ("young,", 1.2, 0)])
			let shown = try scene(words, kind, size, covers["berry"]!, shape: shape)
			let time = words[2].start + 0.3
			let frame = try image(shown, at: time, into: texture)
			try save(frame, "\(kind)-shape-\(shape.rawValue)")
			// the sung word and its box, at full size
			let word = try #require(shown.style.layout(at: time).last { $0.role == .word })
			let centre = CGPoint(x: CGFloat(word.center.x) * size.height, y: CGFloat(word.center.y) * size.height)
			let height = CGFloat(word.height) * size.height
			let half = CGSize(width: max(2.6 * height, 260), height: max(1.3 * height, 130))
			let crop = CGRect(x: centre.x - half.width, y: centre.y - half.height, width: 2 * half.width, height: 2 * half.height)
			cells.append((shape.rawValue, try #require(frame.cropping(to: crop.integral))))
		}
		if let first = cells.first?.1 {
			try sheet(cells, columns: 2, cell: CGSize(width: first.width, height: first.height), name: "shapes-\(kind)")
		}

		// 33 ms steps through three word changes, late enough for a constellation to have gathered
		let words = kind == .constellation ? gathered : english
		let from = kind == .constellation ? 5 : 3
		let shown = try scene(words, kind, size, covers["berry"]!)
		let crop = areaPixels(kind, size)
		var strip: [(String, CGImage)] = []
		for n in 0..<24 {
			let time = words[from].start - 0.1 + Double(n) / 30
			let whole = try image(shown, at: time, into: texture)
			let frame = try #require(whole.cropping(to: crop))
			strip.append((String(format: "%.3f", time), frame))
		}
		try sheet(strip, columns: 4, cell: CGSize(width: crop.width / 3, height: crop.height / 3), name: "strip-\(kind)-words")
	}
}

@Test(.enabled(if: folder != nil)) func lyricPicturesFilm() throws {
	try FileManager.default.createDirectory(atPath: folder!, withIntermediateDirectories: true)
	let size = CGSize(width: 1920, height: 1080)
	let texture = try target(size, try #require(LyricRenderer()))
	for kind in LyricStyleKind.allCases {
		let shown = try scene(film, kind, size, try covers()["berry"]!)
		let ffmpeg = Process()
		let pipe = Pipe()
		ffmpeg.executableURL = URL(fileURLWithPath: "/usr/bin/env")
		ffmpeg.arguments = [
			"ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "1920x1080", "-r", "60", "-i", "-",
			"-vf", "format=yuv420p", "-c:v", "libx264", "-crf", "16", "\(folder!)/\(kind).mp4",
		]
		ffmpeg.standardInput = pipe
		try ffmpeg.run()
		for frame in 0..<600 {
			try autoreleasepool {
				let time = Double(frame) / 60
				var pixels = try render(shown, shown.style.layout(at: time + lyricLead), at: time, into: texture).pixels
				// over black, a premultiplied picture is its own colours
				for i in stride(from: 3, to: pixels.count, by: 4) { pixels[i] = 255 }
				try pipe.fileHandleForWriting.write(contentsOf: Data(pixels))
			}
		}
		try pipe.fileHandleForWriting.close()
		ffmpeg.waitUntilExit()
		#expect(ffmpeg.terminationStatus == 0)
	}
}
