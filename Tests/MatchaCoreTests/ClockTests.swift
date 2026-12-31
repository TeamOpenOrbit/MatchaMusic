import CoreGraphics
import Foundation
import Testing

@testable import MatchaCore

private func song(_ id: String) -> Track { Track(id: id, title: id, artist: "a", album: "b", genre: "g", duration: 100) }
private func playing(_ id: String) -> Playback { .playing(song(id), position: 0, readAt: .now) }

@Test func theClockStandsOverTheStageAndEscGoesBackToIt() {
	var state = StageState()
	state.update(playing("A"))
	state.toggleClock()
	#expect(state.screen(art: false) == .clock && state.screen(art: true) == .clock && state.isOpen)
	state.leave()
	#expect(state.screen(art: false) == .lyrics, "back to the stage, not out of it")
	state.toggleClock()
	state.toggleClock()
	#expect(state.screen(art: false) == .lyrics, "the button and the key put it away too")
	// from the start screen of a song that was left
	state.leave()
	state.toggleClock()
	state.leave()
	#expect(state.screen(art: false) == .lyrics)
}

@Test func theClockStaysWhateverTheMusicDoes() {
	var state = StageState()
	state.toggleClock()
	for playback in [Playback.stopped, .closed, .denied, playing("A"), .paused(song("A"), at: 1), playing("B")] {
		state.update(playback)
		#expect(state.screen(art: false) == .clock, "\(playback)")
	}
	#expect(state.isOpen, "a new song opens the stage behind the clock, for its words")
	state.update(.stopped)
	state.leave()
	#expect(state.screen(art: false) == .start)
}

@Test func theNextMinuteIsTheNextFullOne() {
	let day = Date(timeIntervalSince1970: 1_798_720_860)  // 2026-12-31 12:41:00 UTC
	#expect(nextMinute(after: day) == day + 60)
	#expect(nextMinute(after: day + 59.9) == day + 60)
	#expect(nextMinute(after: day - 0.1) == day)
}

@Test func theClockReadsAsTheMacIsSet() {
	let evening = Date(timeIntervalSince1970: 1_798_720_860)
	let seoul = TimeZone(identifier: "Asia/Seoul")!
	func time(_ locale: String) -> String { clockTime(evening, locale: Locale(identifier: locale), timeZone: seoul) }
	#expect(time("en_US") == "9:41" && time("ko_KR") == "9:41")
	#expect(time("en_GB") == "21:41")
	// the 24-hour switch of the system settings
	var components = Locale.Components(identifier: "ko_KR")
	components.hourCycle = .zeroToTwentyThree
	#expect(clockTime(evening, locale: Locale(components: components), timeZone: seoul) == "21:41")
	#expect(clockTime(evening, locale: Locale(identifier: "en_GB"), timeZone: TimeZone(identifier: "UTC")!) == "12:41")
	#expect(clockDay(evening, timeZone: seoul) == "12월 31일 목요일")
}

@Test(arguments: [(1728, 1117), (1920, 1080), (2560, 1080), (1080, 1920), (800, 560)]) func nothingOverlapsInTheClockScene(
	width: Int, height: Int
) {
	let size = CGSize(width: width, height: height)
	let layout = StageLayout(.clock, size: size)
	// the widest rows: five playback buttons, six tools
	let play = CGSize(width: layout.playButton, height: layout.playButton)
	let round = CGSize(width: layout.button, height: layout.button)
	let rows = [layout.row([round, round, play, round, round], at: layout.transport!), layout.row(Array(repeating: round, count: 6), at: layout.tools!)]
		.map { $0.reduce(CGRect.null) { $0.union($1) } }
	// the digits are wiped a quarter past their box
	let parts = [layout.date, layout.clock.insetBy(dx: 0, dy: -0.01 * size.height), layout.lyrics] + rows
	for (i, part) in parts.enumerated() {
		#expect(CGRect(origin: .zero, size: size).contains(part), "\(i)")
		for other in parts.dropFirst(i + 1) { #expect(!part.intersects(other), "\(part) \(other)") }
	}
	#expect(abs(layout.date.midY - 0.12 * size.height) < 1 && layout.clock.minY == 0.15 * size.height && layout.cover.isNull)
}
