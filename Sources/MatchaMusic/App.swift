import SwiftUI

@main
struct MatchaMusicApp: App {
	@State private var music: MusicStatus

	init() {
		let player: any Player = CommandLine.arguments.contains("--demo") ? DemoPlayer() : MusicApp()
		_music = State(initialValue: MusicStatus(player: player))
	}

	var body: some Scene {
		MenuBarExtra("MatchaMusic", systemImage: "music.note") {
			MusicMenu(status: music)
			Button("MatchaMusic 종료") { NSApplication.shared.terminate(nil) }
				.keyboardShortcut("q")
		}
	}
}
