import AppKit
import MatchaCore

struct Playlist: Equatable, Sendable {
	let id, name: String
	let count: Int
}

enum Command: Equatable, Sendable {
	case playPause, previous, next
	case seek(by: Double)
	case play(playlist: String)
	case open
}

protocol Player: Sendable {
	/// Begins to follow the player; calling it again does nothing.
	func start() async
	/// Every access is a new stream that starts with what is known now.
	var playback: AsyncStream<Playback> { get }
	func artwork(of id: String) async throws -> Data?
	func playlists() async throws -> [Playlist]
	func send(_ command: Command) async throws
}

enum MusicError: Error, Equatable {
	case notRunning, notAllowed, badValue
	/// Any other AppleScript or Apple Event error number.
	case script(Int)

	init(code: Int) {
		switch code {
		case procNotFound: self = .notRunning
		case errAEEventNotPermitted: self = .notAllowed
		default: self = .script(code)
		}
	}
}

/// Apple Music through AppleScript. Only `send(.open)` may launch it.
actor MusicApp: Player {
	static let bundleID = "com.apple.Music"

	// NSAppleScript is not thread safe, and an Apple Event blocks its thread: both stay on this queue
	private let queue = DispatchSerialQueue(label: "MatchaMusic.music")
	nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

	private let isRunning: @Sendable () -> Bool
	private let execute: @Sendable (String) throws -> NSAppleEventDescriptor
	private var current: Playback?
	private var subscribers: [AsyncStream<Playback>.Continuation] = []
	private var nextRead: Task<Void, Never>?
	private var lastArtwork: (id: String, data: Data)?
	private var relay: Relay?

	init(
		isRunning: @escaping @Sendable () -> Bool = MusicApp.musicIsRunning,
		execute: @escaping @Sendable (String) throws -> NSAppleEventDescriptor = MusicApp.appleScript
	) {
		self.isRunning = isRunning
		self.execute = execute
	}

	func start() {
		guard relay == nil else { return }
		let relay = Relay(self)
		self.relay = relay
		// AppKit holds distributed notifications back from an inactive app, and a menu bar app is never active
		DistributedNotificationCenter.default().addObserver(
			relay, selector: #selector(Relay.noticed), name: Notification.Name("com.apple.Music.playerInfo"),
			object: nil, suspensionBehavior: .deliverImmediately)
		for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
			NSWorkspace.shared.notificationCenter.addObserver(relay, selector: #selector(Relay.noticed), name: name, object: nil)
		}
		refresh()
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
		if let current, !value.isNews(after: current) { return }
		current = value
		subscribers = subscribers.filter { if case .terminated = $0.yield(value) { false } else { true } }
	}

	func noticed(stopped: Bool) {
		// Music announces "Stopped" while it quits, and asking it anything then can launch it again
		if stopped, current != .denied, isRunning() {
			nextRead?.cancel()
			publish(.stopped)
		} else {
			refresh()
		}
	}

	func refresh() {
		nextRead?.cancel()
		var failed = false
		do {
			let reply = try run(Scripts.read)
			if let value = Self.playback(from: reply, readAt: .now) { publish(value) } else { failed = true }
		} catch MusicError.notRunning {
			publish(.closed)
			// just launched, not answering yet
			failed = isRunning()
		} catch MusicError.notAllowed {
			publish(.denied)
		} catch {
			NSLog("Music read failed: %@", String(describing: error))
			failed = true
		}
		// seeking may send no notification, and neither does allowing access in System Settings
		let poll = switch current {
		case .playing, .denied: true
		default: false
		}
		guard failed || poll else { return }
		nextRead = Task {
			try? await Task.sleep(for: .seconds(2))
			if !Task.isCancelled { refresh() }
		}
	}

	func artwork(of id: String) throws -> Data? {
		if let lastArtwork, lastArtwork.id == id { return lastArtwork.data }
		let script = try Scripts.artwork(of: id)
		let data: Data
		do { data = try run(script).data } catch MusicError.notRunning { return nil }
		guard !data.isEmpty else { return nil }
		lastArtwork = (id, data)
		return data
	}

	func playlists() throws -> [Playlist] {
		let reply: NSAppleEventDescriptor
		do { reply = try run(Scripts.playlists) } catch MusicError.notRunning { return [] }
		return reply.items.compactMap { item in
			let fields = item.items
			guard fields.count == 3, let id = fields[0].stringValue, let name = fields[1].stringValue else { return nil }
			return Playlist(id: id, name: name, count: Int(fields[2].int32Value))
		}
	}

	func send(_ command: Command) async throws {
		guard let script = try Scripts.command(command) else {
			guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else { throw MusicError.notRunning }
			let configuration = NSWorkspace.OpenConfiguration()
			configuration.activates = false
			_ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
			return
		}
		_ = try run(script)
		refresh()
	}

	/// The only way to a script, so none can launch Music.
	private func run(_ script: String) throws -> NSAppleEventDescriptor {
		guard isRunning() else { throw MusicError.notRunning }
		return try execute(script)
	}

	/// Where a refused permission is given back.
	static func openAutomationSettings() {
		NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
	}

	static func musicIsRunning() -> Bool {
		NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).contains { !$0.isTerminated }
	}

	static func appleScript(_ source: String) throws -> NSAppleEventDescriptor {
		// waits for the user's answer the first time, without the time limit a script has
		let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
		let status = AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, true)
		guard status == noErr else { throw MusicError(code: Int(status)) }
		var error: NSDictionary?
		guard let reply = NSAppleScript(source: source)?.executeAndReturnError(&error), error == nil else {
			throw MusicError(code: error?[NSAppleScript.errorNumber] as? Int ?? 0)
		}
		return reply
	}

	/// nil when the reading is not usable and has to be taken again.
	static func playback(from reply: NSAppleEventDescriptor, readAt: ContinuousClock.Instant) -> Playback? {
		let fields = reply.items
		switch fields.first?.stringValue {
		case "closed": return .closed
		case "stopped": return .stopped
		case let state? where (state == "paused" || state == "playing") && fields.count == 8:
			let text = fields[2...6].map { $0.stringValue ?? "" }
			// "missing value" reads as 0
			let position = fields[1].doubleValue
			let track = Track(
				id: text[0], title: text[1], artist: text[2], album: text[3], genre: text[4], duration: fields[7].doubleValue)
			return state == "paused" ? .paused(track, at: position) : .playing(track, position: position, readAt: readAt)
		default: return nil
		}
	}
}

private extension NSAppleEventDescriptor {
	var items: [NSAppleEventDescriptor] {
		numberOfItems > 0 ? (1...numberOfItems).compactMap { atIndex($0) } : []
	}
}

private final class Relay: NSObject, Sendable {
	private let music: MusicApp

	init(_ music: MusicApp) { self.music = music }

	@objc func noticed(_ notification: Notification) {
		let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
		if let app, app.bundleIdentifier != MusicApp.bundleID { return }
		let stopped = notification.userInfo?["Player State"] as? String == "Stopped"
		Task { await music.noticed(stopped: stopped) }
	}
}

enum Scripts {
	// the position is read late in the script, so the time taken when it returns is close to it
	static let read = tell("""
		if player state is stopped then return {"stopped"}
		set s to "playing"
		if player state is paused then set s to "paused"
		try
			set t to properties of current track
			set p to player position
			if persistent ID of current track is not persistent ID of t then return {"changed"}
		on error number -1728
			return {"stopped"}
		end try
		return {s, p, persistent ID of t, name of t, artist of t, album of t, genre of t, duration of t}
		""", otherwise: #"{"closed"}"#)

	static let playlists = tell("""
		set found to {}
		repeat with p in playlists
			if special kind of p is none then
				set n to count of tracks of p
				if n > 0 then set end of found to {persistent ID of p, name of p, n}
			end if
		end repeat
		return found
		""", otherwise: "{}")

	/// "" unless the current track is still the asked one, before and after reading its artwork.
	static func artwork(of id: String) throws -> String {
		let id = try hex(id)
		return tell("""
			if player state is stopped then return ""
			if persistent ID of current track is not "\(id)" then return ""
			if (count of artworks of current track) is 0 then return ""
			set art to raw data of artwork 1 of current track
			if persistent ID of current track is not "\(id)" then return ""
			return art
			""", otherwise: #""""#)
	}

	/// nil for `.open`, which is not a script.
	static func command(_ command: Command) throws -> String? {
		let body: String
		switch command {
		case .playPause: body = "playpause"
		case .previous: body = "previous track"
		case .next: body = "next track"
		case .seek(let seconds):
			guard seconds.isFinite else { throw MusicError.badValue }
			body = """
				if player state is stopped then return
				set p to (player position) + (\(seconds))
				if p < 0 then set p to 0
				set player position to p
				"""
		case .play(let id): body = "play (first playlist whose persistent ID is \"\(try hex(id))\")"
		case .open: return nil
		}
		return tell(body, otherwise: "false")
	}

	// ids go into the script text, so nothing but a persistent ID gets through
	private static func hex(_ id: String) throws -> String {
		guard id.count == 16, id.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { throw MusicError.badValue }
		return id
	}

	private static func tell(_ body: String, otherwise: String) -> String {
		"""
		if application id "\(MusicApp.bundleID)" is running then
			with timeout of 10 seconds
				tell application id "\(MusicApp.bundleID)"
					\(body)
				end tell
			end timeout
		else
			return \(otherwise)
		end if
		"""
	}
}
