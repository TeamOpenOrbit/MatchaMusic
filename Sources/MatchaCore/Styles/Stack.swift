import CoreGraphics
import Foundation

// seconds a step takes, and a word takes to show or to leave
private let step = 0.15
private let fade = 0.06

// ascender heights before the block is refitted
private let small: Float = 0.085
private let normal: Float = 0.13
private let large: Float = 0.185
private let rows = 4
private let advance: Float = 1.45  // baseline to baseline, in heights of the lower word
private let boxPad: Float = 0.08  // above the top row
private let descent: Float = 0.3  // below the bottom baseline: descenders and the box
private let offset: Float = 0.07  // sideways, in widths of the area
private let widest: Float = 1.25  // a word this much wider than the area still shrinks every row, not only its own
private let alone: Float = 0.9  // the first word grows by about a tenth when the second arrives

/// Up to four words, one a row, the newest at the bottom, refitted to fill the area at every word.
public struct Stack: LyricStyle {
	private let song: Song
	private let area: CGRect
	/// How much larger than usual the words are to be; 1 or less is left to the zoom of the picture.
	private let size: Float
	/// Ascender height of each word by how long it is sung.
	private let sizes: [Float]
	/// Sideways offset of each word, in screen heights.
	private let offsets: [Float]

	public init(_ words: [Word], on stage: Stage) {
		song = Song(words, on: stage, gap: 1 / 3)
		area = stage.area
		size = max(stage.size, 1)
		let lengths = words.map { max($0.end - $0.start, 0) }
		let median = lengths.sorted().dropFirst(words.count / 2).first ?? 0
		sizes = lengths.map { length in
			median > 0 ? (length < 0.7 * median ? small : length < 2 * median ? normal : large) : normal
		}
		let width = Float(stage.area.width)
		offsets = words.indices.map { i in
			// every other word goes the other way, so that the column zigzags
			let side: Float = (i % 2 == 0) == (roll(stage.seed, 0, 2) < 0.5) ? 1 : -1
			return side * (0.35 + 0.65 * roll(stage.seed, i, 3)) * offset * width
		}
	}

	public func layout(at time: Double) -> [Placed] {
		if area.width <= 0 || area.height <= 0 { return [] }
		let bottom = Float(area.maxY)
		return song.layout(
			at: time, rows: mostRows, duration: step, fade: fade, bend: 0,
			// fast start, soft stop, no overshoot
			ease: { 1 - pow(1 - Float(min(max($0 / step, 0), 1)), 3) },
			settled: settled,
			// a new word comes from just under the old bottom row at half size, moving with the rows
			entry: { landing, rise in
				let height = landing.z / 2
				return [landing.x, min(landing.y + rise, bottom - height * (0.5 + descent)), height]
			})
	}

	/// A block that fills its area can only grow by holding fewer words.
	private var mostRows: Int { size > 1 ? rows - 1 : rows }

	private func settled(_ k: Int) -> [Spot] {
		let words = max(song.floors[k], k - mostRows + 1)...k
		let width = Float(area.width)
		let tall = words.map { i in
			min(sizes[i], widest * (width - 2 * abs(offsets[i])) / song.groupWidth(i))
		}
		// baselines, measured from the top of the block
		var baselines = [tall[0] * (1 + boxPad)]
		for n in tall.indices.dropFirst() {
			let lower = tall[n]
			// the second term keeps the descenders of a much taller word off a short one below it
			baselines.append(baselines[n - 1] + max(advance * lower, (1 + boxPad) * lower + descent * tall[n - 1]))
		}
		let block = baselines[baselines.count - 1] + descent * tall[tall.count - 1]
		// rows still missing count as normal ones, so that one word alone does not fill the area
		var scale = Float(area.height) / (block + Float(mostRows - words.count) * advance * normal)
		scale *= min(size * Float(mostRows) / Float(rows), 1)
		for (n, i) in words.enumerated() {
			scale = min(scale, (width - 2 * abs(offsets[i])) / (song.groupWidth(i) * tall[n]))
		}
		if words.count == 1 { scale *= alone }
		let top = Float(area.midY) - block * scale / 2
		return words.enumerated().map { n, i in
			let height = tall[n] * scale
			let x = song.wordX(i, middle: Float(area.midX) + offsets[i], height: height)
			return [x, top + baselines[n] * scale - height / 2, height]
		}
	}
}
