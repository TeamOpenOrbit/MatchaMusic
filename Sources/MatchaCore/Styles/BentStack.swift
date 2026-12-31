import CoreGraphics
import Foundation

// seconds: the spring has arrived, and a word takes to show or to leave
private let settle = 0.2
private let fade = 0.09

private let large: Float = 0.215  // ascender heights, in screen heights
private let small: Float = 0.085
private let widest: Float = 0.72  // of the area, for the word alone; with its icon it may take all of it
private let fullHeight: Float = 0.58  // a lower area shrinks everything
private let rowGap: Float = 0.006  // between a row and what hangs under the row above
private let under: Float = 0.8  // heights from a row's centre to past its descenders
private let over: Float = 0.6  // heights from a row's centre to the top of its box

/// Critically damped and without overshoot, stretched by a sliver to be exactly there at `settle`.
private func spring(_ time: Double) -> Float {
	func left(_ t: Double) -> Double { (1 + 30 * t) * exp(-30 * t) }
	return time >= settle ? 1 : Float((1 - left(max(time, 0))) / (1 - left(settle)))
}

/// Up to three words, the large one in the middle and the sung one boxed under it, seen through a lens.
/// Words are placed flat, where and as large as they should be seen; `bend` asks the renderer for a lens
/// centred on the middle of the stage area that bends the letters without moving the rows much.
public struct BentStack: LyricStyle {
	private let song: Song
	private let area: CGRect

	public init(_ words: [Word], on stage: Stage) {
		song = Song(words, on: stage, gap: 0.35)
		area = stage.area
	}

	public func layout(at time: Double) -> [Placed] {
		if area.width <= 0 || area.height <= 0 { return [] }
		return song.layout(
			at: time, rows: 3, duration: settle, fade: fade, bend: 1, ease: spring, settled: settled,
			entry: { _, landing, _ in landing })  // a new word appears where it will rest
	}

	private func settled(_ k: Int) -> [Spot] {
		let unit = min(1, Float(area.height) / fullHeight)
		let lens = Float(area.midY)
		let words = Array(max(song.floors[k], k - 2)...k)
		// the row in the middle of three, and the row above the sung one of two, is the large one
		let big = words.count == 1 ? 0 : words.count - 2
		var tall = words.enumerated().map { n, i in
			min(
				(n == big ? large : small) * unit, widest * Float(area.width) / song.widths[i],
				Float(area.width) / song.groupWidth(i), i == k ? song.tallest(i, in: area) : .infinity)
		}
		/// From the middle of row n to that of the sung row under it.
		func down(_ n: Int) -> Float {
			let apart = song.clearance(under: words[n], height: tall[n], of: k, height: tall[n + 1])
			return max(under * tall[n] + over * tall[n + 1], apart) + rowGap * unit
		}
		var y: [Float]
		switch words.count {
		case 1: y = [lens]
		case 2:
			let top = lens - 0.06 * unit
			y = [top, top + down(0)]
		default:
			// the outer rows close in when the middle word had to shrink
			y = [
				// hangul and kanji stand higher than an h
				lens - 0.65 * tall[1] - 0.7 * tall[0] - rowGap * unit, lens,
				lens + down(1),
			]
		}

		// the block moves, and shrinks only if it must, to keep the sung word's box in the area
		let box = song.reaches[k]
		let last = words.count - 1
		var lowest = y[last] + max(0.7, box.below) * tall[last]
		var highest = min(y[0] - tall[0] / 2, y[last] - box.above * tall[last])
		let shrink = min(1, Float(area.height) / (lowest - highest))
		if shrink < 1 {
			y = y.map { lens + ($0 - lens) * shrink }
			tall = tall.map { $0 * shrink }
			(lowest, highest) = (lens + (lowest - lens) * shrink, lens + (highest - lens) * shrink)
		}
		let move = max(0, Float(area.minY) - highest) - max(0, lowest - Float(area.maxY))
		return words.enumerated().map { n, i in
			let middle = Float(area.midX)
			let x = i == k ? song.wordX(i, middle: middle, height: tall[n], in: area) : song.wordX(i, middle: middle, height: tall[n])
			return [x, y[n] + move, tall[n]]
		}
	}
}
