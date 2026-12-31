import CoreGraphics
import Foundation
import Testing

@testable import MatchaCore

private func track(_ id: String) -> Track {
	Track(id: id, title: id, artist: "a", album: "b", genre: "g", duration: 100)
}

private func playing(_ id: String) -> Playback { .playing(track(id), position: 0, readAt: .now) }

private func screen(_ state: StageState) -> StageScreen { state.screen(art: false) }

@Test func playingOpensTheStageByItself() {
	var state = StageState()
	#expect(screen(state) == .start)
	state.update(playing("A"))
	#expect(screen(state) == .lyrics && state.screen(art: true) == .art && !state.isDimmed)
}

@Test func aStageThatWasLeftStaysLeftUntilAnotherSong() {
	var state = StageState()
	state.update(playing("A"))
	state.leave()
	#expect(screen(state) == .start)
	for again in [playing("A"), .paused(track("A"), at: 1), playing("A")] {
		state.update(again)
		#expect(screen(state) == .start, "\(again)")
	}
	state.update(playing("B"))
	#expect(screen(state) == .lyrics)
}

@Test func theNextSongOpensItEvenWhenChosenWhilePaused() {
	var state = StageState()
	state.update(playing("A"))
	state.leave()
	state.update(.paused(track("B"), at: 0))
	#expect(screen(state) == .start)
	state.update(playing("B"))
	#expect(screen(state) == .lyrics)
}

@Test func aClickOnTheCoverComesBack() {
	var state = StageState()
	state.update(playing("A"))
	state.leave()
	state.enter()
	#expect(screen(state) == .lyrics)
	state.update(playing("A"))
	#expect(screen(state) == .lyrics)
}

@Test func pauseKeepsWhatIsOnScreenAndDimsOnlyTheStage() {
	var state = StageState()
	state.update(.paused(track("A"), at: 3))
	#expect(screen(state) == .start && !state.isDimmed, "a paused song does not open the stage")
	state.update(playing("A"))
	state.update(.paused(track("A"), at: 4))
	#expect(screen(state) == .lyrics && state.isDimmed)
}

@Test func stopAndNoMusicGiveBackTheirScreens() {
	var state = StageState()
	for (playback, expected) in [(Playback.stopped, StageScreen.start), (.closed, .closed), (.denied, .denied)] {
		state.update(playing("A"))
		state.leave()
		state.update(playback)
		#expect(screen(state) == expected && !state.isOpen)
		// what was left is forgotten: the same song opens the stage again
		state.update(playing("A"))
		#expect(screen(state) == .lyrics)
	}
	state.update(.stopped)
	state.enter()
	#expect(screen(state) == .start, "there is nothing to open the stage for")
}

private func word(_ start: Double, _ end: Double) -> Word { Word(text: "la", start: start, end: end) }

@Test func theCoverStandsAloneWithoutWordsAndInLongBreaks() {
	#expect(artAt([], at: 3).art && artAt([], at: 3).next == nil)
	// an intro of 8 s, then a break of 9 s
	let words = [word(8, 9), word(9, 10), word(19, 20)]
	func art(_ time: Double) -> Bool { artAt(words, at: time).art }
	#expect(art(0) && art(7.39))
	#expect(!art(7.4), "it moves 0.6 s before the first word")
	#expect(!art(8.5) && !art(11.1))
	#expect(art(11.3) && art(18.39))
	#expect(!art(18.4))
	#expect(!art(20.5) && art(21.3))
	// a gap of 5 s is no break
	#expect(!artAt([word(1, 2), word(7, 8)], at: 4).art)
	#expect(!artAt([word(5, 6)], at: 1).art)
}

@Test func theNextLayoutChangeIsNeverMissed() {
	let words = [word(8, 9), word(9, 10), word(19, 20), word(21, 22)]
	var time = 0.0
	var shown = artAt(words, at: 0)
	var wakes = 0
	for step in 1...3000 {
		let now = Double(step) / 100
		if artAt(words, at: now).art != shown.art {
			// a change only happens at or after the time announced
			#expect((shown.next ?? .infinity) <= now + 1e-9, "missed at \(now)")
		}
		if let next = shown.next, now >= next {
			(time, shown) = (now, artAt(words, at: now))
			wakes += 1
		}
	}
	#expect(wakes < 10 && time > 0)
}

private let sizes: [CGSize] = [
	CGSize(width: 1728, height: 1117), CGSize(width: 1920, height: 1080), CGSize(width: 3440, height: 1440),
	CGSize(width: 1080, height: 1920), CGSize(width: 800, height: 560),
]

/// Everything a screen puts down, with the widest rows it can have.
private func pieces(_ layout: StageLayout, _ screen: StageScreen) -> [String: CGRect] {
	var found: [String: CGRect] = [:]
	let border = layout.coverBorder
	if !layout.cover.isNull { found["cover"] = layout.cover.insetBy(dx: -border, dy: -border) }
	for (name, rect) in [("lyrics", layout.lyrics), ("mark", layout.mark), ("title", layout.title), ("artist", layout.artist)]
	where !rect.isNull {
		found[name] = rect
	}
	func row(_ name: String, _ widths: [CGFloat], _ height: CGFloat, _ middle: CGPoint?) {
		guard let middle else { return }
		let frames = layout.row(widths.map { CGSize(width: $0, height: height) }, at: middle)
		found[name] = frames.dropFirst().reduce(frames[0]) { $0.union($1) }
	}
	let b = layout.button
	row("transport", [b, b, layout.playButton, b, b], layout.playButton, layout.transport)
	row("tools", [b, b, b], b, layout.tools)
	row("action", [layout.playButton * 3.4], layout.playButton * 0.9, layout.action)
	return found
}

@Test func nothingOverlapsOrLeavesTheWindow() {
	for size in sizes {
		for screen in [StageScreen.closed, .denied, .start, .art, .lyrics] {
			for fills in [false, true] {
				let layout = StageLayout(screen, size: size, fills: fills)
				let found = pieces(layout, screen)
				// the controls sit on the cover where the cover is the panel or the whole stage
				let onCover = (screen == .art && fills) || (screen == .lyrics && size.width >= 1.2 * size.height)
				for (name, rect) in found {
					#expect(CGRect(origin: .zero, size: size).contains(rect), "\(name) of \(screen) at \(size) is at \(rect)")
					for (other, box) in found where other > name {
						if onCover && (name == "cover" || other == "cover") && (other != "lyrics" && name != "lyrics") { continue }
						#expect(!rect.intersects(box), "\(name) and \(other) of \(screen) at \(size), fills \(fills)")
					}
				}
			}
		}
	}
}

@Test func theLayoutsStandWhereTheyShould() {
	let size = CGSize(width: 1920, height: 1080)
	let lyrics = StageLayout(.lyrics, size: size)
	#expect(lyrics.cover == CGRect(x: 96, y: 54, width: 614.4, height: 993.6))
	#expect(abs(lyrics.lyrics.midX / size.width - 0.62) < 0.001)
	let art = StageLayout(.art, size: size)
	#expect(abs(art.cover.width / size.height - 0.545) < 0.001 && abs(art.cover.minY / size.height - 0.14) < 0.001)
	#expect(abs(art.title.midY / size.height - 0.72) < 0.002)
	#expect(StageLayout(.art, size: size, fills: true).cover == CGRect(x: 420, y: 0, width: 1080, height: 1080))
	#expect(StageLayout(.art, size: size, fills: true).title.isNull)
	let start = StageLayout(.start, size: size)
	#expect(abs(start.cover.width / size.height - 0.3) < 0.001 && abs(start.cover.midY / size.height - 0.37) < 0.001)
	let tall = StageLayout(.lyrics, size: CGSize(width: 1080, height: 1920))
	#expect(tall.cover.maxY <= tall.lyrics.minY, "on a display on its side the words go under the cover")
}

// MARK: - the display and the other displays

/// A song on the stage, a paused one, the start screen, and the clock with and without music.
private enum Scene: CaseIterable {
	case playing, paused, start, clock, clockWithMusic

	var state: StageState {
		var state = StageState()
		switch self {
		case .playing: state.update(.playing(track("A"), position: 0, readAt: .now))
		case .paused:
			state.update(.playing(track("A"), position: 0, readAt: .now))
			state.update(.paused(track("A"), at: 1))
		case .start:
			state.update(.playing(track("A"), position: 0, readAt: .now))
			state.leave()
		case .clock:
			state.update(.stopped)
			state.toggleClock()
		case .clockWithMusic:
			state.update(.playing(track("A"), position: 0, readAt: .now))
			state.toggleClock()
		}
		return state
	}
}

private let up = WindowState(isVisible: true)
private let covered = WindowState(isVisible: true, canBeSeen: false)
private let gone: [WindowState] = [
	WindowState(isVisible: false), WindowState(isVisible: true, isMiniaturized: true), WindowState(isVisible: true, isHidden: true),
]

@Test func theDisplayIsHeldForWhatThereIsToSee() {
	func holds(_ scene: Scene, _ window: WindowState, allowed: Bool = true, isLocked: Bool = false) -> Bool {
		scene.state.holdsDisplay(window: window, allowed: allowed, isLocked: isLocked)
	}
	// a song on the stage, however much of the window is covered; the clock only while some of it can be seen
	for (scene, seen, hidden) in [
		(Scene.playing, true, true), (.paused, false, false), (.start, false, false), (.clock, true, false),
		(.clockWithMusic, true, false),
	] {
		#expect(holds(scene, up) == seen, "\(scene)")
		#expect(holds(scene, covered) == hidden, "\(scene) covered or on another Space")
	}
	for scene in Scene.allCases {
		for window in gone { #expect(!holds(scene, window), "\(scene) \(window)") }
		#expect(!holds(scene, up, allowed: false), "\(scene) with the setting off")
		#expect(!holds(scene, up, isLocked: true), "\(scene) behind the lock screen")
	}
}

@Test func theWordsGoToTheChosenDisplays() {
	func displays(
		_ scene: Scene, _ choice: [String]?, window: WindowState = up, connected: [String] = ["main", "side"]
	) -> [String] {
		let found = scene.state.wordDisplays(choice: choice, connected: connected, home: "main", window: window)
		return (found.isOnStage ? ["stage"] : []) + found.others
	}
	#expect(displays(.playing, nil) == ["stage"])
	#expect(displays(.playing, ["main", "side"]) == ["stage", "side"])
	#expect(displays(.playing, ["side"]) == ["side"])
	#expect(displays(.playing, ["unplugged"]) == ["stage"])
	#expect(displays(.playing, ["side"], connected: ["main"]) == ["stage"])
	for scene in [Scene.paused, .clockWithMusic] {
		#expect(displays(scene, ["side"]) == ["side"], "\(scene)")
	}
	for scene in [Scene.start, .clock] {
		#expect(displays(scene, ["main", "side"]) == ["stage"], "\(scene) has no words to show elsewhere")
	}
	for window in gone { #expect(displays(.playing, ["main", "side"], window: window) == ["stage"], "\(window)") }
	#expect(displays(.playing, ["main", "side"], window: covered) == ["stage", "side"])
}
