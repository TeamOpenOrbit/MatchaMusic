import AppKit

// A suite named by a path is a file there and nothing in ~/Library/Preferences, where removing a suite
// still leaves an empty file. The folder is this run's own, so two runs cannot read each other.
private let suiteFolder = FileManager.default.temporaryDirectory.appendingPathComponent("MatchaMusicTests-\(getpid())").path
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

/// Waits, 15 s at most, until `done`.
@MainActor func wait(until done: () -> Bool) async {
	for _ in 0..<1500 where !done() { try? await Task.sleep(for: .milliseconds(10)) }
}

/// A key going down, as `window` would be handed it.
@MainActor func keyDown(
	_ window: NSWindow, _ code: UInt16, _ characters: String = "", modifiers: NSEvent.ModifierFlags = []
) -> NSEvent {
	NSEvent.keyEvent(
		with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber, context: nil,
		characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
}

@MainActor func press(_ window: NSWindow, _ code: UInt16, _ characters: String = "", modifiers: NSEvent.ModifierFlags = []) {
	window.sendEvent(keyDown(window, code, characters, modifiers: modifiers))
}
