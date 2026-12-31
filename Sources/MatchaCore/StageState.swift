import Foundation

public enum StageScreen: Equatable, Sendable {
	case closed, denied, start
	/// The stage, with the cover beside the words.
	case lyrics
	/// The stage, with the cover alone.
	case art

	public var isStage: Bool { self == .lyrics || self == .art }
}

/// What the player and the person have done, as far as it decides what is on screen.
public struct StageState: Equatable, Sendable {
	public private(set) var playback: Playback?
	/// The stage is open, in front of the start screen.
	public private(set) var isOpen = false
	/// The song during which the stage was left: it stays left until another one.
	private var left: String?

	public init() {}

	public mutating func update(_ new: Playback) {
		playback = new
		switch new {
		case .closed, .denied, .stopped: (isOpen, left) = (false, nil)
		// a pause keeps whatever is on screen
		case .paused(let track, _): if track.id != left { left = nil }
		case .playing(let track, _, _): if track.id != left { (isOpen, left) = (true, nil) }
		}
	}

	/// A click on the cover, a playlist, or the menu.
	public mutating func enter() {
		left = nil
		if playback?.track != nil { isOpen = true }
	}

	/// Esc.
	public mutating func leave() {
		left = playback?.track?.id
		isOpen = false
	}

	public var isDimmed: Bool {
		if case .paused = playback { isOpen } else { false }
	}

	public func screen(art: Bool) -> StageScreen {
		switch playback {
		case .closed: .closed
		case .denied: .denied
		default: isOpen ? (art ? .art : .lyrics) : .start
		}
	}
}

/// Seconds before the first word that the cover starts to step aside; the move takes as long.
public let stageMove = 0.6

/// Whether nobody sings, so that the cover stands alone at `time`, and the next song time at which that may change.
public func artAt(_ words: [Word], at time: Double) -> (art: Bool, next: Double?) {
	let art = words.isEmpty || quietAt(words, wordIndex(words, at: time), at: time, until: stageMove)
	let edges = words.flatMap { [$0.start - stageMove, $0.end + quietDelay] }
	return (art, edges.filter { $0 > time }.min())
}
