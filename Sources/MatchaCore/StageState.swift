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

/// What the stage window is doing, as far as the display and the other displays care.
public struct WindowState: Equatable, Sendable {
	public var isVisible, isMiniaturized, isHidden, canBeSeen: Bool

	public init(isVisible: Bool, isMiniaturized: Bool = false, isHidden: Bool = false, canBeSeen: Bool = true) {
		self.isVisible = isVisible
		self.isMiniaturized = isMiniaturized
		self.isHidden = isHidden
		self.canBeSeen = canBeSeen
	}

	/// Open, not in the Dock and not hidden with the app; other windows may still cover all of it.
	public var isUp: Bool { isVisible && !isMiniaturized && !isHidden }
}

extension StageState {
	/// Whether to hold the display on. `allowed` is the person's setting. A clock is only to be looked
	/// at, so it holds it while some of its window can be seen.
	public func holdsDisplay(window: WindowState, allowed: Bool, isLocked: Bool) -> Bool {
		isWatched && allowed && !isLocked && window.isUp && (!isClock || window.canBeSeen)
	}

	/// Where the words stand: on the stage's own display, `home`, and on which others, which get a
	/// window of their own. `choice` is the person's; with none that is connected, `home` it is.
	public func wordDisplays(
		choice: [String]?, connected: [String], home: String?, window: WindowState
	) -> (isOnStage: Bool, others: [String]) {
		let wanted = chosenScreens(choice, of: connected, automatic: home.map { [$0] } ?? [])
		// a clock without music has no words for another display to show
		return (home.map(wanted.contains) ?? true, isOpen && window.isUp ? wanted.filter { $0 != home } : [])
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
