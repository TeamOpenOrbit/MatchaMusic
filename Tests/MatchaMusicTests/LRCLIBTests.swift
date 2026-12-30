import Foundation
import MatchaCore
import Testing

@testable import MatchaMusic

private func record(_ over: [String: Any] = [:]) -> [String: Any] {
	[
		"id": 1, "trackName": "Paper Boat", "artistName": "Tin Drum", "duration": 100, "hasWordSync": false,
		"syncedLyrics": "[00:01.00]line sync",
	].merging(over) { $1 }
}

private func track(_ title: String = "Paper Boat", artist: String = "Tin Drum") -> Track {
	Track(id: "1", title: title, artist: artist, album: "album", genre: "genre", duration: 100)
}

private struct Answer: Sendable {
	var status = 200
	var headers: [String: String] = [:]
	var body = Data("[]".utf8)

	static func records(_ records: [[String: Any]]) -> Answer {
		Answer(body: try! JSONSerialization.data(withJSONObject: records))
	}
}

private final class Server: @unchecked Sendable {
	private let lock = NSLock()
	private var log: [URLRequest] = []
	private var reply: @Sendable (URLRequest) -> Answer
	private var time = Date(timeIntervalSince1970: 1)

	init(_ reply: @escaping @Sendable (URLRequest) -> Answer = { _ in .records([record()]) }) { self.reply = reply }

	var requests: [URLRequest] { lock.withLock { log } }
	func answer(_ reply: @escaping @Sendable (URLRequest) -> Answer) { lock.withLock { self.reply = reply } }
	func set(seconds: Double) { lock.withLock { time = Date(timeIntervalSince1970: seconds) } }

	func client() -> LRCLIB {
		LRCLIB(version: "9.9", now: { self.lock.withLock { self.time } }) { request in
			let answer = self.lock.withLock {
				self.log.append(request)
				return self.reply(request)
			}
			return (
				answer.body,
				HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: answer.headers)!
			)
		}
	}
}

private func asked(_ request: URLRequest) -> [String: String] {
	let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
	return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value!) })
}

private func texts(_ lines: [Line]?) -> [String] {
	(lines ?? []).map { $0.words.map(\.text).joined() }
}

@Test func sendsOnlyTitleAndArtistWithAnAnonymousUserAgent() async throws {
	let server = Server()
	#expect(try await texts(server.client().lines(for: track())) == ["line sync"])
	let request = try #require(server.requests.first)
	#expect(request.url?.absoluteString == "https://lrclib.net/api/search?track_name=Paper%20Boat&artist_name=Tin%20Drum")
	#expect(request.allHTTPHeaderFields == ["User-Agent": "MatchaMusic/9.9", "Accept-Language": "*"])
	#expect(request.httpBody == nil)
}

@Test func signsInNamesArriveAsTheyAre() async throws {
	let server = Server()
	_ = try await server.client().lines(for: track("1+1 & 2=?", artist: "아이유 #1"))
	let url = try #require(server.requests.first?.url?.absoluteString)
	#expect(!url.contains("+"))
	#expect(asked(server.requests[0]) == ["track_name": "1+1 & 2=?", "artist_name": "아이유 #1"])
}

@Test func retriesByTitleAloneThenGivesUp() async throws {
	let server = Server { asked($0)["artist_name"] == nil ? .records([record(["artistName": "IU"])]) : .records([]) }
	let client = server.client()
	#expect(try await client.lines(for: track(artist: "아이유"))?.count == 1)
	#expect(asked(server.requests[1]) == ["track_name": "Paper Boat"])
	#expect(try await client.lines(for: track()) == nil)
	#expect(server.requests.count == 4)
}

private let lyricsfile = "lines:\n- text: word sync\n  start_ms: 1000\n"

@Test func wordSyncComesFromTheLyricsfileAndFallsBackWhenItIsBroken() async throws {
	for (file, want) in [(lyricsfile, "word sync"), ("lines:\n- text: 'open\n  start_ms: 1000\n", "line sync")] {
		let server = Server { _ in .records([record(["hasWordSync": true, "lyricsfile": file])]) }
		#expect(try await texts(server.client().lines(for: track())) == [want])
	}
}

@Test func aRecordThatCannotBeReadGivesWayToOneThatCan() async throws {
	let server = Server { _ in
		.records([record(["hasWordSync": true, "lyricsfile": "lines:\n- text: |\n", "syncedLyrics": "no times here"]), record()])
	}
	#expect(try await texts(server.client().lines(for: track())) == ["line sync"])
}

@Test func keepsTheLatestFiftySongsMissesIncluded() async throws {
	let server = Server { _ in .records([]) }
	let client = server.client()
	for n in 0..<50 { _ = try await client.lines(for: track("song \(n)")) }
	_ = try await client.lines(for: track("song 0"))
	#expect(server.requests.count == 100)
	_ = try await client.lines(for: track("song 50"))  // pushes out song 1, the least recently used
	_ = try await client.lines(for: track("song 0"))
	#expect(server.requests.count == 102)
	_ = try await client.lines(for: track("song 1"))
	#expect(server.requests.count == 104)
}

@Test func simultaneousRequestsShareOneLookup() async throws {
	let server = Server()
	let client = server.client()
	async let first = client.lines(for: track())
	async let second = client.lines(for: track())
	#expect(try await first == second)
	#expect(server.requests.count == 1)
}

@Test func errorsAreThrownWithoutTheBodyAndNotRemembered() async throws {
	let server = Server { _ in Answer(status: 500) }
	let client = server.client()
	await #expect(throws: LRCLIBError.status(500)) { try await client.lines(for: track()) }
	server.answer { _ in Answer(body: Data("[00:01.00]secret words".utf8)) }
	await #expect { try await client.lines(for: track()) } throws: { !String(reflecting: $0).contains("secret") }
	server.answer { _ in .records([record()]) }
	#expect(try await client.lines(for: track())?.count == 1)
}

@Test func afterA429NothingIsSentUntilRetryAfterPasses() async throws {
	let server = Server { _ in Answer(status: 429, headers: ["retry-after": "30"]) }
	let client = server.client()
	await #expect(throws: LRCLIBError.status(429)) { try await client.lines(for: track()) }
	server.answer { _ in .records([record()]) }
	server.set(seconds: 30.999)
	await #expect(throws: LRCLIBError.rateLimited) { try await client.lines(for: track()) }
	await #expect(throws: LRCLIBError.rateLimited) { try await client.lines(for: track("another")) }
	#expect(server.requests.count == 1)
	server.set(seconds: 31)
	#expect(try await client.lines(for: track())?.count == 1)
}

@Test func a429WithoutRetryAfterWaitsAMinute() async throws {
	let server = Server { _ in Answer(status: 429) }
	let client = server.client()
	await #expect(throws: LRCLIBError.status(429)) { try await client.lines(for: track()) }
	server.set(seconds: 60)
	await #expect(throws: LRCLIBError.rateLimited) { try await client.lines(for: track()) }
}

@Test func aRequestIsGivenEightSecondsAndLeavesNothingBehind() async throws {
	let server = Server()
	_ = try await server.client().lines(for: track())
	#expect(server.requests.first?.timeoutInterval == 8)
	let configuration = LRCLIB.session.configuration
	#expect(configuration.timeoutIntervalForResource == 8)
	#expect(configuration.urlCache == nil)
	#expect(configuration.httpCookieStorage == nil)
}
