import SwiftUI

@main
struct MatchaMusicApp: App {
	@State private var music: MusicStatus
	@State private var light: EdgeLight
	@State private var stage: StageController

	init() {
		let isDemo = CommandLine.arguments.contains("--demo")
		let player: any Player = isDemo ? DemoPlayer() : MusicApp()
		let lrclib = LRCLIB()
		let lyrics: LyricsSource = isDemo ? DemoPlayer.lines : { try await lrclib.lines(for: $0) }
		_music = State(initialValue: MusicStatus(player: player))
		let light = EdgeLight(player: player)
		_light = State(initialValue: light)
		let stage = StageController(model: StageModel(player: player, lyrics: lyrics), light: light)
		_stage = State(initialValue: stage)
		// windows can only be made once the app is up
		Task { @MainActor in
			light.show()
			stage.start()
			// for looking at the panel without clicking; it takes no keyboard
			if isDemo, CommandLine.arguments.contains("--panel") { stage.showLook(activating: false) }
		}
	}

	var body: some Scene {
		MenuBarExtra("MatchaMusic", systemImage: "music.note") {
			MusicMenu(status: music)
			Button("무대 열기") { stage.open() }
			Button("설정…") { stage.showLook() }
				.keyboardShortcut(",")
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
