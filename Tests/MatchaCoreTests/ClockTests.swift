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

@Test func theDisplayStaysOnForTheClockAndForASongOnTheStage() {
	var state = StageState()
	#expect(!state.isWatched)
	state.toggleClock()
	#expect(state.isWatched, "without music too")
	state.update(.paused(song("A"), at: 1))
	#expect(state.isWatched)
	state.leave()
	#expect(!state.isWatched, "a paused stage lets the display sleep")
	state.update(playing("A"))
	#expect(state.isWatched)
	state.leave()
	#expect(!state.isWatched)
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
	#expect(time("en_US") == "9:41")
	#expect(time("ko_KR") == "9:41")
	#expect(time("en_GB") == "21:41")
	// five past midnight, nine and noon
	let midnight = evening - 21 * 3600 - 36 * 60
	func times(_ locale: String) -> [String] {
		[0, 9, 12].map { clockTime(midnight + $0 * 3600, locale: Locale(identifier: locale), timeZone: seoul) }
	}
	#expect(times("ko_KR") == ["12:05", "9:05", "12:05"])
	#expect(times("en_GB") == ["00:05", "09:05", "12:05"])
	// the 24-hour switch of the system settings
	var components = Locale.Components(identifier: "ko_KR")
	components.hourCycle = .zeroToTwentyThree
	#expect(clockTime(evening, locale: Locale(components: components), timeZone: seoul) == "21:41")
	#expect(clockTime(evening, locale: Locale(identifier: "en_GB"), timeZone: TimeZone(identifier: "UTC")!) == "12:41")
	#expect(clockDay(evening, timeZone: seoul) == "12월 31일 목요일")
}

private func word(_ start: Double, _ end: Double) -> Word { Word(text: "la", start: start, end: end) }

@Test func dustComesOnlyInLongBreaks() {
	// an intro of 8 s, a rest of 4 s, a break of 10 s and an outro
	let words = [word(8, 10), word(14, 20), word(30, 31)]
	func span(_ time: Double) -> ClosedRange<Double>? { dustSpan(words, at: time, duration: 60) }
	#expect(span(1) == 0.6...7.4)
	#expect(span(9) == nil && span(12) == nil && span(30.5) == nil)
	#expect(span(20) == 21.8...29.4 && span(29.9) == 21.8...29.4)
	let outro = span(40)
	#expect(abs((outro?.lowerBound ?? 0) - 32.8) < 1e-9 && outro?.upperBound == 59.4, "what follows the last word ends with the song")
	#expect(span(61) == nil)
	#expect(dustSpan([], at: 5, duration: 60) == nil, "no timed words, no breaks")
}

@Test func theDustGoesAndComesBackSmoothly() {
	let span = 21.8...29.4
	#expect(dustAt(20, in: span) == 0 && dustAt(21.8, in: span) == 0 && dustAt(29.4, in: span) == 0 && dustAt(29.9, in: span) == 0)
	#expect(dustAt(24, in: span) == 1)
	var last = 0.0
	for step in 0...900 {
		let amount = dustAt(21 + Double(step) / 100, in: span)
		#expect(amount >= 0 && amount <= 1 && abs(amount - last) < 0.02)
		last = amount
	}
	// too short to get all the way apart, and still whole at both ends
	let short = 0.0...2.6
	#expect(dustAt(1.5, in: short) < 1 && dustAt(2.6, in: short) == 0)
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
	#expect(layout.date.maxY < layout.clock.minY && layout.clock.maxY < layout.lyrics.minY && layout.cover.isNull)
}
