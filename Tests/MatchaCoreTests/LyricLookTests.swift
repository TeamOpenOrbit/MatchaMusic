import CoreGraphics
import Testing

@testable import MatchaCore

private struct Dice: RandomNumberGenerator {
	var state: UInt64
	mutating func next() -> UInt64 {
		state &+= 0x9E37_79B9_7F4A_7C15
		var x = state
		x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
		x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
		return x ^ (x >> 31)
	}
}

/// A 16 × 16 cover of a few flat colours.
private func cover(_ dice: inout Dice) -> [UInt8] {
	let inks = (0..<Int.random(in: 1...4, using: &dice)).map { _ in (0..<3).map { _ in UInt8.random(in: 0...255, using: &dice) } }
	return (0..<256).flatMap { _ in inks.randomElement(using: &dice)! + [255] }
}

private func check(_ album: [SIMD3<Float>], _ name: String) {
	for bent in [false, true] {
		let colors = lyricColors(album, bent: bent)
		let black = SIMD3<Float>(repeating: 0)
		if let box = colors.box { #expect(contrast(colors.onBox, box) >= 4.5, "letters on the box, \(name)") }
		#expect(contrast(colors.current, black) >= 4.5, "sung word, \(name)")
		#expect(contrast(colors.past, black) >= 4.5, "past words, \(name)")
		#expect(contrast(colors.icon, black) >= 3, "icons, \(name)")
		for color in [colors.box ?? black, colors.onBox, colors.current, colors.past, colors.icon] {
			#expect(color.min() >= 0 && color.max() <= 1, "\(name)")
		}
	}
}

@Test func lettersAreReadableOnEveryCover() {
	var dice = Dice(state: 3)
	for i in 0..<600 { check(pickColors(cover(&dice)), "cover \(i)") }
	for grey in 0...255 {
		check(pickColors((0..<256).flatMap { _ in [UInt8(grey), UInt8(grey), UInt8(grey), 255] }), "grey \(grey)")
		check([SIMD3(repeating: Float(grey) / 255)], "plain grey \(grey)")
	}
	// colours no cover gives, deep blue among them
	for i in 0..<600 {
		check([SIMD3(.random(in: 0...1, using: &dice), .random(in: 0...1, using: &dice), .random(in: 0...1, using: &dice))], "any \(i)")
	}
}

@Test func theBoxFollowsTheAlbum() {
	let berry = lyricColors([[0.88, 0.09, 0.42]], bent: false)
	let box = berry.box!
	#expect(box.x > 0.7 && box.y < 0.15 && box.z < 0.45, "still the saturated album colour")
	#expect(berry.onBox.x > 0.9 && berry.onBox.y > 0.85, "cream letters")
	#expect(berry.past.x < berry.current.x && berry.past.y < berry.current.y, "past words are muted")

	let yellow = lyricColors([[0.96, 0.85, 0.3]], bent: false)
	#expect(yellow.box == [0.96, 0.85, 0.3], "a light colour is not darkened to mud")
	#expect(yellow.onBox == [0, 0, 0])
}

@Test func onlyABentGreyAlbumHasNoBox() {
	let grey = pickColors((0..<256).flatMap { _ in [90, 90, 92, 255] })
	#expect(lyricColors(grey, bent: true).box == nil)
	#expect(lyricColors(grey, bent: false).box != nil)
	#expect(lyricColors([[0.88, 0.09, 0.42]], bent: true).box != nil)
}

@Test(arguments: BoxShape.allCases) func everyShapeIsDrawnInsideItsRectangle(_ shape: BoxShape) throws {
	for roundness in [0.0, 1] {
		for advance in [60.0, 400, 1400] as [CGFloat] {
			let em: CGFloat = 200
			let rect = shape.rect(advance: advance, ink: -40...150, em: em, roundness: roundness)
			#expect(rect.minX <= 0 && rect.maxX >= advance)
			#expect(rect.minY <= -40 && rect.maxY >= 150, "covers the letters, descenders too")

			let margin = 40
			let (width, height) = (Int(rect.width) + 2 * margin, Int(rect.height) + 2 * margin)
			let context = try #require(
				CGContext(
					data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
					space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
			context.translateBy(x: CGFloat(margin) - rect.minX, y: CGFloat(margin) - rect.minY)
			shape.fill(context, in: rect, em: em, roundness: roundness)
			let pixels = try #require(context.data).bindMemory(to: UInt8.self, capacity: width * height)
			var inside = 0
			var outside = 0
			for y in 0..<height {
				for x in 0..<width where pixels[y * width + x] > 0 {
					// the antialiased edge may take one pixel more
					let isOut = x < margin - 1 || y < margin - 1 || x > width - margin || y > height - margin
					if isOut { outside += 1 } else if pixels[y * width + x] == 255 { inside += 1 }
				}
			}
			#expect(outside == 0, "\(shape) \(roundness) \(advance)")
			#expect(Double(inside) > 0.4 * rect.width * rect.height, "\(shape) \(roundness) \(advance)")
		}
	}
}

@Test func theShapesDiffer() {
	func picture(_ shape: BoxShape, _ roundness: CGFloat) -> [UInt8] {
		let context = CGContext(
			data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 200, space: CGColorSpaceCreateDeviceGray(),
			bitmapInfo: 0)!
		shape.fill(context, in: CGRect(x: 0, y: 0, width: 200, height: 100), em: 80, roundness: roundness)
		return Array(UnsafeRawBufferPointer(start: context.data, count: 200 * 100))
	}
	#expect(Set(BoxShape.allCases.map { picture($0, 0) }).count == BoxShape.allCases.count)
	#expect(picture(.plain, 0) != picture(.plain, 1))
}

private func song(_ parts: [(Double, Double)]) -> [Word] {
	parts.map { Word(text: "word", start: $0.0, end: $0.0 + $0.1) }
}

@Test func theNextMoveIsAWordOrAPhraseFading() {
	let words = song([(1, 0.4), (2, 0.4), (10, 0.4)])
	#expect(nextMove(words, after: 0) == 1)
	#expect(nextMove(words, after: 1) == 2)
	#expect(nextMove(words, after: 2.5) == 2.4 + fadeAfter, "a break follows the second word")
	#expect(nextMove(words, after: 2.4 + fadeAfter) == 10)
	#expect(nextMove(words, after: 10) == 10.4 + fadeAfter, "the song's last word")
	#expect(nextMove(words, after: 20) == nil)
	#expect(nextMove([], after: 0) == nil)
}

@Test func theStageIsStillBetweenMoves() {
	let words = song([(1, 0.4), (2, 0.4), (10, 0.4)])
	let stage = Stage(area: CGRect(x: 0.7, y: 0.24, width: 0.93, height: 0.69), seed: 1) { _ in 2 }
	for style in [Stack(words, on: stage), BentStack(words, on: stage)] as [any LyricStyle] {
		#expect(abs(stillness(style, words, at: 0) - 1) < 1e-9, "empty until the first word")
		#expect(stillness(style, words, at: 1.05) == 0, "landing")
		#expect(abs(stillness(style, words, at: 1.5) - 0.5) < 1e-9)
		#expect(stillness(style, words, at: 2.4 + fadeAfter + 0.1) == 0, "fading")
		#expect(abs(stillness(style, words, at: 5) - 5) < 1e-9, "empty through the break")
		#expect(stillness(style, words, at: 20) == .infinity)
	}
}

@Test func reduceMotionCrossfadesWithoutTravel() {
	let words = song([(0, 0.4), (0.5, 0.4), (1, 0.4), (1.5, 0.4), (2, 0.4), (2.5, 0.4)])
	let area = CGRect(x: 0.7, y: 0.24, width: 0.93, height: 0.69)
	let still = Stage(area: area, seed: 1, still: true) { _ in 2 }
	let moving = Stage(area: area, seed: 1) { _ in 2 }
	for (quiet, lively) in [
		(Stack(words, on: still), Stack(words, on: moving)), (BentStack(words, on: still), BentStack(words, on: moving)),
	] as [(any LyricStyle, any LyricStyle)] {
		// every spot seen while words change is one where a word rests
		let resting = words.indices.flatMap { lively.layout(at: words[$0].start + 0.3) }
		for time in stride(from: 0.0, to: 3, by: 1 / 120) {
			for placed in quiet.layout(at: time) {
				#expect(resting.contains { $0.id == placed.id && $0.center == placed.center && $0.height == placed.height })
			}
		}
		let turning = quiet.layout(at: 2.075).filter { $0.id == 4 }
		#expect(turning.count >= 1 && turning.allSatisfy { $0.opacity > 0.4 && $0.opacity < 0.6 })
		#expect(quiet.layout(at: 2.3) == lively.layout(at: 2.3))
	}
}

@Test func theBentBigWordIsLargeWhereThereIsRoom() {
	let words = ["so", "it", "is", "up"].enumerated().map { Word(text: $0.element, start: Double($0.offset), end: Double($0.offset) + 0.5) }
	let area = CGRect(x: 0.69, y: 0.24, width: 0.93, height: 0.69)
	let placed = BentStack(words, on: Stage(area: area, seed: 1) { _ in 1.6 }).layout(at: 3.4)
	#expect(placed.map(\.height) == [0.085, 0.215, 0.085])
}

@Test(arguments: [BoxShape.plain, .bevel, .scoop]) func cornerCutsStopBeforeTheLetters(_ shape: BoxShape) {
	let margins: [BoxShape: [CGFloat]] = [.plain: [0.06, 0.22], .bevel: [0.24, 0.5], .scoop: [0.2, 0.5]]
	for (roundness, cut) in zip([0, 1] as [CGFloat], margins[shape]!) {
		let rect = shape.rect(advance: 400, ink: 0...150, em: 200, roundness: roundness)
		#expect(-rect.minX >= cut * 200 && rect.maxX - 400 >= cut * 200, "\(roundness)")
	}
}

// a word blanked out with stars is a sung word, not a dash that trails the one before
@Test func aBlankedWordStaysAWordOfItsOwn() {
	let sung = sungWords(parseLrc("[00:01.00]**** the morning light\n[00:10.00]under **** skies"))
	#expect(sung.map(\.text) == ["****", "the", "morning", "light", "under", "****", "skies"])
	// one star alone marks a chorus and is not sung
	#expect(sungWords(parseLrc("[00:01.00]* love you *\n[00:10.00]")).map(\.text) == ["love", "you *"])
}
