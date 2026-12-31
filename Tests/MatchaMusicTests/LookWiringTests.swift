import AppKit
import MatchaCore
import Metal
import QuartzCore
import Testing

@testable import MatchaMusic

private let track = DemoPlayer.songs[0].track
private let berry: [SIMD3<Float>] = [[0.88, 0.09, 0.42], [0.88, 0.3, 0.1], [0.7, 0.1, 0.8]]
private let size = CGSize(width: 960, height: 540)
// the spaces keep them apart when the stage reads them as lyrics
private let sung = ["keep ", "your ", "moon ", "light"].enumerated().map {
	Word(text: $0.element, start: Double($0.offset), end: Double($0.offset) + 0.8)
}

/// The words at the third one, drawn as the view would draw them.
private func picture(_ look: Look, colors: [SIMD3<Float>] = berry) throws -> [UInt8] {
	let renderer = try #require(LyricRenderer())
	let scene = LyricScene(
		LyricSong(words: sung, genre: "pop", seed: 5), colors: colors, kind: LyricStyleKind(look), area: lyricArea(16.0 / 9),
		size: size, look: look, reduceMotion: false, renderer: renderer)
	let texture = try target(size, renderer)
	return try render(scene, scene.layout(at: 2.5), at: 2.5, into: texture).pixels
}

private let settings: [(String, @Sendable (inout Look) -> Void)] = [
	("style", { $0.style = "bent" }), ("face", { $0.face = .didot }), ("smaller", { $0.size = 0.7 }),
	("larger", { $0.size = 1.3 }), ("now", { $0.now = RGB(value: 0x33FF66) }), ("nowOpacity", { $0.nowOpacity = 0.4 }),
	("past", { $0.past = RGB(value: 0x33FF66) }), ("pastOpacity", { $0.pastOpacity = 0.4 }), ("box", { $0.box = false }),
	("shape", { $0.shape = .burst }), ("boxColor", { $0.boxColor = RGB(value: 0x2255FF) }), ("boxOpacity", { $0.boxOpacity = 0.3 }),
	("roundness", { $0.roundness = 0 }), ("iconsOff", { $0.icons = .off }), ("iconsBehind", { $0.icons = .behind }),
]

@Test func everyWordSettingReachesThePicture() throws {
	let usual = try picture(Look())
	#expect(try picture(Look()) == usual, "the same settings give the same picture")
	for (name, change) in settings {
		var look = Look()
		change(&look)
		#expect(try picture(look) != usual, "\(name) changes nothing")
	}
	var unknown = Look()
	unknown.style = "no such style"
	#expect(try picture(unknown) == usual)
}

@Test func automaticFollowsTheSongAndAPickedColourStays() throws {
	let blue: [SIMD3<Float>] = [[0.1, 0.3, 0.9], [0.1, 0.8, 0.9], [0.4, 0.1, 0.9]]
	#expect(try picture(Look(), colors: blue) != picture(Look()))
	var picked = Look()
	(picked.boxColor, picked.now, picked.past) = (RGB(value: 0x226622), RGB(value: 0xFFFFFF), RGB(value: 0xAAAAAA))
	#expect(try picture(picked, colors: blue) == picture(picked))
}

@MainActor private func light(_ name: String) -> (EdgeLight, LookStore) {
	let looks = LookStore(defaults: scratchSuite(name))
	let light = EdgeLight(player: FakePlayer(), looks: looks)
	light.update(.playing(track, position: 0, readAt: .now))
	return (light, looks)
}

/// Long after every fade.
@MainActor private func ring(_ light: EdgeLight) -> Ring { light.ring(at: CACurrentMediaTime() + 30) }

@MainActor @Test func everyLightSettingReachesTheLight() {
	let (light, looks) = light("lightWiring")
	let start = CACurrentMediaTime()
	var speed: Double { light.motion.speed(at: start + 30) }
	let usual = ring(light)
	#expect(abs(speed - 1 / 2.8) < 1e-9)

	looks.change { $0.motion = .slow }
	#expect(abs(speed - 1.0 / 55) < 1e-9)
	looks.change { $0.motion = .still }
	#expect(speed == 0)
	looks.change { $0.motion = nil }
	#expect(abs(speed - 1 / 2.8) < 1e-9)

	for (name, change) in [
		("thickness", { $0.thickness = 1.5 }), ("glow", { $0.glow = 1.6 }), ("brightness", { $0.brightness = 0.4 }),
		("two", { $0.lightColors = .two }), ("custom", { $0.lightColors = .custom }),
	] as [(String, (inout Look) -> Void)] {
		looks.change { $0 = Look() }
		looks.change(change)
		// the same place on the ring at the same time, so that only the setting differs
		let now = CACurrentMediaTime() + 30
		let changed = light.ring(at: now)
		looks.change { $0 = Look() }
		#expect(changed != light.ring(at: now), "\(name)")
	}
	looks.change {
		$0.lightColors = .custom
		$0.color1 = RGB(value: 0x0000FF)
		$0.color2 = RGB(value: 0x00FF00)
	}
	#expect(light.fade.target == SIMD4(0, 0, 1, 1) && light.secondFade.target == SIMD4(0, 1, 0, 0), "as picked")
	let picked = ring(light)
	#expect(picked.colors.contains([0, 0, 1, 1]) && picked.colors.contains([0, 1, 0, 1]))
	looks.change { $0 = Look() }
	#expect(ring(light).thickness.count == usual.thickness.count && light.secondFade.target == .zero)

	let notched = ScreenShape(width: 1728, height: 1117, notch: 771...956, notchDepth: 32, corner: 10)
	#expect(light.shape(notched) == notched)
	looks.change { $0.notch = false }
	#expect(light.shape(notched).notch == nil && light.shape(notched).notchDepth == 0 && light.shape(notched).corner == 10)

	looks.change { $0.frameRate = 60 }
	#expect(light.frameRate == 60)
	looks.change { $0.light = false }
	#expect(!light.isOn && !light.isDrawn)
}

@MainActor private func stage(_ name: String) -> (StageController, StageWindow, StageView, LookStore) {
	_ = NSApplication.shared
	let looks = LookStore(defaults: scratchSuite(name), output: OutputDevice(id: "speaker", name: "s"))
	let player = FakePlayer()
	let model = StageModel(player: player, lyrics: { _ in [Line(start: 0, end: 60, words: sung)] })
	let light = EdgeLight(player: player, looks: looks)
	let view = StageView(model: model, light: light)
	let window = StageWindow(stage: view, frame: NSRect(x: 0, y: 0, width: 1280, height: 800))
	view.layoutSubtreeIfNeeded()
	model.isShown = true
	return (StageController(model: model, light: light), window, view, looks)
}

@MainActor private func wait(until done: () -> Bool) async {
	for _ in 0..<1500 where !done() { try? await Task.sleep(for: .milliseconds(10)) }
}

@MainActor private func press(_ window: NSWindow, _ code: UInt16, modifiers: NSEvent.ModifierFlags = []) {
	window.sendEvent(
		NSEvent.keyEvent(
			with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber, context: nil,
			characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!)
}

@MainActor @Test(.timeLimit(.minutes(1))) func theArrowKeysMoveTheWords() async throws {
	let (_, window, view, looks) = stage("arrows")
	view.model.update(.paused(track, at: 0.2))
	view.model.enter()
	await wait { view.model.lyrics != .loading }
	view.render()
	func words() async -> [String] {
		guard let shown = view.lyrics.view else { return [] }
		await Task.yield()
		for _ in 0..<2000 {
			shown.tick(at: CACurrentMediaTime())
			if let drawn = shown.drawn { return drawn.filter { $0.role == .word }.map(\.text) }
			try? await Task.sleep(for: .milliseconds(1))
		}
		return []
	}
	shown(view)
	#expect(await words() == ["keep"])
	for _ in 0..<10 { press(window, 124) }
	view.render()
	#expect(looks.look.songOffsets.values.first == 10 && view.model.lyricOffset == 1)
	#expect(view.hint.stringValue == "가사 1.0초 빠르게")
	#expect(await words() == ["keep", "your"])
	press(window, 123, modifiers: .shift)
	view.render()
	#expect(looks.look.outputOffsets == ["speaker": -1] && view.model.lyricOffset == 0.9)
	#expect(view.hint.stringValue == "모든 곡 가사 0.1초 늦게")
}

/// A view that is not on a display has to be given its size once.
@MainActor private func shown(_ view: StageView) {
	if let lyrics = view.lyrics.view { lyrics.setFrameSize(lyrics.frame.size) }
}

@MainActor @Test(.timeLimit(.minutes(1))) func theLyricViewTakesTheLookAsItChanges() async {
	let (_, _, view, looks) = stage("playing")
	view.model.update(.paused(track, at: 2.5))
	view.model.enter()
	await wait { view.model.lyrics != .loading && view.model.screen == .lyrics }
	view.render()
	#expect(view.lyrics.view?.kind == .stack && view.lyrics.view?.look == Look())
	looks.change {
		$0.style = "bent"
		$0.shape = .cloud
	}
	view.render()
	#expect(view.lyrics.view?.kind == .bent && view.lyrics.view?.look.shape == .cloud)
	// the words are on another display only
	view.isWordless = true
	#expect(view.lyrics.isHidden)
	view.isWordless = false
	#expect(!view.lyrics.isHidden)
}

@MainActor @Test func escClosesThePanelBeforeItLeavesTheStage() {
	let (_, window, view, _) = stage("escape")
	view.model.update(.playing(track, position: 0, readAt: .now))
	var open = true
	window.closePanel = {
		defer { open = false }
		return open
	}
	press(window, 53)
	#expect(!open && view.model.screen.isStage)
	press(window, 53)
	#expect(view.model.screen == .start)
}

@MainActor @Test func theSettingsAndStyleButtonsAskForThePanel() {
	let (_, window, view, _) = stage("buttons")
	view.model.update(.playing(track, position: 0, readAt: .now))
	view.render()
	var asked: [LookSection?] = []
	view.showPanel = { asked.append($0) }
	view.buttons[.style]!.performClick(nil)
	view.buttons[.settings]!.performClick(nil)
	let comma = NSEvent.keyEvent(
		with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber, context: nil,
		characters: ",", charactersIgnoringModifiers: ",", isARepeat: false, keyCode: 43)!
	#expect(window.performKeyEquivalent(with: comma))
	#expect(asked == [.words, nil, nil])
}

@MainActor @Test func theWordsAloneDrawOnAnotherDisplay() async {
	let (_, _, view, looks) = stage("words")
	view.model.update(.paused(track, at: 2.5))
	view.model.enter()
	await wait { view.model.lyrics != .loading && view.model.screen == .lyrics }
	let words = WordsView(model: view.model, looks: looks)
	words.frame = NSRect(x: 0, y: 0, width: 1280, height: 800)
	words.layoutSubtreeIfNeeded()
	words.render()
	#expect(!words.lyrics.isHidden && words.lyrics.view != nil)
	view.model.leave()
	words.render()
	#expect(words.lyrics.isHidden)
}

/// A long word cannot grow in a room it already fills, so the room grows with the size.
@MainActor @Test(.timeLimit(.minutes(1))) func aLargerSizeEnlargesLongWordsOnTheStage() async throws {
	let (_, _, view, looks) = stage("larger")
	view.model.update(.paused(track, at: 2.5))
	view.model.enter()
	await wait { view.model.lyrics != .loading }
	func height() async -> CGFloat {
		view.render()
		shown(view)
		guard let lyrics = view.lyrics.view else { return 0 }
		await Task.yield()
		for _ in 0..<2000 {
			lyrics.tick(at: CACurrentMediaTime())
			if let drawn = lyrics.drawn {
				return CGFloat(drawn.filter { $0.role == .word }.map(\.height).max() ?? 0) * (looks.look.size ?? 1)
			}
			try? await Task.sleep(for: .milliseconds(1))
		}
		return 0
	}
	let usual = await height()
	looks.change { $0.size = 1.4 }
	let larger = await height()
	#expect(usual > 0 && larger > usual * 1.2, "\(usual) \(larger)")
}
