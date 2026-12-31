import SwiftUI

@main
struct MatchaMusicApp: App {
	@State private var music: MusicStatus
	@State private var light: EdgeLight

	init() {
		let player: any Player = CommandLine.arguments.contains("--demo") ? DemoPlayer() : MusicApp()
		_music = State(initialValue: MusicStatus(player: player))
		let light = EdgeLight(player: player)
		_light = State(initialValue: light)
		// windows can only be made once the app is up
		Task { @MainActor in light.show() }
	}

	var body: some Scene {
		MenuBarExtra("MatchaMusic", systemImage: "music.note") {
			MusicMenu(status: music)
			Toggle("테두리 빛", isOn: Bindable(light).isOn)
			Picker("빛 프레임", selection: Bindable(light).frameRate) {
				ForEach(EdgeLight.frameRates, id: \.self) { Text("초당 \($0)프레임").tag($0) }
			}
			Divider()
			Button("MatchaMusic 종료") { NSApplication.shared.terminate(nil) }
				.keyboardShortcut("q")
		}
	}
}
