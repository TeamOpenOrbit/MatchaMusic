import MatchaCore
import Testing

private func track(duration: Double) -> Track {
	Track(id: "1", title: "t", artist: "a", album: "b", genre: "", duration: duration)
}

@Test func positionMovesOnlyWhilePlaying() {
	let read = ContinuousClock.now
	let later = read + .milliseconds(1500)
	#expect(abs(Playback.playing(track(duration: 100), position: 10, readAt: read).position(at: later) - 11.5) < 1e-9)
	#expect(Playback.paused(track(duration: 100), at: 10).position(at: later) == 10)
	#expect(Playback.stopped.position(at: later) == 0)
}

@Test func positionStopsAtTheEndOfTheSong() {
	let read = ContinuousClock.now
	#expect(Playback.playing(track(duration: 100), position: 99, readAt: read).position(at: read + .seconds(5)) == 100)
	// an unknown length must not pin the song at 0
	#expect(Playback.playing(track(duration: 0), position: 99, readAt: read).position(at: read + .seconds(5)) == 104)
}
