import Foundation
import MatchaCore
import Testing

// Fixtures/lyrics.json holds what the web demo answers: node scripts/fixtures.mjs <demo>

private struct Timed: Decodable {
	let text: String
	let start, end: Double
	var word: Word { Word(text: text, start: start, end: end) }
}
private struct Sung: Decodable {
	let start, end: Double
	let words: [Timed]
	var line: Line { Line(start: start, end: end, words: words.map(\.word)) }
}
private struct Fixtures: Decodable {
	struct Parsed: Decodable {
		let input: String
		let lines: [Sung]?
	}
	struct Pick: Decodable {
		struct Song: Decodable {
			let title, artist: String
			let duration: Double
		}
		let song: Song
		let records: [LyricsRecord]
		let id: Int?
	}
	struct Words: Decodable {
		let lines: [Sung]
		let words: [Timed]
	}
	struct Timeline: Decodable {
		struct At: Decodable {
			let t: Double
			let index: Int
			let quiet: Bool
			let floor: Int
			let pace: Double
		}
		let words: [Timed]
		let at: [At]
	}
	struct Round: Decodable {
		let words: [Timed]
		let genre: String
		let value: Double
	}
	struct Held: Decodable {
		let shown: Double?
		let t, out: Double
	}
	struct Icon: Decodable {
		let text: String
		let symbol: String?
		init(from decoder: any Decoder) throws {
			var pair = try decoder.unkeyedContainer()
			text = try pair.decode(String.self)
			symbol = try pair.decodeIfPresent(String.self)
		}
	}
	let lrc, lyricsfile: [Parsed]
	let pick: [Pick]
	let words: [Words]
	let timelines: [Timeline]
	let round: [Round]
	let held: [Held]
	let icons: [Icon]
}

private let fixtures = try! JSONDecoder().decode(
	Fixtures.self, from: Data(contentsOf: Bundle.module.url(forResource: "lyrics", withExtension: "json", subdirectory: "Fixtures")!))

private func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) <= 0.001 }

private func same(_ got: [Word], _ want: [Word]) -> Bool {
	got.count == want.count
		// by code units: == would let a differently composed text pass
		&& zip(got, want).allSatisfy { $0.text.utf16.elementsEqual($1.text.utf16) && close($0.start, $1.start) && close($0.end, $1.end) }
}

private func same(_ got: [Line], _ want: [Line]) -> Bool {
	got.count == want.count
		&& zip(got, want).allSatisfy { close($0.start, $1.start) && close($0.end, $1.end) && same($0.words, $1.words) }
}

@Test func lrcMatchesTheDemo() {
	for item in fixtures.lrc {
		let got = parseLrc(item.input)
		#expect(same(got, item.lines!.map(\.line)), "\(item.input.debugDescription): \(got)")
	}
}

@Test func lyricsfileMatchesTheDemo() {
	for item in fixtures.lyricsfile {
		let got = try? parseLyricsfile(item.input)
		guard let want = item.lines else {
			#expect(got == nil, "\(item.input.debugDescription) should throw, got \(got ?? [])")
			continue
		}
		#expect(got.map { same($0, want.map(\.line)) } == true, "\(item.input.debugDescription): \(String(describing: got))")
	}
}

@Test func pickingMatchesTheDemo() {
	for item in fixtures.pick {
		let track = Track(id: "", title: item.song.title, artist: item.song.artist, album: "", genre: "", duration: item.song.duration)
		#expect(pickRecord(item.records, for: track)?.id == item.id, "\(item.song) \(item.records)")
	}
}

@Test func sungWordsMatchTheDemo() {
	for item in fixtures.words {
		let got = sungWords(item.lines.map(\.line))
		let want = item.words.map(\.word)
		#expect(same(got, want), "got \(got.map(\.text)) want \(want.map(\.text))")
	}
}

@Test func timelineMatchesTheDemo() {
	for item in fixtures.timelines {
		let words = item.words.map(\.word)
		for at in item.at {
			let index = wordIndex(words, at: at.t)
			#expect(index ?? -1 == at.index, "at \(at.t)")
			#expect(quietAt(words, index, at: at.t) == at.quiet, "quiet at \(at.t)")
			#expect(floorAt(words, at: at.t) == at.floor, "floor at \(at.t)")
			#expect(close(paceAt(words, at: at.t), at.pace), "pace at \(at.t)")
		}
	}
	for item in fixtures.held { #expect(heldAt(item.shown, item.t) == item.out, "\(item.t)") }
}

@Test func roundnessMatchesTheDemo() {
	for item in fixtures.round {
		let got = roundnessOf(item.words.map(\.word), genre: item.genre)
		#expect(close(got, item.value), "\(item.genre) \(item.words.first?.text ?? ""): \(got) want \(item.value)")
	}
	#expect(roundnessOf([]) == 0)
}

@Test func iconsMatchTheDemo() {
	for item in fixtures.icons { #expect(iconFor(item.text) == item.symbol, "\(item.text)") }
}
