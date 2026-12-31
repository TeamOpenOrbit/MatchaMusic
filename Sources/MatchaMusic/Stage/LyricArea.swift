import AppKit
import MatchaCore

/// The layer of the stage that holds the words of the song playing now. A new song gets a new `LyricView`.
@MainActor final class LyricArea: NSView {
	private(set) var view: LyricView?
	private var song: LyricSong?
	private var playback: Playback?

	override var isFlipped: Bool { true }

	private var offset = 0.0
	/// How far right words that were made larger may reach, in widths of the view.
	private static let edge: CGFloat = 0.97

	/// `area` is where the words may stand, in heights of this view from its top left.
	func show(_ song: LyricSong, playback: Playback, colors: [SIMD3<Float>], area: CGRect, look: Look, offset: Double) {
		// a long word is as wide as its room: a larger size needs more of it, and the room is to the right
		var area = area
		if let size = look.size, size > 1, bounds.height > 0 {
			let aspect = bounds.width / bounds.height
			// words in the middle stay there, as in the clock scene
			let isCentred = abs(area.midX - aspect / 2) < 0.001
			area.size.width = max(area.width, min(area.width * size, Self.edge * aspect - area.minX))
			if isCentred { area.origin.x = (aspect - area.width) / 2 }
		}
		var isNews = playback != self.playback || offset != self.offset
		(self.playback, self.offset) = (playback, offset)
		let kind = LyricStyleKind(look)
		if song != self.song {
			self.song = song
			view?.removeFromSuperview()
			let made = LyricView(song: song, colors: colors, kind: kind, area: area, look: look) { [weak self] clock in
				guard let self, let playback = self.playback else { return 0 }
				return playback.position(at: .now + .seconds(clock - CACurrentMediaTime())) + self.offset
			}
			made.frame = bounds
			made.autoresizingMask = [.width, .height]
			addSubview(made)
			view = made
			isNews = true
		}
		view?.look = look
		view?.kind = kind
		view?.colors = colors
		view?.area = area
		guard isNews else { return }
		let isPlaying = if case .playing = playback { true } else { false }
		view?.follow(playing: isPlaying)
	}

	override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
