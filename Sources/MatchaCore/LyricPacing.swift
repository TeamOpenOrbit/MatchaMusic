/// The next moment after `time` at which the stage starts to change on its own: a word arrives, or
/// the last word of a phrase starts to fade. nil when the song has nothing left to show.
public func nextMove(_ words: [Word], after time: Double) -> Double? {
	var low = 0
	var high = words.count
	while low < high {
		let mid = (low + high) / 2
		if words[mid].start <= time { low = mid + 1 } else { high = mid }
	}
	var next = low < words.count ? words[low].start : nil
	if low > 0, low == words.count || followsBreak(words, low) {
		let fade = max(words[low - 1].start, words[low - 1].end) + quietDelay
		if fade > time { next = min(fade, next ?? fade) }
	}
	return next
}

/// How long the picture at `time` stays exactly as it is: 0 while anything moves, infinity after
/// the song's last word has gone. Songs play at one second a second.
public func stillness(_ style: any LyricStyle, _ words: [Word], at time: Double) -> Double {
	let next = nextMove(words, after: time + style.lead).map { $0 - style.lead }
	// styles only ever move towards a resting place, so equal ends mean nothing happens in between
	let later = style.layout(at: next.map { $0 - 1e-4 } ?? time + 10)
	return style.layout(at: time) == later ? (next ?? .infinity) - time : 0
}
