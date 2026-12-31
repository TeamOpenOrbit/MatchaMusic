import Foundation

/// An sRGB colour as the person picked it, 8 bits a channel, so that what is stored is what was chosen.
public struct RGB: Equatable, Sendable {
	public let value: Int

	public init?(value: Int) {
		guard (0...0xFFFFFF).contains(value) else { return nil }
		self.value = value
	}

	public init(_ color: SIMD3<Float>) {
		func byte(_ x: Float) -> Int { Int((min(max(x, 0), 1) * 255).rounded()) }
		value = byte(color.x) << 16 | byte(color.y) << 8 | byte(color.z)
	}

	public var simd: SIMD3<Float> { SIMD3(Float(value >> 16), Float(value >> 8 & 0xFF), Float(value & 0xFF)) / 255 }
}

/// How the person wants the stage to look. nil, or an empty table, is automatic: it follows the album
/// and the song, and nothing is stored for it.
public struct Look: Equatable, Sendable {
	public static let key = "look"
	// the light had these before the rest of the look, and keeps them
	public static let lightKey = "edgeLight"
	public static let rateKey = "edgeLightFrameRate"
	public static let frameRates = [30, 60]

	public static let thicknesses = 0.5...2.0
	public static let glows = 0.25...2.0
	public static let brightnesses = 0.2...1.0
	public static let sizes = 0.7...1.4
	public static let letterOpacities = 0.3...1.0
	public static let boxOpacities = 0.2...1.0
	public static let roundnesses = 0.0...1.0
	/// Tenths of a second the lyrics come early.
	public static let offsets = -100...100

	// in each the first case is the automatic one
	public enum Motion: String, CaseIterable, Sendable { case music, slow, still }
	public enum LightColors: String, CaseIterable, Sendable { case band, two, custom }
	public enum Icons: String, CaseIterable, Sendable { case on, off, behind }
	public enum Face: String, CaseIterable, Sendable { case system, rounded, serif, helvetica, avenir, futura, didot }

	public var light: Bool?
	public var frameRate: Int?
	public var motion: Motion?
	public var thickness, glow, brightness: Double?
	public var lightColors: LightColors?
	/// The two colours of `.custom`.
	public var color1, color2: RGB?
	public var notch: Bool?

	/// The raw name of a lyric style; the app knows which there are.
	public var style: String?
	public var face: Face?
	public var size: Double?
	public var now, past: RGB?
	public var nowOpacity, pastOpacity: Double?
	public var box: Bool?
	public var shape: BoxShape?
	public var boxColor: RGB?
	public var boxOpacity, roundness: Double?
	public var icons: Icons?
	/// By `songKey`, and by output device: tenths of a second.
	public var songOffsets: [String: Int] = [:]
	public var outputOffsets: [String: Int] = [:]

	/// Display ids.
	public var lightScreens, lyricScreens: [String]?

	public var keepAwake: Bool?
	public var checksUpdates: Bool?

	public init() {}

	/// A value that says what automatic says anyway is automatic.
	public mutating func normalize() {
		func drop<T: Equatable>(_ path: WritableKeyPath<Look, T?>, _ automatic: T) {
			if self[keyPath: path] == automatic { self[keyPath: path] = nil }
		}
		drop(\.light, true)
		drop(\.frameRate, Self.frameRates[0])
		drop(\.motion, .music)
		drop(\.thickness, 1)
		drop(\.glow, 1)
		drop(\.brightness, 1)
		drop(\.lightColors, .band)
		drop(\.face, .system)
		drop(\.size, 1)
		drop(\.nowOpacity, 1)
		drop(\.pastOpacity, 1)
		drop(\.shape, .plain)
		drop(\.boxOpacity, 1)
		drop(\.icons, .on)
		drop(\.keepAwake, true)
		drop(\.checksUpdates, true)
		songOffsets = songOffsets.filter { $0.value != 0 }
		outputOffsets = outputOffsets.filter { $0.value != 0 }
		if lightScreens == [] { lightScreens = nil }
		if lyricScreens == [] { lyricScreens = nil }
	}

	/// Seconds the lyrics of `song` on `output` come early.
	public func offset(song: String?, output: String?) -> Double {
		Double((song.flatMap { songOffsets[$0] } ?? 0) + (output.flatMap { outputOffsets[$0] } ?? 0)) / 10
	}

	/// Moves one of the two tables by `tenths`, and says where it is now.
	@discardableResult
	public mutating func nudge(_ table: WritableKeyPath<Look, [String: Int]>, _ key: String, by tenths: Int) -> Int {
		let moved = min(max((self[keyPath: table][key] ?? 0) + tenths, Self.offsets.lowerBound), Self.offsets.upperBound)
		self[keyPath: table][key] = moved == 0 ? nil : moved
		return moved
	}
}

/// What a song's own time offset is filed under; the title itself is not written down.
public func songKey(title: String, artist: String) -> String { String(textSeed(title + "\n" + artist), radix: 16) }

/// The displays to use: the chosen ones that are connected, or the automatic ones when none is.
public func chosenScreens(_ choice: [String]?, of connected: [String], automatic: [String]) -> [String] {
	let found = connected.filter { choice?.contains($0) == true }
	return found.isEmpty ? automatic : found
}

// MARK: - stored form

extension Look {
	/// Anything broken, unknown or out of range is left automatic.
	public init(defaults: UserDefaults) {
		self.init(stored: defaults.dictionary(forKey: Self.key) ?? [:])
		// by hand, because a launch argument arrives as text
		light = switch defaults.object(forKey: Self.lightKey) {
		case let number as NSNumber: number.boolValue
		case let text as String where ["YES", "NO", "true", "false", "1", "0"].contains(text): defaults.bool(forKey: Self.lightKey)
		default: nil
		}
		let rate = defaults.integer(forKey: Self.rateKey)
		frameRate = Self.frameRates.contains(rate) ? rate : nil
		normalize()
	}

	/// Writes only what differs from `old`, so that a launch argument is never made permanent.
	public func save(to defaults: UserDefaults, from old: Look) {
		if light != old.light { defaults.set(light, forKey: Self.lightKey) }
		if frameRate != old.frameRate { defaults.set(frameRate, forKey: Self.rateKey) }
		var (rest, before) = (self, old)
		(rest.light, rest.frameRate, before.light, before.frameRate) = (nil, nil, nil, nil)
		guard rest != before else { return }
		let stored = rest.stored
		if stored.isEmpty { defaults.removeObject(forKey: Self.key) } else { defaults.set(stored, forKey: Self.key) }
	}

	/// Everything but the two the light stores itself.
	var stored: [String: Any] {
		let all: [String: Any?] = [
			"motion": motion?.rawValue, "thickness": thickness, "glow": glow, "brightness": brightness,
			"lightColors": lightColors?.rawValue, "color1": color1?.value, "color2": color2?.value, "notch": notch,
			"style": style, "face": face?.rawValue, "size": size, "now": now?.value, "nowOpacity": nowOpacity,
			"past": past?.value, "pastOpacity": pastOpacity, "box": box, "shape": shape?.rawValue,
			"boxColor": boxColor?.value, "boxOpacity": boxOpacity, "roundness": roundness, "icons": icons?.rawValue,
			"songOffsets": songOffsets.isEmpty ? nil : songOffsets,
			"outputOffsets": outputOffsets.isEmpty ? nil : outputOffsets,
			"lightScreens": lightScreens, "lyricScreens": lyricScreens, "keepAwake": keepAwake, "checksUpdates": checksUpdates,
		]
		return all.compactMapValues { $0 }
	}

	init(stored: [String: Any]) {
		self.init()
		func isBool(_ value: NSNumber) -> Bool { CFGetTypeID(value) == CFBooleanGetTypeID() }
		func flag(_ key: String) -> Bool? {
			(stored[key] as? NSNumber).flatMap { isBool($0) ? $0.boolValue : nil }
		}
		func real(_ value: Any?) -> Double? {
			(value as? NSNumber).flatMap { isBool($0) ? nil : $0.doubleValue }
		}
		func number(_ key: String, _ range: ClosedRange<Double>) -> Double? {
			real(stored[key]).flatMap { range.contains($0) ? $0 : nil }
		}
		func choice<T: RawRepresentable>(_ key: String) -> T? where T.RawValue == String {
			(stored[key] as? String).flatMap(T.init(rawValue:))
		}
		func color(_ key: String) -> RGB? {
			real(stored[key]).flatMap { Int(exactly: $0) }.flatMap(RGB.init(value:))
		}
		func table(_ key: String) -> [String: Int] {
			(stored[key] as? [String: Any] ?? [:]).compactMapValues { value in
				real(value).flatMap { Int(exactly: $0) }.flatMap { Self.offsets.contains($0) ? $0 : nil }
			}
		}
		func screens(_ key: String) -> [String]? { stored[key] as? [String] }

		motion = choice("motion")
		thickness = number("thickness", Self.thicknesses)
		glow = number("glow", Self.glows)
		brightness = number("brightness", Self.brightnesses)
		lightColors = choice("lightColors")
		color1 = color("color1")
		color2 = color("color2")
		notch = flag("notch")
		style = stored["style"] as? String
		face = choice("face")
		size = number("size", Self.sizes)
		now = color("now")
		nowOpacity = number("nowOpacity", Self.letterOpacities)
		past = color("past")
		pastOpacity = number("pastOpacity", Self.letterOpacities)
		box = flag("box")
		shape = choice("shape")
		boxColor = color("boxColor")
		boxOpacity = number("boxOpacity", Self.boxOpacities)
		roundness = number("roundness", Self.roundnesses)
		icons = choice("icons")
		songOffsets = table("songOffsets")
		outputOffsets = table("outputOffsets")
		lightScreens = screens("lightScreens")
		lyricScreens = screens("lyricScreens")
		keepAwake = flag("keepAwake")
		checksUpdates = flag("checksUpdates")
		normalize()
	}
}
