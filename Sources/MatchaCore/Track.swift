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
}
