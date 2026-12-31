import Foundation
import MatchaCore
import Testing

@Test func versionsAreComparedNumberByNumber() {
	#expect(isNewer("1.10.0", than: "1.9.0"))
	#expect(isNewer("v2.0.0", than: "1.99.99"))
	#expect(isNewer("1.0.1", than: "1.0"))
	#expect(!isNewer("1.9.0", than: "1.10.0"))
	#expect(!isNewer("v1.2.0", than: "1.2.0"))
	#expect(!isNewer("1.2", than: "1.2.0"))
}

@Test(arguments: ["", "v", "1..2", "1.2.", "1.2.0-beta", "latest", "1.-2", "1.2.3.4.5", "99999999999999999999.0"])
func aVersionThatCannotBeReadIsNeverNewer(_ text: String) {
	#expect(versionNumbers(text) == nil)
	#expect(!isNewer(text, than: "0.0.0"))
	#expect(!isNewer("9.0.0", than: text))
}

@Test func aCheckIsDueOnceADay() {
	let now = Date(timeIntervalSince1970: 1_000_000_000)
	#expect(isCheckDue(last: nil, now: now))
	#expect(!isCheckDue(last: now, now: now))
	#expect(!isCheckDue(last: now - 86_399, now: now))
	#expect(isCheckDue(last: now - 86_400, now: now))
	// the clock was set back
	#expect(isCheckDue(last: now + 3600, now: now))
}

@Test func onlyADiskImageDownloadsAndTheirCopiesAreTheWrongPlace() {
	func wrong(_ path: String) -> Bool { isMisplaced(bundle: path, home: "/Users/someone") }
	#expect(wrong("/Volumes/MatchaMusic/MatchaMusic.app"))
	#expect(wrong("/Users/someone/Downloads/MatchaMusic.app"))
	#expect(wrong("/private/var/folders/ab/cd/T/AppTranslocation/1234/d/MatchaMusic.app"))
	#expect(!wrong("/Applications/MatchaMusic.app"))
	#expect(!wrong("/Users/someone/Applications/MatchaMusic.app"))
	#expect(!wrong("/Volumes/Big Disk/Applications/MatchaMusic.app"))
	// a build of one's own
	#expect(!wrong("/Users/someone/code/MatchaMusic/build/MatchaMusic.app"))
}
