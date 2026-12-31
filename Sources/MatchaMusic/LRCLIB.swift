import Foundation
import MatchaCore

enum LRCLIBError: Error, Equatable {
	case rateLimited
	case status(Int)
	case unreadable
}

/// Finds the timed lines of a track. Only its title and artist leave the Mac.
actor LRCLIB {
	typealias Fetch = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

	// lyrics must not reach the disk, so no URL cache and no cookies
	static let session: URLSession = {
		let configuration = URLSessionConfiguration.ephemeral
		configuration.urlCache = nil
		configuration.httpCookieStorage = nil
		// the whole exchange, where the request's own timeout only limits silence
		configuration.timeoutIntervalForResource = 8
		return URLSession(configuration: configuration)
	}()

	/// Sends a request over `session`.
	static let live: Fetch = { request in
		let (data, response) = try await session.data(for: request)
		guard let response = response as? HTTPURLResponse else { throw LRCLIBError.unreadable }
		return (data, response)
	}

	private struct Song: Hashable {
		let title, artist: String
		let duration: Double
	}

	private let version: String
	private let fetch: Fetch
	private let now: @Sendable () -> Date
	private var cache: [Song: Task<[Line]?, any Error>] = [:]
	private var recent: [Song] = []  // least recently used first
	private var blockedUntil = Date.distantPast

	init(
		version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0",
		now: @escaping @Sendable () -> Date = { Date() },
		fetch: @escaping Fetch = LRCLIB.live
	) {
		self.version = version
		self.now = now
		self.fetch = fetch
	}

	/// nil when LRCLIB has no timed lyrics for the song. Errors are not remembered.
	func lines(for track: Track) async throws -> [Line]? {
		let song = Song(title: track.title, artist: track.artist, duration: track.duration)
		let task = cache[song] ?? Task { try await lookup(track) }
		cache[song] = task
		recent.removeAll { $0 == song }
		recent.append(song)
		if recent.count > 50 { cache[recent.removeFirst()] = nil }
		do {
			return try await task.value
		} catch {
			if cache[song] == task {
				cache[song] = nil
				recent.removeAll { $0 == song }
			}
			throw error
		}
	}

	private func lookup(_ track: Track) async throws -> [Line]? {
		var record = try await pick(track, [("track_name", track.title), ("artist_name", track.artist)])
		if record == nil { record = try await pick(track, [("track_name", track.title)]) }
		return record.flatMap(linesOf)
	}

	private func pick(_ track: Track, _ query: [(String, String)]) async throws -> LyricsRecord? {
		// only records we can read
		pickRecord(try await search(query).filter { linesOf($0) != nil }, for: track)
	}

	private func search(_ query: [(String, String)]) async throws -> [LyricsRecord] {
		if now() < blockedUntil { throw LRCLIBError.rateLimited }
		var url = URLComponents(string: "https://lrclib.net/api/search")!
		// URLComponents leaves + as it is, and a server reads that as a space
		let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
		url.percentEncodedQueryItems = query.map { URLQueryItem(name: $0, value: $1.addingPercentEncoding(withAllowedCharacters: plain)) }
		var request = URLRequest(url: url.url!, timeoutInterval: 8)
		request.setValue("MatchaMusic/\(version)", forHTTPHeaderField: "User-Agent")
		// the default would send the languages this Mac is set to
		request.setValue("*", forHTTPHeaderField: "Accept-Language")

		let (data, response) = try await fetch(request)
		if response.statusCode == 429 {
			let wait = response.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
			blockedUntil = now() + (wait.map { $0.isFinite ? $0 : 60 } ?? 60)
		}
		guard (200..<300).contains(response.statusCode) else { throw LRCLIBError.status(response.statusCode) }
		// a decoding error can quote the body, which holds lyrics
		guard let records = try? JSONDecoder().decode([LyricsRecord].self, from: data) else { throw LRCLIBError.unreadable }
		return records
	}
}
