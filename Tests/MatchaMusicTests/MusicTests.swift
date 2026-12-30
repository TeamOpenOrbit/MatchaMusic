import Foundation
import MatchaCore
import Synchronization
import Testing

@testable import MatchaMusic

private let song = Track(id: "00000000000000AA", title: "t", artist: "a", album: "b", genre: "g", duration: 100)

/// Music as the tests see it: whether it runs, what it answers, and which scripts reached it.
private final class Script: Sendable {
	struct State {
		var running = true
		var error: MusicError?
		var art = Data()
		var player = "stopped"
		var scripts: [String] = []
	}

	let state = Mutex(State())

	func app() -> MusicApp {
		MusicApp(
			isRunning: { self.state.withLock { $0.running } },
			execute: { source in
				let (error, art, player) = self.state.withLock { state in
					state.scripts.append(source)
					return (state.error, state.art, state.player)
				}
				if let error { throw error }
				if source.contains("raw data") { return NSAppleEventDescriptor(descriptorType: typeData, data: art)! }
				if player == "stopped" { return list(.init(string: player)) }
				return reply(player, position: .init(double: 1))
			})
	}

	var count: Int { state.withLock { $0.scripts.count } }
}

private func list(_ items: NSAppleEventDescriptor...) -> NSAppleEventDescriptor {
	let list = NSAppleEventDescriptor.list()
	for item in items { list.insert(item, at: 0) }
	return list
}

private func reply(_ state: String, position: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
	list(
		.init(string: state), position, .init(string: song.id), .init(string: song.title), .init(string: song.artist),
		.init(string: song.album), .init(string: song.genre), .init(double: song.duration))
}

private func first(of app: MusicApp) async -> Playback? {
	var states = app.playback.makeAsyncIterator()
	return await states.next()
}

@Test func aReadingThatAgreesWithTheClockIsNotNews() {
	let read = ContinuousClock.now
	let old = Playback.playing(song, position: 10, readAt: read)
	func reading(_ position: Double, of track: Track = song) -> Playback {
		.playing(track, position: position, readAt: read + .seconds(2))
	}
	#expect(!reading(12.04).isNews(after: old))
	#expect(!reading(11.96).isNews(after: old))
	#expect(reading(12.06).isNews(after: old))
	#expect(reading(27).isNews(after: old))
	let other = Track(id: "00000000000000BB", title: "u", artist: "a", album: "b", genre: "g", duration: 100)
	#expect(reading(12, of: other).isNews(after: old))
	#expect(Playback.paused(song, at: 12).isNews(after: old))
	#expect(!Playback.paused(song, at: 12).isNews(after: .paused(song, at: 12)))
}

@Test func aScriptReplyBecomesPlayback() {
	let read = ContinuousClock.now
	func parse(_ reply: NSAppleEventDescriptor) -> Playback? { MusicApp.playback(from: reply, readAt: read) }
	#expect(parse(reply("playing", position: .init(double: 12.5))) == .playing(song, position: 12.5, readAt: read))
	#expect(parse(reply("paused", position: .init(double: 3))) == .paused(song, at: 3))
	// "missing value", as Music answers while a stream loads
	#expect(parse(reply("paused", position: .init(typeCode: 0x6D73_6E67))) == .paused(song, at: 0))
	#expect(parse(list(.init(string: "stopped"))) == .stopped)
	#expect(parse(list(.init(string: "closed"))) == .closed)
	#expect(parse(list(.init(string: "changed"))) == nil)
}

@Test func nothingReachesAClosedMusic() async throws {
	let music = Script()
	music.state.withLock { $0.running = false }
	let app = music.app()
	await app.refresh()
	await app.noticed(stopped: true)
	#expect(await first(of: app) == .closed)
	#expect(try await app.artwork(of: song.id) == nil)
	#expect(try await app.playlists() == [])
	for command in [Command.playPause, .previous, .next, .seek(by: 15), .play(playlist: song.id)] {
		await #expect(throws: MusicError.notRunning) { try await app.send(command) }
	}
	#expect(music.count == 0)
}

@Test func aStoppedNoticeAsksMusicNothing() async {
	let music = Script()
	let app = music.app()
	await app.noticed(stopped: true)
	#expect(await first(of: app) == .stopped)
	#expect(music.count == 0)
}

@Test(.timeLimit(.minutes(1))) func deniedRecoversByItselfOnceAllowed() async {
	let music = Script()
	music.state.withLock { $0.error = .notAllowed }
	let app = music.app()
	var states = app.playback.makeAsyncIterator()
	await app.refresh()
	#expect(await states.next() == .denied)
	music.state.withLock { $0.error = nil }
	#expect(await states.next() == .stopped)
}

@Test(.timeLimit(.minutes(1))) func musicIsPolledOnlyWhilePlaying() async throws {
	let music = Script()
	music.state.withLock { $0.player = "playing" }
	let app = music.app()
	var states = app.playback.makeAsyncIterator()
	await app.refresh()
	#expect(await states.next()?.track == song)
	// no notification follows: only the poll can see this
	music.state.withLock { $0.player = "paused" }
	#expect(await states.next() == .paused(song, at: 1))
	let count = music.count
	try await Task.sleep(for: .seconds(2.5))
	#expect(music.count == count)
}

@Test func onlyArtworkThatCameBackIsKept() async throws {
	let music = Script()
	let app = music.app()
	#expect(try await app.artwork(of: song.id) == nil)
	music.state.withLock { $0.art = Data([1, 2, 3]) }
	#expect(try await app.artwork(of: song.id) == Data([1, 2, 3]))
	#expect(try await app.artwork(of: song.id) == Data([1, 2, 3]))
	#expect(music.count == 2)
}

@Test func onlyAPersistentIdEntersAScript() async {
	let music = Script()
	let app = music.app()
	for id in ["", "1234", #"" & (do shell script "true") & ""#, "００００００００００００００００"] {
		await #expect(throws: MusicError.badValue) { try await app.send(.play(playlist: id)) }
		await #expect(throws: MusicError.badValue) { try await app.artwork(of: id) }
	}
	await #expect(throws: MusicError.badValue) { try await app.send(.seek(by: .nan)) }
	#expect(music.count == 0)
}

// compiled, never run: running would change what the user hears
@MainActor @Test func everyScriptCompiles() throws {
	let commands: [Command] = [.playPause, .previous, .next, .seek(by: -15), .seek(by: 1e-7), .play(playlist: song.id)]
	let sources = try [Scripts.read, Scripts.playlists, Scripts.artwork(of: song.id)] + commands.compactMap(Scripts.command)
	#expect(sources.count == 9)
	for source in sources {
		var error: NSDictionary?
		#expect(NSAppleScript(source: source)?.compileAndReturnError(&error) == true, "\(source)\n\(error ?? [:])")
	}
}
