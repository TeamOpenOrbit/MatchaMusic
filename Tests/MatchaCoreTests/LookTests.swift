import CoreGraphics
import Foundation
import Testing

@testable import MatchaCore

private func suite(_ name: String) -> UserDefaults {
	let defaults = UserDefaults(suiteName: "MatchaCoreTests." + name)!
	defaults.removePersistentDomain(forName: "MatchaCoreTests." + name)
	return defaults
}

private func stored(_ defaults: UserDefaults, _ name: String) -> [String: Any] {
	defaults.persistentDomain(forName: "MatchaCoreTests." + name) ?? [:]
}

/// A look with every setting away from automatic.
private var everything: Look {
	var look = Look()
	look.light = false
	look.frameRate = 60
	look.motion = .slow
	(look.thickness, look.glow, look.brightness) = (1.5, 0.5, 0.6)
	look.lightColors = .custom
	(look.color1, look.color2, look.notch) = (RGB(value: 0xFF0000), RGB(value: 0), false)
	(look.style, look.face, look.size) = ("bent", .futura, 1.25)
	(look.now, look.past) = (RGB(value: 0x00FF00), RGB(value: 0x123456))
	(look.nowOpacity, look.pastOpacity) = (0.9, 0.5)
	(look.box, look.shape, look.boxColor) = (false, .cloud, RGB(value: 0x3366FF))
	(look.boxOpacity, look.roundness, look.icons) = (0.4, 0.75, .behind)
	look.songOffsets = ["abc": 3]
	look.outputOffsets = ["speaker": -12]
	(look.lightScreens, look.lyricScreens) = (["A"], ["A", "B"])
	(look.keepAwake, look.checksUpdates) = (false, false)
	return look
}

@Test func theLookComesBackAsItWasStored() {
	let defaults = suite("round")
	#expect(Look(defaults: defaults) == Look())
	everything.save(to: defaults)
	#expect(Look(defaults: defaults) == everything)
	// every field is away from automatic above, so a new one that is not stored fails here
	for field in Mirror(reflecting: everything).children {
		let empty = Mirror(reflecting: Look()).children.first { $0.label == field.label }!
		#expect(String(describing: field.value) != String(describing: empty.value), "\(field.label!) is automatic in the fixture")
	}
	Look().save(to: defaults)
	#expect(stored(defaults, "round").isEmpty, "back to automatic leaves nothing behind")
}

@Test func onlyWhatDiffersFromAutomaticIsStored() {
	let defaults = suite("little")
	var look = Look()
	look.thickness = 1
	look.shape = .plain
	look.light = true
	look.frameRate = 30
	look.songOffsets = ["a": 0]
	look.normalize()
	#expect(look == Look())
	look.size = 1.2
	look.save(to: defaults)
	#expect(Set(stored(defaults, "little").keys) == [Look.key])
	#expect((defaults.dictionary(forKey: Look.key) as NSDictionary?) == ["size": 1.2])
}

/// Defaults of a run that was started with `-look`.
private final class LaunchedWithALook: UserDefaults, @unchecked Sendable {
	override func volatileDomain(forName name: String) -> [String: Any] {
		name == UserDefaults.argumentDomain ? [Look.key: ["light": false]] : [:]
	}
}

@Test func aLaunchArgumentIsNotMadePermanent() {
	let name = "MatchaCoreTests.argument"
	let defaults = LaunchedWithALook(suiteName: name)!
	defaults.removePersistentDomain(forName: name)
	var look = Look()
	(look.light, look.glow) = (false, 1.5)
	look.save(to: defaults)
	#expect((defaults.persistentDomain(forName: name) ?? [:]).isEmpty)
}

@Test func aBrokenLightOrFrameRateReadsAsAutomatic() {
	for (light, rate) in [("NO" as Any, 45 as Any), ([1], "60"), (0, 30.5)] {
		#expect(Look(stored: ["light": light, "frameRate": rate]) == Look(), "\(light) \(rate)")
	}
	let off = Look(stored: ["light": false, "frameRate": 60])
	#expect(off.light == false && off.frameRate == 60)
}

@Test func aBrokenStoreReadsAsAutomatic() {
	let defaults = suite("broken")
	defaults.set("nonsense", forKey: Look.key)
	#expect(Look(defaults: defaults) == Look())
	let keys = everything.stored.keys
	let junk: [Any] = ["?", -1, 1e9, Double.nan, true, [1, 2], ["x": "y"], Data([1])]
	for value in junk {
		// a flag may be true and a number may not: only what fits its own key is taken
		let look = Look(stored: Dictionary(uniqueKeysWithValues: keys.map { ($0, value) }))
		var expected = Look()
		if value as? Bool == true, CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID() {
			(expected.notch, expected.box) = (true, true)
		}
		if value as? String == "?" { expected.style = "?" }
		#expect(look == expected, "\(value)")
	}
	let odd = Look(stored: ["unknown": 1, "size": 9.0, "thickness": 0.1, "color1": 0x1000000, "color2": 2.5, "shape": "star"])
	#expect(odd == Look())
	#expect(Look(stored: ["songOffsets": ["a": 101, "b": -100, "c": "x", "d": 1.5]]).songOffsets == ["b": -100])
}

@Test func timeOffsetsAddUpAndStopAtTenSeconds() {
	var look = Look()
	#expect(look.nudge(\.songOffsets, "song", by: 250) == 100)
	#expect(look.nudge(\.outputOffsets, "out", by: -5) == -5)
	#expect(look.offset(song: "song", output: "out") == 9.5)
	#expect(look.offset(song: "other", output: nil) == 0)
	#expect(look.nudge(\.outputOffsets, "out", by: 5) == 0)
	#expect(look.outputOffsets.isEmpty)
	func key(_ title: String, _ artist: String) -> String {
		Track(id: "", title: title, artist: artist, album: "", genre: "", duration: 0).key
	}
	#expect(key("t", "a") != key("a", "t"))
}

@Test func theChosenScreensGiveWayWhenNoneIsThere() {
	#expect(chosenScreens(nil, of: ["a", "b"], automatic: ["a"]) == ["a"])
	#expect(chosenScreens(["b"], of: ["a", "b"], automatic: ["a"]) == ["b"])
	#expect(chosenScreens(["gone"], of: ["a", "b"], automatic: ["a", "b"]) == ["a", "b"])
}

private let berry: [SIMD3<Float>] = [[0.88, 0.09, 0.42], [0.88, 0.3, 0.1]]

@Test func aPickedBoxColourIsUsedAsItIsAndTheLettersStayReadable() {
	var generator = SystemRandomNumberGenerator()
	for _ in 0..<500 {
		var look = Look()
		let box = SIMD3<Float>.random(in: 0...1, using: &generator)
		let now = SIMD3<Float>.random(in: 0...1, using: &generator)
		(look.boxColor, look.now, look.past) = (RGB(box), RGB(now), RGB(now))
		look.boxOpacity = Double.random(in: 0.2...1, using: &generator)
		let (colors, adjusted) = lyricColors(berry, bent: false).chosen(look)
		#expect(colors.box == RGB(box).simd)
		let ground = colors.box! * colors.boxOpacity
		#expect(contrast(colors.onBox, ground) >= 4.5, "\(box) \(now) \(colors.boxOpacity)")
		#expect(adjusted.contains(.onBox) == (colors.onBox != RGB(now).simd))
		#expect(contrast(colors.past, .zero) >= 4.5)
		#expect(adjusted.contains(.past) == (colors.past != RGB(now).simd))
	}
}

@Test func automaticColoursFollowTheAlbumAndPickedOnesStay() {
	let blue: [SIMD3<Float>] = [[0.1, 0.3, 0.9]]
	let plain = Look()
	#expect(lyricColors(berry, bent: false).chosen(plain).colors == lyricColors(berry, bent: false))
	#expect(lyricColors(blue, bent: false).chosen(plain).colors != lyricColors(berry, bent: false))
	#expect(lyricColors(blue, bent: false).chosen(plain).adjusted == [])
	var look = Look()
	look.boxColor = RGB(value: 0x2266AA)
	#expect(lyricColors(blue, bent: false).chosen(look).colors.box == lyricColors(berry, bent: false).chosen(look).colors.box)
}

@Test func theBoxCanBeTakenAwayOrForced() {
	var look = Look()
	look.box = false
	#expect(lyricColors(berry, bent: false).chosen(look).colors.box == nil)
	look.box = true
	let grey: [SIMD3<Float>] = [[0.5, 0.5, 0.5]]
	#expect(lyricColors(grey, bent: true).box == nil)
	let forced = lyricColors(grey, bent: true).chosen(look).colors
	#expect(forced.box != nil && contrast(forced.onBox, forced.box!) >= 4.5)
	look.box = false
	look.now = RGB(value: 0x101010)
	let dark = lyricColors(berry, bent: false).chosen(look)
	#expect(dark.adjusted == .current && contrast(dark.colors.current, .zero) >= 4.5)
}

private func words(_ texts: [String]) -> [Word] {
	texts.enumerated().map { Word(text: $0.element, start: Double($0.offset), end: Double($0.offset) + 0.8) }
}

private let area = CGRect(x: 0.6, y: 0.1, width: 0.7, height: 0.8)
private let list = words(["night", "comes", "with", "a", "moon", "again"])
@Sendable private func width(_ text: String) -> Float { Float(text.count) * 0.7 }

private func stage(icons: Bool = true, size: Float = 1) -> Stage {
	Stage(area: area, seed: 9, icons: icons, size: size, width: width)
}

@Test func iconsCanBeLeftOut() {
	#expect(Stack(list, on: stage()).layout(at: 4.5).contains { $0.role == .icon })
	#expect(!Stack(list, on: stage(icons: false)).layout(at: 4.5).contains { $0.role == .icon })
	#expect(!BentStack(list, on: stage(icons: false)).layout(at: 4.5).contains { $0.role == .icon })
}

@Test func aLargerStackHoldsFewerAndLargerWords() {
	let usual = Stack(list, on: stage()).layout(at: 3.5).filter { $0.role == .word }
	#expect(usual.count == 4)
	// ascender heights as the picture shows them: the style's own, times the zoom it cannot see
	var last = usual.map(\.height).max()!
	for size: Float in [1.1, 1.25] {
		let larger = Stack(list, on: stage(size: size)).layout(at: 3.5).filter { $0.role == .word }
		#expect(larger.count == 3)
		// the style is set up in an area 1 / size as large, so here it grows by size only on the whole
		let grown = larger.map(\.height).max()!
		#expect(grown > last * 0.999, "\(size)")
		last = grown
	}
	#expect(Stack(list, on: stage(size: 0.7)).layout(at: 3.5) == Stack(list, on: stage()).layout(at: 3.5), "smaller is the zoom's job")
}

@Test func theSungWordsIconLiesLargeBehind() {
	let style = Stack(list, on: stage())
	func behind(_ time: Double) -> [Placed] { backdrop(style.layout(at: time), words: list, at: time, center: [1, 0.5]) }
	// "night" and "moon" have the same picture
	#expect(behind(4.5).map(\.text) == ["moon.fill"])
	let big = behind(4.5)[0]
	#expect(big.center == [1, 0.5] && big.height > 0.25 && big.opacity > 0.1 && big.opacity < 0.16)
	#expect(behind(4.02)[0].opacity < big.opacity, "it arrives")
	#expect(behind(5.05).first.map { $0.id == 4 && $0.opacity < big.opacity } == true, "and leaves with the next word")
	#expect(behind(5.5).isEmpty && behind(-1).isEmpty)
}

@Test func theRingTakesThicknessGlowAndTwoColours() {
	let red = SIMD4<Float>(1, 0, 0, 1)
	func ring(second: SIMD3<Float>? = nil, scale: Float = 1, glow: Float = 1) -> Ring {
		Ring(laps: 0, breath: 0, time: 0, color: red, second: second, thickness: scale, glow: glow)
	}
	let usual = ring()
	let thick = ring(scale: 2)
	#expect(zip(usual.thickness, thick.thickness).allSatisfy { abs($1 - 2 * $0) < 1e-6 })
	#expect(thick.underNotch == 2 * usual.underNotch && ring(glow: 1.7).glow == 1.7)

	// two colours, used as they are, 60 to 40
	let two = ring(second: [0, 0, 1])
	#expect(two.colors.allSatisfy { $0.w > 0.4 }, "no gap when both are bright")
	#expect(two.colors.count { $0 == [1, 0, 0, 1] } > Ring.samples / 2)
	#expect(two.colors.count { $0 == [0, 0, 1, 1] } > Ring.samples / 4)
	let dark = ring(second: .zero)
	#expect(dark.colors.count { $0.w == 0 } > Ring.samples / 4, "black turns its part off")
	#expect(dark.colors.count { $0 == [1, 0, 0, 1] } > Ring.samples / 2)
}

@Test func thePanelStandsBesideTheStageWhereThereIsRoom() {
	let screen = CGRect(x: 0, y: 0, width: 1728, height: 1080)
	let size = CGSize(width: 360, height: 640)
	func panel(_ stage: CGRect, words: CGRect? = nil) -> CGRect {
		StageLayout.panel(size, beside: stage, on: screen, words: words)
	}
	let small = CGRect(x: 100, y: 100, width: 900, height: 700)
	#expect(panel(small).minX == 1012 && panel(small).size == size)
	#expect(panel(small.offsetBy(dx: 600, dy: 0)).maxX == 688, "left when there is none on the right")
	// the whole display: inside, away from the words
	let words = CGRect(x: 700, y: 80, width: 780, height: 900)
	let inside = panel(screen, words: words)
	#expect(screen.contains(inside) && !inside.intersects(words))
	#expect(panel(screen, words: words.offsetBy(dx: -600, dy: 0)).minX > 1000)
	#expect(inside.minY > 0.18 * screen.height, "the buttons at the foot stay in reach")
	let laptop = CGRect(x: 0, y: 0, width: 800, height: 500)
	#expect(laptop.contains(StageLayout.panel(size, beside: laptop, on: laptop, words: nil)))
}
