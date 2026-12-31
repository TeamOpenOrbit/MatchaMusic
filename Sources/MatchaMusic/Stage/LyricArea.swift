import AppKit
import MatchaCore

/// The layer of the stage that holds the words of the song playing now. A new song gets a new `LyricView`.
@MainActor final class LyricArea: NSView {
	private(set) var view: LyricView?
	private var song: LyricSong?
	private var playback: Playback?

	override var isFlipped: Bool { true }

	/// `area` is where the words may stand, in heights of this view from its top left.
	func show(_ song: LyricSong, playback: Playback, colors: [SIMD3<Float>], area: CGRect) {
		var isNews = playback != self.playback
		self.playback = playback
		if song != self.song {
			self.song = song
			view?.removeFromSuperview()
			let made = LyricView(song: song, colors: colors, kind: .stack, area: area) { [weak self] clock in
				self?.playback?.position(at: .now + .seconds(clock - CACurrentMediaTime())) ?? 0
			}
			made.frame = bounds
			made.autoresizingMask = [.width, .height]
			addSubview(made)
			view = made
			isNews = true
		}
		view?.colors = colors
		view?.area = area
		guard isNews else { return }
		let isPlaying = if case .playing = playback { true } else { false }
		view?.follow(playing: isPlaying)
	}

	override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
