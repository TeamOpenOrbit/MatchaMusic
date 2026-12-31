import Foundation

public struct Word: Equatable, Sendable {
	public let text: String
	public let start, end: Double

	public init(text: String, start: Double, end: Double) {
		self.text = text
		self.start = start
		self.end = end
	}
}

public struct Line: Equatable, Sendable {
	public let start, end: Double
	public let words: [Word]

	public init(start: Double, end: Double, words: [Word]) {
		self.start = start
		self.end = end
		self.words = words
	}
}

/// One search result from LRCLIB.
public struct LyricsRecord: Decodable, Sendable {
	public let id: Int?
	let trackName, artistName: String?
	let duration: Double?
	let hasWordSync: Bool?
	let syncedLyrics, lyricsfile: String?
}

struct Pattern: Sendable {
	private let regex: NSRegularExpression

	init(_ pattern: String, _ options: NSRegularExpression.Options = []) {
		regex = try! NSRegularExpression(pattern: pattern, options: options)
	}

	private func range(_ text: String) -> NSRange { NSRange(location: 0, length: text.utf16.count) }

	/// The captured groups of every match; group 0 is the whole match.
	func matches(_ text: String) -> [[String?]] {
		regex.matches(in: text, range: range(text)).map { match in
			(0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } }
		}
	}

	func starts(_ text: String) -> [Int] { regex.matches(in: text, range: range(text)).map(\.range.location) }
	func count(_ text: String) -> Int { regex.numberOfMatches(in: text, range: range(text)) }
	func found(in text: String) -> Bool { regex.firstMatch(in: text, range: range(text)) != nil }
	func remove(from text: String) -> String { regex.stringByReplacingMatches(in: text, range: range(text), withTemplate: "") }
}

private let cjk = #"\p{sc=Hangul}\p{sc=Han}\p{sc=Hiragana}\p{sc=Katakana}"#
let oneBeat = Pattern("[\(cjk)]")
let letterOrNumber = Pattern(#"[\p{L}\p{N}]"#)

// lyric files are read by the whitespace rules of the web: U+FEFF is a space, U+0085 is not
private let space = #"\t\n\x0B\f\r\x20\xA0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000\uFEFF"#
private func isSpace(_ scalar: Unicode.Scalar) -> Bool {
	scalar == "\u{FEFF}" || (scalar.properties.isWhitespace && scalar != "\u{85}")
}
private func trimmedEnd(_ text: String) -> String {
	var scalars = Substring(text).unicodeScalars
	while let last = scalars.last, isSpace(last) { scalars.removeLast() }
	return String(Substring(scalars))
}
private func trimmed(_ text: String) -> String {
	String(Substring(trimmedEnd(text).unicodeScalars.drop(while: isSpace)))
}

// MARK: - word times

private let beat = 0.36  // seconds one Korean, Chinese or Japanese character is sung
private let latin = 0.7  // beats of a syllable in the other scripts
private let spelled = Pattern(#"[^\P{L}"# + cjk + #"]+|[0-9]"#)
private let silentE = Pattern("(?<=.)e$")
private let vowels = Pattern("[aeiouyà-ÿ]+")
private let anySpace = Pattern("[\(space)]")
private let spacedWord = Pattern("[^\(space)]+[\(space)]*")
private let unspacedScript = Pattern(#"[\p{sc=Han}\p{sc=Hiragana}\p{sc=Katakana}]"#)

// How long a word takes to sing. Letters mislead: "strengths" is as short as "the".
// lowercased(with: nil) here and below: unlike lowercased(), it gives a last Σ its ς as the web does.
private func beats(of word: String) -> Double {
	let text = word.precomposedStringWithCanonicalMapping.lowercased(with: nil)
	var beats = Double(oneBeat.count(text))
	for run in spelled.matches(text) {
		// a syllable has one group of vowels, and a last e is mostly silent
		let sung = silentE.remove(from: run[0]!)
		let groups = vowels.count(sung)
		beats += latin * Double(groups > 0 ? groups : (sung.utf16.count + 1) / 2)
	}
	return beats == 0 ? latin : beats
}

// A line without word timing: its words share the time it takes to sing, not the time until the next line.
private func estimate(_ text: String, start: Double, limit: Double = .infinity) -> Line {
	let unspaced = !anySpace.found(in: text) && unspacedScript.found(in: text)
	let parts = unspaced ? text.unicodeScalars.map { String($0) } : spacedWord.matches(text).map { $0[0]! }
	let counts = parts.map { beats(of: $0) }
	let total = counts.reduce(0, +)
	let end = min(limit, start + total * beat + 0.2)
	var done = 0.0
	var now: Double { start + ((end - start) * done) / total }
	let words = zip(parts, counts).map { part, count in
		let from = now
		done += count
		return Word(text: part, start: from, end: now)
	}
	return Line(start: start, end: end, words: words)
}

// MARK: - LRC

private let lrcRow = Pattern(
	"^[\(space)]*((?:\\[[0-9]+:[0-9]+(?:\\.[0-9]+)?\\][\(space)]*)*)(.*)\\z", .dotMatchesLineSeparators)
private let stamp = Pattern(#"\[([0-9]+):([0-9.]+)\]"#)
private let wordStamp = Pattern(#"<[0-9]+:[0-9]+(?:\.[0-9]+)?>"#)
private let lineBreaks: Set<Unicode.Scalar> = ["\r", "\n", "\u{2028}", "\u{2029}"]

public func parseLrc(_ text: String) -> [Line] {
	var rows: [(start: Double, text: String)] = []
	for row in text.unicodeScalars.split(omittingEmptySubsequences: false, whereSeparator: lineBreaks.contains) {
		guard let parts = lrcRow.matches(String(row)).first else { continue }
		for found in stamp.matches(parts[1]!) {
			rows.append((Double(found[1]!)! * 60 + Double(found[2]!)!, trimmed(wordStamp.remove(from: parts[2]!))))
		}
	}
	// at one time the first text wins, over a translation or a blank row
	let sorted = rows.enumerated().sorted { a, b in
		(a.element.start, a.element.text.isEmpty ? 1 : 0, a.offset) < (b.element.start, b.element.text.isEmpty ? 1 : 0, b.offset)
	}.map(\.element)
	let kept = sorted.indices.filter { $0 == 0 || sorted[$0].start != sorted[$0 - 1].start }.map { sorted[$0] }
	// blank rows only mark where the line before them ends
	return kept.indices.compactMap { i in
		kept[i].text.isEmpty
			? nil : estimate(kept[i].text, start: kept[i].start, limit: i + 1 < kept.count ? kept[i + 1].start : .infinity)
	}
}

// MARK: - Lyricsfile

public struct LyricsfileError: Error {}

private let field = Pattern(#"^( *)(- )?([A-Za-z0-9_]+):(?: ([^\n\r\u2028\u2029]*))?\z"#)

private func scalar(_ raw: String) throws -> String {
	let quote = raw.unicodeScalars.first
	if quote == "|" || quote == ">" { throw LyricsfileError() }
	if quote != "'" && quote != "\"" { return raw }
	guard raw.unicodeScalars.count >= 2, raw.unicodeScalars.last == quote else { throw LyricsfileError() }
	if quote == "\"" { return try JSONDecoder().decode(String.self, from: Data(raw.utf8)) }
	return String(Substring(raw.unicodeScalars.dropFirst().dropLast())).replacingOccurrences(of: "''", with: "'")
}

private func seconds(_ value: String?) throws -> Double {
	guard let value, !value.isEmpty, value.utf8.allSatisfy({ (48...57).contains($0) }), let ms = Double(value) else {
		throw LyricsfileError()
	}
	return ms / 1000
}

/// Reads only the `lines:` block in the layout LRCLIB writes. Anything else throws.
public func parseLyricsfile(_ yaml: String) throws -> [Line] {
	let rows = yaml.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).map {
		String($0.last == "\r" ? $0.dropLast() : $0)
	}
	guard let from = rows.firstIndex(of: "lines:") else { return [] }
	var lines: [(fields: [String: String], words: [[String: String]])] = []
	for row in rows[(from + 1)...] {
		if trimmed(row).isEmpty { continue }
		if let first = row.unicodeScalars.first, first != " ", first != "-" { break }  // next top-level key
		guard let found = field.matches(trimmedEnd(row)).first else { throw LyricsfileError() }
		let indent = found[1]!.count
		let dash = found[2] != nil
		let key = found[3]!
		if dash && indent == 0 {
			lines.append(([:], []))
		} else if lines.isEmpty {
			if dash || indent == 4 || key != "words" { throw LyricsfileError() }
		} else if dash {
			lines[lines.count - 1].words.append([:])
		}
		if key == "words" { continue }
		let value = try scalar(found[4] ?? "")
		let line = lines.count - 1
		if indent + (dash ? 2 : 0) == 4 {
			if lines[line].words.isEmpty { throw LyricsfileError() }
			lines[line].words[lines[line].words.count - 1][key] = value
		} else {
			lines[line].fields[key] = value
		}
	}
	// a second text at the same time is a translation
	var previous: String?
	let kept = lines.filter { line in
		guard let text = line.fields["text"], !trimmed(text).isEmpty else { return false }
		defer { previous = line.fields["start_ms"] }
		return line.fields["start_ms"] != previous
	}
	return try kept.indices.map { i in
		let (fields, words) = kept[i]
		let text = fields["text"]!
		let start = try seconds(fields["start_ms"])
		let limit = fields["end_ms"] ?? (i + 1 < kept.count ? kept[i + 1].fields["start_ms"] : nil)
		let end = try limit.map { try seconds($0) }
		if words.isEmpty { return estimate(text, start: start, limit: end ?? .infinity) }
		let texts = try words.map { word in
			guard let text = word["text"] else { throw LyricsfileError() }
			return text
		}
		let starts = try words.map { try seconds($0["start_ms"]) }
		let last = end ?? max(estimate(text, start: start).end, starts.last! + 0.5)
		return Line(
			start: start, end: last,
			words: texts.indices.map { Word(text: texts[$0], start: starts[$0], end: $0 + 1 < starts.count ? starts[$0 + 1] : last) })
	}
}

// MARK: - picking a record

private let notNameLetter = Pattern(#"[^\p{L}\p{M}\p{N}]"#)
private let bracketed = Pattern(#"\([^)]*\)|\[[^\]]*\]"#)
private let featuring = Pattern("[\(space)](?:feat|ft)\\..*$")
private let bracketInner = Pattern(#"[(\[]([^)\]]*)[)\]]"#)
private let hangul = Pattern(#"\p{sc=Hangul}"#)

private func normalize(_ value: String?) -> String {
	let text = (value ?? "").precomposedStringWithCompatibilityMapping.lowercased(with: nil)
	// a name that is all brackets keeps them, so it cannot match every other such name
	let core = notNameLetter.remove(from: featuring.remove(from: bracketed.remove(from: text)))
	return core.isEmpty ? notNameLetter.remove(from: text) : core
}

// "Song (Japanese Ver.)" is as long as the original and has other words
private let languages = ["japanese|日本語|일본어", "english|영어", "korean|한국어", "chinese|中文|중국어"]
	.map { Pattern($0, .caseInsensitive) }
private func language(of title: String) -> Int? { languages.firstIndex { $0.found(in: title) } }

public func pickRecord(_ records: [LyricsRecord], for track: Track) -> LyricsRecord? {
	let wantTitle = normalize(track.title)
	let wantArtist = normalize(track.artist)
	func off(_ record: LyricsRecord) -> Double { abs((record.duration ?? 0) - track.duration) }
	func named(_ record: LyricsRecord) -> Bool { normalize(record.artistName) == wantArtist }
	// 아이유 is listed as IU: names in different scripts cannot be compared, so the length has to be closer
	func sameArtist(_ record: LyricsRecord) -> Bool {
		named(record) || (hangul.found(in: normalize(record.artistName)) != hangul.found(in: wantArtist) && off(record) <= 1)
	}
	// LRCLIB lists some Korean songs as "English title (한글 제목)"
	func sameTitle(_ name: String?) -> Bool {
		if normalize(name) == wantTitle { return true }
		return hangul.found(in: wantTitle)
			&& bracketInner.matches((name ?? "").precomposedStringWithCompatibilityMapping)
				.contains { normalize($0[1]) == wantTitle }
	}
	// named before cross-script, word sync before line sync, then the closest length
	func rank(_ record: LyricsRecord) -> (Int, Int, Double) {
		(named(record) ? 0 : 1, record.hasWordSync == true ? 0 : 1, off(record))
	}
	return records
		.filter { (!($0.syncedLyrics ?? "").isEmpty || $0.hasWordSync == true) && off($0) <= 3 }
		.filter { sameTitle($0.trackName) && language(of: $0.trackName ?? "") == language(of: track.title) && sameArtist($0) }
		.min { rank($0) < rank($1) }
}

/// Word sync when it can be read, the LRC text otherwise; nil when neither has a line.
public func linesOf(_ record: LyricsRecord) -> [Line]? {
	var lines = (try? parseLyricsfile(record.lyricsfile ?? "")) ?? []
	if lines.isEmpty { lines = parseLrc(record.syncedLyrics ?? "") }
	return lines.isEmpty ? nil : lines
}

// MARK: - one item per sung word

private let fast = 0.12  // seconds: a word that starts this soon after another shares its item
private let long = 10  // graphemes: a longer word is cut into chunks of about `chunk`
private let chunk = 5
// ICU's word breaker, with the Japanese and Chinese dictionaries
private let boundary = Pattern(#"\b"#, .useUnicodeWordBoundaries)
// a lone hiragana is a particle or a verb ending and stays with what it follows
private let ending = Pattern(#"^\p{sc=Hiragana}\z"#)

private struct Mark {
	let start, end: Double
	/// UTF-16 offset in the word up to which this time is sung.
	let to: Int
}

// timed parts with no space between them are one word
private func wordsOf(_ line: Line) -> [(text: String, marks: [Mark])] {
	var words: [(text: String, marks: [Mark])] = []
	var open = false
	for word in line.words {
		let part = trimmed(word.text)
		if !part.isEmpty {
			if !open { words.append(("", [])) }
			open = true
			words[words.count - 1].text += part
			words[words.count - 1].marks.append(Mark(start: word.start, end: word.end, to: words[words.count - 1].text.utf16.count))
		}
		if part.isEmpty || word.text.utf16.count != trimmedEnd(word.text).utf16.count { open = false }
	}
	return words
}

// the characters from a to b of a word, each mark sharing its time by length
private func slice(_ text: NSString, _ marks: [Mark], _ a: Int, _ b: Int) -> Word {
	let piece = trimmedEnd(text.substring(with: NSRange(location: a, length: b - a)))
	var times: [(start: Double, end: Double)] = []
	var from = 0
	for mark in marks {
		let low = max(from, a)
		let high = min(mark.to, a + piece.utf16.count)
		func at(_ i: Int) -> Double { mark.start + (mark.end - mark.start) * Double(i - from) / Double(mark.to - from) }
		if low < high { times.append((at(low), at(high))) }
		from = mark.to
	}
	return Word(text: piece, start: times.first!.start, end: times.last!.end)
}

// Japanese and Chinese have no spaces, so a long word is cut where the dictionary says words end
private func cut(_ text: String, _ marks: [Mark]) -> [Word] {
	if text.count <= long { return [Word(text: text, start: marks.first!.start, end: marks.last!.end)] }
	let whole = text as NSString
	let breaks = [0] + boundary.starts(text).filter { $0 > 0 && $0 < whole.length } + [whole.length]
	var cuts = [0]
	var size = 0
	for (from, to) in zip(breaks, breaks.dropFirst()) {
		let segment = whole.substring(with: NSRange(location: from, length: to - from))
		let length = segment.count
		if letterOrNumber.found(in: segment), !ending.found(in: segment), size > 0, size + length > chunk {
			cuts.append(from)
			size = 0
		}
		size += length
	}
	return zip(cuts, cuts.dropFirst() + [whole.length]).map { slice(whole, marks, $0, $1) }
}

/// One item per word on stage, sorted by start.
public func sungWords(_ lines: [Line]) -> [Word] {
	var sung: [Word] = []
	for line in lines {
		var row: Int?  // the item this line's next word may join
		for word in wordsOf(line) {
			for (i, piece) in cut(word.text, word.marks).enumerated() {
				// a dash or dots only ever follow a word of their line; two stars or more are a blanked-out word
				let silent = !letterOrNumber.found(in: piece.text) && !piece.text.contains("**")
				if let row,
					silent
						|| (i == 0 && piece.start - sung[row].start < fast && sung[row].text.utf16.count + piece.text.utf16.count < 12)
				{
					sung[row] = Word(text: sung[row].text + (i > 0 ? "" : " ") + piece.text, start: sung[row].start, end: piece.end)
				} else if !silent {
					row = sung.count
					sung.append(piece)
				}
			}
		}
	}
	// lines can overlap
	return sung.enumerated().sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }.map(\.element)
}
