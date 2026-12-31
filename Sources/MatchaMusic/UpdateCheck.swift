import AppKit
import MatchaCore

/// Asks GitHub whether a newer release is out: on its own at most once a day, and when the person
/// presses 지금 확인. It only tells: nothing is downloaded, and only a check the person asked for says
/// that it failed.
@MainActor @Observable final class UpdateCheck {
	static let askedKey = "updateAskedAt"
	static let latestKey = "updateLatest"
	// fixed, so nothing in an answer decides what gets opened
	static let page = URL(string: "https://github.com/TeamOpenOrbit/MatchaMusic/releases/latest")!
	private static let api = URL(string: "https://api.github.com/repos/TeamOpenOrbit/MatchaMusic/releases/latest")!

	/// The newer version's number, when there is one.
	private(set) var newer: String?
	/// How the last check the person asked for went; nil before one.
	private var answered: Bool?
	/// For the settings panel.
	var note: String? {
		if let newer { return "새 버전 \(newer)이 있습니다. 메뉴 막대에서 받습니다." }
		return answered.map { $0 ? "새 버전이 없습니다." : "확인하지 못했습니다. 잠시 뒤 다시 해 보세요." }
	}

	@ObservationIgnored private let current: String
	@ObservationIgnored private let defaults: UserDefaults
	@ObservationIgnored private let now: () -> Date
	@ObservationIgnored private let fetch: LRCLIB.Fetch

	init(
		current: String, defaults: UserDefaults = .standard, now: @escaping () -> Date = { Date() },
		fetch: @escaping LRCLIB.Fetch = { request in
			// the lyrics' session: nothing is kept on disk and no cookie is sent
			let (data, response) = try await LRCLIB.session.data(for: request)
			guard let response = response as? HTTPURLResponse else { throw LRCLIBError.unreadable }
			return (data, response)
		}
	) {
		self.current = current
		self.defaults = defaults
		self.now = now
		self.fetch = fetch
		show()
	}

	/// Looks every hour whether a day has passed.
	func start(isOn: @escaping @MainActor () -> Bool) {
		Task { [weak self] in
			while !Task.isCancelled {
				if isOn() { await self?.check() }
				try? await Task.sleep(for: .seconds(3600))
			}
		}
	}

	/// `asked` by the person: it does not wait for the day to pass, and says how it went.
	func check(asked: Bool = false) async {
		var isAnswered = false
		defer { if asked { answered = isAnswered } }
		guard asked || isCheckDue(last: defaults.object(forKey: Self.askedKey) as? Date, now: now()) else { return }
		var request = URLRequest(url: Self.api, timeoutInterval: 8)
		request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
		request.setValue("MatchaMusic", forHTTPHeaderField: "User-Agent")
		// the default would send the languages this Mac is set to
		request.setValue("*", forHTTPHeaderField: "Accept-Language")
		// offline: GitHub was not asked, so the next hour tries again
		guard let (data, response) = try? await fetch(request) else { return }
		defaults.set(now(), forKey: Self.askedKey)
		struct Release: Decodable { let tag_name: String }
		switch response.statusCode {
		case 200:
			guard let release = try? JSONDecoder().decode(Release.self, from: data), let numbers = versionNumbers(release.tag_name)
			else { return }
			defaults.set(numbers.map(String.init).joined(separator: "."), forKey: Self.latestKey)
			isAnswered = true
		// no release
		case 404:
			defaults.removeObject(forKey: Self.latestKey)
			isAnswered = true
		default: return
		}
		show()
	}

	private func show() {
		newer = defaults.string(forKey: Self.latestKey).flatMap { isNewer($0, than: current) ? $0 : nil }
	}
}
