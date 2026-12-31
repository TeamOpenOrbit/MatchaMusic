import Foundation
import MatchaCore
import Testing

private let rate = 48_000.0

private struct Noise: RandomNumberGenerator {
	var state: UInt64 = 1
	mutating func next() -> UInt64 {
		state &+= 0x9E37_79B9_7F4A_7C15
		var z = state
		z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
		z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
		return z ^ (z >> 31)
	}
}

/// Made-up sound: kicks on the beat over a bed of hiss, a held low note and quieter low notes between.
private func sound(bpm: Double? = nil, kick: Double = 0.5, hiss: Double = 0.01, bass: Double = 0, between: Double = 0)
	-> (samples: [Float], onsets: [Double])
{
	var random = Noise()
	let onsets = bpm.map { bpm in Array(stride(from: 1.0, to: 29.8, by: 60 / bpm)) } ?? []
	var next = 0
	let samples = (0..<Int(30 * rate)).map { i -> Float in
		let time = Double(i) / rate
		while next < onsets.count && onsets[next] <= time { next += 1 }
		var x = Double.random(in: -1...1, using: &random) * hiss + bass * sin(2 * .pi * 55 * time)
		if next > 0, let bpm {
			func thump(_ after: Double, _ loud: Double, _ pitch: Double) -> Double {
				after < 0 ? 0 : loud * exp(-after / 0.08) * sin(2 * .pi * pitch * after)
			}
			let after = time - onsets[next - 1]
			x += thump(after, kick, 60) + thump(after - 30 / bpm, between, 80)
		}
		return Float(x)
	}
	return (samples, onsets)
}

/// Each kick with how much sound had been given when it was returned.
private func hear(_ samples: [Float], chunk: Int = 480) -> [(heard: Double, known: Double)] {
	var beat = Beat(sampleRate: rate)
	return stride(from: 0, to: samples.count, by: chunk).flatMap { start in
		let end = min(start + chunk, samples.count)
		return beat.feed(Array(samples[start..<end])).map { ($0, Double(end) / rate) }
	}
}

private func score(_ made: (samples: [Float], onsets: [Double])) -> (found: Double, wrong: Double) {
	let kicks = hear(made.samples)
	// within 50 ms of the beat, counted from when the app would know of it
	func near(_ onset: Double, _ kick: (heard: Double, known: Double)) -> Bool { kick.known - onset > 0 && kick.known - onset <= 0.05 }
	let found = made.onsets.filter { onset in kicks.contains { near(onset, $0) } }.count
	let wrong = kicks.filter { kick in !made.onsets.contains { near($0, kick) } }.count
	return (Double(found) / Double(made.onsets.count), Double(wrong) / Double(max(kicks.count, 1)))
}

@Test(arguments: [80.0, 120, 160])
func theBeatsOfAClickTrackAreFound(bpm: Double) {
	for loud in [0.5, 0.05] {
		let result = score(sound(bpm: bpm, kick: loud, hiss: loud / 50))
		#expect(result.found > 0.95 && result.wrong <= 0.05, "\(bpm) at \(loud): \(result)")
	}
}

@Test(arguments: [80.0, 120, 160])
func quieterLowNotesBetweenTheBeatsAreNotBeats(bpm: Double) {
	let result = score(sound(bpm: bpm, kick: 0.4, between: 0.08))
	#expect(result.found > 0.95 && result.wrong <= 0.05, "\(result)")
}

@Test func theSizeOfThePiecesDoesNotChangeTheAnswer() {
	let samples = sound(bpm: 120, bass: 0.1).samples
	let whole = hear(samples, chunk: samples.count).map(\.heard)
	#expect(whole.count > 20)
	for chunk in [1, 37, 512, 4096] {
		#expect(hear(samples, chunk: chunk).map(\.heard) == whole, "\(chunk)")
	}
}

@Test func thereAreNoBeatsWhereNoneIsPlayed() {
	#expect(hear(sound(hiss: 0).samples).isEmpty)
	#expect(hear(sound(bpm: 120, kick: 0.002, hiss: 0.0005).samples).isEmpty)
	#expect(hear(sound(hiss: 0.02).samples).isEmpty)
	// only where the note starts
	#expect(hear(sound(hiss: 0, bass: 0.3).samples).count <= 1)
	// loud hiss is not music, and may still move the light now and then: under once in two seconds
	#expect(hear(sound(hiss: 0.3).samples).count < 15)
}

/// A kick whose pitch falls, as drum machines make it, over a loud bass line that changes its note.
@Test(arguments: [85.0, 120, 128])
func theBeatsUnderALoudBassLineAreFound(bpm: Double) {
	var random = Noise()
	let period = 60 / bpm
	let onsets = Array(stride(from: 1.0, to: 29.8, by: period))
	var next = 0
	var kickPhase = 0.0
	var bassPhase = 0.0
	let samples = (0..<Int(30 * rate)).map { i -> Float in
		let time = Double(i) / rate
		while next < onsets.count && onsets[next] <= time { (next, kickPhase) = (next + 1, 0) }
		bassPhase += 2 * .pi * [41.2, 55, 49, 65.4][Int(time / (2 * period)) % 4] / rate
		var x = Double.random(in: -1...1, using: &random) * 0.02 + 0.2 * sin(bassPhase)
		if next > 0 {
			let after = time - onsets[next - 1]
			kickPhase += 2 * .pi * (50 + 100 * exp(-after / 0.03)) / rate
			x += 0.4 * exp(-after / 0.1) * sin(kickPhase)
		}
		return Float(x)
	}
	let result = score((samples, onsets))
	#expect(result.found > 0.9 && result.wrong <= 0.1, "\(result)")
}

@Test func joiningASongMidwayIsNotAKick() {
	// listening starts between two beats, 0.4 s before the next
	let made = sound(bpm: 60, bass: 0.2)
	let kicks = hear(Array(made.samples[Int(2.6 * rate)...]))
	#expect(kicks.first.map { abs($0.heard - 0.4) < 0.05 } == true, "\(kicks.prefix(2))")
}
