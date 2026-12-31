import AppKit
import MatchaCore
import Testing

@testable import MatchaMusic

// The README's pictures, made from the demo's songs without putting anything on a display:
//   MATCHA_README=images swift test -c release --filter readmePictures
private let folder = ProcessInfo.processInfo.environment["MATCHA_README"]

@MainActor @Test(.enabled(if: folder != nil)) func readmePictures() async throws {
	try FileManager.default.createDirectory(atPath: folder!, withIntermediateDirectories: true)
	_ = NSApplication.shared
	let size = NSSize(width: 1440, height: 900)
	let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
	// name, demo song, second of the song, where the light is
	for (name, index, time, laps) in [("stage-berry", 0, 14.4, 0.85), ("stage-lantern", 1, 22.7, 0.35)] {
		let song = DemoPlayer.songs[index]
		let data = try #require(DemoPlayer.cover(of: song))
		let defaults = try #require(UserDefaults(suiteName: "MatchaMusicTests.readme"))
		let player = FakePlayer(covers: [song.track.id: data])
		let model = StageModel(player: player, lyrics: DemoPlayer.lines)
		let view = StageView(model: model, light: EdgeLight(player: player, defaults: defaults))
		view.reduceMotion = true
		let window = StageWindow(stage: view, frame: NSRect(origin: .zero, size: size))
		window.setContentSize(size)
		view.frame = NSRect(origin: .zero, size: size)
		model.isShown = true
		model.update(.playing(song.track, position: time, readAt: .now))
		for _ in 0..<500 where model.cover == nil || model.lyrics == .loading { try? await Task.sleep(for: .milliseconds(10)) }
		model.update(.playing(song.track, position: time, readAt: .now))
		view.render()
		#expect(model.screen == .lyrics)
		// the words are drawn below, by the renderer the view uses
		view.lyrics.isHidden = true
		view.layoutSubtreeIfNeeded()
		view.displayIfNeeded()
		CATransaction.flush()
		let stage = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
		view.cacheDisplay(in: view.bounds, to: stage)

		let pixels = CGSize(width: stage.pixelsWide, height: stage.pixelsHigh)
		let scale = pixels.width / size.width
		let renderer = try #require(LyricRenderer())
		let area = StageLayout(.lyrics, size: size).lyrics
		let lines = try #require(DemoPlayer.lines(for: song.track))
		let scene = LyricScene(
			LyricSong(
				words: sungWords(lines), genre: song.track.genre, seed: textSeed(song.track.title + "\n" + song.track.artist)),
			colors: try #require(model.cover).colors, kind: .stack,
			area: area.applying(CGAffineTransform(scaleX: 1 / size.height, y: 1 / size.height)), size: pixels, shape: .plain,
			reduceMotion: false, renderer: renderer)
		let words = try render(scene, scene.style.layout(at: time), at: time, into: try target(pixels, renderer))
		let lights = try #require(LightRenderer())
		let map = try #require(lights.map(of: ScreenShape(width: Float(size.width), height: Float(size.height)), scale: Float(scale)))
		let light = try Frame(
			Ring(laps: laps, breath: 0, time: 0, color: SIMD4(try #require(coverColor(data)), 1)), map: map, renderer: lights)

		let context = try #require(
			CGContext(
				data: nil, width: 1280, height: 800, bitsPerComponent: 8, bytesPerRow: 0, space: space,
				bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
		context.interpolationQuality = .high
		let whole = CGRect(x: 0, y: 0, width: 1280, height: 800)
		context.draw(try #require(stage.cgImage), in: whole)
		for layer in [words.pixels, light.pixels] {
			let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
			let provider = try #require(CGDataProvider(data: Data(layer) as CFData))
			let image = try #require(
				CGImage(
					width: Int(pixels.width), height: Int(pixels.height), bitsPerComponent: 8, bitsPerPixel: 32,
					bytesPerRow: Int(pixels.width) * 4, space: space, bitmapInfo: info, provider: provider, decode: nil,
					shouldInterpolate: true, intent: .defaultIntent))
			context.draw(image, in: whole)
		}
		let picture = try #require(context.makeImage())
		let jpeg = try #require(
			NSBitmapImageRep(cgImage: picture).representation(using: .jpeg, properties: [.compressionFactor: 0.86]))
		try jpeg.write(to: URL(fileURLWithPath: folder!).appendingPathComponent(name + ".jpg"))
	}
}
