import CoreGraphics
import Testing

@testable import MatchaCore

private let widescreen = CGRect(x: 0.69, y: 0.24, width: 0.93, height: 0.69)
private let areas = [
	widescreen,
	CGRect(x: 0.03, y: 0.5, width: 0.5, height: 0.4),  // a tall screen
	CGRect(x: 0.9, y: 0.3, width: 1.4, height: 0.25),  // a low strip
]

private func stage(_ area: CGRect = widescreen) -> Stage {
	Stage(area: area, seed: 42) { Float($0.count) * 0.6 }
}

private let flat: @Sendable ([Word], Stage) -> any LyricStyle = { Stack($0, on: $1) }
private let bent: @Sendable ([Word], Stage) -> any LyricStyle = { BentStack($0, on: $1) }
private let styles = [flat, bent]

/// Words from (text, seconds sung, seconds of rest before it).
private func song(_ parts: [(String, Double, Double)]) -> [Word] {
	var time = 0.0
	return parts.map { text, length, rest in
		time += rest
		defer { time += length }
		return Word(text: text, start: time, end: time + length)
	}
}

private let madeUp = song([
	("I", 0.14, 0.4), ("keep", 0.34, 0), ("your", 0.22, 0), ("light,", 0.62, 0), ("and", 0.05, 0), ("the", 0.05, 0),
	("midnight", 1.2, 0), ("너의", 0.4, 0.3), ("목소리가", 0.75, 0), ("밤을", 0.33, 0), ("또", 0.12, 0), ("물들여", 1.1, 0),
	("君の", 0.28, 0), ("声が", 0.55, 0), ("Again", 0.4, 7), ("we", 0.3, 0), ("dance", 0.7, 0), ("home", 0.05, 0),
])

private struct Dice: RandomNumberGenerator {
	var state: UInt64
	mutating func next() -> UInt64 {
		state &+= 0x9E37_79B9_7F4A_7C15
		var x = state
		x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
		x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
		return x ^ (x >> 31)
	}
}

private func randomSong(_ seed: UInt64) -> [Word] {
	var dice = Dice(state: seed)
	let pool = ["a", "so", "love", "rain", "everything", "바람", "지나간다", "ゆめ", "ひかりの", String(repeating: "w", count: 60)]
	return song(
		(0..<40).map { _ in
			let rest = Int.random(in: 0..<12, using: &dice) == 0 ? Double.random(in: 5.5...8, using: &dice) : 0
			let length = [0.05, 0.12, 0.3, 0.6, 1.2].randomElement(using: &dice)!
			return (pool.randomElement(using: &dice)!, length, rest)
		})
}

private let songs = [madeUp, randomSong(1), randomSong(2), randomSong(3)]

/// Every 1/120 s of a song, and both sides of each moment where something starts or ends.
private func times(of words: [Word]) -> [Double] {
	let last = words.last?.end ?? 0
	var times = stride(from: -0.5, through: last + 2, by: 1 / 120).map { $0 }
	for word in words {
		for edge in [word.start, word.start + 0.15, word.start + 0.2, word.start - 1.2, word.end + 0.9, word.end + 1.2] {
			times += [edge - 1e-7, edge + 1e-7]
		}
	}
	return times.sorted()
}

/// The moments between two words when everything has landed.
private func settledTimes(of words: [Word]) -> [Double] {
	words.indices.compactMap { i in
		let time = words[i].start + 0.25
		return i + 1 == words.count || words[i + 1].start > time ? time : nil
	}
}

private func key(_ placed: Placed) -> String { "\(placed.id)\(placed.role)" }

@Test func nothingMovesBetweenWords() {
	// slow enough for every step to end before the next word
	let words = madeUp.filter { $0.end - $0.start > 0.2 }
	for style in styles.map({ $0(words, stage()) }) {
		for (i, word) in words.enumerated() {
			let next = i + 1 < words.count ? words[i + 1].start : word.end + 1
			let until = min(next, word.end + fadeAfter) - 1e-6
			let landed = style.layout(at: word.start + 0.2)
			#expect(!landed.isEmpty)
			for time in stride(from: word.start + 0.2, to: until, by: 0.05) {
				#expect(style.layout(at: time) == landed, "word \(i) at \(time)")
			}
		}
	}
}

@Test func seekingInAnyOrderGivesTheSameLayout() {
	for make in styles {
		let played = make(madeUp, stage())
		let forward = times(of: madeUp).map { ($0, played.layout(at: $0)) }
		let sought = make(madeUp, stage())
		var dice = Dice(state: 9)
		for (time, layout) in forward.shuffled(using: &dice) {
			#expect(sought.layout(at: time) == layout)
		}
	}
}

@Test(arguments: [0, 1]) func nothingJumps(_ index: Int) {
	// the steepest each ease gets, per second
	let slope: Float = [20, 12][index]
	for words in songs {
		let style = styles[index](words, stage())
		var before: [String: Placed] = [:]
		var last = -0.5
		for time in times(of: words) {
			let step = Float(time - last)
			let now = Dictionary(uniqueKeysWithValues: style.layout(at: time).map { (key($0), $0) })
			let fade = step / 0.06 + 1e-4
			for (name, placed) in now {
				guard let old = before[name] else {
					#expect(placed.opacity <= fade, "popped in at \(time)")
					continue
				}
				let move = slope * step * Float(widescreen.width) + 1e-4
				#expect(abs(placed.center.x - old.center.x) <= move, "x at \(time)")
				#expect(abs(placed.center.y - old.center.y) <= move, "y at \(time)")
				#expect(abs(placed.height - old.height) <= move, "height at \(time)")
				#expect(abs(placed.opacity - old.opacity) <= fade, "opacity at \(time)")
				#expect(abs(placed.box - old.box) <= fade, "box at \(time)")
				#expect(abs(placed.current - old.current) <= fade, "colour at \(time)")
			}
			for (name, old) in before where now[name] == nil {
				#expect(old.opacity <= fade, "popped out at \(time)")
			}
			before = now
			last = time
		}
	}
}

private func isHangul(_ text: String) -> Bool { text.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) } }

/// The box of `shape` around a word of this made-up face: an h is 0.73 em, Hangul stands higher than it
/// and hardly goes below the line, and a few Latin letters reach far under it.
private func reach(_ shape: BoxShape, roundness: CGFloat) -> @Sendable (String) -> Reach {
	{ text in
		let (em, ascender): (CGFloat, CGFloat) = (1, 0.73)
		let ink: ClosedRange<CGFloat> =
			isHangul(text) ? -0.09...0.86 : text.contains(where: "gjpqy,".contains) ? -0.22...0.77 : -0.01...0.77
		let box = shape.rect(advance: CGFloat(text.count) * 0.6 * ascender, ink: ink, em: em, roundness: roundness)
		return Reach(
			side: Float(-box.minX / ascender), above: Float(box.maxY / ascender) - 0.5, below: 0.5 - Float(box.minY / ascender),
			under: Float(-ink.lowerBound / ascender))
	}
}

private let plainSongs = [
	song(["so", "it", "is", "love"].map { ($0, 0.4, 0) }), song(["we", "never", "knew", "everything"].map { ($0, 0.4, 0) }),
	song(["너의", "목소리가", "밤하늘을", "물들이는데"].map { ($0, 0.4, 0) }),
	song([("go", 1.2, 0), ("stay", 1.2, 0), ("그", 1.2, 0), ("밤", 1.2, 0)]),
]

/// Every 1/30 s of a song and each moment a word has landed.
private func glances(at words: [Word]) -> [Double] {
	Array(stride(from: 0, through: (words.last?.end ?? 0) + 2, by: 1 / 30)) + settledTimes(of: words)
}

@Test(arguments: areas, BoxShape.allCases) func everythingStaysInsideTheArea(_ area: CGRect, _ shape: BoxShape) {
	let reach = reach(shape, roundness: 1)
	// a larger size is set up in a smaller area and zoomed back to this one
	for size: CGFloat in [1, 1.4] {
		let inner = area.insetBy(dx: area.width * (1 - 1 / size) / 2, dy: area.height * (1 - 1 / size) / 2)
		let measure = Stage(area: inner, seed: 42, size: Float(size), width: stage().width, reach: reach)
		for words in songs + plainSongs {
			for style in styles.map({ $0(words, measure) }) {
				for time in glances(at: words) {
					for placed in style.layout(at: time) {
						let h = placed.height
						let half = h * (placed.role == .icon ? 1 : measure.width(placed.text)) / 2
						let values = [placed.center.x, placed.center.y, h, placed.opacity, placed.box, placed.current]
						let finite = values.allSatisfy { $0.isFinite }
						#expect(finite, "not a number at \(time)")
						#expect(placed.center.x - half >= Float(inner.minX) - 1e-4, "\(placed.text) left at \(time)")
						#expect(placed.center.x + half <= Float(inner.maxX) + 1e-4, "\(placed.text) right at \(time)")
						#expect(placed.center.y - h / 2 >= Float(inner.minY) - 1e-4, "\(placed.text) top at \(time)")
						#expect(placed.center.y + h * 0.7 <= Float(inner.maxY) + 1e-4, "\(placed.text) bottom at \(time)")
						// the sung word's; the one before fades out in 80 ms on its way up
						guard placed.role == .word, placed.box == 1 else { continue }
						let box = reach(placed.text)
						let side = half + box.side * h
						#expect(placed.center.x - side >= Float(inner.minX) - 1e-4, "box of \(placed.text) left at \(time) x\(size)")
						#expect(placed.center.x + side <= Float(inner.maxX) + 1e-4, "box of \(placed.text) right at \(time) x\(size)")
						#expect(placed.center.y - box.above * h >= Float(inner.minY) - 1e-4, "box of \(placed.text) top at \(time) x\(size)")
						#expect(placed.center.y + box.below * h <= Float(inner.maxY) + 1e-4, "box of \(placed.text) bottom at \(time) x\(size)")
					}
				}
			}
		}
	}
}

@Test(arguments: areas, BoxShape.allCases) func theSungBoxLeavesTheRowAboveAlone(_ area: CGRect, _ shape: BoxShape) {
	let reach = reach(shape, roundness: 1)
	let measure = Stage(area: area, seed: 42, width: stage().width, reach: reach)
	for words in songs + plainSongs {
		for style in styles.map({ $0(words, measure) }) {
			for time in settledTimes(of: words) {
				let rows = style.layout(at: time).filter { $0.role == .word && $0.opacity == 1 }
				guard let sung = rows.last, sung.box == 1, let above = rows.dropLast().last else { continue }
				let top = sung.center.y - reach(sung.text).above * sung.height
				// under the letters of the row above, descenders and all
				#expect(top >= above.center.y + (0.5 + reach(above.text).under) * above.height - 1e-4, "\(sung.text) at \(time)")
			}
		}
	}
}

/// Otherwise a long word that its box holds small jumps up in size once it is sung.
@Test(arguments: areas, BoxShape.allCases) func aStackedWordStaysAsSmallAsItsBoxMadeIt(_ area: CGRect, _ shape: BoxShape) {
	let reach = reach(shape, roundness: 1)
	let measure = Stage(area: area, seed: 42, width: stage().width, reach: reach)
	for words in songs + plainSongs {
		let style = Stack(words, on: measure)
		for time in settledTimes(of: words) {
			for word in style.layout(at: time) where word.role == .word {
				let wide = (measure.width(word.text) + 2 * reach(word.text).side) * word.height
				#expect(wide <= Float(area.width) + 1e-4, "\(word.text) at \(time)")
			}
		}
	}
}

@Test(arguments: areas) func thePlainBoxShrinksNothing(_ area: CGRect) {
	for words in songs + plainSongs {
		for make in styles {
			let bare = make(words, stage(area))
			let boxed = make(words, Stage(area: area, seed: 42, width: stage().width, reach: reach(.plain, roundness: 1)))
			for time in settledTimes(of: words) {
				for (now, then) in zip(boxed.layout(at: time), bare.layout(at: time)) {
					// only a word that fills the area from side to side has to give up the width of its box
					#expect(now.height >= (area == widescreen ? 0.95 : 0.9) * then.height, "\(now.text) at \(time)")
				}
			}
		}
	}
}

@Test(arguments: areas) func landedRowsDoNotOverlap(_ area: CGRect) {
	for words in songs {
		for style in styles.map({ $0(words, stage(area)) }) {
			for time in settledTimes(of: words) {
				let rows = style.layout(at: time).filter { $0.role == .word && $0.opacity == 1 }
				for (upper, lower) in zip(rows, rows.dropFirst()) {
					// 0.2 of the height under the baseline for descenders and the box
					#expect(upper.center.y + upper.height * 0.7 <= lower.center.y - lower.height / 2 + 1e-5, "at \(time)")
				}
			}
		}
	}
}

@Test func theStageEmptiesOnlyAtABreak() {
	let words = song([("하나", 0.4, 1), ("둘", 0.4, 4.9), ("셋", 0.4, 6), ("넷", 0.4, 0)])
	for style in styles.map({ $0(words, stage()) }) {
		#expect(style.layout(at: words[0].start - 0.01).isEmpty)
		#expect(style.layout(at: words[1].start + 0.3).map(\.id) == [0, 1])
		#expect(style.layout(at: words[2].start - 1).isEmpty)
		let first = style.layout(at: words[2].start + 0.3)
		#expect(first.map(\.id) == [2])
		#expect(abs(first[0].center.y - Float(widescreen.midY)) < 0.03, "alone in the middle")
		#expect(style.layout(at: words[2].start + 0.02)[0].center == first[0].center, "the first word does not travel")
		#expect(style.layout(at: words[3].end + 2).isEmpty)
	}
}

/// The stage hides the words when the cover takes their place: they have faded out by then, not only begun.
@Test func theWordsHaveFadedByTheTimeTheyAreHidden() {
	let words = song([("one", 0.5, 0), ("two", 0.5, 0), ("three", 0.5, 7), ("four", 0.5, 0)])
	let sky: @Sendable ([Word], Stage) -> any LyricStyle = { Constellation($0, on: $1) }
	for (index, style) in (styles + [sky]).map({ $0(words, stage()) }).enumerated() {
		// before a break, and at the end
		for last in [1, 3] {
			let hidden = words[last].end + quietDelay
			#expect(!artAt(words, at: hidden - 1e-3).art && artAt(words, at: hidden).art, "hidden from \(hidden)")
			let strongest = { (time: Double) in style.layout(at: time).map(\.opacity).max() ?? 0 }
			#expect(strongest(hidden - 0.35) > 0.95, "style \(index) is whole before its fade")
			#expect(strongest(hidden - 0.15) > 0.2 && strongest(hidden - 0.15) < 0.8, "style \(index) fades")
			#expect(strongest(hidden - 0.01) < 0.1, "style \(index) is gone when hidden")
			#expect(nextMove(words, after: hidden - 0.35).map { abs($0 - (hidden - 0.3)) < 1e-9 } == true, "and wakes for the fade")
		}
	}
}

@Test func onlyTheSungWordKeepsItsBox() {
	let words = song([("one", 0.5, 0), ("two", 0.5, 0), ("three", 0.5, 0)])
	for style in styles.map({ $0(words, stage()) }) {
		let landed = style.layout(at: words[2].start + 0.3)
		#expect(landed.map(\.box) == [0, 0, 1])
		#expect(landed.map(\.current) == [0, 0, 1])
		// the box is gone before the letters have changed colour
		let turning = style.layout(at: words[2].start + 0.1)[1]
		#expect(turning.box == 0)
		#expect(turning.current > 0)
	}
}

@Test func aNewWordRisesInTheStackAndAppearsInPlaceWhenBent() {
	let words = song([("one", 0.5, 0), ("two", 0.5, 0)])
	for (index, style) in styles.map({ $0(words, stage()) }).enumerated() {
		let early = style.layout(at: words[1].start + 0.02)[1]
		let landed = style.layout(at: words[1].start + 0.3)[1]
		if index == 0 {
			#expect(early.center.y > landed.center.y)
			#expect(early.height < landed.height)
		} else {
			#expect(early.center == landed.center)
			#expect(early.height == landed.height)
		}
		#expect(early.opacity < 1)
		#expect(landed.bend == Float(index))
	}
}

@Test func wordsSungLongerAreLarger() {
	let words = song([("aaaa", 0.1, 0), ("bbbb", 0.4, 0), ("cccc", 1.2, 0), ("dddd", 0.4, 0)])
	let heights = Stack(words, on: stage()).layout(at: words[3].start + 0.3).map(\.height)
	#expect(heights[0] < heights[1])
	#expect(heights[1] == heights[3])
	#expect(heights[1] < heights[2])
}

@Test func wordsOfEqualLengthAreAllNormal() {
	let words = song((0..<6).map { _ in ("word", 0.3, 0) })
	let heights = Stack(words, on: stage()).layout(at: words[5].start + 0.3).map(\.height)
	#expect(heights.count == 4)
	#expect(Set(heights).count == 1)
}

@Test func aWordKeepsItsSideAsItRises() {
	let words = song(["ab", "cd", "ef", "gh", "ij"].map { ($0, 0.4, 0) })
	let style = Stack(words, on: stage())
	let xs = (1...4).map { k in style.layout(at: words[k].start + 0.3).first { $0.id == 1 }!.center.x }
	#expect(Set(xs).count == 1)
	#expect(xs[0] != Float(widescreen.midX))
}

@Test func anIconMovesWithItsWord() {
	let words = song([("love", 0.5, 0), ("you", 0.5, 0)])
	for style in styles.map({ $0(words, stage()) }) {
		for time in [0.02, 0.56, 0.9] {
			let placed = style.layout(at: time)
			let icon = placed[1]
			#expect(icon.role == .icon)
			#expect(icon.text == "heart.fill")
			#expect(icon.center.y == placed[0].center.y)
			#expect(icon.height == placed[0].height)
			#expect(icon.opacity == placed[0].opacity)
		}
	}
}

@Test func emptyAndOneWordSongs() {
	for make in styles {
		#expect(make([], stage()).layout(at: 3).isEmpty)
		let one = make(song([("안녕", 0.5, 1)]), stage())
		#expect(one.layout(at: 0).isEmpty)
		#expect(one.layout(at: 1.4).map(\.id) == [0, 0])  // the word and its waving hand
		#expect(one.layout(at: 60).isEmpty)
		#expect(make(madeUp, stage(.zero)).layout(at: 1).isEmpty)
	}
}

@Test func aLateWordCostsNoMoreThanAnEarlyOne() {
	let words = song((0..<1100).map { _ in ("word", 0.3, 0) })
	for style in styles.map({ $0(words, stage()) }) {
		func cost(_ index: Int) -> Duration {
			(0..<5).map { _ in
				ContinuousClock().measure {
					for _ in 0..<500 { _ = style.layout(at: words[index].start + 0.05) }
				}
			}.min()!
		}
		// a walk through the song would make this a hundred times or more
		#expect(cost(1000) < cost(5) * 4)
	}
}
