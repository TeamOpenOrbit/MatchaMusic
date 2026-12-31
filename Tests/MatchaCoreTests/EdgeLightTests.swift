import MatchaCore
import Testing

private let laptop = ScreenShape(width: 1728, height: 1117, notch: 771.5...956.5, notchDepth: 32, corner: 10)
private let monitor = ScreenShape(width: 2560, height: 1440)
private let portrait = ScreenShape(width: 1080, height: 1920)

@Test func theLightNeverJumpsOrRunsBackwards() {
	var motion = LightMotion()
	// every change between the three modes, some of them in the middle of an ease
	var changes: [(Double, LightMode)] = [
		(1, .playing), (3, .still), (3.3, .playing), (5, .idle), (5.2, .still), (8, .idle), (12, .playing), (14, .idle), (16, .still),
	]
	var last = motion.laps(at: 0)
	var speed = 0.0
	var breath = 0.0
	for step in 1...20_000 {
		let time = Double(step) / 1000
		if let next = changes.first, time >= next.0 {
			motion.set(next.1, at: time)
			changes.removeFirst()
		}
		let laps = motion.laps(at: time)
		#expect(laps >= last, "ran back at \(time)")
		#expect(laps - last <= 0.00036, "jumped at \(time)")
		#expect(abs(motion.speed(at: time) - speed) < 0.001, "lurched at \(time)")
		#expect(abs(motion.breath(at: time) - breath) < 0.003, "swelled at \(time)")
		(last, speed, breath) = (laps, motion.speed(at: time), motion.breath(at: time))
	}
}

@Test func eachModeHasItsPace() {
	var motion = LightMotion()
	#expect(!motion.moves(at: 0))
	motion.set(.playing, at: 0)
	#expect(abs(motion.laps(at: 12.8) - motion.laps(at: 10) - 1) < 1e-9)
	motion.set(.idle, at: 20)
	#expect(abs(motion.laps(at: 85) - motion.laps(at: 30) - 1) < 1e-9)
	motion.set(.still, at: 100)
	#expect(motion.moves(at: 100.5))
	#expect(!motion.moves(at: 101.3))
	#expect(motion.laps(at: 102) == motion.laps(at: 200))
}

@Test func aFadeGoesOnFromWhereItIs() {
	var fade = Fade([1, 0, 0, 1])
	fade.set([0, 0, 1, 1], at: 10)
	#expect(fade.value(at: 10) == [1, 0, 0, 1])
	#expect(fade.value(at: 10.3) == [0.5, 0, 0.5, 1])
	fade.set([0, 1, 0, 1], at: 10.3)
	#expect(fade.value(at: 10.3) == [0.5, 0, 0.5, 1])
	#expect(fade.moves(at: 10.8))
	#expect(fade.value(at: 10.9) == [0, 1, 0, 1])
	#expect(!fade.moves(at: 10.91))
}

@Test(arguments: [0, 0.3337, 0.71, 0.999, 41.52])
func theRingClosesWithoutASeam(laps: Double) {
	let ring = Ring(laps: laps, breath: 1, time: 0.65, color: [1, 0.2, 0.4, 1])
	for i in 0..<Ring.samples {
		let next = (i + 1) % Ring.samples
		#expect(abs(ring.colors[i] - ring.colors[next]).max() < 0.13, "colour at \(i)")
		#expect(abs(ring.thickness[i] - ring.thickness[next]) < 0.0015, "thickness at \(i)")
	}
}

@Test func theBandAndTheRippleHaveTheirShape() {
	let ring = Ring(laps: 0, breath: 0, time: 0, color: [1, 0.2, 0.4, 1])
	let lit = ring.colors.filter { $0.w > 0 }.count
	#expect(abs(Double(lit) / Double(Ring.samples) - 0.58) < 0.01)
	// pale in the middle, deep where it fades
	let middle = ring.colors[Ring.samples * 29 / 100]
	let end = ring.colors[Ring.samples * 3 / 100]
	#expect(middle.y > 0.4)
	#expect(end.y / end.x < 0.1)
	// away from the tips, where the band thins
	let body = ring.thickness[Ring.samples * 14 / 100..<Ring.samples * 44 / 100]
	let ratio = body.max()! / body.min()!
	#expect((1.6...2.1).contains(ratio), "\(ratio)")
	#expect(body.min()! > 0.015 && ring.thickness.max()! < 0.033)
	#expect(Ring(laps: 0, breath: 0, time: 0, color: [1, 0, 0, 0]).colors.allSatisfy { $0 == .zero })
}

private func abs(_ v: SIMD4<Float>) -> SIMD4<Float> { SIMD4(Swift.abs(v.x), Swift.abs(v.y), Swift.abs(v.z), Swift.abs(v.w)) }

@Test func theLightGoesCounterclockwise() {
	// along the top to the left, down the left side, right along the bottom, up the right side
	let walk: [(Float, Float)] = [(1400, 5), (900, 40), (200, 5), (5, 300), (5, 900), (300, 1112), (1400, 1112), (1723, 900), (1723, 300)]
	let places = walk.map { laptop.place(x: $0.0, y: $0.1) }
	#expect(places == places.sorted(), "\(places)")
}

/// Every point the light can reach: up to 3.4 thicknesses deep.
private func reached(_ shape: ScreenShape, x: Float, y: Float) -> Bool {
	let under = shape.underNotch(x: x, y: y)
	return shape.depth(x: x, y: y) < 3.4 * (0.0343 * (1 - under) + 0.044 * under)
}

@Test(arguments: [laptop, monitor, portrait])
func thePlaceAlongTheRingIsContinuousWhereverThereIsLight(shape: ScreenShape) {
	let whole = 2 * (shape.width + shape.height)
	var worst: Float = 0
	for y in stride(from: Float(0.5), to: shape.height - 1, by: 2) {
		for x in stride(from: Float(0.5), to: shape.width - 1, by: 2) where reached(shape, x: x, y: y) {
			let here = shape.place(x: x, y: y)
			for next in [shape.place(x: x + 1, y: y), shape.place(x: x, y: y + 1)] {
				let step = abs(here - next)
				worst = max(worst, min(step, 1 - step))
			}
		}
	}
	// near a corner's centre a point of screen covers a few of the path; a jump would be hundreds
	#expect(worst * whole < 4, "a point's neighbour is \(worst * whole) points along the ring")
}

@Test(arguments: [laptop, monitor, portrait])
func theDepthHasNoFold(shape: ScreenShape) {
	// the way the depth grows turns gently from point to point; a fold would snap it by 90 degrees
	func slope(_ x: Float, _ y: Float) -> SIMD2<Float> {
		SIMD2(
			shape.depth(x: x + 0.5, y: y) - shape.depth(x: x - 0.5, y: y),
			shape.depth(x: x, y: y + 0.5) - shape.depth(x: x, y: y - 0.5)) * shape.unit
	}
	var worst: Float = 0
	var spot = SIMD2<Float>.zero
	for y in stride(from: Float(20), to: shape.height - 20, by: 3) {
		for x in stride(from: Float(20), to: shape.width - 20, by: 3) where reached(shape, x: x, y: y) {
			// only points a little off the edge: the camera housing itself has no depth
			guard [(x, y), (x + 3, y), (x, y + 3)].allSatisfy({ shape.depth(x: $0.0, y: $0.1) * shape.unit > 3 }) else { continue }
			let here = slope(x, y)
			for next in [slope(x + 3, y), slope(x, y + 3)] {
				let change = here - next
				let turn = (change * change).sum().squareRoot()
				if turn > worst { (worst, spot) = (turn, [x, y]) }
			}
		}
	}
	#expect(worst < 0.3, "\(worst) at \(spot)")
}

@Test func theLightFollowsTheNotch() {
	#expect(laptop.depth(x: 864, y: 20) == 0)
	#expect(abs(laptop.depth(x: 864, y: 52) - 20 / 1117) < 0.002)
	#expect(laptop.underNotch(x: 864, y: 52) == 1)
	#expect(laptop.underNotch(x: 771.5, y: 20) > 0.7)
	#expect(laptop.underNotch(x: 100, y: 5) < 0.001)
	#expect(monitor.underNotch(x: 1280, y: 5) == 0)
}

@Test func aKickPushesTheLightOnAndTheModeStillHasItsPace() {
	var motion = LightMotion()
	motion.set(.playing, at: 0)
	let steady = motion
	motion.kick(at: 10)
	#expect(motion.laps(at: 10) == steady.laps(at: 10))
	// most of the push at its start, all of it after 0.12 s, and it stays
	#expect(motion.laps(at: 10.06) - steady.laps(at: 10.06) > LightMotion.push * 0.7)
	#expect(abs(motion.laps(at: 10.12) - steady.laps(at: 10.12) - LightMotion.push) < 1e-9)
	#expect(abs(motion.laps(at: 90) - steady.laps(at: 90) - LightMotion.push) < 1e-9)
}

@Test func kicksNeverMakeTheLightJumpOrRunBack() {
	var motion = LightMotion()
	motion.set(.playing, at: 0)
	// apart, on top of each other, and across every change of mode
	var kicks = [1, 1.001, 1.002, 1.05, 1.06, 2, 2.5, 2.99, 3.05, 4, 5.02, 6, 6.01]
	var changes: [(Double, LightMode)] = [(3, .still), (3.5, .playing), (5, .idle), (5.5, .playing), (6.02, .still)]
	var last = motion.laps(at: 0)
	for step in 1...9000 {
		let time = Double(step) / 1000
		if let next = changes.first, time >= next.0 {
			motion.set(next.1, at: time)
			changes.removeFirst()
		}
		if let next = kicks.first, time >= next {
			motion.kick(at: time)
			kicks.removeFirst()
		}
		let laps = motion.laps(at: time)
		#expect(laps >= last, "ran back at \(time)")
		// the steady speed and one push, never two
		#expect(laps - last <= (1 / 2.8 + 2 * LightMotion.push / LightMotion.pushTime) / 1000 + 1e-9, "jumped at \(time)")
		last = laps
	}
	#expect(!motion.moves(at: 9))
}

@Test func onlyALightThatMovesWithTheMusicIsPushed() {
	for mode in [LightMode.idle, .still] {
		var motion = LightMotion()
		motion.set(mode, at: 0)
		let before = motion.laps(at: 20)
		motion.kick(at: 10)
		#expect(motion.laps(at: 20) == before)
	}
}
