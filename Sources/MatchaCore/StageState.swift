import Foundation

public enum StageScreen: Equatable, Sendable {
	case closed, denied, start
	/// The stage, with the cover beside the words.
	case lyrics
	/// The stage, with the cover alone.
	case art
	/// The stage as a clock, for a monitor left on.
	case clock

	public var isStage: Bool { self == .lyrics || self == .art || self == .clock }
}

/// What the player and the person have done, as far as it decides what is on screen.
public struct StageState: Equatable, Sendable {
	public private(set) var playback: Playback?
	/// The stage is open, in front of the start screen.
	public private(set) var isOpen = false
	/// The clock stands in front of whatever else would be there, until it is put away.
	public private(set) var isClock = false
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

	/// Somebody may be looking without touching the Mac: a song on the stage, or the clock with or without one.
	public var isWatched: Bool {
		if case .playing = playback { isClock || isOpen } else { isClock }
	}

	/// The button and the C key. The clock shows the words, so it opens the stage, and back there it goes.
	public mutating func toggleClock() {
		isClock.toggle()
		if isClock { enter() }
	}

	/// Esc: out of the clock to the stage, or out of the stage.
	public mutating func leave() {
		if isClock {
			isClock = false
			return
		}
		left = playback?.track?.id
		isOpen = false
	}

	public var isDimmed: Bool {
		if case .paused = playback { isOpen } else { false }
	}

	public func screen(art: Bool) -> StageScreen {
		if isClock { return .clock }
		return switch playback {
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
