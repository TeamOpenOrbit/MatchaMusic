import MatchaCore
import QuartzCore
import SwiftUI

/// The timed lines of a song; nil when there are none.
typealias LyricsSource = @Sendable (Track) async throws -> [Line]?

enum Lyrics: Equatable {
	case loading
	case words([Word])
	case none, failed
}

/// Runs `show` now, and again after anything it read has changed.
@MainActor func keepShowing(_ show: @escaping @MainActor @Sendable () -> Void) {
	withObservationTracking {
		show()
	} onChange: {
		Task { @MainActor in keepShowing(show) }
	}
}

/// What the stage window shows: the player's reports and the person's actions, and what was fetched
/// for the song.
@MainActor @Observable final class StageModel {
	private(set) var state = StageState()
	private(set) var lyrics = Lyrics.loading
	private(set) var cover: Cover?
	/// Nobody sings right now.
	private(set) var isArt = true
	/// Seconds the person has moved the lyrics of this song ahead.
	var lyricOffset = 0.0 {
		didSet { if lyricOffset != oldValue { arrange() } }
	}
	/// The window is there to be seen; nothing is fetched while it is not.
	var isShown = false {
		didSet { if isShown != oldValue { fetch() } }
	}

	@ObservationIgnored let player: any Player
	@ObservationIgnored private let source: LyricsSource
	@ObservationIgnored private let retryAfter: Duration
	/// Whose lyrics and cover are here or on their way; a reply for any other is dropped.
	@ObservationIgnored private var lyricsFor: Track?
	@ObservationIgnored private var lyricsTask: Task<Void, Never>?
	@ObservationIgnored private var coverFor: String?
	@ObservationIgnored private var coverTask: Task<Void, Never>?
	@ObservationIgnored private var layoutTask: Task<Void, Never>?

	init(player: any Player, lyrics: @escaping LyricsSource, retryAfter: Duration = .seconds(15)) {
		self.player = player
		source = lyrics
		self.retryAfter = retryAfter
	}

	var screen: StageScreen { state.screen(art: isArt) }

	/// The words are to be seen: on the stage, or in the clock scene while somebody sings.
	var isSinging: Bool { screen == .lyrics || screen == .clock && !isArt }

	func follow() {
		let states = player.playback
		Task { [weak self] in
			for await playback in states { self?.update(playback) }
		}
	}

	func update(_ playback: Playback) {
		state.update(playback)
		fetch()
		arrange()
	}

	func enter() {
		state.enter()
		fetch()
		arrange()
	}

	func leave() {
		state.leave()
		arrange()
	}

	func toggleClock() {
		state.toggleClock()
		fetch()
		arrange()
	}

	func send(_ command: Command) {
		Task {
			do { try await player.send(command) } catch { NSLog("Music command failed: %@", String(describing: error)) }
		}
	}

	func play(_ playlist: Playlist) {
		enter()
		send(.play(playlist: playlist.id))
	}

	private func fetch() {
		let track = state.playback?.track
		if track != lyricsFor {
			lyricsTask?.cancel()
			(lyricsFor, lyrics) = (nil, .loading)
		}
		guard let track, isShown else {
			// a lookup that keeps failing does not go on behind a closed window
			if lyrics == .failed {
				lyricsTask?.cancel()
				(lyricsFor, lyrics) = (nil, .loading)
			}
			return
		}
		if coverFor != track.id { loadCover(of: track) }
		// only the stage sends a title out, and a stream can report its length late
		if lyricsFor == nil, state.isOpen, track.duration > 0 { loadLyrics(of: track) }
	}

	private func loadLyrics(of track: Track) {
		lyricsFor = track
		lyricsTask = Task { [weak self, source, retryAfter] in
			while !Task.isCancelled {
				let found: Lyrics
				do {
					let words = try await sungWords(source(track) ?? [])
					found = words.isEmpty ? .none : .words(words)
				} catch {
					found = .failed
				}
				guard !Task.isCancelled, self?.lyricsFor == track else { return }
				self?.lyrics = found
				self?.arrange()
				guard found == .failed else { return }
				try? await Task.sleep(for: retryAfter)
			}
		}
	}

	private func loadCover(of track: Track) {
		coverFor = track.id
		coverTask?.cancel()
		coverTask = Task { [weak self, player] in
			await askForCover(of: track.id, from: player) { data in
				let cover = await Cover.make(id: track.id, title: track.title, data: data)
				guard !Task.isCancelled, let self, self.coverFor == track.id else { return }
				if data != nil || self.cover?.id != track.id { self.cover = cover }
			}
		}
	}

	/// Picks the layout for now and wakes again when the song may change it.
	private func arrange() {
		layoutTask?.cancel()
		guard state.isOpen, case .words(let words) = lyrics, let playback = state.playback else {
			if !isArt { isArt = true }
			return
		}
		let time = playback.position(at: .now) + lyricLead + lyricOffset
		let (art, next) = artAt(words, at: time)
		if art != isArt { isArt = art }
		guard case .playing = playback, let next else { return }
		layoutTask = Task { [weak self] in
			try? await Task.sleep(for: .seconds(next - time + 0.005))
			if !Task.isCancelled { self?.arrange() }
		}
	}
}
