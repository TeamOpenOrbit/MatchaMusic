import Foundation

/// Hears the kicks of a song: the moments its low notes rise sharply.
// shortcut: loudness only, so a kick that a loud held bass cancels is missed; track the pitch of the
// low notes too if real songs lose too many beats
public struct Beat: Sendable {
	// above this a kick has little of its weight, and voices and cymbals have theirs
	static let cutoff = 150.0
	/// The quietest a rise may be; under it is silence.
	static let floor = 0.004
	/// No two kicks are closer than this.
	static let gap = 0.25

	private let rate: Double
	/// Samples in one step of 10 ms.
	private let step: Int
	private let b0, b1, b2, a1, a2: Double
	private var z1 = 0.0, z2 = 0.0
	private var sum = 0.0
	private var count = 0, steps = 0
	/// The energy of the latest steps, and the loudness they gave, oldest first.
	private var energies = [0.0, 0, 0, 0]
	private var levels = [0.0, 0, 0]
	/// The loudness of late, and the strongest rise of late.
	private var usual = 0.0, strongest = 0.0
	private var last = -Double.infinity

	public init(sampleRate: Double) {
		rate = sampleRate
		step = max(Int(sampleRate / 100), 1)
		// a second-order Butterworth low-pass
		let w = 2 * Double.pi * Self.cutoff / sampleRate
		let alpha = sin(w) / 2.0.squareRoot()
		let a0 = 1 + alpha
		b0 = (1 - cos(w)) / 2 / a0
		b1 = (1 - cos(w)) / a0
		b2 = b0
		a1 = -2 * cos(w) / a0
		a2 = (1 - alpha) / a0
	}

	/// Takes the samples that follow the ones before, and returns when each kick among them was heard,
	/// in seconds from the first sample ever given.
	public mutating func feed(_ samples: [Float]) -> [Double] {
		var kicks: [Double] = []
		for sample in samples {
			let x = Double(sample)
			let y = b0 * x + z1
			z1 = b1 * x - a1 * y + z2
			z2 = b2 * x - a2 * y
			sum += y * y
			count += 1
			guard count == step else { continue }
			if let kick = close() { kicks.append(kick) }
		}
		return kicks
	}

	private mutating func close() -> Double? {
		energies.removeFirst()
		energies.append(sum / Double(step))
		(sum, count, steps) = (0, 0, steps + 1)
		// four steps hold a whole swing of the lowest notes, so a held note reads as level
		let level = (energies.reduce(0, +) / 4).squareRoot()
		let before = levels.removeFirst()
		levels.append(level)
		let rise = level - before
		// halves in about 3 s, so a quieter part of the song is heard again soon
		strongest = max(rise, strongest * 0.9977)
		// follows the loudness over about a second
		let loud = usual
		usual += (level - usual) * 0.01
		let time = Double(steps * step) / rate
		guard rise > Self.floor, level > before * 1.3, rise > strongest * 0.3, rise > loud * 0.7, time - last >= Self.gap else {
			return nil
		}
		last = time
		return time
	}
}
