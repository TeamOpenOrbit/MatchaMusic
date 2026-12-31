public struct Track: Equatable, Sendable {
	public let id, title, artist, album, genre: String
	/// Seconds; 0 when Music does not know it.
	public let duration: Double

	public init(id: String, title: String, artist: String, album: String, genre: String, duration: Double) {
		self.id = id
		self.title = title
		self.artist = artist
		self.album = album
		self.genre = genre
		self.duration = duration
	}

	/// The same for the same title and artist at every launch.
	public var seed: UInt64 { textSeed(title + "\n" + artist) }
	/// What the song's own time offset is filed under; the title itself is not written down.
	public var key: String { String(seed, radix: 16) }
}

public enum Playback: Equatable, Sendable {
	case closed, denied, stopped
	case paused(Track, at: Double)
	case playing(Track, position: Double, readAt: ContinuousClock.Instant)

	public var track: Track? {
		switch self {
		case .closed, .denied, .stopped: nil
		case .paused(let track, _), .playing(let track, _, _): track
		}
	}

	public var isPlaying: Bool { if case .playing = self { true } else { false } }

	/// Seconds into the song; the clock fills the time since the last reading.
	public func position(at now: ContinuousClock.Instant) -> Double {
		switch self {
		case .closed, .denied, .stopped: return 0
		case .paused(_, let position): return position
		case .playing(let track, let position, let readAt):
			let position = position + (now - readAt) / .seconds(1)
			return track.duration > 0 ? min(position, track.duration) : position
		}
	}

	/// Whether this reading shows anything `old` does not already say. A playing song moves by itself,
	/// so only a position the clock did not predict counts.
	public func isNews(after old: Playback) -> Bool {
		guard case .playing(let track, let position, let readAt) = self, case .playing = old else { return self != old }
		return track != old.track || abs(position - old.position(at: readAt)) > 0.05
	}
}
