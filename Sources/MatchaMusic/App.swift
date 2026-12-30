import SwiftUI

@main
struct MatchaMusicApp: App {
	var body: some Scene {
		MenuBarExtra("MatchaMusic", systemImage: "music.note") {
			Button("MatchaMusic 종료") { NSApplication.shared.terminate(nil) }
				.keyboardShortcut("q")
		}
	}
}
