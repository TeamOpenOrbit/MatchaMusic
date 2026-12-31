import AppKit
import MatchaCore
import Metal
import QuartzCore
import Testing

@testable import MatchaMusic

// The panel and the stage under every setting, drawn without putting a window on a display:
//   MATCHA_PICTURES=<folder> swift test --filter lookPictures
// The words, the cards and the light are Metal layers, so their own renderers draw them over the views.

private let folder = ProcessInfo.processInfo.environment["MATCHA_PICTURES"]
private let stageSize = NSSize(width: 1600, height: 1000)

@MainActor private func bitmap(of view: NSView, ground: NSColor) throws -> NSBitmapImageRep {
	view.layoutSubtreeIfNeeded()
	view.displayIfNeeded()
	CATransaction.flush()
	let size = view.bounds.size
	let made = try #require(
		NSBitmapImageRep(
			bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8,
			samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
	made.size = size
	NSGraphicsContext.saveGraphicsState()
	NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: made)
	ground.setFill()
	NSRect(origin: .zero, size: size).fill()
	NSGraphicsContext.restoreGraphicsState()
	view.cacheDisplay(in: view.bounds, to: made)
	return made
}

/// Draws premultiplied BGRA pixels into `rect`, in the points of `into` with y up.
private func composite(_ pixels: [UInt8], width: Int, height: Int, at rect: CGRect, into: NSBitmapImageRep) throws {
	let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
	let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
	let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
	let image = try #require(
		CGImage(
			width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
			bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent))
	let context = try #require(NSGraphicsContext(bitmapImageRep: into))
	context.cgContext.interpolationQuality = .high
	context.cgContext.draw(image, in: rect)
}

@MainActor private func draw(_ view: LyricView, at time: Double, over root: NSView, into: NSBitmapImageRep) throws {
	guard let scene = view.scene, !view.isHiddenOrHasHiddenAncestor else { return }
	let renderer = try #require(LyricRenderer())
	let texture = try target(scene.size, renderer)
	let picture = try render(scene, scene.layout(at: time), at: time, into: texture)
	var frame = view.convert(view.bounds, to: root)
	if root.isFlipped { frame.origin.y = root.bounds.height - frame.maxY }
	// only what the scroll view lets through
	let context = try #require(NSGraphicsContext(bitmapImageRep: into))
	context.cgContext.saveGState()
	var seen = view.visibleRect
	seen = view.convert(seen, to: root)
	if root.isFlipped { seen.origin.y = root.bounds.height - seen.maxY }
	context.cgContext.clip(to: seen)
	NSGraphicsContext.saveGraphicsState()
	NSGraphicsContext.current = context
	try composite(picture.pixels, width: picture.width, height: picture.height, at: frame, into: into)
	NSGraphicsContext.restoreGraphicsState()
	context.cgContext.restoreGState()
}

private func save(_ image: NSBitmapImageRep, _ name: String) throws {
	let png = try #require(image.representation(using: .png, properties: [:]))
	try png.write(to: URL(fileURLWithPath: folder!).appendingPathComponent(name + ".png"))
}

@MainActor private func picture(of panel: LookPanel, height: CGFloat, _ name: String) throws {
	panel.setContentSize(NSSize(width: LookPanel.size.width, height: height))
	panel.content.layoutSubtreeIfNeeded()
	panel.content.refresh()
	// the scroll position and the cards' visibility follow the size
	let section = panel.content.section
	panel.content.section = section
	let image = try bitmap(of: panel.content, ground: NSColor(white: 0.14, alpha: 1))
	for card in panel.content.cards {
		let isStyle = card.preview.bounds.width > 80
		try draw(card.preview, at: isStyle ? 2.2 : 0.8, over: panel.content, into: image)
	}
	try save(image, name)
}

private let demo = DemoPlayer.songs[0].track

@MainActor private func wait(until done: () -> Bool) async {
	for _ in 0..<500 where !done() { try? await Task.sleep(for: .milliseconds(10)) }
}

/// The stage as it looks at a moment of the demo song, light and words included.
@MainActor private func stagePicture(
	_ looks: LookStore, light lit: Bool = true, size: NSSize = stageSize, panel: LookPanel? = nil, at position: Double = 31,
	song: DemoPlayer.Song = DemoPlayer.songs[0], clock: Bool = false
) async throws -> NSBitmapImageRep {
	let demo = song.track
	let player = FakePlayer(covers: [demo.id: try #require(DemoPlayer.cover(of: song))])
	let model = StageModel(player: player, lyrics: { DemoPlayer.lines(for: $0) })
	let light = EdgeLight(player: player, looks: looks)
	let view = StageView(model: model, light: light)
	view.reduceMotion = true
	// Thursday 31 December 2026, 21:41
	view.clock.now = { Date(timeIntervalSince1970: 1_798_720_860) }
	view.clock.timeZone = TimeZone(identifier: "Asia/Seoul")!
	let window = StageWindow(stage: view, frame: NSRect(origin: .zero, size: size))
	window.setContentSize(size)
	view.frame = NSRect(origin: .zero, size: size)
	model.isShown = true
	model.update(.paused(demo, at: position))
	model.enter()
	if clock { model.toggleClock() }
	light.update(.playing(demo, position: position, readAt: .now))
	await wait { model.cover?.id == demo.id && model.lyrics != .loading && light.fade.target.x > 0.7 }
	view.render()
	// paused dims the stage; the pictures are of it playing
	model.update(.playing(demo, position: position, readAt: .now))
	view.render()
	// the clock as it stands, with the buttons gone
	if clock { view.settle() }
	let image = try bitmap(of: view, ground: .black)
	if let words = view.lyrics.view, !view.lyrics.isHidden {
		words.setFrameSize(words.frame.size)
		try draw(words, at: position + lyricLead + model.lyricOffset, over: view, into: image)
	}
	if lit, light.isOn {
		let renderer = try #require(LightRenderer())
		let shape = light.shape(
			ScreenShape(width: Float(size.width), height: Float(size.height), notch: 700...900, notchDepth: 30, corner: 10))
		let map = try #require(renderer.map(of: shape, scale: 1))
		let frame = try Frame(light.ring(at: CACurrentMediaTime() + 20), map: map, renderer: renderer)
		NSGraphicsContext.saveGraphicsState()
		NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
		try composite(frame.pixels, width: frame.width, height: frame.height, at: view.bounds, into: image)
		NSGraphicsContext.restoreGraphicsState()
	}
	return image
}

@MainActor @Test(.enabled(if: folder != nil)) func lookPictures() async throws {
	try FileManager.default.createDirectory(atPath: folder!, withIntermediateDirectories: true)
	_ = NSApplication.shared

	// the panel, every section, whole and at its real size
	let (panel, looks, model) = lookPanel(
		"pictures", updates: .init(check: {}, note: { "새 버전 1.2.0이 있습니다. 메뉴 막대에서 받습니다." }))
	model.isShown = true
	model.enter()
	await wait { model.cover != nil && model.lyrics != .loading }
	for section in LookSection.allCases {
		panel.content.section = section
		panel.content.layoutSubtreeIfNeeded()
		let height = max(640, (panel.content.pages[section]?.fittingSize.height ?? 0) + 110)
		try picture(of: panel, height: height, "panel-\(section)-whole")
		try picture(of: panel, height: 640, "panel-\(section)")
	}
	looks.change {
		$0.lightColors = .custom
		$0.boxColor = RGB(value: 0xF4E04D)
		$0.now = RGB(value: 0xFFFFFF)
		$0.past = RGB(value: 0x331111)
		$0.shape = .bolt
		$0.thickness = 1.3
		$0.songOffsets = [songKey(title: demo.title, artist: demo.artist): 3]
		$0.lyricScreens = ["B"]
	}
	for section in LookSection.allCases {
		panel.content.section = section
		panel.content.layoutSubtreeIfNeeded()
		let height = max(640, (panel.content.pages[section]?.fittingSize.height ?? 0) + 110)
		try picture(of: panel, height: height, "panel-\(section)-chosen")
	}
	// a key held on a control
	panel.content.section = .words
	panel.setContentSize(LookPanel.size)
	panel.content.layoutSubtreeIfNeeded()
	_ = panel.makeFirstResponder(panel.content.cards[1])
	try picture(of: panel, height: 640, "panel-focus")

	// the stage before and after each setting
	let changes: [(String, (inout Look) -> Void)] = [
		("00-automatic", { _ in }), ("light-off", { $0.light = false }), ("thickness-200", { $0.thickness = 2 }),
		("thickness-50", { $0.thickness = 0.5 }), ("glow-200", { $0.glow = 2 }), ("glow-25", { $0.glow = 0.25 }),
		("brightness-20", { $0.brightness = 0.2 }), ("light-two", { $0.lightColors = .two }),
		("light-custom", {
			$0.lightColors = .custom
			($0.color1, $0.color2) = (RGB(value: 0x2266FF), RGB(value: 0xFFAA00))
		}), ("notch-off", { $0.notch = false }), ("thickness-200-glow-200", { ($0.thickness, $0.glow) = (2, 2) }),
		("style-bent", { $0.style = "bent" }), ("face-rounded", { $0.face = .rounded }), ("face-serif", { $0.face = .serif }),
		("face-helvetica", { $0.face = .helvetica }), ("face-avenir", { $0.face = .avenir }), ("face-futura", { $0.face = .futura }),
		("face-didot", { $0.face = .didot }), ("size-70", { $0.size = 0.7 }), ("size-115", { $0.size = 1.15 }),
		("size-140", { $0.size = 1.4 }), ("size-140-bent", { ($0.size, $0.style) = (1.4, "bent") }),
		("now-green", { $0.now = RGB(value: 0x33FF66) }), ("past-blue-half", { ($0.past, $0.pastOpacity) = (RGB(value: 0x66AAFF), 0.5) }),
		("box-off", { $0.box = false }), ("box-yellow", { $0.boxColor = RGB(value: 0xF4E04D) }),
		("box-thin", { $0.boxOpacity = 0.3 }), ("shape-cloud", { $0.shape = .cloud }),
		("corner-100", { $0.roundness = 1 }), ("corner-0", { $0.roundness = 0 }), ("icons-off", { $0.icons = .off }),
		("icons-behind", { $0.icons = .behind }), ("offset-early", { $0.songOffsets = [songKey(title: demo.title, artist: demo.artist): 40] }),
		("sky", { $0.style = "constellation" }), ("sky-140", { ($0.style, $0.size) = ("constellation", 1.4) }),
		("sky-70", { ($0.style, $0.size) = ("constellation", 0.7) }),
		("sky-behind", { ($0.style, $0.icons) = ("constellation", .behind) }),
		("sky-colours", { ($0.style, $0.now, $0.past) = ("constellation", RGB(value: 0x33FF66), RGB(value: 0x66AAFF)) }),
		("wordless", { $0.lyricScreens = ["elsewhere"] }),
	]
	for (name, change) in changes {
		let store = LookStore(defaults: scratchSuite("stagePictures"))
		store.change(change)
		try save(try await stagePicture(store), "stage-\(name)")
	}
	// Korean words in each face, which most of them lack
	for face in Look.Face.allCases {
		let renderer = try #require(LyricRenderer())
		var look = Look()
		look.face = face == .system ? nil : face
		let words = ["창가에 ", "작은 ", "불을 ", "켜 ", "두고"].enumerated().map {
			Word(text: $0.element, start: Double($0.offset), end: Double($0.offset) + 0.8)
		}
		let size = CGSize(width: 800, height: 450)
		let scene = LyricScene(
			LyricSong(words: words, genre: "pop", seed: 5), colors: [[0.96, 0.52, 0.06]], kind: .stack,
			area: CGRect(x: 0.2, y: 0.05, width: 1.4, height: 0.9), size: size, look: look, reduceMotion: false, renderer: renderer)
		let texture = try target(size, renderer)
		let shown = try render(scene, scene.layout(at: 4.5), at: 4.5, into: texture)
		let image = try #require(
			NSBitmapImageRep(
				bitmapDataPlanes: nil, pixelsWide: 800, pixelsHigh: 450, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
				isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
		NSGraphicsContext.saveGraphicsState()
		NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
		NSColor.black.setFill()
		NSRect(x: 0, y: 0, width: 800, height: 450).fill()
		try composite(shown.pixels, width: 800, height: 450, at: CGRect(x: 0, y: 0, width: 800, height: 450), into: image)
		NSGraphicsContext.restoreGraphicsState()
		try save(image, "korean-\(face)")
	}

	// black letters on a picked light box, every shape at its own and its roundest corners
	for (row, roundness) in [("auto", nil), ("round", 1.0)] as [(String, Double?)] {
		for shape in BoxShape.allCases {
			let renderer = try #require(LyricRenderer())
			var look = Look()
			(look.shape, look.boxColor, look.roundness) = (shape, RGB(value: 0xF4E04D), roundness)
			let size = CGSize(width: 400, height: 200)
			let scene = LyricScene(
				LyricSong(words: [Word(text: "모습", start: 0, end: 1)], genre: "pop", seed: 5), colors: [[0.96, 0.52, 0.06]],
				kind: .stack, area: CGRect(x: 0.2, y: 0.05, width: 1.6, height: 0.9), size: size, look: look, reduceMotion: false,
				renderer: renderer)
			let shown = try render(scene, scene.layout(at: 0.5), at: 0.5, into: try target(size, renderer))
			let image = try #require(
				NSBitmapImageRep(
					bitmapDataPlanes: nil, pixelsWide: 400, pixelsHigh: 200, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
					isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
			NSGraphicsContext.saveGraphicsState()
			NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
			NSColor.black.setFill()
			NSRect(x: 0, y: 0, width: 400, height: 200).fill()
			try composite(shown.pixels, width: 400, height: 200, at: CGRect(x: 0, y: 0, width: 400, height: 200), into: image)
			NSGraphicsContext.restoreGraphicsState()
			try save(image, "box-\(row)-\(String(format: "%02d", BoxShape.allCases.firstIndex(of: shape)!))-\(shape)")
		}
	}

	// the panel where it opens over a stage that fills the display, and the words alone
	let store = LookStore(defaults: scratchSuite("stagePictures"))
	let behind = try await stagePicture(store)
	let area = StageLayout(.lyrics, size: stageSize).lyrics
	let words = CGRect(x: area.minX, y: stageSize.height - area.maxY, width: area.width, height: area.height)
	let whole = CGRect(origin: .zero, size: stageSize)
	let frame = StageLayout.panel(LookPanel.size, beside: whole, on: whole, words: words)
	panel.content.section = .words
	panel.setContentSize(frame.size)
	panel.content.layoutSubtreeIfNeeded()
	panel.content.section = .words
	let over = try bitmap(of: panel.content, ground: NSColor(white: 0.14, alpha: 1))
	for card in panel.content.cards { try draw(card.preview, at: card.preview.bounds.width > 80 ? 2.2 : 0.8, over: panel.content, into: over) }
	NSGraphicsContext.saveGraphicsState()
	NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: behind)
	over.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
	NSGraphicsContext.restoreGraphicsState()
	try save(behind, "stage-with-panel")

	let player = FakePlayer()
	let stageModel = StageModel(player: player, lyrics: { DemoPlayer.lines(for: $0) })
	stageModel.isShown = true
	stageModel.update(.playing(demo, position: 31, readAt: .now))
	await wait { stageModel.lyrics != .loading && stageModel.screen == .lyrics }
	let alone = WordsView(model: stageModel, looks: store)
	alone.frame = NSRect(origin: .zero, size: stageSize)
	alone.layoutSubtreeIfNeeded()
	alone.render()
	let image = try bitmap(of: alone, ground: .black)
	if let view = alone.lyrics.view {
		view.setFrameSize(view.frame.size)
		try draw(view, at: 31.05, over: alone, into: image)
	}
	try save(image, "words-alone")
}

private func run(_ commands: MTLCommandBuffer) {
	commands.commit()
	commands.waitUntilCompleted()
}

/// Tiles of the same size, left to right and top to bottom.
@MainActor private func strip(_ images: [CGImage], columns: Int, _ name: String) throws {
	let (w, h) = (images[0].width, images[0].height)
	let rows = (images.count + columns - 1) / columns
	let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
	let context = try #require(
		CGContext(
			data: nil, width: w * columns, height: h * rows, bitsPerComponent: 8, bytesPerRow: 0, space: space,
			bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
	context.setFillColor(gray: 0.3, alpha: 1)
	context.fill(CGRect(x: 0, y: 0, width: w * columns, height: h * rows))
	for (i, image) in images.enumerated() {
		context.draw(image, in: CGRect(x: i % columns * w, y: (rows - 1 - i / columns) * h, width: w - 4, height: h - 4))
	}
	let image = try #require(context.makeImage())
	try save(NSBitmapImageRep(cgImage: image), name)
}

/// The clock scene in four shapes, the change of a minute, and the cover turning to dust and back:
///   MATCHA_PICTURES=<folder> swift test --filter clockPictures
@MainActor @Test(.enabled(if: folder != nil)) func clockPictures() async throws {
	try FileManager.default.createDirectory(atPath: folder!, withIntermediateDirectories: true)
	_ = NSApplication.shared
	let looks = LookStore(defaults: scratchSuite("clockPictures"))
	let shapes = [
		("16x10", NSSize(width: 1600, height: 1000)), ("16x9", NSSize(width: 1600, height: 900)),
		("21x9", NSSize(width: 1680, height: 720)), ("portrait", NSSize(width: 900, height: 1600)),
		("smallest", NSSize(width: 800, height: 560)),
	]
	for (shape, size) in shapes {
		for (language, song, position) in [("en", DemoPlayer.songs[0], 17.5), ("ko", DemoPlayer.songs[1], 25.0)] {
			let image = try await stagePicture(looks, size: size, at: position, song: song, clock: true)
			try save(image, "clock-\(language)-\(shape)")
		}
	}

	for (name, still) in [("minute-wipe", false), ("minute-reduced", true)] {
		let clock = ClockView()
		clock.frame = NSRect(x: 0, y: 0, width: 640, height: 400)
		let layout = StageLayout(.clock, size: clock.frame.size)
		(clock.dayBox, clock.timeBox, clock.reduceMotion) = (layout.date, layout.clock, still)
		clock.timeZone = TimeZone(identifier: "Asia/Seoul")!
		var now = Date(timeIntervalSince1970: 1_798_720_860)
		clock.now = { now }
		clock.isRunning = true
		now += 60
		clock.tick()
		var frames: [CGImage] = []
		for step in 0...7 {
			clock.progress = CGFloat(step) / 7
			let image = try bitmap(of: clock, ground: .black)
			frames.append(try #require(image.cgImage?.cropping(to: CGRect(x: 320, y: 0, width: 640, height: 260))))
		}
		try strip(frames, columns: 4, name)
		clock.isRunning = false
	}

	// the first demo song is quiet from 18 s to 29 s
	let song = DemoPlayer.songs[0]
	let renderer = try #require(DustRenderer())
	let textures = try #require(LyricRenderer())
	for (name, size) in [("dust", NSSize(width: 960, height: 600)), ("dust-large", NSSize(width: 1600, height: 1000))] {
		let player = FakePlayer(covers: [song.track.id: try #require(DemoPlayer.cover(of: song))])
		let model = StageModel(player: player, lyrics: { DemoPlayer.lines(for: $0) })
		let view = StageView(model: model, light: EdgeLight(player: player, looks: looks))
		let window = StageWindow(stage: view, frame: NSRect(origin: .zero, size: size))
		window.setContentSize(size)
		view.frame = NSRect(origin: .zero, size: size)
		model.isShown = true
		model.update(.playing(song.track, position: 24, readAt: .now))
		await wait { model.cover != nil && model.lyrics != .loading }
		let times = name == "dust" ? [19.4, 20.0, 20.4, 21.0, 21.8, 24, 27.0, 27.6, 28.1, 28.6] : [24.0]
		var frames: [CGImage] = []
		for time in times {
			model.update(.playing(song.track, position: time - lyricLead, readAt: .now))
			view.reduceMotion = false
			view.render()
			// the pictures are of the pieces at rest
			view.art.layer?.sublayers?.forEach { $0.removeAllAnimations() }
			let image = try bitmap(of: view, ground: .black)
			if view.dust.amount > 0 {
				let side = Int(view.dust.bounds.width * 2)
				let texture = try target(CGSize(width: side, height: side), textures)
				let commands = try #require(renderer.queue.makeCommandBuffer())
				view.dust.draw(into: texture, with: commands)
				run(commands)
				var pixels = [UInt8](repeating: 0, count: side * side * 4)
				texture.getBytes(&pixels, bytesPerRow: side * 4, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
				var frame = view.dust.frame
				frame.origin.y = size.height - frame.maxY
				NSGraphicsContext.saveGraphicsState()
				NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
				try composite(pixels, width: side, height: side, at: frame, into: image)
				NSGraphicsContext.restoreGraphicsState()
			}
			frames.append(try #require(image.cgImage))
			await Task.yield()
		}
		if frames.count == 1 { try save(NSBitmapImageRep(cgImage: frames[0]), name) } else { try strip(frames, columns: 2, name) }
	}
}
