import Foundation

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
