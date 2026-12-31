import CoreGraphics

/// Where everything on the stage window sits, in points from the top left. Heights are shares of the
/// window's height; sizes of its shorter side, so that a display on its side does not get huge buttons.
public struct StageLayout: Equatable, Sendable {
	public var cover = CGRect.null
	public var coverRadius: CGFloat = 0
	/// The translucent frame around the cover, outside `cover`.
	public var coverBorder: CGFloat = 0
	public var lyrics = CGRect.null
	/// The symbol above a message.
	public var mark = CGRect.null
	public var title = CGRect.null
	public var artist = CGRect.null
	/// The date and the digits of the clock scene.
	public var date = CGRect.null
	public var clock = CGRect.null
	/// Point sizes of the two texts.
	public var titleSize: CGFloat = 0
	public var artistSize: CGFloat = 0
	/// Middle of the row of playback buttons, and of the row below it.
	public var transport: CGPoint?
	public var tools: CGPoint?
	/// Middle of the one button of a message.
	public var action: CGPoint?
	/// Diameters and the space between buttons.
	public var button: CGFloat
	public var playButton: CGFloat
	public var gap: CGFloat

	/// Narrower than this, the words go under the cover instead of beside it.
	public static let wide: CGFloat = 1.2

	/// `fills` is a cover with dark edges, which stands on black without a card.
	public init(_ screen: StageScreen, size: CGSize, fills: Bool = false) {
		let (w, h) = (size.width, size.height)
		let unit = min(w, h)
		button = 0.047 * unit
		playButton = 0.06 * unit
		gap = 0.014 * unit

		func band(_ width: CGFloat, top: CGFloat, height: CGFloat) -> CGRect {
			CGRect(x: (w - width) / 2, y: top, width: width, height: height)
		}
		func square(_ side: CGFloat, middle: CGFloat) -> CGRect { band(side, top: middle - side / 2, height: side) }

		switch screen {
		case .start:
			let side = min(0.3 * h, 0.5 * w)
			cover = square(side, middle: 0.37 * h)
			coverRadius = 0.1 * side
			coverBorder = 0.045 * side
			titleSize = 0.022 * unit
			artistSize = 0.018 * unit
			// room for two lines, so a long title moves nothing
			title = band(min(0.8 * w, 0.8 * unit), top: cover.maxY + coverBorder + 0.008 * h, height: 2.6 * titleSize)
			artist = band(title.width, top: title.maxY + 0.004 * h, height: 1.4 * artistSize)
			transport = CGPoint(x: w / 2, y: max(0.67 * h, artist.maxY + playButton))
			tools = CGPoint(x: w / 2, y: 0.905 * h)
		case .art:
			if fills {
				cover = square(unit, middle: h / 2)
			} else {
				let side = min(0.545 * h, 0.86 * w)
				cover = band(side, top: 0.14 * h, height: side)
				coverRadius = 0.07 * side
				titleSize = 0.026 * unit
				artistSize = 0.019 * unit
				title = band(0.8 * w, top: cover.maxY + 0.035 * h - 0.7 * titleSize, height: 1.4 * titleSize)
				artist = band(0.8 * w, top: title.maxY + 0.006 * h, height: 1.4 * artistSize)
			}
			transport = CGPoint(x: w / 2, y: 0.885 * h)
			tools = CGPoint(x: w / 2, y: 0.956 * h)
		case .lyrics:
			coverRadius = 0.024 * unit
			if w >= Self.wide * h {
				cover = CGRect(x: 0.05 * w, y: 0.05 * h, width: 0.32 * w, height: 0.92 * h)
				lyrics = CGRect(x: 0.4 * w, y: 0.08 * h, width: 0.44 * w, height: 0.84 * h)
				transport = CGPoint(x: cover.midX, y: cover.minY + 0.85 * cover.height)
				tools = CGPoint(x: cover.midX, y: cover.minY + 0.93 * cover.height)
			} else {
				cover = CGRect(x: 0.06 * w, y: 0.04 * h, width: 0.88 * w, height: 0.36 * h)
				lyrics = CGRect(x: 0.06 * w, y: 0.43 * h, width: 0.88 * w, height: 0.41 * h)
				transport = CGPoint(x: w / 2, y: 0.885 * h)
				tools = CGPoint(x: w / 2, y: 0.956 * h)
			}
		case .clock:
			// as on the lock screen of a Mac, with the words large below as its wallpaper
			date = band(0.8 * w, top: 0.105 * h - 0.018 * unit, height: 0.036 * unit)
			// the height of the digits
			clock = band(0.9 * w, top: 0.135 * h, height: 0.12 * h)
			lyrics = band(min(0.92 * w, 1.5 * h), top: 0.3 * h, height: 0.54 * h)
			transport = CGPoint(x: w / 2, y: 0.885 * h)
			tools = CGPoint(x: w / 2, y: 0.956 * h)
		case .closed, .denied:
			titleSize = 0.028 * unit
			artistSize = 0.018 * unit
			mark = square(0.09 * unit, middle: 0.35 * h)
			title = band(0.8 * w, top: 0.43 * h, height: 1.4 * titleSize)
			artist = band(min(0.8 * w, unit), top: title.maxY + 0.025 * h, height: 6 * artistSize)
			action = CGPoint(x: w / 2, y: artist.maxY + 0.06 * h)
			tools = CGPoint(x: w / 2, y: 0.93 * h)
		}
	}

	/// Where the settings panel goes, in screen coordinates with y up: beside the stage where the
	/// display has room, else inside it on the side the words are not on.
	public static func panel(_ size: CGSize, beside stage: CGRect, on screen: CGRect, words: CGRect?) -> CGRect {
		let margin: CGFloat = 12
		func at(_ x: CGFloat, _ height: CGFloat) -> CGRect {
			let y = max(min(stage.maxY - 44, screen.maxY) - height, screen.minY)
			return CGRect(x: x, y: y, width: size.width, height: height)
		}
		let full = min(size.height, screen.height)
		if stage.maxX + margin + size.width <= screen.maxX { return at(stage.maxX + margin, full) }
		if stage.minX - margin - size.width >= screen.minX { return at(stage.minX - margin - size.width, full) }
		// inside, short enough to leave the rows of buttons at the foot of the stage in reach
		let height = min(full, max(stage.height * 0.78, 360))
		let left = at(max(stage.minX + margin, screen.minX), height)
		let right = at(min(stage.maxX, screen.maxX) - margin - size.width, height)
		guard let words else { return left }
		func covered(_ frame: CGRect) -> CGFloat {
			let shared = frame.intersection(words)
			return shared.isNull ? 0 : shared.width * shared.height
		}
		return covered(right) < covered(left) ? right : left
	}

	/// Frames of a row of buttons, centred on `middle`.
	public func row(_ sizes: [CGSize], at middle: CGPoint) -> [CGRect] {
		var x = middle.x - (sizes.reduce(0) { $0 + $1.width } + gap * CGFloat(sizes.count - 1)) / 2
		return sizes.map { size in
			defer { x += size.width + gap }
			return CGRect(x: x, y: middle.y - size.height / 2, width: size.width, height: size.height)
		}
	}
}
