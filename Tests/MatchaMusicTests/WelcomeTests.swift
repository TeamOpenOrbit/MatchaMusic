import AppKit
import MatchaCore
import SwiftUI
import Synchronization
import Testing

@testable import MatchaMusic

/// Music as the first-run window meets it: it answers when the test says so.
private final class AskedPlayer: Player {
	let starts = Mutex(0)
	/// How many asked to hear what plays.
	let followers = Mutex(0)
	let sent = Mutex([Command]())
	private let stream = AsyncStream.makeStream(of: Playback.self)

	var playback: AsyncStream<Playback> {
		followers.withLock { $0 += 1 }
		return stream.stream
	}
	func start() async { starts.withLock { $0 += 1 } }
	func artwork(of id: String) async -> Data? { nil }
	func playlists() async -> [Playlist] { [] }
	func send(_ command: Command) async { sent.withLock { $0.append(command) } }
	func say(_ state: Playback) { stream.continuation.yield(state) }
}

private let track = Track(id: "1", title: "Berry Evening", artist: "Demo Band", album: "Demo", genre: "Pop", duration: 60)

@MainActor private func scratch(_ name: String) -> UserDefaults {
	let defaults = UserDefaults(suiteName: "MatchaMusicTests.welcome." + name)!
	defaults.removePersistentDomain(forName: "MatchaMusicTests.welcome." + name)
	return defaults
}

@MainActor private func wait(until done: () -> Bool) async {
	for _ in 0..<1500 where !done() { try? await Task.sleep(for: .milliseconds(10)) }
}

@MainActor @Test(.timeLimit(.minutes(1))) func theFirstRunGoesThroughEveryStateAndAsksOnlyWhenTold() async {
	let player = AskedPlayer()
	let defaults = scratch("states")
	let model = WelcomeModel(music: MusicStatus(player: player), isMisplaced: false, defaults: defaults)
	#expect(model.screen == .hello && !model.isSeen)
	model.next()
	#expect(model.screen == .ask)
	try? await Task.sleep(for: .milliseconds(50))
	#expect(player.starts.withLock { $0 } == 0, "Music is not touched before the person asks for it")

	model.connect()
	#expect(model.screen == .waiting && model.isSeen)
	await wait { player.starts.withLock { $0 } > 0 }
	#expect(player.starts.withLock { $0 } == 1)
	for (state, screen) in [
		(Playback.closed, WelcomeScreen.musicClosed), (.denied, .refused), (.stopped, .connected(nil)),
		(.paused(track, at: 1), .connected(track)), (.playing(track, position: 1, readAt: .now), .connected(track)),
		(.denied, .refused),
	] {
		player.say(state)
		await wait { model.screen == screen }
		#expect(model.screen == screen)
	}
	model.next()
	#expect(model.screen == .done)
}

@MainActor @Test func aCopyInTheWrongPlaceSaysSoFirst() {
	let player = AskedPlayer()
	let model = WelcomeModel(music: MusicStatus(player: player), isMisplaced: true, defaults: scratch("misplaced"))
	#expect(model.screen == .move)
	model.stayHere()
	#expect(model.screen == .hello && !model.isSeen)
}

@MainActor @Test func theLightShowsItselfBeforeThereIsMusic() {
	let light = EdgeLight(player: AskedPlayer(), defaults: scratch("preview"))
	light.update(.closed)
	#expect(light.fade.target.w == 0)
	light.isPreviewing = true
	#expect(light.fade.target.w == 1)
	light.isPreviewing = false
	#expect(light.fade.target.w == 0)
}

@MainActor @Test(.timeLimit(.minutes(1))) func closingTheWindowStartsTheStageOnlyOnceMusicWasAskedFor() async {
	let player = AskedPlayer()
	let defaults = scratch("closing")
	let light = EdgeLight(player: player, defaults: defaults)
	let model = WelcomeModel(music: MusicStatus(player: player), isMisplaced: false, defaults: defaults)
	let stage = StageController(model: StageModel(player: player, lyrics: { _ in nil }), light: light)
	let welcome = Welcome(model: model, light: light, stage: stage)
	light.isPreviewing = true
	welcome.windowWillClose(Notification(name: NSWindow.willCloseNotification))
	try? await Task.sleep(for: .milliseconds(50))
	#expect(player.starts.withLock { $0 } == 0 && !light.isPreviewing)

	model.connect()
	await wait { player.starts.withLock { $0 } == 1 }
	#expect(player.followers.withLock { $0 } == 1)
	welcome.windowWillClose(Notification(name: NSWindow.willCloseNotification))
	// the stage follows the player without starting it again
	try? await Task.sleep(for: .milliseconds(50))
	#expect(player.followers.withLock { $0 } == 2 && player.starts.withLock { $0 } == 1)
}

@MainActor @Test(.timeLimit(.minutes(1))) func aLaterLaunchStartsThePlayerOnce() async {
	let player = AskedPlayer()
	let defaults = scratchSuite("welcome.later")
	defaults.set(true, forKey: WelcomeModel.key)
	let light = EdgeLight(player: player, defaults: defaults)
	let model = WelcomeModel(music: MusicStatus(player: player), isMisplaced: false, defaults: defaults)
	let stage = StageController(model: StageModel(player: player, lyrics: { _ in nil }), light: light)
	// nothing plays, so no window comes up
	Welcome(model: model, light: light, stage: stage).start()
	await wait { player.starts.withLock { $0 } > 0 }
	try? await Task.sleep(for: .milliseconds(50))
	// the menu, the light and the stage
	#expect(player.followers.withLock { $0 } == 3 && player.starts.withLock { $0 } == 1)
}

// the demo shares the app's settings: walking through it there is not having seen it
@MainActor @Test func theDemoDoesNotCountTheIntroductionAsSeen() {
	let defaults = scratch("demo")
	let model = WelcomeModel(music: MusicStatus(player: DemoPlayer()), isMisplaced: false, defaults: defaults)
	model.next()
	model.connect()
	#expect(model.music.isStarted && !model.isSeen)
}

@MainActor @Test func openingTheAppAgainIsAnswered() {
	_ = NSApplication.shared
	var opened = 0
	AppDelegate.reopen = { opened += 1 }
	defer { AppDelegate.reopen = {} }
	let delegate: any NSApplicationDelegate = AppDelegate()
	// with windows or without: the light's panels count as windows, and none of them opens anything
	for hasVisibleWindows in [false, true] {
		#expect(delegate.applicationShouldHandleReopen?(NSApp, hasVisibleWindows: hasVisibleWindows) == false)
	}
	#expect(opened == 2)
}

// Pictures of the first-run window in every state, drawn without putting it on a display:
//   MATCHA_PICTURES=<folder> MATCHA_ICON=<icns> swift test --filter welcomePictures
private let folder = ProcessInfo.processInfo.environment["MATCHA_PICTURES"]

@MainActor @Test(.enabled(if: folder != nil)) func welcomePictures() async throws {
	try FileManager.default.createDirectory(atPath: folder!, withIntermediateDirectories: true)
	_ = NSApplication.shared
	if let icon = ProcessInfo.processInfo.environment["MATCHA_ICON"] { NSApp.applicationIconImage = NSImage(contentsOfFile: icon) }
	let long = Track(
		id: "2", title: "비가 그친 뒤에도 한참 동안 창가에 남아 있던 여름밤의 아주 긴 노래 제목", artist: "이름이 아주 긴 어느 밴드와 그 친구들의 모임",
		album: "Demo", genre: "Pop", duration: 60)
	// step, what Music says after being asked (nil: not asked), still unanswered, in the wrong place, light on
	let cases: [(String, WelcomeModel.Step, Playback?, Bool, Bool, Bool)] = [
		("move", .hello, nil, false, true, true), ("hello", .hello, nil, false, false, true),
		("hello-light-off", .hello, nil, false, false, false), ("ask", .music, nil, false, false, true),
		("waiting", .music, nil, true, false, true), ("music-closed", .music, .closed, true, false, true),
		("refused", .music, .denied, true, false, true), ("connected", .music, .playing(track, position: 0, readAt: .now), true, false, true),
		("connected-long", .music, .paused(long, at: 0), true, false, true), ("connected-nothing", .music, .stopped, true, false, true),
		("done", .done, nil, false, false, true),
	]
	for (name, step, playback, asked, misplaced, light) in cases {
		let player = AskedPlayer()
		let model = WelcomeModel(music: MusicStatus(player: player), isMisplaced: misplaced, defaults: scratch("pictures"))
		model.step = step
		if asked { model.connect() }
		if let playback {
			player.say(playback)
			await wait { model.music.playback != nil }
		}
		let view = NSHostingView(rootView: WelcomeView(model: model, isLightOn: light))
		let window = NSWindow(
			contentRect: NSRect(origin: .zero, size: WelcomeView.size), styleMask: [.titled, .closable], backing: .buffered, defer: false)
		window.appearance = NSAppearance(named: .darkAqua)
		window.contentView = view
		view.layoutSubtreeIfNeeded()
		try? await Task.sleep(for: .milliseconds(100))
		let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
		view.cacheDisplay(in: view.bounds, to: bitmap)
		let png = try #require(bitmap.representation(using: .png, properties: [:]))
		try png.write(to: URL(fileURLWithPath: folder!).appendingPathComponent("welcome-\(name).png"))
	}
}
