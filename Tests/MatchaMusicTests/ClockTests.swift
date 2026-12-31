import AppKit
import MatchaCore
import Testing

@testable import MatchaMusic

private let track = DemoPlayer.songs[0].track

/// A stage on the first demo song, which sings until 18 s and again from 29 s, in a window that is
/// never put on a display.
@MainActor private func stage(at position: Double) async throws -> (StageWindow, StageView, StageModel) {
	_ = NSApplication.shared
	let player = FakePlayer(covers: [track.id: try #require(DemoPlayer.cover(of: DemoPlayer.songs[0]))])
	let model = StageModel(player: player, lyrics: { DemoPlayer.lines(for: $0) })
	let name = "MatchaMusicTests.clock"
	let defaults = try #require(UserDefaults(suiteName: name))
	defaults.removePersistentDomain(forName: name)
	let view = StageView(model: model, light: EdgeLight(player: player, defaults: defaults))
	view.reduceMotion = false
	let window = StageWindow(stage: view, frame: NSRect(x: 0, y: 0, width: 960, height: 600))
	view.layoutSubtreeIfNeeded()
	model.isShown = true
	model.update(.playing(track, position: position, readAt: .now))
	for _ in 0..<1000 where model.cover == nil || model.lyrics == .loading { try? await Task.sleep(for: .milliseconds(10)) }
	// the wait does not count as song time
	model.update(.playing(track, position: position, readAt: .now))
	view.render()
	return (window, view, model)
}

@MainActor private func press(_ window: NSWindow, _ code: UInt16, _ characters: String) {
	window.sendEvent(
		NSEvent.keyEvent(
			with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
			characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!)
}

@MainActor @Test(.timeLimit(.minutes(1))) func theWordsGoOnIntoTheClockAndBack() async throws {
	let (window, view, model) = try await stage(at: 10)
	let words = try #require(view.lyrics.view)
	words.tick(at: CACurrentMediaTime())
	let onStage = words.area
	// the Korean layout types a Hangul letter for C
	press(window, 8, "ㅊ")
	view.render()
	#expect(model.screen == .clock && view.clock.alphaValue == 1 && view.clock.isRunning)
	#expect(view.lyrics.view === words && !view.lyrics.isHidden && words.area != onStage)
	#expect(abs(words.area.midX - 0.8) < 0.001, "in the middle of a 16:10 window")
	// nothing blinks away: the first frame at the new place has every word
	await Task.yield()
	words.tick(at: CACurrentMediaTime())
	#expect(words.drawn?.isEmpty == false)
	// only the clock at first, and the buttons with the mouse
	#expect(view.isResting && view.buttons[.clock]!.alphaValue == 0)
	view.wake()
	#expect(view.buttons[.clock]!.alphaValue == 1 && !view.buttons[.clock]!.isHidden)

	press(window, 53, "\u{1B}")
	view.render()
	#expect(model.screen == .lyrics && view.lyrics.view === words && words.area == onStage)
	#expect(view.clock.alphaValue == 0 && !view.clock.isRunning && !view.isResting)

	view.buttons[.clock]!.performClick(nil)
	view.render()
	model.update(.stopped)
	view.render()
	#expect(model.screen == .clock && view.lyrics.isHidden && view.clock.isRunning, "no song: the clock and no words")
	view.buttons[.clock]!.performClick(nil)
	view.render()
	#expect(model.screen == .start)
}

@MainActor @Test(.timeLimit(.minutes(1))) func theCoverIsDustOnlyInABreakAndAPauseOrASeekKeepsItRight() async throws {
	let (_, view, model) = try await stage(at: 10)
	#expect(model.screen == .lyrics && view.dust.isHidden && view.dust.amount == 0 && view.art.dissolved == 0)

	model.update(.playing(track, position: 24, readAt: .now))
	view.render()
	#expect(model.screen == .art && !view.dust.isHidden && view.dust.amount == 1 && view.art.dissolved == 1)
	await Task.yield()

	model.update(.paused(track, at: 24))
	view.render()
	#expect(view.dust.amount == 1 && !view.dust.isAwake && view.dust.sleepsFor == nil, "a pause holds the dust")
	#expect(view.dust.alphaValue == 0.6)

	model.update(.paused(track, at: 10))
	view.render()
	#expect(view.dust.isHidden && view.art.dissolved == 0, "a seek out of the break gives the cover back")

	// the cover has just taken the stage and the dust is not due: nothing is drawn until then
	model.update(.playing(track, position: 19.25, readAt: .now))
	view.render()
	let wait = try #require(view.dust.sleepsFor)
	#expect(view.dust.isHidden && !view.dust.isAwake && wait > 0.1 && wait < 0.5)

	model.update(.playing(track, position: 24, readAt: .now))
	view.reduceMotion = true
	#expect(view.dust.isHidden && view.art.dissolved == 0, "not with reduce motion")
	view.reduceMotion = false
	#expect(view.dust.amount == 1)
	model.toggleClock()
	view.render()
	#expect(view.dust.isHidden && view.art.dissolved == 0, "the clock has no cover")
}

@MainActor @Test func theDigitsChangeWithTheMinute() {
	let clock = ClockView()
	var now = Date(timeIntervalSince1970: 1_798_720_860)
	clock.now = { now }
	clock.locale = Locale(identifier: "en_GB")
	clock.timeZone = TimeZone(identifier: "Asia/Seoul")!
	clock.isRunning = true
	#expect(clock.time == "21:41" && clock.progress == 1, "it appears as it is")
	now += 60
	clock.tick()
	#expect(clock.old == "21:41" && clock.time == "21:42" && clock.progress == 0)
	#expect(clock.accessibilityLabel() == "12월 31일 목요일 21:42")
	clock.isRunning = false
	#expect(clock.progress == 1)
	// out of sight it does not follow, and is right when it comes back
	now += 3600
	clock.tick()
	#expect(clock.time == "21:42")
	clock.isRunning = true
	#expect(clock.time == "22:42" && clock.progress == 1)
	// the zone is changed
	clock.timeZone = TimeZone(identifier: "UTC")!
	NotificationCenter.default.post(name: .NSSystemTimeZoneDidChange, object: nil)
	#expect(clock.time == "13:42")
	clock.isRunning = false
}
