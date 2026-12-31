import Foundation

/// The colours of the words of one song, as sRGB in 0...1. The stage behind them is black.
public struct LyricColors: Equatable, Sendable {
	/// Behind the sung word; nil when the song has no box.
	public var box: SIMD3<Float>?
	/// Letters on the box, and the sung word when there is no box.
	public var onBox, current: SIMD3<Float>
	public var past, icon: SIMD3<Float>
	public var boxOpacity: Float = 1
	public var currentOpacity: Float = 1
	public var pastOpacity: Float = 1
}

private let black = SIMD3<Float>(repeating: 0)
private let white = SIMD3<Float>(repeating: 1)
private let cream = SIMD3<Float>(0.96, 0.91, 0.78)

private let textContrast: Float = 4.5
private let iconContrast: Float = 3
private let deepest: Float = 0.25  // how far a box may move towards black to carry cream letters
private let greyChroma: Float = 0.2  // a cover with a hue gives 0.45 or more, a grey one 0.12 or less

private func luminance(_ color: SIMD3<Float>) -> Float {
	func linear(_ c: Float) -> Float { c <= 0.04045 ? c / 12.92 : powf((c + 0.055) / 1.055, 2.4) }
	return 0.2126 * linear(color.x) + 0.7152 * linear(color.y) + 0.0722 * linear(color.z)
}

/// The WCAG contrast ratio of two sRGB colours, 1 to 21.
public func contrast(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
	let (x, y) = (luminance(a), luminance(b))
	return (max(x, y) + 0.05) / (min(x, y) + 0.05)
}

/// `color` mixed towards white until it has `luminance`, or towards black when it is brighter.
private func toned(_ color: SIMD3<Float>, to target: Float) -> SIMD3<Float> {
	let end = luminance(color) < target ? white : black
	var (low, high): (Float, Float) = (0, 1)
	for _ in 0..<20 {
		let mid = (low + high) / 2
		let value = luminance(color + (end - color) * mid)
		if (value < target) == (end == white) { low = mid } else { high = mid }
	}
	return color + (end - color) * high
}

/// Lightened only when it cannot be seen on black.
private func readable(_ color: SIMD3<Float>, _ ratio: Float) -> SIMD3<Float> {
	contrast(color, black) >= ratio ? color : toned(color, to: 0.05 * ratio - 0.05 + 0.002)
}

/// `album` is what `pickColors` gives, the strongest first. `bent` is the lens style: its past words are
/// quieter, and a cover without a hue gives it no box.
public func lyricColors(_ album: [SIMD3<Float>], bent: Bool) -> LyricColors {
	let first = album.first ?? white * 0.6
	let chroma = max(first.x, first.y, first.z) - min(first.x, first.y, first.z)
	let accent = readable(first, iconContrast)

	// cream letters on the album colour, deepened a little if that is all it takes
	var box = accent
	var onBox: SIMD3<Float>?
	for step in 0...Int(deepest * 100) {
		let deep = accent * (1 - Float(step) / 100)
		if contrast(cream, deep) >= textContrast {
			(box, onBox) = (deep, cream)
			break
		}
	}
	// a light album colour keeps its brightness and takes dark letters
	let dark = contrast(black, box) >= contrast(white, box) ? black : white

	// the album hue, greyed, and dimmer than the sung word
	let grey = SIMD3<Float>(repeating: (first.x + first.y + first.z) / 3)
	let past = toned(first + (grey - first) * 0.4, to: bent ? 0.19 : 0.235)

	return LyricColors(
		box: bent && chroma < greyChroma ? nil : box, onBox: onBox ?? dark, current: cream, past: past,
		icon: readable(box, iconContrast))
}

/// For words that stand among stars: the sung one nearly white, everything sung before it in the
/// album's first colour, dimmed, and the light around the sung one in its second.
public func skyColors(_ album: [SIMD3<Float>]) -> LyricColors {
	let first = album.first ?? white * 0.6
	let second = album.count > 1 ? album[1] : first
	// without a hue only brightness sets the sung star apart
	let grey = max(first.x, first.y, first.z) - min(first.x, first.y, first.z) < greyChroma
	let accent = grey ? toned(second, to: 0.55) : readable(second, iconContrast)
	let current = white + (accent - white) * 0.1
	return LyricColors(box: nil, onBox: current, current: current, past: toned(first, to: 0.19), icon: accent)
}

extension LyricColors {
	/// The letter colours that could not be what was asked for.
	public struct Adjusted: OptionSet, Sendable {
		public let rawValue: Int
		public init(rawValue: Int) { self.rawValue = rawValue }
		/// Letters on the box, the sung word without one, and the words already sung.
		public static let onBox = Adjusted(rawValue: 1)
		public static let current = Adjusted(rawValue: 2)
		public static let past = Adjusted(rawValue: 4)
	}

	/// The person's choices on top of the style's own colours. A box takes a picked colour as it is,
	/// and the letters give way until they can be read.
	public func chosen(_ look: Look) -> (colors: LyricColors, adjusted: Adjusted) {
		var colors = self
		var adjusted: Adjusted = []
		colors.boxOpacity = Float(look.boxOpacity ?? 1)
		colors.currentOpacity = Float(look.nowOpacity ?? 1)
		colors.pastOpacity = Float(look.pastOpacity ?? 1)
		if look.box ?? (box != nil) {
			// a style that gives this cover no box still has its accent
			colors.box = look.boxColor?.simd ?? box ?? icon
			if let picked = look.boxColor { colors.icon = readable(picked.simd, iconContrast) }
		} else {
			colors.box = nil
		}
		let wanted = look.now?.simd ?? current
		colors.current = readable(wanted, textContrast)
		if let box = colors.box, look.boxColor != nil || look.now != nil || look.box == true || colors.boxOpacity < 1 {
			// what the letters stand on: a thin box lets the black stage through
			let ground = box * colors.boxOpacity
			colors.onBox =
				contrast(wanted, ground) >= textContrast
				? wanted : contrast(black, ground) >= contrast(white, ground) ? black : white
			if colors.onBox != wanted { adjusted.insert(.onBox) }
		}
		if colors.box == nil, colors.current != wanted { adjusted.insert(.current) }
		if let picked = look.past?.simd {
			colors.past = readable(picked, textContrast)
			if colors.past != picked { adjusted.insert(.past) }
		}
		return (colors, adjusted)
	}
}
