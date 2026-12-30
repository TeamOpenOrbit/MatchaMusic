import SwiftUI

@main
struct MatchaMusicApp: App {
	@State private var music = MusicStatus()

	var body: some Scene {
		MenuBarExtra("MatchaMusic", systemImage: "music.note") {
			MusicMenu(status: music)
			Button("MatchaMusic 종료") { NSApplication.shared.terminate(nil) }
				.keyboardShortcut("q")
		}
	}
}
