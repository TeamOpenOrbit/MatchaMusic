import Foundation

// The light around the screen: where it is at a time, what it looks like along the ring, and the
// shape it follows. A place on the ring is 0..<1, growing counterclockwise on screen.

public enum LightMode: Sendable {
	case playing, idle, still

	/// Laps a second.
	var speed: Double {
		switch self {
		case .playing: 1 / 2.8
		case .idle: 1 / 55
		case .still: 0
		}
	}
}

/// How far the light has travelled. A change of mode eases from the speed it has, and a kick pushes it
/// on top of that, so it never jumps or runs backwards.
public struct LightMotion: Sendable {
	/// The laps one kick adds, and the seconds its push takes to die out.
	public static let push = 0.05
	public static let pushTime = 0.12

	/// When the latest kick landed, and what the ones before it had added by then.
	private var kicked = -Double.infinity
	private var pushed = 0.0
	private var mode = LightMode.still
	private var since = -Double.infinity
	private var from: (laps: Double, speed: Double, breath: Double)

	/// `laps` is where the tail of the band starts out.
	public init(laps: Double = 0) {
		from = (laps, 0, 0)
	}

	public mutating func set(_ new: LightMode, at time: Double) {
		guard new != mode else { return }
		from = (travel(at: time), speed(at: time), breath(at: time))
		since = time
		mode = new
	}

	/// Only a light that moves with the music is pushed. A push that comes before the one before it has
	/// ended takes its place, so kicks close together never add up to a lurch.
	public mutating func kick(at time: Double) {
		guard mode == .playing else { return }
		pushed = pushes(at: time)
		kicked = time
	}

	private func pushes(at time: Double) -> Double {
		guard kicked > -.infinity else { return 0 }
		let u = min(max((time - kicked) / Self.pushTime, 0), 1)
		// fastest at once and at rest after `pushTime`
		return pushed + Self.push * u * (2 - u)
	}

	private var ramp: Double { mode == .still ? 1.2 : 0.8 }
	private var breathGoal: Double { mode == .idle ? 1 : 0 }

	public func laps(at time: Double) -> Double { travel(at: time) + pushes(at: time) }

	/// The way made at the steady speed of the modes.
	private func travel(at time: Double) -> Double {
		// before the first change nothing has ever moved
		guard since > -.infinity else { return from.laps }
		let elapsed = max(time - since, 0)
		let u = min(elapsed / ramp, 1)
		// the integral of `speed`, written so that a light at rest stays exactly where it is
		let eased = u * u * u - u * u * u * u / 2
		return from.laps + from.speed * ramp * (u - eased) + mode.speed * (ramp * eased + max(elapsed - ramp, 0))
	}

	public func speed(at time: Double) -> Double {
		from.speed + (mode.speed - from.speed) * smoothstep(0, ramp, time - since)
	}

	/// 0 to 1: how much the thickness swells and shrinks in place.
	public func breath(at time: Double) -> Double {
		from.breath + (breathGoal - from.breath) * smoothstep(0, ramp, time - since)
	}

	public func moves(at time: Double) -> Bool {
		mode != .still || time < since + ramp || time < kicked + Self.pushTime
	}
}

/// The light's colour (rgb) and brightness (a), crossfading over 0.6 s.
public struct Fade: Sendable {
	public static let seconds = 0.6
	private var from: SIMD4<Float>
	public private(set) var target: SIMD4<Float>
	private var since = -Double.infinity

	public init(_ value: SIMD4<Float>) {
		from = value
		target = value
	}

	public mutating func set(_ new: SIMD4<Float>, at time: Double) {
		guard new != target else { return }
		from = value(at: time)
		target = new
		since = time
	}

	public func value(at time: Double) -> SIMD4<Float> {
		from + (target - from) * Float(smoothstep(0, Self.seconds, time - since))
	}

	public func moves(at time: Double) -> Bool {
		from != target && time < since + Self.seconds
	}
}

/// What the light looks like all the way around, at even steps of the ring.
public struct Ring: Equatable, Sendable {
	/// Premultiplied: the band's colour times its weight, and the weight.
	public var colors: [SIMD4<Float>]
	/// The distance from the edge at which the brightness is half, in screen heights.
	public var thickness: [Float]

	public static let samples = 256
	static let length = 0.58
	static let fade = 0.065
	static let half = 0.024
	/// The thickness under the notch, the deepest anywhere.
	public static let underNotch: Float = 0.044
	/// The share of the ring the first of two colours takes, and how far the two blend into each other.
	static let firstShare = 0.6
	static let blend = 0.075

	/// The thickness under the notch of this ring, and how far the soft part reaches, 1 being usual.
	public var underNotch: Float
	public var glow: Float

	/// `color` alone is a band of the album's colour over nothing. With `second`, it and `color` go all
	/// the way around as they are, and a black one leaves its part of the ring dark.
	public init(
		laps: Double, breath: Double, time: Double, color: SIMD4<Float>, second: SIMD3<Float>? = nil, thickness scale: Float = 1,
		glow: Float = 1
	) {
		underNotch = Self.underNotch * scale
		self.glow = glow
		// light is as bright as its colour allows; a grey cover stays a little under white
		let rgb = SIMD3(color.x, color.y, color.z)
		let lit = rgb * min(1 / max(rgb.max(), 0.001), 1.5)
		let deep = SIMD3(pow(lit.x, 1.8), pow(lit.y, 1.8), pow(lit.z, 1.8))
		let pale = lit + (SIMD3(repeating: 1) - lit) * 0.4

		// whole numbers of waves, so the ring closes on itself; they drift at about the band's pace
		let slow = fraction(laps * 7 * 0.75)
		let fast = fraction(laps * 5 * 1.25)
		let swell = breath * 0.1 * sin(2 * .pi * time / 2.6)

		colors = []
		thickness = []
		colors.reserveCapacity(Self.samples)
		thickness.reserveCapacity(Self.samples)
		for i in 0..<Self.samples {
			let place = Double(i) / Double(Self.samples)
			let along = fraction(place - laps)
			let wave =
				0.24 * sin(2 * .pi * (7 * place - slow)) + 0.09 * sin(2 * .pi * (5 * place - fast) + 1.7)
				+ swell * sin(2 * .pi * 3 * place)
			if let second {
				let h = Self.blend / 2
				let turn =
					smoothstep(Self.firstShare - h, Self.firstShare + h, along) - smoothstep(1 - h, 1 + h, along) + 1
					- smoothstep(-h, h, along)
				let mixed = rgb + (second - rgb) * Float(turn)
				colors.append(SIMD4(mixed, mixed.max()) * color.w)
				thickness.append(Float(Self.half * (1 + wave)) * scale)
				continue
			}
			let weight = smoothstep(0, Self.fade, along) * smoothstep(0, Self.fade, Self.length - along)
			let middle = smoothstep(0, 1, 1 - abs(along / Self.length - 0.5) * 2)
			var tone = deep + (pale - deep) * Float(middle)
			// the weak channels give out first, so the ends deepen as they fade
			let power = Float(1 + 2 * (1 - weight))
			tone = SIMD3(pow(tone.x, power), pow(tone.y, power), pow(tone.z, power))
			colors.append(SIMD4(tone, 1) * Float(weight) * color.w)

			// the band thins towards its tips as well as dimming
			let taper = smoothstep(0, 2 * Self.fade, along) * smoothstep(0, 2 * Self.fade, Self.length - along)
			thickness.append(Float(Self.half * (1 + wave) * (0.6 + 0.4 * taper)) * scale)
		}
	}
}

/// One display, in points with y going down.
public struct ScreenShape: Equatable, Sendable {
	public var width, height: Float
	/// The camera housing that hangs from the top edge.
	public var notch: ClosedRange<Float>?
	public var notchDepth: Float
	/// The display's own rounding of its top corners; the bottom ones are square.
	public var corner: Float

	public init(width: Float, height: Float, notch: ClosedRange<Float>? = nil, notchDepth: Float = 0, corner: Float = 0) {
		self.width = width
		self.height = height
		self.notch = notch
		self.notchDepth = notchDepth
		self.corner = corner
	}

	/// The unit of every depth: the height, or the width of a display on its side.
	public var unit: Float { min(width, height) }

	/// Where a point sits along the ring. It is read from a rounded path whose radius is deeper than
	/// any light, so the jumps of "nearest point" fall where nothing is drawn.
	public func place(x: Float, y: Float) -> Float {
		let radius = 0.2 * unit
		let (cx, cy) = (width / 2 - radius, height / 2 - radius)
		let px = x - width / 2
		let py = y - height / 2
		var qx = min(max(px, -cx), cx)
		var qy = min(max(py, -cy), cy)
		var nx = px - qx
		var ny = py - qy
		if nx == 0 && ny == 0 {
			// inside the path: the nearest side
			if cx - abs(px) < cy - abs(py) {
				nx = px < 0 ? -1 : 1
				qx = nx * cx
			} else {
				ny = py < 0 ? -1 : 1
				qy = ny * cy
			}
		}
		let quarter = radius * .pi / 2
		let along: Float =
			switch (nx.sign == .minus && nx != 0, nx > 0, ny.sign == .minus && ny != 0, ny > 0) {
			case (false, false, true, _): cx - qx
			case (true, _, true, _): 2 * cx + radius * atan2(-nx, -ny)
			case (true, _, false, false): 2 * cx + quarter + qy + cy
			case (true, _, _, true): 2 * cx + quarter + 2 * cy + radius * atan2(ny, -nx)
			case (false, false, _, true): 2 * cx + 2 * quarter + 2 * cy + qx + cx
			case (_, true, _, true): 4 * cx + 2 * quarter + 2 * cy + radius * atan2(nx, ny)
			case (_, true, false, false): 4 * cx + 3 * quarter + 2 * cy + cy - qy
			default: 4 * cx + 3 * quarter + 4 * cy + radius * atan2(-ny, nx)
			}
		let whole = 4 * cx + 4 * cy + 4 * quarter
		return (along / whole).truncatingRemainder(dividingBy: 1)
	}

	/// How deep a point lies, in `unit`s. The edges are blended rather than taken one by one, so the
	/// light turns corners and the notch in a curve, without a fold.
	public func depth(x: Float, y: Float) -> Float {
		var sum: Float = 0
		for distance in [x, width - x, y, height - y, notchDistance(x: x, y: y)] {
			if distance <= 0 { return 0 }
			sum += 1 / (distance * distance * distance)
		}
		var depth = 1 / cbrt(sum)
		let side = min(x, width - x)
		if side < corner && y < corner { depth = min(depth, max(corner - hypot(corner - side, corner - y), 0)) }
		return depth / unit
	}

	private func notchDistance(x: Float, y: Float) -> Float {
		guard let notch else { return .infinity }
		let round = min(9, notchDepth / 2)
		let dx = max(notch.lowerBound + round - x, 0, x - (notch.upperBound - round))
		let dy = max(y - (notchDepth - round), 0)
		return hypot(dx, dy) - round
	}

	/// 0 to 1: how much of the deeper pool of light under the notch a point gets.
	public func underNotch(x: Float, y: Float) -> Float {
		guard let notch else { return 0 }
		let off = (x - (notch.lowerBound + notch.upperBound) / 2) / (0.75 * (notch.upperBound - notch.lowerBound))
		// flat under the housing, so the pool has a round bottom rather than a point
		return exp(-off * off * off * off) * Float(1 - smoothstep(0.25, 0.4, Double(y / unit)))
	}
}

private func smoothstep(_ low: Double, _ high: Double, _ x: Double) -> Double {
	let u = min(max((x - low) / (high - low), 0), 1)
	return u * u * (3 - 2 * u)
}

private func fraction(_ x: Double) -> Double { x - x.rounded(.down) }
