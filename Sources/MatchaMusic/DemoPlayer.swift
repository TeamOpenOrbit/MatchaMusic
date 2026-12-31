import AppKit
import MatchaCore

/// Made-up songs for `--demo`: it needs no permission and never touches Music.
actor DemoPlayer: Player {
	struct Song: Sendable {
		let track: Track
		let background, shape: SIMD3<Float>

		init(_ id: String, _ title: String, background: SIMD3<Float>, shape: SIMD3<Float>) {
			track = Track(id: id, title: title, artist: "Demo Band", album: "Demo", genre: "Pop", duration: 180)
			self.background = background
			self.shape = shape
		}
	}

	static let songs = [
		Song("D000000000000001", "Berry Evening", background: [0.86, 0.08, 0.36], shape: [1, 0.55, 0.68]),
		Song("D000000000000002", "Two Lanterns", background: [0.96, 0.52, 0.06], shape: [0.08, 0.32, 0.92]),
		Song("D000000000000003", "Graphite Rain", background: [0.32, 0.32, 0.33], shape: [0.68, 0.68, 0.66]),
	]

	enum State: Equatable { case playing, paused, stopped }

	/// One round: a new song every 20 s, then a pause, the song going on, and a stop.
	static let steps: [(song: Int, state: State, seconds: Double)] = [
		(0, .playing, 20), (1, .playing, 20), (2, .playing, 20), (2, .paused, 5), (2, .playing, 5), (2, .stopped, 8),
	]

	private var current: Playback?
	private var subscribers: [AsyncStream<Playback>.Continuation] = []
	private var loop: Task<Void, Never>?

	func start() {
		guard loop == nil else { return }
		loop = Task {
			var position = 0.0
			var song = -1
			while !Task.isCancelled {
				for step in Self.steps {
					if step.song != song { (song, position) = (step.song, 0) }
					let track = Self.songs[step.song].track
					switch step.state {
					case .playing: publish(.playing(track, position: position, readAt: .now))
					case .paused: publish(.paused(track, at: position))
					case .stopped: publish(.stopped)
					}
					try? await Task.sleep(for: .seconds(step.seconds))
					if step.state == .playing { position += step.seconds }
				}
				song = -1
			}
		}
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

	private func publish(_ value: Playback) {
		current = value
		subscribers.forEach { $0.yield(value) }
	}

	func artwork(of id: String) -> Data? {
		Self.songs.first { $0.track.id == id }.flatMap(Self.cover)
	}

	func playlists() -> [Playlist] { [] }

	// shortcut: the demo runs by itself and ignores commands; answer them when a screen needs buttons to work
	func send(_ command: Command) {}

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
