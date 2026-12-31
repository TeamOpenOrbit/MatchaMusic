import Foundation
import MatchaCore

// A suite named by a path is a file there and nothing in ~/Library/Preferences, where removing a suite
// still leaves an empty file. The folder is this run's own, so two runs cannot read each other.
private let suiteFolder = FileManager.default.temporaryDirectory.appendingPathComponent("MatchaCoreTests-\(getpid())").path
private let removesSuites: Void = {
	atexit { try? FileManager.default.removeItem(atPath: suiteFolder) }
}()

func suiteName(_ name: String) -> String { suiteFolder + "/" + name }

/// Defaults of a test of its own, empty.
func scratchSuite(_ name: String) -> UserDefaults {
	_ = removesSuites
	let defaults = UserDefaults(suiteName: suiteName(name))!
	defaults.removePersistentDomain(forName: suiteName(name))
	return defaults
}

struct Dice: RandomNumberGenerator {
	var state: UInt64
	mutating func next() -> UInt64 {
		state &+= 0x9E37_79B9_7F4A_7C15
		var x = state
		x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
		x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
		return x ^ (x >> 31)
	}
}

func track(_ id: String) -> Track { Track(id: id, title: id, artist: "a", album: "b", genre: "g", duration: 100) }
func playing(_ id: String) -> Playback { .playing(track(id), position: 0, readAt: .now) }
func word(_ start: Double, _ end: Double) -> Word { Word(text: "la", start: start, end: end) }
