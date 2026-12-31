import AppKit
import MatchaCore

/// What the lyric view is given about the song on stage.
struct LyricSong: Equatable {
	let words: [Word]
	/// `position(at:)` gives the song time at any clock time; add `lyricLead` before asking for a layout.
	let playback: Playback
	/// The three album colours, the strongest first.
	let colors: [SIMD3<Float>]
	let genre: String
	/// The same for the same song at every launch.
	let seed: UInt64
	/// The rectangle of this view in the window, in window heights from the top left.
	let area: CGRect
}

/// The space the words have. It is the only place that knows what draws them.
@MainActor final class LyricArea: NSView {
	/// The one way in: the view that draws the words takes over here, and `nil` means draw nothing.
	var song: LyricSong? {
		didSet { if song != oldValue { showCurrentWord() } }
	}

	// stands in for the lyric view: the current word as plain text
	private let word = NSTextField(labelWithString: "")
	private var next: Task<Void, Never>?

	init() {
		super.init(frame: .zero)
		word.alignment = .center
		word.textColor = .white
		word.lineBreakMode = .byTruncatingTail
		addSubview(word)
	}

	@available(*, unavailable) required init?(coder: NSCoder) { nil }

	override func hitTest(_ point: NSPoint) -> NSView? { nil }

	override func layout() {
		super.layout()
		word.font = .systemFont(ofSize: max(24, bounds.height * 0.11), weight: .bold)
		let height = word.intrinsicContentSize.height
		word.frame = NSRect(x: 0, y: (bounds.height - height) / 2, width: bounds.width, height: height)
	}

	private func showCurrentWord() {
		next?.cancel()
		guard let song else { return word.stringValue = "" }
		let time = song.playback.position(at: .now) + lyricLead
		let index = wordIndex(song.words, at: time)
		word.stringValue = index.map { quietAt(song.words, $0, at: time) ? "" : song.words[$0].text } ?? ""
		let following = index.map { $0 + 1 } ?? 0
		guard case .playing = song.playback, following < song.words.count else { return }
		let wait = song.words[following].start - time
		next = Task { [weak self] in
			try? await Task.sleep(for: .seconds(wait + 0.005))
			if !Task.isCancelled { self?.showCurrentWord() }
		}
	}
}
