import CoreGraphics
import Foundation

// seconds
private let dotLead = (least: 0.07, most: 0.2)  // a star comes this long before its word, more after a pause
private let grow = 0.17  // from a dot to the full star
private let appear = 0.07  // a word
private let hold = 0.06  // a sung word stays large this long after the next one has started
private let swap = 0.09  // and then crosses over to its small self
private let drawn = (least: 0.1, most: 0.45, perHeight: 1.4)  // how long a line takes, by its length
private let ringing = 0.4
private let clearing = 0.07  // a full sky, before the first word of the next one
private let dusting = 0.3

private let most = 14  // words in one sky
private let enough = 10  // from here a pause ends it
private let breath = 0.2

// screen heights on a stage as large as `roomy`; a smaller one shrinks everything
private let roomy = SIMD2<Float>(0.7, 0.6)
private let nowSize: (short: Float, normal: Float) = (0.042, 0.048)
private let thenSize: (short: Float, normal: Float) = (0.027, 0.03)
private let held: (now: Float, more: Float, most: Float, then: Float) = (0.07, 0.01, 0.1, 0.05)  // emphasised
private let starSize: (normal: Float, held: Float, past: Float) = (0.03, 0.052, 0.72)  // past: of the full size
private let line: Float = 0.0023
private let gap: Float = 0.3  // between a star and its word, in sizes of the star
private let above: Float = 0.68  // heights from a word's centre to the top of most ink: hangul stands higher than an h
private let below: Float = 0.8  // and to past its descenders
private let ink: (up: Float, down: Float) = (0.86, 0.92)  // and as far as any letter goes: É, Didot's j
private let air: Float = 0.3  // beside a word, in heights
private let widest: Float = 0.6  // of the area, for a word and its icon
private let squeezed: [Float] = [1, 0.8, 0.64]  // a crowded sky takes an emphasised word smaller before it gives up
private let step: Float = 0.24  // the distance from a star to the next that looks best
private let tries = 90  // places near the last star, and as many anywhere when none of those is free
private let dust = 44

/// Every word is a star, joined to the one before it in the order sung. The words gather into a
/// constellation until the phrase is long enough or there is no room left, and a new one begins.
///
/// All the places are chosen when the song is made, from the seed, as shares of the area. A word
/// takes a place where it, as large as it is sung, covers nothing that is there with it. A line
/// that has to pass a word stops short of it and goes on behind.
public struct Constellation: LyricStyle {
	private struct Node: Sendable {
		var star = SIMD2<Float>.zero
		/// -1 when the word stands above its star, 1 below.
		var side: Float = -1
		/// Ascender height while sung and after, and the full size of the star.
		var now, then, size: Float
		/// The first word of the same sky.
		var sky = 0
		/// How long before its word the star appears.
		var lead = 0.0
	}

	private struct Box {
		var low, high: SIMD2<Float>

		func meets(_ other: Box) -> Bool {
			low.x < other.high.x && other.low.x < high.x && low.y < other.high.y && other.low.y < high.y
		}

		/// Whether the segment from `a` to `b` passes through.
		func crosses(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool { span(a, b) != nil }

		/// The part of that segment inside, as shares of it.
		func span(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> ClosedRange<Float>? {
			var (from, to): (Float, Float) = (0, 1)
			for axis in 0..<2 {
				let d = b[axis] - a[axis]
				if abs(d) < 1e-6 {
					if a[axis] < low[axis] || a[axis] > high[axis] { return nil }
					continue
				}
				let (near, far) = ((low[axis] - a[axis]) / d, (high[axis] - a[axis]) / d)
				(from, to) = (max(from, min(near, far)), min(to, max(near, far)))
			}
			return from < to ? from...to : nil
		}
	}

	private let song: Song
	private let area: CGRect
	private var nodes: [Node] = []
	/// Faint points behind each sky, by its first word: x, y and size.
	private var specks: [Int: [SIMD3<Float>]] = [:]

	public var lead: Double { song.still ? clearing : dotLead.most }

	public init(_ words: [Word], on stage: Stage) {
		song = Song(words, on: stage, gap: 1 / 3)
		area = stage.area
		guard area.width > 0, area.height > 0 else { return }
		let low = SIMD2(Float(area.minX), Float(area.minY))
		let span = SIMD2(Float(area.width), Float(area.height))
		// the area of a larger size is smaller by as much, which must not make the words small again
		let room = span * max(stage.size, 1)
		let unit = min(1, room.x / roomy.x, room.y / roomy.y)
		let ratios = sungRatios(words)

		var sky = 0
		for (i, word) in words.enumerated() {
			let ratio = ratios[i]
			let emphasised = ratio >= 2
			let short = ratio < 0.7
			let wanted = emphasised ? min(held.now + held.more * Float(ratio - 2), held.most) : short ? nowSize.short : nowSize.normal
			let now = min(wanted * unit, widest * span.x / song.groupWidth(i), 0.25 * span.y)
			let then = min((emphasised ? held.then : short ? thenSize.short : thenSize.normal) * unit, 0.7 * now)
			var node = Node(now: now, then: then, size: (emphasised ? starSize.held : starSize.normal) * unit)
			let pause = i > 0 ? word.start - words[i - 1].end : .infinity
			node.lead = song.still ? clearing : min(max(pause, dotLead.least), dotLead.most)
			if i > 0 { node.lead = min(node.lead, max(word.start - words[i - 1].start, 0)) }

			let over = i == 0 || song.floors[i] == i || i - sky >= most || (i - sky >= enough && pause >= breath)
			var placed: Node?
			for share in emphasised ? squeezed : [1] where !over && placed == nil {
				var smaller = node
				smaller.now = max(node.now * share, 1.3 * node.then)
				placed = next(smaller, i, since: sky, seed: stage.seed, unit: unit)
			}
			if let placed {
				node = placed
			} else {
				sky = i
				node.side = roll(stage.seed, i, 4) < 0.5 ? -1 : 1
				var middle = low + span * SIMD2(0.38 + 0.24 * roll(stage.seed, i, 5), 0.42 + 0.16 * roll(stage.seed, i, 6))
				// the star and its word together are what stands there
				middle.y -= node.side * (node.size / 2 + gap * node.size + node.now) / 2
				node.star = inside(middle, node, i)
			}
			node.sky = sky
			nodes.append(node)
		}

		for first in Set(nodes.map(\.sky)) {
			let taken = nodes.indices.filter { nodes[$0].sky == first }.flatMap { boxes($0, nodes[$0], large: true) }
			specks[first] = (0..<dust).compactMap { n in
				let size = (0.0035 + 0.0075 * powf(roll(stage.seed, first, UInt64(102 + 3 * n)), 3)) * unit
				let share = SIMD2(roll(stage.seed, first, UInt64(100 + 3 * n)), roll(stage.seed, first, UInt64(101 + 3 * n)))
				let at = low + size + (span - 2 * size) * share
				let speck = Box(low: at - size * 2, high: at + size * 2)
				return taken.contains(where: speck.meets) ? nil : SIMD3(at.x, at.y, size)
			}
		}
	}

	/// `star` moved as little as it takes for the star, its ring and its word to be in the area.
	private func inside(_ star: SIMD2<Float>, _ node: Node, _ i: Int) -> SIMD2<Float> {
		let ring = 0.95 * node.size
		// a little to spare: ink may lean past the advance of its word
		let across = max(ring, (song.groupWidth(i) / 2 + 0.1) * node.now)
		let reach = max(ring, node.size * (0.5 + gap) + (node.side < 0 ? below + ink.up : above + ink.down) * node.now)
		let (up, down) = node.side < 0 ? (reach, ring) : (ring, reach)
		func clamp(_ x: Float, _ low: Float, _ high: Float) -> Float { high < low ? (low + high) / 2 : min(max(x, low), high) }
		return [
			clamp(star.x, Float(area.minX) + across, Float(area.maxX) - across),
			clamp(star.y, Float(area.minY) + up, Float(area.maxY) - down),
		]
	}

	/// Where the word of `i` stands, as sung or small, `y` its centre.
	private func wordY(_ node: Node, large: Bool) -> Float {
		let height = large ? node.now : node.then
		let clear = node.size * (large ? 0.5 + gap : starSize.past * (0.5 + gap))
		return node.star.y + node.side * (clear + (node.side < 0 ? below : above) * height)
	}

	/// Where the letters and the icon of `i` are, as sung or small.
	private func letters(_ i: Int, _ node: Node, large: Bool) -> Box {
		let height = large ? node.now : node.then
		let half = (song.groupWidth(i) / 2 + air / 2) * height
		let y = wordY(node, large: large)
		return Box(low: [node.star.x - half, y - ink.up * height], high: [node.star.x + half, y + ink.down * height])
	}

	/// The word and its star. A large word also covers where its small self will be.
	private func boxes(_ i: Int, _ node: Node, large: Bool) -> [Box] {
		let height = large ? node.now : node.then
		let half = song.groupWidth(i) * height / 2 + air * height
		let near = wordY(node, large: false) - node.side * (node.side < 0 ? ink.down : ink.up) * node.then
		let far = wordY(node, large: large) + node.side * (node.side < 0 ? ink.up : ink.down) * height
		let star = SIMD2<Float>(repeating: node.size / 2)
		return [
			Box(low: [node.star.x - half, min(near, far)], high: [node.star.x + half, max(near, far)]),
			Box(low: node.star - star, high: node.star + star),
		]
	}

	/// The best of many places for the word after `i - 1`; nil when none is free.
	private func next(_ node: Node, _ i: Int, since sky: Int, seed: UInt64, unit: Float) -> Node? {
		let span = SIMD2(Float(area.width), Float(area.height))
		let centre = SIMD2(Float(area.midX), Float(area.midY))
		let last = nodes[i - 1].star
		// the path goes up and down in turn
		let climbed: Float = i - sky > 1 ? last.y - nodes[i - 2].star.y : 0
		let turn: Float = climbed > 0 ? -1 : climbed < 0 ? 1 : roll(seed, i, 7) < 0.5 ? -1 : 1
		// only the word just before can still be large when this one arrives
		let taken = (sky..<i).flatMap { boxes($0, nodes[$0], large: $0 == i - 1) }

		var best: (cost: Float, node: Node)?
		for n in 0..<2 * tries {
			// the far places are only for a sky with no room left nearby
			if n == tries, best != nil { break }
			let salt = UInt64(1000 + 3 * n)
			let way: Float = roll(seed, i, salt) < 0.8 ? turn : -turn
			let move = SIMD2((roll(seed, i, salt + 1) * 2 - 1) * 0.45, way * (0.04 + 0.36 * roll(seed, i, salt + 2))) * span
			let anywhere = SIMD2(Float(area.minX), Float(area.minY)) + SIMD2(roll(seed, i, salt + 1), roll(seed, i, salt + 2)) * span
			var at = node
			at.side = n % 2 == 0 ? -1 : 1
			at.star = inside(n < tries ? last + move : anywhere, at, i)
			let mine = boxes(i, at, large: true)
			if mine.contains(where: { box in taken.contains(where: box.meets) }) { continue }
			let path = at.star - last
			let length = (path * path).sum().squareRoot()
			let from = (at.star - centre) / span
			var cost = abs(length / (step * unit) - 1) + 1.6 * (from * from).sum().squareRoot()
			if path.y * turn < 0 { cost += 0.7 }
			// a line is broken where it meets a word, so better that it meets none
			if mine[0].crosses(last, at.star) { cost += 3 }
			for box in stride(from: 0, to: taken.count, by: 2) where taken[box].crosses(last, at.star) { cost += 3 }
			for j in sky + 1..<i where mine[0].crosses(nodes[j - 1].star, nodes[j].star) { cost += 2 }
			for j in sky..<i {
				let away = at.star - nodes[j].star
				cost += 1.5 * max(0, 1 - (away * away).sum().squareRoot() / (0.2 * unit))
				guard j < i - 1 else { continue }
				// nor may it run through another star, or across another line
				if distance(nodes[j].star, from: last, to: at.star) < 0.04 * unit { cost += 4 }
				if j > sky, meet(last, at.star, nodes[j - 1].star, nodes[j].star) { cost += 1.5 }
			}
			if cost < best?.cost ?? .infinity { best = (cost, at) }
		}
		return best?.node
	}

	private func distance(_ p: SIMD2<Float>, from a: SIMD2<Float>, to b: SIMD2<Float>) -> Float {
		let (ab, ap) = (b - a, p - a)
		let along = min(max((ap * ab).sum() / max((ab * ab).sum(), 1e-9), 0), 1)
		let away = ap - ab * along
		return (away * away).sum().squareRoot()
	}

	private func meet(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>, _ d: SIMD2<Float>) -> Bool {
		func side(_ p: SIMD2<Float>, _ q: SIMD2<Float>, _ r: SIMD2<Float>) -> Float { (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x) }
		return side(a, b, c) * side(a, b, d) < 0 && side(c, d, a) * side(c, d, b) < 0
	}

	public func layout(at time: Double) -> [Placed] {
		if nodes.isEmpty { return [] }
		let words = song.words
		let k = song.started(by: time)
		var coming: Int?
		if k + 1 < words.count, time >= words[k + 1].start - nodes[k + 1].lead { coming = k + 1 }
		let fresh = coming.map { nodes[$0].sky == $0 } ?? false
		var placed: [Placed] = []
		if k >= 0 {
			var shown: Float = 1
			if k + 1 == words.count || song.floors[k + 1] == k + 1 {
				shown -= ramp(time - max(words[k].start, words[k].end) - quietDelay, quietFade)
			}
			if fresh, let coming {
				shown *= 1 - ramp(time - (words[coming].start - nodes[coming].lead), max(min(nodes[coming].lead, clearing), 1e-3))
			}
			if shown > 0 { sky(nodes[k].sky...(fresh ? k : coming ?? k), at: time, shown: shown, into: &placed) }
		}
		if fresh, let coming { sky(coming...coming, at: time, shown: 1, into: &placed) }
		return placed
	}

	/// One sky as it is at `time`: dust, lines, rings, stars, light, words.
	private func sky(_ range: ClosedRange<Int>, at time: Double, shown: Float, into placed: inout [Placed]) {
		let words = song.words
		let still = song.still
		func add(
			_ role: Placed.Role, _ id: Int, _ center: SIMD2<Float>, _ height: Float, _ opacity: Float, current: Float,
			text: String = "", blur: Float = 0, end: SIMD2<Float> = .zero
		) {
			guard opacity > 0 else { return }
			placed.append(
				Placed(
					id: id, text: text, role: role, center: center, height: height, opacity: opacity, blur: blur, box: 0,
					current: current, bend: 0, end: end))
		}
		/// Seconds since the star of `j` appeared.
		func age(_ j: Int) -> Double { time - (still ? words[j].start : words[j].start - nodes[j].lead) }
		/// 0 while word `j` is the sung one, 1 once it has made way.
		func past(_ j: Int) -> Float {
			guard j + 1 < words.count, nodes[j + 1].sky == nodes[j].sky else { return 0 }
			var (from, lasts) = (words[j + 1].start + hold, swap)
			// it has made way when the word after next arrives, however hurried the singing
			if j + 2 < words.count {
				from = max(words[j + 1].start, min(from, words[j + 2].start - swap))
				lasts = max(min(swap, words[j + 2].start - from), 1e-3)
			}
			return ramp(time - from, lasts)
		}
		/// 0 to 1, fast then slowing.
		func eased(_ x: Float) -> Float { 1 - (1 - x) * (1 - x) * (1 - x) }

		/// The words to be seen, which the lines go behind.
		let shownWords = range.flatMap { j -> [Box] in
			guard time >= words[j].start else { return [] }
			let turned = past(j)
			return (turned < 1 ? [letters(j, nodes[j], large: true)] : []) + (turned > 0 ? [letters(j, nodes[j], large: false)] : [])
		}

		let first = range.lowerBound
		let speckled = shown * ramp(age(first), dusting)
		for speck in specks[first] ?? [] {
			add(.star, first, [speck.x, speck.y], speck.z, 0.45 * speckled, current: 0)
		}
		for j in range.dropFirst() where age(j) > 0 {
			let (a, b) = (nodes[j - 1].star, nodes[j].star)
			let path = b - a
			let length = (path * path).sum().squareRoot()
			let trim = (nodes[j - 1].size * 0.34, nodes[j].size * 0.34)
			guard length > trim.0 + trim.1 else { continue }
			let along = path / length
			let from = a + along * trim.0
			var to = b - along * trim.1
			var opacity = shown
			if still {
				opacity *= ramp(age(j), stillFade)
			} else {
				let lasts = min(max(Double(length) * drawn.perHeight, drawn.least), drawn.most)
				to = from + (to - from) * eased(ramp(age(j), lasts))
			}
			let new = 1 - past(j)
			var open: Float = 0
			let hidden = shownWords.compactMap { $0.span(from, to) }.sorted { $0.lowerBound < $1.lowerBound }
			for gone in hidden + [1...1] {
				// a short stub between two words would read as a dash in one of them
				if (gone.lowerBound - open) * length > 8 * line {
					let (a, b) = (from + (to - from) * open, from + (to - from) * gone.lowerBound)
					add(.link, j, a, line, opacity * (0.5 + 0.35 * new), current: new, end: b)
				}
				open = max(open, gone.upperBound)
			}
		}
		for j in range where !still && time >= words[j].start {
			let gone = ramp(time - words[j].start, ringing)
			if gone < 1 {
				add(.ring, j, nodes[j].star, nodes[j].size * (1.3 + 0.6 * eased(gone)), 0.8 * shown * (1 - gone), current: 1)
			}
		}
		for j in range where age(j) > 0 {
			let turned = past(j)
			let full = nodes[j].size * (1 - (1 - starSize.past) * turned)
			let born = still ? 1 : eased(ramp(age(j), grow))
			let opacity = shown * ramp(age(j), still ? stillFade : appear)
			add(.star, j, nodes[j].star, full * (0.25 + 0.75 * born), opacity, current: 1 - turned)
		}
		let fade = still ? stillFade : appear
		for j in range where time >= words[j].start {
			let opacity = shown * ramp(time - words[j].start, fade) * (1 - past(j))
			let node = nodes[j]
			let x = song.wordX(j, middle: node.star.x, height: node.now)
			add(.glow, j, [x, wordY(node, large: true)], node.now, 0.75 * opacity, current: 1, text: words[j].text, blur: 0.1 * node.now)
		}
		// the sung word last, so that nothing lies over it
		for j in range where time >= words[j].start {
			let node = nodes[j]
			let came = shown * ramp(time - words[j].start, fade)
			let turned = past(j)
			for (height, y, opacity, current) in [
				(node.then, wordY(node, large: false), came * turned, Float(0)),
				(node.now, wordY(node, large: true), came * (1 - turned), 1),
			] {
				let x = song.wordX(j, middle: node.star.x, height: height)
				add(.word, j, [x, y], height, opacity, current: current, text: words[j].text)
				guard let icon = song.icons[j] else { continue }
				let beside = x + song.sides[j] * (song.widths[j] + 2 * song.gap + 1) * height / 2
				add(.icon, j, [beside, y], height, opacity * (0.6 + 0.4 * current), current: current, text: icon)
			}
		}
	}
}
