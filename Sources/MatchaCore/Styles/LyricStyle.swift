import CoreGraphics
import Foundation

/// One thing on the stage. Lengths are in screen heights, the origin is the top left.
/// The list is drawn in its order.
public struct Placed: Equatable, Sendable {
	/// `backdrop` is the sung word's icon, large and faint behind everything. `glow` is the light around
	/// a word, `star` a four-pointed one, `ring` a circle around it, `link` a line between two places.
	public enum Role: Equatable, Sendable { case word, icon, backdrop, glow, star, ring, link }

	/// Index of the word; whatever else comes with it shares it.
	public var id: Int
	/// The word, or the SF Symbols name of the icon; empty for what is only a shape.
	public var text: String
	public var role: Role
	/// Middle of the rectangle from the ascender top to the baseline; of the square for an icon,
	/// a star or a ring; one end of a link.
	public var center: SIMD2<Float>
	/// Ascender height; the side of the square for an icon, a star or a ring; how thick a link is.
	public var height: Float
	public var opacity: Float
	public var blur: Float = 0
	/// 0 to 1: how much of the current-word box is still there.
	public var box: Float
	/// 0 to 1: the letters, or an icon, between the past colour and the current one.
	public var current: Float
	/// 0 is flat, 1 the full lens.
	public var bend: Float
	/// The other end of a link.
	public var end = SIMD2<Float>.zero
}

/// How far a word's box and letters reach, in ascender heights: the box past each end of the word and
/// above and below its middle, the letters below their baseline. All zero for a word without a box.
public struct Reach: Equatable, Sendable {
	public var side, above, below, under: Float

	public init(side: Float = 0, above: Float = 0, below: Float = 0, under: Float = 0) {
		self.side = side
		self.above = above
		self.below = below
		self.under = under
	}
}

public struct Stage: Sendable {
	/// The rectangle the lyrics may use, in screen heights.
	public let area: CGRect
	/// From the song: the same song always gets the same offsets and icon sides.
	public let seed: UInt64
	/// The width of a word drawn so that an h is 1 tall.
	public let width: @Sendable (String) -> Float
	/// Reduce motion: words change with a short crossfade and nothing travels.
	public let still: Bool
	/// Whether words have their icons beside them.
	public let icons: Bool
	/// The size the person asked for. A style that fills its area takes it into account above 1; the
	/// picture is zoomed to it as a whole besides.
	public let size: Float
	/// What the box of a word adds around it, which the styles that have boxes keep inside the area.
	public let reach: @Sendable (String) -> Reach

	public init(
		area: CGRect, seed: UInt64, still: Bool = false, icons: Bool = true, size: Float = 1,
		width: @escaping @Sendable (String) -> Float, reach: @escaping @Sendable (String) -> Reach = { _ in Reach() }
	) {
		self.area = area
		self.seed = seed
		self.still = still
		self.icons = icons
		self.size = size
		self.width = width
		self.reach = reach
	}
}

/// Where every word of one song is at any moment. Pass the song time plus `lyricLead`.
public protocol LyricStyle: Sendable {
	/// The same time always gives the same answer, whatever was asked before.
	func layout(at time: Double) -> [Placed]
	/// The longest that anything moves ahead of the word it belongs to.
	var lead: Double { get }
}

extension LyricStyle {
	public var lead: Double { 0 }
}

private let backdropHeight: Float = 0.29
private let backdropOpacity: Float = 0.13
private let backdropIn = 0.07
private let backdropOut = 0.1

/// The large icons to draw under `placed`: that of the sung word arrives, that of the word before leaves.
public func backdrop(_ placed: [Placed], words: [Word], at time: Double, center: SIMD2<Float>) -> [Placed] {
	guard let k = wordIndex(words, at: time) else { return [] }
	let since = time - words[k].start
	// the last of a word's icons is the one it is sung with
	return [(k - 1, 1 - ramp(since, backdropOut)), (k, ramp(since, backdropIn))].compactMap { j, share in
		guard share > 0, var icon = placed.last(where: { $0.id == j && $0.role == .icon }) else { return nil }
		icon.role = .backdrop
		icon.center = center
		icon.height = backdropHeight
		icon.opacity *= share * backdropOpacity
		icon.bend = 0
		return icon
	}
}

// MARK: - what the styles share

/// Centre x, centre y and ascender height of a word: the three things that move.
typealias Spot = SIMD3<Float>

let quietFade = 0.3
/// After the last word: the fade is over at `quietDelay`, when the stage hides the words.
let fadeAfter = quietDelay - quietFade
private let boxFade = 0.08
private let colorFade = 0.12
let stillFade = 0.15
// shortcut: past this many words landing at once the oldest snap; raise it if real lyrics ever do that
private let mostMoving = 8

/// How long each word is sung, in medians of the song's words; 1 when there is nothing to compare.
func sungRatios(_ words: [Word]) -> [Double] {
	let lengths = words.map { max($0.end - $0.start, 0) }
	let median = lengths.sorted().dropFirst(words.count / 2).first ?? 0
	return lengths.map { median > 0 ? $0 / median : 1 }
}

/// 0 to 1 as `time` goes from 0 to `duration`.
func ramp(_ time: Double, _ duration: Double) -> Float {
	Float(min(max(time / duration, 0), 1))
}

/// A number from 0 to 1 that depends only on its arguments; `Hasher` changes with every launch.
func roll(_ seed: UInt64, _ index: Int, _ salt: UInt64) -> Float {
	var x = seed &+ UInt64(truncatingIfNeeded: index) &* 0x9E37_79B9_7F4A_7C15 &+ salt &* 0xD1B5_4A32_D192_ED03
	x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
	x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
	return Float((x ^ (x >> 31)) >> 40) / Float(1 << 24)
}

/// What is known about a song before it plays, so that a frame only looks at the words on stage.
struct Song: Sendable {
	let words: [Word]
	/// The first word after the last break before each word: nothing older is on stage with it.
	let floors: [Int]
	/// Width of each word and, beside it, its icon, at ascender height 1.
	let widths: [Float]
	let reaches: [Reach]
	let icons: [String?]
	/// -1 when the icon stands left of its word, 1 when right.
	let sides: [Float]
	let gap: Float
	let still: Bool

	init(_ words: [Word], on stage: Stage, gap: Float) {
		self.words = words
		self.gap = gap
		still = stage.still
		var floor = 0
		floors = words.indices.map { i in
			if followsBreak(words, i) { floor = i }
			return floor
		}
		widths = words.map { .maximum(0.1, stage.width($0.text)) }
		reaches = words.map { stage.reach($0.text) }
		icons = words.map { stage.icons ? iconFor($0.text) : nil }
		sides = words.indices.map { roll(stage.seed, $0, 1) < 0.5 ? -1 : 1 }
	}

	/// Word and icon together, at ascender height 1.
	func groupWidth(_ i: Int) -> Float { widths[i] + (icons[i] == nil ? 0 : gap + 1) }

	/// The x of the word when word and icon are centred together on `middle`.
	func wordX(_ i: Int, middle: Float, height: Float) -> Float {
		icons[i] == nil ? middle : middle - sides[i] * (gap + 1) * height / 2
	}

	/// How far the box, or the icon where it reaches farther, stands out past each end of the word.
	private func overhang(_ i: Int) -> (left: Float, right: Float) {
		let side = reaches[i].side
		let icon = icons[i] == nil ? 0 : gap + 1
		return (max(side, sides[i] < 0 ? icon : 0), max(side, sides[i] > 0 ? icon : 0))
	}

	/// The same as `wordX`, moved no farther than it takes to keep the box and the icon in `area`.
	func wordX(_ i: Int, middle: Float, height: Float, in area: CGRect) -> Float {
		let (left, right) = overhang(i)
		let half = widths[i] / 2
		let x = min(wordX(i, middle: middle, height: height), Float(area.maxX) - (half + right) * height)
		return max(x, Float(area.minX) + (half + left) * height)
	}

	/// The tallest word `i` can be with its box and its icon still in `area`.
	func tallest(_ i: Int, in area: CGRect) -> Float {
		let (left, right) = overhang(i)
		return min(Float(area.width) / (widths[i] + left + right), Float(area.height) / (reaches[i].above + reaches[i].below))
	}

	/// How far under the middle of the row above the middle of the sung word has to be, for its box to
	/// clear the letters there.
	func clearance(under upper: Int, height: Float, of sung: Int, height sungHeight: Float) -> Float {
		(0.5 + reaches[upper].under) * height + reaches[sung].above * sungHeight
	}

	/// 0 to 1: how much of what stands with word `k` is left as its phrase ends.
	func shown(_ k: Int, at time: Double) -> Float {
		guard k + 1 == words.count || floors[k + 1] == k + 1 else { return 1 }
		return 1 - ramp(time - max(words[k].start, words[k].end) - fadeAfter, quietFade)
	}

	/// Where the icon of word `i` stands, when the middle of the word is at `x`.
	func iconX(_ i: Int, beside x: Float, height: Float) -> Float { x + sides[i] * (widths[i] + 2 * gap + 1) * height / 2 }

	/// `settled(k)` is where the words rest once word k has landed, oldest first, k last; at most `rows`.
	/// The position is the settled one plus, for every word still landing, its step times its ease,
	/// so overlapping words stay continuous and nothing has to be remembered between frames.
	func layout(
		at time: Double, rows: Int, duration: Double, fade: Double, bend: Float, ease: (Double) -> Float,
		settled: (Int) -> [Spot], entry: (_ word: Int, _ landing: Spot, _ rise: Float) -> Spot
	) -> [Placed] {
		guard let k = wordIndex(words, at: time) else { return [] }
		let shown = shown(k, at: time)
		if shown <= 0 { return [] }
		let floor = floors[k]
		var placed: [Placed] = []
		func place(_ j: Int, _ at: Spot, opacity: Float, box: Float, current: Float) {
			placed.append(
				Placed(
					id: j, text: words[j].text, role: .word, center: [at.x, at.y], height: at.z, opacity: opacity,
					box: box, current: current, bend: bend))
			guard let icon = icons[j] else { return }
			placed.append(
				Placed(
					id: j, text: icon, role: .icon, center: [iconX(j, beside: at.x, height: at.z), at.y], height: at.z, opacity: opacity,
					box: 0, current: 1, bend: bend))
		}
		if still {
			// the arrangement before fades out where it was while the new one fades in
			let turn = ramp(time - words[k].start, stillFade)
			for (i, alpha) in [(k - 1, 1 - turn), (k, turn)] where i >= floor && alpha > 0 {
				let spots = settled(i)
				for (n, spot) in spots.enumerated() {
					let j = i - spots.count + 1 + n
					place(j, spot, opacity: shown * alpha, box: j == i ? 1 : 0, current: j == i ? 1 : 0)
				}
			}
			return placed
		}
		var rest = k
		// the margin keeps a landed word exact: summing its steps would be off by the last bit
		while rest > floor, k - rest < mostMoving, time - words[rest].start < duration - 1e-9 { rest -= 1 }
		let steps = (rest...k).map(settled)
		let eases = (rest...k).map { ease(time - words[$0].start) }
		/// Where word j rests in the arrangement after word i, one of those words it is part of.
		func spot(_ j: Int, after i: Int) -> Spot {
			let step = steps[i - rest]
			return step[step.count - 1 - (i - j)]
		}
		/// The same for any i: before word j it waits at its entry, after leaving it stays where it was.
		func key(_ j: Int, _ i: Int) -> Spot {
			if i >= j { return spot(j, after: min(i, j + rows - 1)) }
			return entry(j, spot(j, after: j), spot(j - 1, after: j - 1).y - spot(j - 1, after: j).y)
		}

		for j in max(floor, rest - rows + 1)...k {
			var opacity = shown * ramp(time - words[j].start, fade)
			if j + rows <= k { opacity *= 1 - ramp(time - words[j + rows].start, fade) }
			if opacity <= 0 { continue }
			var at = key(j, rest)
			for i in stride(from: rest + 1, through: k, by: 1) {
				at += (key(j, i) - key(j, i - 1)) * eases[i - rest]
			}
			let since = j < k ? time - words[j + 1].start : 0
			place(j, at, opacity: opacity, box: 1 - ramp(since, boxFade), current: 1 - ramp(since, colorFade))
		}
		return placed
	}
}
