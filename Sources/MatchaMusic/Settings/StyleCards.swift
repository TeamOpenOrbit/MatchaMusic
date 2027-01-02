import AppKit
import MatchaCore

extension LyricStyleKind {
	/// `zoom` is for a style whose words are too small to make out on a card.
	var card: (name: String, zoom: Double?) {
		switch self {
		case .stack: (String(localized: "스택"), nil)
		case .bent: (String(localized: "휜 스택"), nil)
		case .constellation: (String(localized: "별자리"), 2.2)
		}
	}
}

extension BoxShape {
	var name: String {
		switch self {
		case .plain: String(localized: "기본")
		case .bolt: String(localized: "번개")
		case .burst: String(localized: "폭발")
		case .crown: String(localized: "왕관")
		case .teeth: String(localized: "톱니")
		case .cloud: String(localized: "구름")
		case .ticket: String(localized: "티켓")
		case .slant: String(localized: "기울임")
		case .bevel: String(localized: "깎임")
		case .scoop: String(localized: "오목")
		}
	}
}

/// Made-up words that are sung over and over, in seconds.
private func loop(_ parts: [(String, Double, Double)]) -> LyricSong {
	LyricSong(words: parts.map { Word(text: $0.0, start: $0.1, end: $0.1 + $0.2) }, genre: "Pop", seed: 7)
}

/// A choice drawn as it will look: a short lyric on the stage's own renderer, under its name. The words
/// are drawn only while the card can be seen.
final class CardButton: NSButton {
	// one line for all five words, so that a translation can order them; the spaces part them
	static let styleSong = loop(
		zip(String(localized: "달빛 아래 천천히 걷는 밤").split(separator: " "), [(0.2, 0.45), (0.7, 0.4), (1.2, 1.1), (2.4, 0.4), (2.9, 0.9)])
			.map { (String($0), $1.0, $1.1) })
	static let shapeSong = loop([(String(localized: "가사"), 0.3, 1.2)])
	private static let caption: CGFloat = 18

	let preview: LyricView
	private let label = NSTextField(labelWithString: "")
	private let size: NSSize
	private let still: Bool
	/// The moment a card that may not move shows.
	private let pose: Double
	var isChosen = false { didSet { paint() } }

	/// `area` is where the words stand, in heights of the preview.
	init(_ name: String, song: LyricSong, kind: LyricStyleKind, area: CGRect, size: NSSize, still: Bool) {
		self.size = size
		self.still = still
		let length = (song.words.last?.end ?? 0) + 1
		let pose = (song.words.last?.start ?? 0) + 0.3
		self.pose = pose
		preview = LyricView(song: song, colors: [], kind: kind, area: area) { clock in
			still ? pose : clock.truncatingRemainder(dividingBy: length)
		}
		super.init(frame: NSRect(origin: .zero, size: size))
		title = ""
		isBordered = false
		setButtonType(.momentaryChange)
		wantsLayer = true
		layer?.backgroundColor = .black
		layer?.cornerRadius = 8
		preview.frameRate = 30
		preview.reduceMotion = still
		preview.frame = NSRect(x: 0, y: Self.caption, width: size.width, height: size.height - Self.caption)
		label.stringValue = name
		label.alignment = .center
		label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
		label.frame = NSRect(x: 0, y: 3, width: size.width, height: Self.caption - 2)
		label.cell?.setAccessibilityElement(false)
		addSubview(preview)
		addSubview(label)
		setAccessibilityLabel(name)
		cell?.setAccessibilityLabel(name)
		cell?.setAccessibilityRole(.radioButton)
		widthAnchor.constraint(equalToConstant: size.width).isActive = true
		heightAnchor.constraint(equalToConstant: size.height).isActive = true
		paint()
	}

	@available(*, unavailable) required init?(coder: NSCoder) { nil }

	override var intrinsicContentSize: NSSize { size }
	// the preview and the name are decoration: the card takes the click
	override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

	private func paint() {
		layer?.borderWidth = isChosen ? 2 : 1
		layer?.borderColor = isChosen ? NSColor.controlAccentColor.cgColor : CGColor(gray: 1, alpha: 0.18)
		label.textColor = isChosen ? .labelColor : .secondaryLabelColor
		cell?.setAccessibilityValue(isChosen ? 1 : 0)
	}

	func show(colors: [SIMD3<Float>], look: Look) {
		preview.colors = colors
		preview.look = look
		// a still card is drawn once and then sleeps
		preview.follow(playing: !still)
	}
}
