import MatchaCore
import SwiftUI

@main
struct MatchaMusicApp: App {
	@NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
	@State private var music: MusicStatus
	@State private var light: EdgeLight
	@State private var welcome: Welcome
	@State private var updates: UpdateCheck?

	init() {
		let isDemo = CommandLine.arguments.contains("--demo")
		let player: any Player = isDemo ? DemoPlayer() : MusicApp()
		let lrclib = LRCLIB()
		let lyrics: LyricsSource = isDemo ? DemoPlayer.lines : { try await lrclib.lines(for: $0) }
		let music = MusicStatus(player: player)
		_music = State(initialValue: music)
		let light = EdgeLight(player: player)
		_light = State(initialValue: light)
		let kick: @MainActor () -> Void = { [weak light] in light?.kick() }
		light.ear = isDemo ? .demo(kick: kick) : .music(kick: kick, deaf: { [weak light] in light?.hearsNothing = $0 })
		let stage = StageController(model: StageModel(player: player, lyrics: lyrics), light: light)
		let place = isMisplaced(bundle: Bundle.main.bundlePath, home: NSHomeDirectory())
		let welcome = Welcome(model: WelcomeModel(music: music, isMisplaced: place), light: light, stage: stage)
		_welcome = State(initialValue: welcome)
		// the demo sends nothing out, and a build without a version has nothing to compare
		let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
		let updates = isDemo ? nil : version.map { UpdateCheck(current: $0) }
		_updates = State(initialValue: updates)
		stage.updates = updates.map { updates in
			.init(check: { Task { await updates.check(asked: true) } }, note: { updates.note })
		}
		// windows can only be made once the app is up
		Task { @MainActor in
			welcome.start()
			AppDelegate.reopen = { welcome.reopen() }
			updates?.start { light.looks.look.checksUpdates ?? true }
			// for looking at the panel without clicking; it takes no keyboard
			if isDemo, CommandLine.arguments.contains("--panel") { stage.showLook(activating: false) }
		}
	}

	var body: some Scene {
		MenuBarExtra("MatchaMusic", systemImage: "music.note") {
			MusicMenu(status: music)
			Button("무대 열기") { welcome.openStage() }
			Button("설정…") { welcome.openStage(settings: true) }
				.keyboardShortcut(",")
			Toggle("테두리 빛", isOn: Bindable(light).isOn)
			Picker("빛 프레임", selection: Bindable(light).frameRate) {
				ForEach(EdgeLight.frameRates, id: \.self) { Text("초당 \($0)프레임").tag($0) }
			}
			Divider()
			if let version = updates?.newer {
				Button("새 버전 \(version) 받기…") { NSWorkspace.shared.open(UpdateCheck.page) }
			}
			Button("처음 안내 보기") { welcome.show() }
			Button("MatchaMusic 종료") { NSApplication.shared.terminate(nil) }
				.keyboardShortcut("q")
		}
	}
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
	/// What opening the app again does; set once there is something to open.
	static var reopen: () -> Void = {}

	// the menu bar icon may be behind the notch, and then this is the way in
	func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
		Self.reopen()
		return false
	}
}
