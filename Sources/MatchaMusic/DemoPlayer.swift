import AppKit
import MatchaCore

/// Made-up songs for `--demo`: it needs no permission, sends nothing out and never touches Music.
actor DemoPlayer: Player {
	struct Song: Sendable {
		let track: Track
		let background, shape: SIMD3<Float>
		/// LRC text, or nil for a song without lyrics.
		let lyrics: String?

		init(_ id: String, _ title: String, background: SIMD3<Float>, shape: SIMD3<Float>, lyrics: String? = nil) {
			track = Track(id: id, title: title, artist: "Demo Band", album: "Demo", genre: "Pop", duration: 60)
			self.background = background
			self.shape = shape
			self.lyrics = lyrics
		}
	}

	static let songs = [
		Song(
			"D000000000000001", "Berry Evening", background: [0.86, 0.08, 0.36], shape: [1, 0.55, 0.68],
			lyrics: """
				[00:06.00]The kettle hums a little song
				[00:09.00]while evening folds the light away
				[00:12.20]I leave the window open wide
				[00:15.60]and let the berry colours stay
				[00:19.00]
				[00:29.00]So slow, so slow, the night comes in
				[00:33.00]it takes a chair beside the door
				[00:37.00]we count the lanterns one by one
				[00:41.00]until we cannot count them more
				[00:45.50]
				"""),
		Song(
			"D000000000000002", "두 개의 등불", background: [0.96, 0.52, 0.06], shape: [0.08, 0.32, 0.92],
			lyrics: """
				[00:02.00]창가에 작은 불을 켜 두고
				[00:05.20]식은 차를 다시 데워
				[00:08.40]너의 발소리를 닮은 빗소리에
				[00:12.00]한참을 귀 기울였어
				[00:15.60]
				[00:17.00]두 개의 등불이 나란히
				[00:20.40]밤새 서로를 비추고
				[00:23.80]말없이 앉아 있어도
				[00:27.20]그걸로 충분한 저녁
				[00:31.00]
				[00:38.00]천천히 흔들리는 그림자
				[00:42.00]벽 위에서 손을 잡고
				[00:46.00]아침이 올 때까지
				[00:50.00]우리는 여기 있을게
				[00:55.00]
				"""),
		Song("D000000000000003", "Graphite Rain", background: [0.32, 0.32, 0.33], shape: [0.68, 0.68, 0.66]),
	]

	private static let lists = [
		("D0000000000000A1", "데모 전체", [0, 1, 2]),
		("D0000000000000A2", "비 오는 밤 (가사 없음)", [2]),
	]

	private enum State { case playing, paused, stopped }

	/// The songs to play, and whether to start over after the last one.
	private var queue = lists[0].2
	private var repeats = true
	private var index = 0
	private var state = State.playing
	/// Where the song was at `since`.
	private var position = 0.0
	private var since = ContinuousClock.now
	private var started = false
	private var current: Playback?
	private var subscribers: [AsyncStream<Playback>.Continuation] = []
	private var songEnd: Task<Void, Never>?

	static func lines(for track: Track) -> [Line]? {
		songs.first { $0.track.id == track.id }?.lyrics.map(parseLrc)
	}

	func start() {
		guard !started else { return }
		started = true
		since = .now
		publish()
	}

	nonisolated var playback: AsyncStream<Playback> {
		let (stream, continuation) = AsyncStream.makeStream(of: Playback.self, bufferingPolicy: .bufferingNewest(1))
		Task { await subscribe(continuation) }
		return stream
	}

	private func subscribe(_ continuation: AsyncStream<Playback>.Continuation) {
		subscribers.append(continuation)
		if let current { continuation.yield(current) }
	}

	private var song: Song { Self.songs[queue[index]] }

	private func now() -> Double {
		state == .playing ? min(position + (.now - since) / .seconds(1), song.track.duration) : position
	}

	private func publish() {
		songEnd?.cancel()
		let value: Playback =
			switch state {
			case .stopped: .stopped
			case .paused: .paused(song.track, at: position)
			case .playing: .playing(song.track, position: position, readAt: since)
			}
		current = value
		subscribers.forEach { $0.yield(value) }
		guard state == .playing else { return }
		songEnd = Task {
			try? await Task.sleep(for: .seconds(song.track.duration - position))
			if !Task.isCancelled { skip(1) }
		}
	}

	private func skip(_ step: Int) {
		let next = index + step
		if state == .stopped {
			(index, state) = (0, .playing)
		} else if next >= queue.count && !repeats {
			(index, state) = (0, .stopped)
		} else {
			index = (next + queue.count) % queue.count
		}
		(position, since) = (0, .now)
		publish()
	}

	func artwork(of id: String) -> Data? {
		Self.songs.first { $0.track.id == id }.flatMap(Self.cover)
	}

	func playlists() -> [Playlist] {
		Self.lists.map { Playlist(id: $0.0, name: $0.1, count: $0.2.count) }
	}

	func send(_ command: Command) {
		switch command {
		case .playPause:
			if state == .stopped { return skip(0) }
			position = now()
			state = state == .playing ? .paused : .playing
			since = .now
		case .previous: return skip(-1)
		case .next: return skip(1)
		case .seek(let seconds):
			guard state != .stopped, seconds.isFinite else { return }
			position = min(max(now() + seconds, 0), song.track.duration)
			since = .now
		case .play(let id):
			guard let list = Self.lists.first(where: { $0.0 == id }) else { return }
			queue = list.2
			repeats = list.2.count > 1
			(index, state, position, since) = (0, .playing, 0, .now)
		case .open: return
		}
		publish()
	}

	/// A disc on a plain ground, as PNG.
	static func cover(of song: Song) -> Data? {
		guard let space = CGColorSpace(name: CGColorSpace.sRGB),
			let context = CGContext(
				data: nil, width: 600, height: 600, bitsPerComponent: 8, bytesPerRow: 0, space: space,
				bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
		else { return nil }
		func fill(_ color: SIMD3<Float>) {
			context.setFillColor(red: CGFloat(color.x), green: CGFloat(color.y), blue: CGFloat(color.z), alpha: 1)
		}
		fill(song.background)
		context.fill(CGRect(x: 0, y: 0, width: 600, height: 600))
		fill(song.shape)
		context.fillEllipse(in: CGRect(x: 130, y: 130, width: 340, height: 340))
		return context.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
	}
}
