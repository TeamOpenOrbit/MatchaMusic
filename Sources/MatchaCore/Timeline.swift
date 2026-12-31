/// Seconds the stage runs ahead of the song: a landing word takes that long to be seen.
public let lyricLead = 0.05

private let longBreak = 5.0  // seconds without singing
let quietDelay = 1.2  // the stage goes quiet this long after the singing stops
public let breakEnd = 1.2  // a break is over this long before the next word: the cover takes 1.4 s to step aside

/// The last word that has started; nil before the first. `words` are sorted by start.
public func wordIndex(_ words: [Word], at time: Double) -> Int? {
	var low = 0
	var high = words.count
	while low < high {
		let mid = (low + high) / 2
		if words[mid].start <= time { low = mid + 1 } else { high = mid }
	}
	return low > 0 ? low - 1 : nil
}

/// Nobody sings for a while: before the first word, between words, after the last.
/// `lead` is how long before the next word the quiet is over.
public func quietAt(_ words: [Word], _ index: Int?, at time: Double, until lead: Double = breakEnd) -> Bool {
	let next = index.map { $0 + 1 } ?? 0
	let from = index.map { words[$0].end } ?? 0
	let to = next < words.count ? words[next].start : .infinity
	return to - from > longBreak && time >= from + (index == nil ? 0 : quietDelay) && time < to - lead
}

/// Song seconds between which the cover may be dust, for the break that `time` is in: after the cover
/// has taken its place in the middle, and whole again before it steps aside. A song without timed
/// words has no breaks, and what follows the last word ends with the song.
public func dustSpan(_ words: [Word], at time: Double, duration: Double) -> ClosedRange<Double>? {
	guard !words.isEmpty else { return nil }
	let index = wordIndex(words, at: time)
	let next = index.map { $0 + 1 } ?? 0
	let from = index.map { words[$0].end } ?? 0
	let to = next < words.count ? words[next].start : duration
	guard to - from > longBreak, time >= from, time < to else { return nil }
	return (from + (index == nil ? 0 : quietDelay) + stageMove)...(to - stageMove)
}

private let scatterTime = 2.0
private let gatherTime = 1.4

/// How far the cover has turned to dust at `time`: 0 is whole, 1 is all dust.
public func dustAt(_ time: Double, in span: ClosedRange<Double>) -> Double {
	let x = max(min((time - span.lowerBound) / scatterTime, (span.upperBound - time) / gatherTime, 1), 0)
	return x * x * (3 - 2 * x)
}

/// The first word that may be on stage: the words before a break are gone once it is over.
public func floorAt(_ words: [Word], at time: Double) -> Int {
	words.indices.last { followsBreak(words, $0) && time >= words[$0].start - breakEnd } ?? 0
}

func followsBreak(_ words: [Word], _ i: Int) -> Bool {
	words[i].start - (i > 0 ? words[i - 1].end : 0) > longBreak
}

/// Position reads jitter: the time shown only goes back for a real seek.
public func heldAt(_ shown: Double?, _ time: Double) -> Double {
	guard let shown, time < shown, shown - time <= 0.25 else { return time }
	return shown
}

private let slow = 0.5  // words a second: this or less is the calmest light
private let fastSinging = 4.5  // words a second: rap; a ballad is near 1, most songs 2 to 3

/// 0 to 1: how dense the singing is from 3 s before `time` to 3 s after.
public func paceAt(_ words: [Word], at time: Double) -> Double {
	var count = 0
	for word in words where word.start >= time - 3 && word.start < time + 3 {
		count += word.text.unicodeScalars.split(separator: " ", omittingEmptySubsequences: false).count
	}
	return min(max((Double(count) / 6 - slow) / (fastSinging - slow), 0), 1)
}

private let sharp = Pattern(
	#"hip.?hop|(?<![A-Za-z0-9_])rap(?![A-Za-z0-9_])|rock|metal|punk|electronic|dance|house|techno|힙합|랩|록|메탈|일렉|댄스"#,
	.caseInsensitive)
private let soft = Pattern(
	"classical|jazz|soul|r&b|ballad|acoustic|folk|country|soundtrack|클래식|재즈|소울|발라드|어쿠스틱|포크", .caseInsensitive)

/// 0 for sharp corners, 1 for round ones: how fast the song is sung, and a nudge from its genre.
public func roundnessOf(_ words: [Word], genre: String = "") -> Double {
	var sung = 0.0  // Korean characters; about three Latin letters take as long as one
	var seconds = 0.0
	for (i, word) in words.enumerated() {
		let letters = letterOrNumber.count(word.text)
		let whole = oneBeat.count(word.text)
		sung += Double(whole) + Double(letters - whole) * 0.36
		seconds += min((i + 1 < words.count ? words[i + 1].start : word.end) - word.start, 2)  // not the rests
	}
	// no words at all has no speed
	if sung == 0 && seconds == 0 { return 0 }
	let nudge = sharp.found(in: genre) ? 0.25 : soft.found(in: genre) ? -0.25 : 0
	// most songs are sung at 2 to 3.8 a second, half of them under 2.7
	let edge = 1 - min(max((sung / seconds - 1.8) / 1.4 + nudge, 0), 1)
	return edge * edge
}
