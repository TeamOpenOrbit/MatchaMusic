import AppKit
@testable import MatchaCore
import Metal
import Testing

@testable import MatchaMusic

private let berry: [SIMD3<Float>] = [[0.88, 0.09, 0.42], [0.88, 0.3, 0.1], [0.7, 0.1, 0.8]]

/// The rectangle the stage gives the lyrics, to the right of the cover.
func lyricArea(_ aspect: CGFloat) -> CGRect { CGRect(x: 0.39 * aspect, y: 0.24, width: 0.52 * aspect, height: 0.69) }

/// A frame read back: BGRA, premultiplied, the first row on top.
struct Picture {
	let width, height: Int
	var pixels: [UInt8]

	func alpha(_ x: Int, _ y: Int) -> UInt8 { pixels[(y * width + x) * 4 + 3] }
}

func target(_ size: CGSize, _ renderer: LyricRenderer) throws -> MTLTexture {
	let descriptor = MTLTextureDescriptor.texture2DDescriptor(
		pixelFormat: LyricRenderer.format, width: Int(size.width), height: Int(size.height), mipmapped: false)
	descriptor.usage = .renderTarget
	descriptor.storageMode = .shared
	return try #require(renderer.device.makeTexture(descriptor: descriptor))
}

func read(_ texture: MTLTexture) -> Picture {
	var pixels = [UInt8](repeating: 0, count: texture.width * texture.height * 4)
	texture.getBytes(
		&pixels, bytesPerRow: texture.width * 4, from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
	return Picture(width: texture.width, height: texture.height, pixels: pixels)
}

func render(_ scene: LyricScene, _ placed: [Placed], at time: Double, into texture: MTLTexture) throws -> Picture {
	let commands = try #require(scene.commandBuffer())
	#expect(scene.draw(placed, at: time, into: texture, with: commands, wait: true))
	commands.commit()
	commands.waitUntilCompleted()
	#expect(commands.status == .completed)
	return read(texture)
}

private func words(_ texts: [String], every: Double = 0.5) -> [Word] {
	texts.enumerated().map { Word(text: $0.element, start: Double($0.offset) * every, end: Double($0.offset) * every + every * 0.9) }
}

private func scene(
	_ words: [Word], kind: LyricStyleKind = .stack, size: CGSize, colors: [SIMD3<Float>] = berry, look: Look = Look(),
	reduceMotion: Bool = false
) throws -> LyricScene {
	LyricScene(
		LyricSong(words: words, genre: "pop", seed: 5), colors: colors, kind: kind, area: lyricArea(size.width / size.height),
		size: size, look: look, reduceMotion: reduceMotion, renderer: try #require(LyricRenderer()))
}

private func placed(
	_ id: Int, _ text: String, x: Float, y: Float, height: Float, box: Float = 0, bend: Float = 0, role: Placed.Role = .word,
	blur: Float = 0
) -> Placed {
	Placed(id: id, text: text, role: role, center: [x, y], height: height, opacity: 1, blur: blur, box: box, current: box, bend: bend)
}

/// The rectangle of everything that is not transparent.
private func ink(_ picture: Picture, in columns: Range<Int>? = nil) -> CGRect? {
	var (left, right, top, bottom) = (picture.width, -1, picture.height, -1)
	for y in 0..<picture.height {
		for x in columns ?? 0..<picture.width where picture.alpha(x, y) > 0 {
			(left, right) = (min(left, x), max(right, x))
			(top, bottom) = (min(top, y), max(bottom, y))
		}
	}
	return right < left ? nil : CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
}

@Test func inkIsWhereTheLayoutSaysAndNowhereElse() throws {
	let size = CGSize(width: 1920, height: 1080)
	let list = words(["hill", "love"])
	let shown = try scene(list, size: size)
	let texture = try target(size, try #require(LyricRenderer()))
	// ascenders only, so the ink of "hill" is the advance wide and one height tall
	let height: Float = 0.1
	let word = placed(0, "hill", x: 0.5, y: 0.5, height: height)
	let picture = try render(shown, [word], at: 0.2, into: texture)
	let found = try #require(ink(picture))
	let pixels = CGFloat(height) * 1080
	let wide = CGFloat(wordWidth("hill")) * pixels
	#expect(abs(found.midX - 540) < 0.04 * pixels)
	#expect(abs(found.width - wide) < 0.2 * pixels, "as wide as measured")
	#expect(abs(found.minY - (540 - pixels / 2)) < 0.06 * pixels, "the ascender top")
	#expect(abs(found.maxY - (540 + pixels / 2)) < 0.06 * pixels, "the baseline")

	// boxed, with the icon beside it, both where the layout puts them
	let icon = placed(1, "heart.fill", x: 1.4, y: 0.7, height: height, role: .icon)
	let boxed = try render(shown, [placed(0, "hill", x: 0.5, y: 0.5, height: height, box: 1), icon], at: 0.2, into: texture)
	let box = try #require(ink(boxed, in: 0..<960))
	#expect(box.width >= wide && box.width < wide + 0.3 * pixels)
	#expect(box.minY < 540 - pixels / 2 && box.maxY > 540 + pixels * 0.65)
	let symbol = try #require(ink(boxed, in: 960..<1920))
	#expect(abs(symbol.midX - 1.4 * 1080) < 3 && abs(symbol.midY - 0.7 * 1080) < 3)
	#expect(abs(max(symbol.width, symbol.height) - pixels) < 0.08 * pixels)
}

@Test func theLensLeavesARowInPlaceAndTapersTheBoxUnderIt() throws {
	let size = CGSize(width: 1920, height: 1080)
	let shown = try scene(words(["midnight"]), kind: .bent, size: size)
	let texture = try target(size, try #require(LyricRenderer()))
	let area = lyricArea(size.width / size.height)
	let x = Float(area.midX) + 0.12
	func box(_ bend: Float) throws -> Picture {
		try render(shown, [placed(0, "midnight", x: x, y: Float(area.midY) + 0.21, height: 0.085, box: 1, bend: bend)], at: 1, into: texture)
	}
	let flat = try #require(ink(try box(0)))
	let bent = try box(1)
	let curved = try #require(ink(bent))
	func span(_ row: Int) -> Int { (0..<bent.width).count { bent.alpha($0, row) > 127 } }
	// a fifth in from each edge, clear of the slope of the edges themselves
	let inset = curved.height / 5
	let ratio = Double(span(Int(curved.maxY - inset))) / Double(span(Int(curved.minY + inset)))
	#expect(ratio > 0.8 && ratio < 0.95, "wider above than below: \(ratio)")
	#expect(abs(curved.midY - flat.midY) < 0.012 * 1080, "the row stays")
	#expect(abs(curved.width - flat.width) < 0.08 * flat.width)
}

@Test func blurSpreadsAWord() throws {
	let size = CGSize(width: 1280, height: 720)
	let shown = try scene(words(["hill"]), size: size)
	let texture = try target(size, try #require(LyricRenderer()))
	func picture(_ blur: Float) throws -> Picture {
		try render(shown, [placed(0, "hill", x: 0.8, y: 0.5, height: 0.2, blur: blur)], at: 0.2, into: texture)
	}
	func solid(_ picture: Picture) -> Int { stride(from: 3, to: picture.pixels.count, by: 4).count { picture.pixels[$0] > 250 } }
	let sharp = try picture(0)
	let soft = try picture(0.015)
	#expect(ink(soft)!.width > ink(sharp)!.width)
	#expect(solid(soft) < solid(sharp) / 2)
}

@Test(arguments: ["שלום", "مرحبا", "🔥", "love🔥", "💜💜", "你好", "君の", "a\u{301}", "️", "-"])
func anyScriptComesOutOfTheTextures(_ text: String) throws {
	let size = CGSize(width: 1280, height: 720)
	let shown = try scene(words([text]), size: size)
	let texture = try target(size, try #require(LyricRenderer()))
	let picture = try render(shown, [placed(0, text, x: 0.9, y: 0.5, height: 0.15)], at: 0.2, into: texture)
	// a lone variation selector is nothing to see
	if text != "️" { #expect(ink(picture) != nil, "\(text)") }
}

@Test func anEmojiKeepsItsColours() throws {
	let size = CGSize(width: 1280, height: 720)
	let shown = try scene(words(["go💚"]), size: size)
	let texture = try target(size, try #require(LyricRenderer()))
	let picture = try render(shown, [placed(0, "go💚", x: 0.9, y: 0.5, height: 0.2)], at: 0.2, into: texture)
	let green = stride(from: 0, to: picture.pixels.count, by: 4).count {
		picture.pixels[$0 + 1] > 150 && picture.pixels[$0 + 2] < 100
	}
	#expect(green > 1000)
}

@Test(arguments: LyricStyleKind.allCases) func theTexturesOfALongSongStayUnderTheBudget(_ kind: LyricStyleKind) throws {
	let pool = [
		"I", "love", "the", "midnight", "supercalifragilisticexpialidocious", "목소리가", "물들여", "君の", "声が", "rain",
		"night🌙", "🔥🔥🔥🔥🔥🔥🔥🔥", "WWWWWWWW", "home,", "you",
	]
	let list = words((0..<1000).map { pool[($0 * 7 + $0 / 13) % pool.count] }, every: 0.4)
	// the largest screen the pictures are made for
	let size = CGSize(width: 3840, height: 2160)
	let shown = try scene(list, kind: kind, size: size)
	var most = 0
	func look(_ time: Double) {
		let now = shown.style.layout(at: time)
		let ready = shown.prepare(now, at: time, wait: true)
		#expect(now.allSatisfy { !$0.role.needsSprites || ready[$0.id] != nil })
		// a constellation holds a whole sky of up to fourteen words
		#expect(ready.count <= (kind == .constellation ? 18 : 8))
		most = max(most, shown.textures.bytes)
	}
	for i in 0..<60 { look(Double(i) * 0.4 + 0.05) }
	var seek = 12.0
	for i in 0..<60 {
		seek = (seek + Double(i) * 37.7).truncatingRemainder(dividingBy: 400)
		look(seek)
	}
	#expect(most > 1_000_000 && most < 40_000_000, "\(kind) held \(most) bytes")
	print("textures \(kind): at most \(Double(most) / 1e6) MB")
}

/// Mipmaps made on the graphics processor cost 80 MB for as long as words keep coming.
@Test func everySizeOfAWordIsThereWithoutTheGraphicsProcessor() throws {
	let shown = try scene(words(["night🌙"]), size: CGSize(width: 1280, height: 720))
	let stall = try #require(shown.commandBuffer())
	let event = try #require(stall.device.makeSharedEvent())
	stall.encodeWaitForEvent(event, value: 1)
	stall.commit()
	defer { event.signaledValue = 1 }

	let ready = shown.prepare(shown.style.layout(at: 0.1), at: 0.1, wait: true)
	let word = try #require(ready[0])
	for sprite in [word.letters, word.emoji, word.box] {
		let texture = try #require(sprite).texture
		let channels = texture.pixelFormat == .r8Unorm ? 1 : 4
		// under eight rows the edges start to weigh more; only the faintest glow is drawn from those
		let coverage = (0..<texture.mipmapLevelCount).filter { texture.height >> $0 >= 8 }.map { level in
			let (width, height) = (texture.width >> level, texture.height >> level)
			var pixels = [UInt8](repeating: 0, count: width * height * channels)
			texture.getBytes(
				&pixels, bytesPerRow: width * channels, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: level)
			let alpha = stride(from: channels - 1, to: pixels.count, by: channels).map { Double(pixels[$0]) }
			return alpha.reduce(0, +) / Double(alpha.count)
		}
		#expect(coverage.count > 3 && coverage[0] > 10)
		for level in coverage { #expect(abs(level - coverage[0]) < 0.1 * coverage[0], "\(coverage)") }
	}
}

@MainActor private func view(_ list: [Word], kind: LyricStyleKind, songTime: @escaping (CFTimeInterval) -> Double) -> LyricView {
	let view = LyricView(
		song: LyricSong(words: list, genre: "pop", seed: 3), colors: berry, kind: kind, area: lyricArea(16.0 / 9),
		songTime: songTime)
	view.setFrameSize(NSSize(width: 640, height: 360))
	return view
}

/// One frame once its textures have arrived: the clock of these tests runs far ahead of the rasterizer.
/// It lets go of the main actor every time, which other tests need: asking a layer without a window for
/// its next drawable holds it for a whole refresh.
@MainActor private func frame(_ view: LyricView, at clock: Double) async {
	await Task.yield()
	for _ in 0..<2000 {
		view.tick(at: clock)
		if view.drawn != nil { return }
		try? await Task.sleep(for: .milliseconds(1))
	}
}

/// Plays `view` on a clock of its own at 60 Hz, asleep when it says so. Returns the time of every
/// frame it took and of the first one that shows each word.
@MainActor private func play(_ view: LyricView, until end: Double) async -> (frames: [Double], seen: [Int: Double]) {
	var clock = 0.0
	var frames: [Double] = []
	var seen: [Int: Double] = [:]
	view.follow(playing: true)
	while clock < end {
		await frame(view, at: clock)
		frames.append(clock)
		for placed in view.drawn ?? [] where placed.role == .word && placed.opacity > 0 && seen[placed.id] == nil {
			seen[placed.id] = clock
		}
		if view.isAwake {
			clock += 1.0 / 60
		} else {
			// the timer fires, and the link's first frame is the next one on the 60 Hz grid
			guard let pause = view.sleepsFor else { break }
			clock = max(((clock + pause) * 60).rounded(.up), (clock * 60).rounded() + 1) / 60
		}
	}
	return (frames, seen)
}

@MainActor @Test(arguments: LyricStyleKind.allCases) func theLinkSleepsUntilSomethingCanMove(_ kind: LyricStyleKind) async {
	// a word, a second of nothing, two close words, a long break, one more
	let list = [(1.0, 0.3), (2.0, 0.3), (2.3, 0.3), (12, 0.5)].map { Word(text: "sun", start: $0.0, end: $0.0 + $0.1) }
	let shown = view(list, kind: kind) { $0 }
	let (frames, seen) = await play(shown, until: 30)
	#expect(seen.count == 4)
	for (id, clock) in seen {
		let error = clock - (list[id].start - lyricLead)
		#expect(error >= -1e-9 && error <= 1.0 / 30, "word \(id) seen \(error) s after it was due")
	}
	// each word is about a quarter of a second of frames, each fade a third; a star, its line and its
	// ring take up to two thirds, and the link wakes a fifth of a second sooner for them
	#expect(frames.count < (kind == .constellation ? 230 : 110), "\(frames.count) frames in 30 s")
	let early = kind == .constellation ? 0.2 : 0
	#expect(!frames.contains { $0 > 4.2 && $0 < 11.6 - early }, "awake through the break")
	#expect(!shown.isAwake && shown.sleepsFor == nil, "nothing left to show")
}

@MainActor @Test func framesFlowAgainBeforeTheWordAfterALongRest() async throws {
	let shown = view([0.0, 2].map { Word(text: "sun", start: $0, end: $0 + 0.1) }, kind: .stack) { $0 }
	shown.follow(playing: true)
	await frame(shown, at: 0.6)
	#expect(!shown.isAwake)
	#expect(shown.tick(at: 0.7) == nil, "nothing changed")
	try await Task.sleep(for: .seconds(shown.sleepsFor! + 0.1))
	#expect(shown.isAwake)
	#expect(shown.tick(at: 1.75) != nil, "the display is kept busy")
	#expect(shown.isAwake)
}

@MainActor @Test func theLinkStopsOnPauseAndStartsOnPlay() async {
	let list = words((0..<20).map { _ in "go" }, every: 1)
	var paused: Double?
	let shown = view(list, kind: .stack) { paused ?? $0 }
	shown.follow(playing: true)
	await frame(shown, at: 3)
	#expect(shown.isAwake, "a word is landing")

	paused = 3.05
	shown.follow(playing: false)
	await frame(shown, at: 3.1)
	#expect(!shown.isAwake && shown.sleepsFor == nil, "paused, in mid-movement too")

	paused = nil
	shown.follow(playing: true)
	await frame(shown, at: 3.5)
	#expect(!shown.isAwake)
	#expect(abs((shown.sleepsFor ?? 0) - (4 - 3.5 - lyricLead - LyricView.early)) < 1e-6, "until just before the next word")
}

@MainActor @Test func aSmallStepBackInThePositionChangesNothing() async {
	let list = words(["a", "b", "c"], every: 1)
	var offset = 0.0
	let shown = view(list, kind: .stack) { $0 + offset }
	shown.follow(playing: true)
	await frame(shown, at: 1.0)
	let landing = shown.drawn
	offset = -0.1
	await frame(shown, at: 1.0)
	#expect(shown.drawn == landing)
	offset = -1
	await frame(shown, at: 1.0)
	#expect(shown.drawn?.map(\.id) != landing?.map(\.id), "a real seek goes back")
}

@MainActor @Test func wordsChangeWithin20msOfTheirTime() async {
	// a ten hundredth of jitter in the starts, so that they fall anywhere between two frames
	let list = (0..<60).map { i in
		let start = 0.5 + Double(i) * 0.41 + Double(i * 37 % 100) / 6000
		return Word(text: "la", start: start, end: start + 0.3)
	}
	for kind in LyricStyleKind.allCases {
		let (_, seen) = await play(view(list, kind: kind) { $0 }, until: 30)
		let errors = seen.map { id, clock in clock - (list[id].start - lyricLead) }.sorted()
		#expect(errors.count == 60)
		#expect(errors[30] <= 0.020)
		print("word change \(kind): median \(errors[30] * 1000) ms, worst \(errors.last! * 1000) ms")
	}
}
