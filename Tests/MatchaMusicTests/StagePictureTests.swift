import AppKit
import MatchaCore
import Testing

@testable import MatchaMusic

// Pictures of every screen of the stage window, drawn without putting a window on a display:
//   MATCHA_PICTURES=<folder> swift test --filter stagePictures

private let folder = ProcessInfo.processInfo.environment["MATCHA_PICTURES"]

private func art(_ ground: SIMD3<Float>, _ shape: SIMD3<Float>) -> Data {
	DemoPlayer.cover(of: .init("0", "t", background: ground, shape: shape))!
}

private let longTitle = "비가 그친 뒤에도 한참 동안 창가에 남아 있던 여름밤의 아주 긴 노래 제목 (다시 부른 버전)"
private let covers: [String: Data] = [
	"plain": art([0.86, 0.08, 0.36], [1, 0.55, 0.68]),
	"dark": art([0.01, 0.01, 0.02], [0.3, 0.55, 0.95]),
	"light": art([0.97, 0.95, 0.9], [0.99, 0.82, 0.55]),
]
private let songs: [(name: String, track: Track)] = [
	("plain", Track(id: "plain", title: "Berry Evening", artist: "Demo Band", album: "a", genre: "Pop", duration: 100)),
	("longtitle", Track(id: "plain", title: longTitle, artist: "이름이 아주 긴 어느 밴드와 그 친구들의 모임", album: "a", genre: "Pop", duration: 100)),
	("noart", Track(id: "noart", title: "두 개의 등불", artist: "Demo Band", album: "a", genre: "Pop", duration: 100)),
	("darkedge", Track(id: "dark", title: "Midnight Window", artist: "Demo Band", album: "a", genre: "Pop", duration: 100)),
	("lightcover", Track(id: "light", title: "하얀 아침", artist: "Demo Band", album: "a", genre: "Pop", duration: 100)),
]
private let sizes: [(name: String, size: NSSize)] = [
	("16x10", NSSize(width: 1728, height: 1117)), ("16x9", NSSize(width: 1920, height: 1080)),
	("21x9", NSSize(width: 2560, height: 1080)), ("portrait", NSSize(width: 1080, height: 1920)),
	// the smallest the window gets
	("smallest", NSSize(width: 800, height: 560)),
]

@MainActor private func save(_ view: NSView, _ name: String) throws {
	view.layoutSubtreeIfNeeded()
	view.displayIfNeeded()
	CATransaction.flush()
	let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
	view.cacheDisplay(in: view.bounds, to: bitmap)
	let png = try #require(bitmap.representation(using: .png, properties: [:]))
	try png.write(to: URL(fileURLWithPath: folder!).appendingPathComponent(name + ".png"))
}

@MainActor private func wait(until done: () -> Bool) async {
	for _ in 0..<500 where !done() { try? await Task.sleep(for: .milliseconds(10)) }
}

@MainActor @Test(.enabled(if: folder != nil)) func stagePictures() async throws {
	try FileManager.default.createDirectory(atPath: folder!, withIntermediateDirectories: true)
	_ = NSApplication.shared
	let defaults = try #require(UserDefaults(suiteName: "MatchaMusicTests.pictures"))
	defaults.removePersistentDomain(forName: "MatchaMusicTests.pictures")
	for (sizeName, size) in sizes {
		for (songName, track) in songs {
			let player = FakePlayer(covers: covers)
			let sung = [Line(start: 0, end: 90, words: [Word(text: "천천히", start: 0, end: 90)])]
			var withWords = true
			let stage = StageModel(player: player, lyrics: { _ in sung })
			let silent = StageModel(player: player, lyrics: { _ in nil })
			for (screenName, model, playback, leaves) in [
				("lyrics", stage, Playback.playing(track, position: 10, readAt: .now), false),
				("art", silent, .playing(track, position: 10, readAt: .now), false),
				("paused", stage, .paused(track, at: 10), false),
				("start", stage, .playing(track, position: 10, readAt: .now), true),
			] {
				withWords = model === stage
				let view = StageView(model: model, light: EdgeLight(player: player, defaults: defaults))
				view.reduceMotion = true
				let window = StageWindow(stage: view, frame: NSRect(origin: .zero, size: size))
				window.setContentSize(size)
				view.frame = NSRect(origin: .zero, size: size)
				model.isShown = true
				model.update(.playing(track, position: 10, readAt: .now))
				model.update(playback)
				if leaves { model.leave() }
				await wait { model.cover?.id == track.id && (!withWords || model.lyrics != .loading) }
				if screenName == "paused" || screenName == "lyrics" { model.enter() }
				view.render()
				try save(view, "\(screenName)-\(songName)-\(sizeName)")
			}
		}
		let player = FakePlayer()
		for (name, playback) in [("closed", Playback.closed), ("denied", .denied), ("stopped", .stopped)] {
			let model = StageModel(player: player, lyrics: { _ in nil })
			let view = StageView(model: model, light: EdgeLight(player: player, defaults: defaults))
			let window = StageWindow(stage: view, frame: NSRect(origin: .zero, size: size))
			window.setContentSize(size)
			view.frame = NSRect(origin: .zero, size: size)
			model.update(playback)
			view.render()
			try save(view, "\(name)-\(sizeName)")
		}
	}
}
