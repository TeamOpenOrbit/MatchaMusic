import AppKit
import IOKit.pwr_mgt
import MatchaCore
import Metal
import QuartzCore
import Synchronization
import Testing

@testable import MatchaMusic

/// A player that only remembers what it was told.
final class FakePlayer: Player {
	let sent = Mutex([Command]())
	let covers: [String: Data]

	init(covers: [String: Data] = [:]) { self.covers = covers }

	var playback: AsyncStream<Playback> { AsyncStream { _ in } }
	func start() async {}
	func artwork(of id: String) async -> Data? { covers[id] }
	func playlists() async -> [Playlist] { [Playlist(id: "00000000000000CC", name: "밤 산책", count: 12)] }
	func send(_ command: Command) async { sent.withLock { $0.append(command) } }

	/// Everything sent, once at least `count` commands have arrived.
	func commands(_ count: Int = 0) async -> [Command] {
		for _ in 0..<1500 where sent.withLock({ $0.count < count }) { try? await Task.sleep(for: .milliseconds(10)) }
		// and a moment for one too many
		try? await Task.sleep(for: .milliseconds(30))
		return sent.withLock { $0 }
	}
}

/// Lyrics that arrive when the test says so.
private final class SlowLyrics: Sendable {
	let asked = Mutex([String: CheckedContinuation<[Line]?, Never>]())
	let count = Mutex(0)

	var source: LyricsSource {
		{ track in
			self.count.withLock { $0 += 1 }
			return await withCheckedContinuation { reply in self.asked.withLock { $0[track.id] = reply } }
		}
	}

	/// Waits until the song has been asked for.
	func question(_ id: String) async {
		// generous: the suite runs beside this one and can hold the main actor for seconds
		for _ in 0..<1500 where asked.withLock({ $0[id] == nil }) { try? await Task.sleep(for: .milliseconds(10)) }
	}

	func answer(_ id: String, _ lines: [Line]?) async {
		await question(id)
		guard let reply = asked.withLock({ $0.removeValue(forKey: id) }) else { return #expect(Bool(false), "\(id) was not asked") }
		reply.resume(returning: lines)
		try? await Task.sleep(for: .milliseconds(30))
	}
}

func song(_ id: String, title: String? = nil, artist: String = "Demo Band") -> Track {
	Track(id: id, title: title ?? "Song \(id)", artist: artist, album: "b", genre: "Pop", duration: 100)
}

private func playing(_ track: Track, at position: Double = 0) -> Playback {
	.playing(track, position: position, readAt: .now)
}

@MainActor private func model(
	_ lyrics: @escaping LyricsSource = { _ in nil }, player: any Player = FakePlayer(), retryAfter: Duration = .seconds(15)
) -> StageModel {
	let made = StageModel(player: player, lyrics: lyrics, retryAfter: retryAfter)
	made.isShown = true
	return made
}

@MainActor private func wait(until done: () -> Bool) async {
	for _ in 0..<1500 where !done() { try? await Task.sleep(for: .milliseconds(10)) }
}

@MainActor private func words(_ lyrics: Lyrics) -> [String] {
	if case .words(let words) = lyrics { words.map(\.text) } else { [] }
}

private func line(_ text: String, _ start: Double) -> [Line] {
	[Line(start: start, end: start + 2, words: [Word(text: text, start: start, end: start + 2)])]
}

// MARK: - lyrics

@MainActor @Test(.timeLimit(.minutes(1))) func aReplyForAnEarlierSongIsDropped() async {
	let lyrics = SlowLyrics()
	let stage = model(lyrics.source)
	stage.update(playing(song("A")))
	#expect(stage.lyrics == .loading && stage.screen == .art)
	await lyrics.question("A")
	stage.update(playing(song("B")))
	await lyrics.answer("B", line("second", 1))
	#expect(words(stage.lyrics) == ["second"])
	await lyrics.answer("A", line("first", 1))
	#expect(words(stage.lyrics) == ["second"], "the earlier song's lyrics must be dropped")
	stage.update(playing(song("C")))
	#expect(stage.lyrics == .loading && stage.screen == .art, "the words of the last song are gone at once")
	await lyrics.answer("C", nil)
	#expect(stage.lyrics == .none && stage.screen == .art)
}

@MainActor @Test(.timeLimit(.minutes(1))) func aFailedLookupIsTriedAgain() async {
	let tries = Mutex(0)
	let stage = model(
		{ _ in
			if tries.withLock({ $0 += 1; return $0 }) == 1 { throw LRCLIBError.status(500) }
			return line("again", 1)
		}, retryAfter: .milliseconds(200))
	stage.update(playing(song("A")))
	await wait { stage.lyrics == .failed }
	#expect(stage.lyrics == .failed && stage.screen == .art)
	#expect(tries.withLock { $0 } == 1)
	await wait { !words(stage.lyrics).isEmpty }
	#expect(words(stage.lyrics) == ["again"] && tries.withLock { $0 } == 2)
}

@MainActor @Test func nothingIsAskedForAWindowThatIsNotThereOrAStageThatIsNotOpen() async {
	let lyrics = SlowLyrics()
	let stage = StageModel(player: FakePlayer(), lyrics: lyrics.source)
	stage.update(playing(song("A")))
	stage.isShown = true
	await lyrics.answer("A", nil)
	stage.isShown = false
	stage.update(playing(song("B")))
	stage.isShown = true
	await lyrics.answer("B", nil)
	// paused on the start screen: the title stays here
	stage.update(.stopped)
	stage.update(.paused(song("C"), at: 0))
	try? await Task.sleep(for: .milliseconds(50))
	#expect(lyrics.count.withLock { $0 } == 2)
}

@MainActor @Test(.timeLimit(.minutes(1))) func theWordsTakeTheirPlaceJustBeforeTheyAreSung() async {
	let stage = model { _ in line("late", 10) }
	stage.update(playing(song("A"), at: 1))
	await wait { !words(stage.lyrics).isEmpty }
	#expect(stage.screen == .art)
	// 10 - 0.6 - 0.05 = 9.35 s into the song
	stage.update(playing(song("A"), at: 9.1))
	#expect(stage.screen == .art)
	await wait { stage.screen == .lyrics }
	#expect(stage.screen == .lyrics, "it moves over by itself")
}

// MARK: - the window

private final class CountingWindow: StageWindow {
	var fullScreen = 0
	override func toggleFullScreen(_ sender: Any?) { fullScreen += 1 }
}

private final class Quiet: Player {
	var playback: AsyncStream<Playback> { AsyncStream { _ in } }
	func start() async {}
	func artwork(of id: String) async -> Data? { nil }
	func playlists() async -> [Playlist] { [] }
	func send(_ command: Command) async {}
}

@MainActor private func scratchLight() -> EdgeLight {
	let name = "MatchaMusicTests.stage"
	let defaults = UserDefaults(suiteName: name)!
	defaults.removePersistentDomain(forName: name)
	return EdgeLight(player: Quiet(), defaults: defaults)
}

/// A stage in a window that is never put on a display.
@MainActor private func window(
	_ player: FakePlayer = FakePlayer(), size: NSSize = NSSize(width: 1280, height: 800)
) -> (CountingWindow, StageView, StageModel) {
	_ = NSApplication.shared
	let stage = model(player: player)
	let view = StageView(model: stage, light: scratchLight())
	let window = CountingWindow(stage: view, frame: NSRect(origin: .zero, size: size))
	view.layoutSubtreeIfNeeded()
	return (window, view, stage)
}

@MainActor private func show(_ view: StageView, _ playback: Playback) {
	view.model.update(playback)
	view.render()
}

@MainActor private func press(_ window: NSWindow, _ code: UInt16, _ characters: String = "", modifiers: NSEvent.ModifierFlags = []) {
	window.sendEvent(
		NSEvent.keyEvent(
			with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber, context: nil,
			characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!)
}

@MainActor private func shownControls(_ view: StageView) -> [Control] {
	Control.allCases.filter { view.buttons[$0]!.isHidden == false }
}

@MainActor @Test func eachScreenHasItsButtons() {
	let (_, view, stage) = window()
	show(view, .closed)
	#expect(shownControls(view) == [.light, .style, .settings, .clock, .fullScreen, .action])
	show(view, .denied)
	#expect(shownControls(view) == [.light, .style, .settings, .clock, .fullScreen, .action])
	show(view, .stopped)
	#expect(shownControls(view) == [.play, .playlists, .light, .style, .settings, .clock, .fullScreen])
	#expect(view.title.stringValue == "재생 중인 곡이 없습니다")
	show(view, playing(song("A")))
	#expect(shownControls(view) == [.back, .previous, .play, .next, .forward, .playlists, .light, .style, .settings, .clock, .fullScreen])
	stage.leave()
	view.render()
	#expect(shownControls(view) == [.cover, .back, .previous, .play, .next, .forward, .playlists, .light, .style, .settings, .clock, .fullScreen])
}

@MainActor @Test func theButtonsAndKeysReachThePlayer() async {
	let player = FakePlayer()
	let (window, view, stage) = window(player)
	show(view, playing(song("A")))
	var expected: [Command] = []
	for (control, command) in [
		(Control.back, Command.seek(by: -15)), (.previous, .previous), (.play, .playPause), (.next, .next), (.forward, .seek(by: 15)),
	] {
		view.buttons[control]!.performClick(nil)
		expected.append(command)
		#expect(await player.commands(expected.count) == expected)
	}
	press(window, 49, " ")
	#expect(await player.commands(6) == expected + [.playPause])

	press(window, 53, "\u{1B}")
	view.render()
	#expect(stage.screen == .start)
	view.buttons[.cover]!.performClick(nil)
	#expect(stage.screen.isStage)

	show(view, .closed)
	press(window, 49, " ")
	view.buttons[.action]!.performClick(nil)
	#expect(await player.commands(7) == expected + [.playPause, .open], "Space tells a closed Music nothing")

	var opened = 0
	view.openSettings = { opened += 1 }
	show(view, .denied)
	view.buttons[.action]!.performClick(nil)
	#expect(opened == 1)

	// the Korean layout types a Hangul letter for F
	press(window, 3, "ㄹ")
	view.buttons[.fullScreen]!.performClick(nil)
	#expect(window.fullScreen == 2)
	press(window, 3, "f", modifiers: .command)
	#expect(window.fullScreen == 2)
}

@MainActor @Test func aPlaylistPlaysWhenPicked() async throws {
	let player = FakePlayer()
	let (_, view, stage) = window(player)
	show(view, playing(song("A")))
	stage.leave()
	let menu = view.playlistMenu(await player.playlists())
	#expect(menu.items.map(\.title) == ["밤 산책"] && menu.items[0].badge?.stringValue == "12곡")
	let item = menu.items[0]
	NSApp.sendAction(try #require(item.action), to: item.target, from: item)
	#expect(stage.screen.isStage, "picking music brings the stage back")
	#expect(await player.commands(1) == [.play(playlist: "00000000000000CC")])
	#expect(view.playlistMenu([]).items.map(\.title) == ["플레이리스트가 없습니다"])
	#expect(view.playlistMenu(nil).items.map(\.title) == ["플레이리스트를 불러오지 못했습니다"])
}

@MainActor private func tabbed(_ window: NSWindow, times: Int) -> [String] {
	window.makeFirstResponder(nil)
	return (0..<times).map { _ in
		press(window, 48, "\t")
		return (window.firstResponder as? NSButton)?.accessibilityLabel() ?? "-"
	}
}

@MainActor @Test func tabReachesEveryControlAndSpacePressesIt() async {
	let player = FakePlayer()
	let (window, view, stage) = window(player)
	show(view, playing(song("A")))
	stage.leave()
	view.render()
	let names = [
		"무대로 돌아가기", "15초 뒤로", "이전 곡", "일시정지", "다음 곡", "15초 앞으로", "플레이리스트", "테두리 빛 끄기", "가사 스타일", "설정", "시계 장면", "전체 화면",
	]
	#expect(tabbed(window, times: 13) == names + [names[0]])
	press(window, 48, "\t", modifiers: .shift)
	#expect((window.firstResponder as? StageButton)?.control == .fullScreen, "Shift-Tab goes back")
	window.makeFirstResponder(nil)
	for _ in 0..<5 { press(window, 48, "\t") }
	#expect((window.firstResponder as? StageButton)?.control == .next)
	press(window, 49, " ")
	#expect(await player.commands(1) == [.next], "Space presses the button that has the keyboard, not play")

	show(view, .closed)
	#expect(tabbed(window, times: 6).sorted() == ["가사 스타일", "설정", "시계 장면", "음악 앱 열기", "전체 화면", "테두리 빛 끄기"].sorted())
}

/// Role and name of everything VoiceOver finds, in order.
@MainActor private func tree(_ element: Any, depth: Int = 0) -> [String] {
	guard let element = element as? any NSAccessibilityProtocol else { return [] }
	var found: [String] = []
	if element.isAccessibilityElement(), let role = element.accessibilityRole() {
		let name = element.accessibilityLabel() ?? (element.accessibilityValue() as? String) ?? ""
		found.append("\(role.rawValue) \(name)")
	}
	for child in element.accessibilityChildren() ?? [] { found += tree(child, depth: depth + 1) }
	return found
}

@MainActor @Test func everyControlIsNamedForVoiceOver() {
	let (_, view, stage) = window()
	for playback in [Playback.closed, .denied, .stopped, playing(song("A"))] {
		show(view, playback)
		let found = tree(view)
		if ProcessInfo.processInfo.environment["MATCHA_PICTURES"] != nil { print("== \(playback)\n" + found.joined(separator: "\n")) }
		let buttons = found.filter { $0.hasPrefix("AXButton") }
		#expect(!found.contains { $0.hasPrefix("AXImage") }, "\(found)")
		#expect(buttons.count == shownControls(view).count, "\(found)")
		let names = Set(shownControls(view).map { "AXButton " + (view.buttons[$0]!.accessibilityLabel() ?? "") })
		#expect(Set(buttons) == names && !names.contains("AXButton "), "\(found)")
		#expect(shownControls(view).allSatisfy { view.buttons[$0]!.toolTip?.isEmpty == false })
	}
	stage.leave()
	view.render()
	#expect(tree(view).contains("AXButton 무대로 돌아가기") && tree(view).contains("AXStaticText Song A"))
}

@MainActor @Test func theStageRestsAfterAWhileAndOnlyThere() {
	let (window, view, stage) = window()
	show(view, playing(song("A")))
	view.settle()
	#expect(view.isResting && view.buttons[.play]!.alphaValue == 0 && view.title.alphaValue == 0 && view.art.alphaValue == 1)
	press(window, 0, "a")
	#expect(!view.isResting && view.buttons[.play]!.alphaValue == 1 && view.title.alphaValue == 1)
	window.makeFirstResponder(view.buttons[.next])
	view.settle()
	#expect(!view.isResting, "a button with the keyboard stays")
	view.settle(lettingGo: true)
	#expect(view.isResting && !(window.firstResponder is StageButton), "but not for hours after the last key")
	view.wake()
	show(view, .paused(song("A"), at: 3))
	#expect(view.art.alphaValue == 0.6 && view.buttons[.play]!.alphaValue == 1)
	stage.leave()
	view.render()
	view.settle()
	#expect(!view.isResting && view.art.alphaValue == 1, "the start screen stays as it is")
}

@MainActor @Test func theStageNeverCutsIntoTyping() {
	#expect(StageController.comesForward(frontmost: "com.apple.Music", secondsSinceKey: 0.1))
	#expect(StageController.comesForward(frontmost: "com.apple.dt.Xcode", secondsSinceKey: 40))
	#expect(!StageController.comesForward(frontmost: "com.apple.dt.Xcode", secondsSinceKey: 1))
}

@MainActor @Test func theStageWindowCanTakeTheDisplay() {
	let (window, _, _) = window()
	#expect(window.canBecomeKey && window.styleMask.contains(.titled) && window.collectionBehavior.contains(.fullScreenPrimary))
	#expect(window.level.rawValue < LightPanel(frame: .zero).level.rawValue)
}

@MainActor @Test(.timeLimit(.minutes(1))) func nudgingTheWordsAcrossALayoutChangeMovesTheStageToo() async {
	_ = NSApplication.shared
	let stage = model { _ in line("late", 10) }
	let view = StageView(model: stage, light: EdgeLight(player: Quiet(), defaults: scratchSuite("nudgeAcross")))
	let window = CountingWindow(stage: view, frame: NSRect(x: 0, y: 0, width: 1280, height: 800))
	view.layoutSubtreeIfNeeded()
	// the cover steps aside at 9.35 s into the song: a moment short of that, and paused
	stage.update(playing(song("A"), at: 9.27))
	stage.update(.paused(song("A"), at: 9.27))
	await wait { !words(stage.lyrics).isEmpty }
	try? await Task.sleep(for: .milliseconds(100))
	#expect(stage.screen == .art)

	press(window, 124)
	let want = StageLayout(.lyrics, size: view.bounds.size)
	await wait { view.buttons[.play]!.frame.midX == want.transport!.x && !view.lyrics.isHidden }
	#expect(stage.screen == .lyrics)
	#expect(view.buttons[.play]!.frame.midX == want.transport!.x, "the buttons are those of the layout with words")
	let area = view.lyrics.view?.area
	#expect(area.map { $0.minX.isFinite && $0.width > 0 } == true, "the words have their place: \(String(describing: area))")
}

@MainActor @Test(.timeLimit(.minutes(1))) func theKeyboardStaysOnAButtonThatIsStillThere() async {
	_ = NSApplication.shared
	let stage = model { _ in line("late", 10) }
	let view = StageView(model: stage, light: EdgeLight(player: Quiet(), defaults: scratchSuite("focus")))
	let window = CountingWindow(stage: view, frame: NSRect(x: 0, y: 0, width: 1280, height: 800))
	view.layoutSubtreeIfNeeded()
	stage.update(playing(song("A"), at: 1))
	await wait { !words(stage.lyrics).isEmpty }
	view.render()
	var focused: Control? { (window.firstResponder as? StageButton)?.control }

	window.makeFirstResponder(view.buttons[.next])
	stage.update(playing(song("A"), at: 10))
	view.render()
	#expect(stage.screen == .lyrics && focused == .next, "the words arriving move the button, and it keeps the keyboard")

	// the clock starts with nothing but itself
	stage.toggleClock()
	view.render()
	#expect(stage.screen == .clock && focused == nil)

	stage.toggleClock()
	view.render()
	window.makeFirstResponder(view.buttons[.next])
	show(view, .closed)
	#expect(focused == nil, "a button that went away lets the keyboard go")
}

@MainActor @Test(.timeLimit(.minutes(1))) func theKeysOfTheStageWorkOnAnotherDisplaysWords() async {
	let player = FakePlayer()
	let (window, view, stage) = window(player)
	show(view, playing(song("A")))
	let words = WordsWindow(model: stage, looks: LookStore(defaults: scratchSuite("wordsKeys")))
	words.stage = window

	press(words, 49, " ")
	#expect(await player.commands(1) == [.playPause])
	// the Korean layout types a Hangul letter for F
	press(words, 3, "ㄹ")
	#expect(window.fullScreen == 1)
	press(words, 124)
	#expect(view.hint.stringValue == "가사 0.1초 빠르게")
	press(words, 123)
	#expect(view.hint.stringValue == "가사 시간 원래대로")
	press(words, 8, "c")
	#expect(stage.screen == .clock)
	press(words, 53, "\u{1B}")
	#expect(stage.screen.isStage && stage.screen != .clock, "Esc out of the clock")
	press(words, 53, "\u{1B}")
	#expect(stage.screen == .start, "and then out of the stage")
}

// with the display put to sleep by hand, the Mac has to be free to sleep too
@MainActor @Test func holdingTheDisplayDoesNotHoldTheMacItself() throws {
	func held() -> [String] {
		var all: Unmanaged<CFDictionary>?
		IOPMCopyAssertionsByProcess(&all)
		let mine = (all?.takeRetainedValue() as? [Int: [[String: Any]]])?[Int(getpid())] ?? []
		return mine.compactMap { $0[kIOPMAssertionTypeKey] as? String }
	}
	let activity = StageController.holdDisplay()
	defer { ProcessInfo.processInfo.endActivity(activity) }
	#expect(held().contains("PreventUserIdleDisplaySleep"), "\(held())")
	#expect(!held().contains("PreventUserIdleSystemSleep"), "\(held())")
}

// MARK: - the cover

/// What Core Animation shows of a view that is on no display, drawn into a picture of its own.
@MainActor private final class Camera {
	private let texture: MTLTexture
	private let renderer: CARenderer
	private let commands: MTLCommandQueue

	init?(_ view: NSView) {
		let descriptor = MTLTextureDescriptor.texture2DDescriptor(
			pixelFormat: .bgra8Unorm, width: Int(view.bounds.width), height: Int(view.bounds.height), mipmapped: false)
		descriptor.usage = [.renderTarget, .shaderRead]
		descriptor.storageMode = .shared
		guard let device = MTLCreateSystemDefaultDevice(), let commands = device.makeCommandQueue(),
			let texture = device.makeTexture(descriptor: descriptor), let layer = view.layer
		else { return nil }
		(self.texture, self.commands) = (texture, commands)
		renderer = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: commands])
		renderer.layer = layer
		renderer.bounds = view.bounds
	}

	/// Red, green and blue at a point from the top left, now.
	func color(_ at: CGPoint) -> SIMD3<Int> {
		CATransaction.flush()
		renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
		renderer.addUpdate(renderer.bounds)
		renderer.render()
		renderer.endFrame()
		// after what the renderer has committed
		let done = commands.makeCommandBuffer()!
		done.commit()
		done.waitUntilCompleted()
		var pixel = [UInt8](repeating: 0, count: 4)
		texture.getBytes(&pixel, bytesPerRow: 4, from: MTLRegionMake2D(Int(at.x), Int(at.y), 1, 1), mipmapLevel: 0)
		return [Int(pixel[2]), Int(pixel[1]), Int(pixel[0])]
	}

	/// Frames for so long, as a display would ask for them.
	func run(_ seconds: Double) async {
		let end = CACurrentMediaTime() + seconds
		while CACurrentMediaTime() < end {
			_ = color(.zero)
			try? await Task.sleep(for: .milliseconds(30))
		}
	}
}

private func plain(_ color: SIMD3<Float>) async -> Cover? {
	await Cover.make(id: "\(color)", title: "", data: DemoPlayer.cover(of: .init("0", "t", background: color, shape: color)))
}

@MainActor @Test(.timeLimit(.minutes(1))) func theCoverStillChangesWhileItsDriftIsHeld() async throws {
	_ = NSApplication.shared
	let art = ArtworkView()
	art.frame = NSRect(x: 0, y: 0, width: 640, height: 400)
	let camera = try #require(Camera(art))
	let card = StageLayout(.art, size: art.bounds.size)
	let panel = StageLayout(.lyrics, size: art.bounds.size)
	let red = try #require(await plain([1, 0, 0]))
	let blue = try #require(await plain([0, 0, 1]))
	art.show(red, layout: card, screen: .art, over: 0)
	art.drift(true, allowed: true)
	await camera.run(0.6)
	art.drift(false, allowed: true)
	await camera.run(0.1)
	let held = art.drifted.scale
	await camera.run(0.3)
	#expect(held > 1 && art.drifted.scale == held, "a pause holds the drift where it is: \(held)")

	art.show(blue, layout: card, screen: .art, over: 0)
	art.drift(false, allowed: true)
	await camera.run(0.8)
	let middle = camera.color(CGPoint(x: card.cover.midX, y: card.cover.midY))
	#expect(middle.z > 200 && middle.x < 60, "the next song's cover, not the one before: \(middle)")

	art.show(blue, layout: panel, screen: .lyrics, over: 0)
	art.drift(false, allowed: true)
	await camera.run(0.8)
	for point in [CGPoint(x: panel.cover.midX, y: panel.cover.minY + 12), CGPoint(x: panel.cover.midX, y: panel.cover.maxY - 12)] {
		let seen = camera.color(point)
		#expect(seen.z > 200, "the picture fills its new place at \(point): \(seen)")
	}

	art.drift(true, allowed: true)
	await camera.run(0.3)
	#expect(art.drifted.scale > held, "and goes on from where it was held")
}

// MARK: - the demo

@Test(.timeLimit(.minutes(1))) func theDemoAnswersEveryButton() async {
	let demo = DemoPlayer()
	var states = demo.playback.makeAsyncIterator()
	await demo.start()
	func next(after command: Command) async -> Playback {
		await demo.send(command)
		return await states.next()!
	}
	#expect(await states.next()?.track == DemoPlayer.songs[0].track)
	guard case .paused = await next(after: .playPause) else { return #expect(Bool(false), "no pause") }
	#expect(await next(after: .seek(by: 15)).position(at: .now) >= 15)
	#expect(await next(after: .seek(by: -100)).position(at: .now) == 0)
	#expect(await next(after: .next).track == DemoPlayer.songs[1].track)
	#expect(await next(after: .previous).track == DemoPlayer.songs[0].track)
	#expect(await next(after: .previous).track == DemoPlayer.songs[2].track)
	let lists = await demo.playlists()
	#expect(lists.map(\.count) == [3, 1])
	guard case .playing = await next(after: .play(playlist: lists[1].id)) else { return #expect(Bool(false), "no play") }
	#expect(await next(after: .next) == .stopped, "a list of one song ends")
	#expect(await next(after: .playPause).track == DemoPlayer.songs[2].track)
}

@Test func theDemoLyricsHaveBothLanguagesABreakAndASongWithout() throws {
	let songs = DemoPlayer.songs.map { DemoPlayer.lines(for: $0.track).map(sungWords) }
	let english = try #require(songs[0])
	let korean = try #require(songs[1])
	#expect(songs[2] == nil)
	#expect(english.contains { $0.text.hasPrefix("kettle") } && korean.contains { $0.text.hasPrefix("등불") })
	#expect(artAt(english, at: 2).art && artAt(english, at: 24).art && !artAt(english, at: 31).art)
	#expect(!artAt(korean, at: 3).art)
}

@MainActor @Test func theCoverGlowsEvenWhenDrawnBeforeTheFirstLayout() throws {
	let model = model()
	model.update(playing(song("a")))
	model.leave()
	let view = StageView(model: model, light: scratchLight())
	view.frame = NSRect(x: 0, y: 0, width: 1600, height: 1000)
	view.render()
	CATransaction.flush()
	let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
	view.cacheDisplay(in: view.bounds, to: bitmap)
	// a little left of the cover, at its middle
	let glow = try #require(bitmap.colorAt(x: bitmap.pixelsWide * 60 / 160, y: bitmap.pixelsHigh * 37 / 100))
	#expect(glow.greenComponent > 0.05)
}
