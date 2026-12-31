import Foundation
import Synchronization
import Testing

@testable import MatchaMusic

/// GitHub as the tests see it.
private final class GitHub: Sendable {
	let answer = Mutex((status: 200, body: #"{"tag_name": "v1.10.0"}"#, offline: false))
	let requests = Mutex([URLRequest]())

	var fetch: LRCLIB.Fetch {
		{ request in
			self.requests.withLock { $0.append(request) }
			let answer = self.answer.withLock { $0 }
			if answer.offline { throw URLError(.notConnectedToInternet) }
			let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: nil)!
			return (Data(answer.body.utf8), response)
		}
	}

	var count: Int { requests.withLock { $0.count } }
	func say(_ status: Int = 200, _ body: String = "", offline: Bool = false) { answer.withLock { $0 = (status, body, offline) } }
}

private final class Clock {
	var now = Date(timeIntervalSince1970: 1_000_000_000)
}

@MainActor private func scratch(_ name: String) -> UserDefaults {
	let defaults = UserDefaults(suiteName: "MatchaMusicTests.update." + name)!
	defaults.removePersistentDomain(forName: "MatchaMusicTests.update." + name)
	return defaults
}

@MainActor private func checker(_ github: GitHub, _ defaults: UserDefaults, _ clock: Clock, current: String = "1.9.0") -> UpdateCheck {
	UpdateCheck(current: current, defaults: defaults, now: { clock.now }, fetch: github.fetch)
}

@MainActor @Test func aNewerReleaseIsToldOnceADayAndKeptAcrossStarts() async {
	let (github, defaults, clock) = (GitHub(), scratch("daily"), Clock())
	let check = checker(github, defaults, clock)
	#expect(check.newer == nil && github.count == 0, "nothing is sent before a check")
	await check.check()
	#expect(check.newer == "1.10.0" && github.count == 1)
	clock.now += 86_399
	await check.check()
	// started again within the day: it knows without asking
	let again = checker(github, defaults, clock)
	#expect(again.newer == "1.10.0")
	await again.check()
	#expect(github.count == 1)
	clock.now += 1
	await again.check()
	#expect(github.count == 2)
	// installed since: the same answer is no news
	#expect(checker(github, defaults, clock, current: "1.10.0").newer == nil)
}

@MainActor @Test func theRequestCarriesNothingPersonal() async throws {
	let (github, check) = (GitHub(), scratch("request"))
	await checker(github, check, Clock()).check()
	let request = try #require(github.requests.withLock { $0.first })
	#expect(request.url?.absoluteString == "https://api.github.com/repos/TeamOpenOrbit/MatchaMusic/releases/latest")
	#expect(request.httpMethod == "GET" && request.httpBody == nil)
	#expect(
		request.allHTTPHeaderFields
			== ["Accept": "application/vnd.github+json", "User-Agent": "MatchaMusic", "Accept-Language": "*"])
}

@MainActor @Test(arguments: [
	"", "not json", "[]", "{}", #"{"tag_name": 3}"#, #"{"tag_name": "nightly"}"#, #"{"message": "Not Found"}"#,
])
func aBrokenOrEmptyAnswerSaysNothing(_ body: String) async {
	let (github, clock) = (GitHub(), Clock())
	github.say(200, body)
	let check = checker(github, scratch("broken"), clock)
	await check.check()
	#expect(check.newer == nil && github.count == 1)
	await check.check()
	#expect(github.count == 1, "the answer came, so it counts for the day")
}

@MainActor @Test func noReleaseAndRefusalsSayNothingAndAPulledReleaseIsForgotten() async {
	let (github, defaults, clock) = (GitHub(), scratch("status"), Clock())
	let check = checker(github, defaults, clock)
	for status in [404, 403, 429, 500] {
		clock.now += 86_400
		github.say(status, #"{"tag_name": "v9.0.0"}"#)
		await check.check()
		#expect(check.newer == nil, "\(status)")
	}
	clock.now += 86_400
	github.say(200, #"{"tag_name": "v2.0.0"}"#)
	await check.check()
	clock.now += 86_400
	github.say(500)
	await check.check()
	#expect(check.newer == "2.0.0", "a server error takes nothing back")
	clock.now += 86_400
	github.say(404)
	await check.check()
	#expect(check.newer == nil)
}

@MainActor @Test func beingOfflineDoesNotUseUpTheDay() async {
	let (github, check) = (GitHub(), scratch("offline"))
	let clock = Clock()
	let updates = checker(github, check, clock)
	github.say(offline: true)
	await updates.check()
	#expect(updates.newer == nil)
	github.say(200, #"{"tag_name": "v2.0.0"}"#)
	await updates.check()
	#expect(updates.newer == "2.0.0" && github.count == 2)
}

@MainActor @Test func aCheckThePersonAsksForGoesOutAtOnceAndAnswers() async {
	let (github, clock) = (GitHub(), Clock())
	let check = checker(github, scratch("asked"), clock)
	github.say(404)
	await check.check()
	#expect(check.note == nil, "a check nobody asked for is silent")
	await check.check(asked: true)
	#expect(github.count == 2 && check.note == "새 버전이 없습니다.")
	github.say(offline: true)
	await check.check(asked: true)
	#expect(check.note?.hasPrefix("확인하지 못했습니다") == true)
	github.say(200, #"{"tag_name": "v2.0.0"}"#)
	await check.check(asked: true)
	#expect(check.note?.contains("2.0.0") == true)
}
