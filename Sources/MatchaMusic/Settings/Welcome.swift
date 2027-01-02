import AppKit
import MatchaCore
import SwiftUI

/// What the first-run window shows.
enum WelcomeScreen: Equatable {
	/// The app runs from a disk image or from Downloads.
	case move
	case hello
	/// The permission: before macOS asks, while it asks, and how it went.
	case ask, waiting, musicClosed, refused
	/// Allowed, with the song there is now, if any.
	case connected(Track?)
	case done
}

@MainActor @Observable final class WelcomeModel {
	static let key = "welcomed"
	enum Step: CaseIterable { case hello, music, done }

	var step = Step.hello
	private(set) var isMisplaced: Bool
	let music: MusicStatus
	@ObservationIgnored private let defaults: UserDefaults

	init(music: MusicStatus, isMisplaced: Bool, defaults: UserDefaults = .standard) {
		self.music = music
		self.isMisplaced = isMisplaced
		self.defaults = defaults
	}

	/// The person has been told about the permission and asked for it: Music may be read from the start.
	var isSeen: Bool { defaults.bool(forKey: Self.key) }

	var screen: WelcomeScreen {
		if isMisplaced { return .move }
		switch step {
		case .hello: return .hello
		case .done: return .done
		case .music:
			guard music.isStarted else { return .ask }
			return switch music.playback {
			case nil: .waiting
			case .closed: .musicClosed
			case .denied: .refused
			case .stopped: .connected(nil)
			case .paused(let track, _), .playing(let track, _, _): .connected(track)
			}
		}
	}

	func next() {
		if step == .hello { step = .music } else { step = .done }
	}

	/// The one thing that makes macOS ask.
	func connect() {
		// the demo shares the app's settings, and must not say the real app was introduced
		if !(music.player is DemoPlayer) { defaults.set(true, forKey: Self.key) }
		music.start()
	}

	func stayHere() { isMisplaced = false }
}

/// Opens the first-run window, and holds back the stage, and before that Music, until the person is through it.
@MainActor final class Welcome: NSObject, NSWindowDelegate {
	let model: WelcomeModel
	private let light: EdgeLight
	private let stage: StageController
	private var window: NSWindow?

	init(model: WelcomeModel, light: EdgeLight, stage: StageController) {
		self.model = model
		self.light = light
		self.stage = stage
	}

	/// At launch.
	func start() {
		light.show()
		if model.isSeen { model.music.start() }
		if model.isSeen && !model.isMisplaced { stage.start() } else { show() }
	}

	/// The menu's way to the stage.
	func openStage(settings: Bool = false) {
		guard model.music.isStarted else { return show() }
		stage.start()
		if settings { stage.showLook() } else { stage.open() }
	}

	/// Opening the app again, or a click on its Dock icon: the stage, or this window while the person is
	/// not through it.
	func reopen() {
		if window != nil { show() } else if !stage.comeBack() { openStage() }
	}

	func show() {
		if window == nil {
			model.step = .hello
			let view = WelcomeView(
				model: model, isLightOn: light.isOn,
				openMusic: { [player = model.music.player] in
					Task { do { try await player.send(.open) } catch { NSLog("Music did not open: %@", String(describing: error)) } }
				},
				finish: { [weak self] in
					self?.window?.close()
					self?.openStage()
				},
				changed: { [light] in light.isPreviewing = $0 == .hello })
			let made = NSWindow(
				contentRect: NSRect(origin: .zero, size: WelcomeView.size), styleMask: [.titled, .closable], backing: .buffered,
				defer: false)
			made.title = String(localized: "MatchaMusic 시작하기")
			made.titlebarAppearsTransparent = true
			made.titleVisibility = .hidden
			made.appearance = NSAppearance(named: .darkAqua)
			made.backgroundColor = NSColor(white: 0.07, alpha: 1)
			made.isReleasedWhenClosed = false
			made.contentView = NSHostingView(rootView: view)
			made.center()
			made.delegate = self
			window = made
		}
		window?.makeKeyAndOrderFront(nil)
		// macOS may refuse to activate the app: the first launch comes from System Settings, which stays in front
		window?.orderFrontRegardless()
		NSApp.activate()
	}

	func windowWillClose(_ notification: Notification) {
		window = nil
		light.isPreviewing = false
		if model.music.isStarted { stage.start() }
	}
}

struct WelcomeView: View {
	static let size = NSSize(width: 480, height: 460)

	let model: WelcomeModel
	let isLightOn: Bool
	var openMusic: @MainActor () -> Void = {}
	var finish: @MainActor () -> Void = {}
	var changed: (WelcomeScreen) -> Void = { _ in }

	private typealias Action = (name: String, run: @MainActor () -> Void)

	private struct Page {
		/// nil is the app's own icon.
		var symbol: String?
		var title, text: String
		/// Numbered steps, set flush left.
		var steps: [String] = []
		var main, other: Action?
	}

	private var page: Page {
		let next: Action = (String(localized: "다음"), model.next)
		switch model.screen {
		case .move:
			return Page(
				symbol: "folder", title: String(localized: "응용 프로그램 폴더로 옮겨 주세요"),
				text: String(localized: "지금은 디스크 이미지나 다운로드 폴더에서 실행 중입니다.\n디스크 이미지를 추출하면 앱도 사라지고,\n다운로드 폴더에 두면 업데이트할 때 헷갈립니다."),
				steps: [
					String(localized: "아래 버튼으로 앱을 끕니다."), String(localized: "MatchaMusic을 응용 프로그램 폴더로 끌어다 놓습니다."),
					String(localized: "응용 프로그램 폴더에서 다시 엽니다."),
				],
				main: (String(localized: "MatchaMusic 종료"), { NSApp.terminate(nil) }), other: (String(localized: "여기서 계속하기"), model.stayHere))
		case .hello:
			let text =
				isLightOn
				? String(localized: """
					Apple Music을 틀면 화면 테두리에 앨범 색 빛이 돌고,
					가사가 노래에 맞춰 움직입니다.

					지금 화면 가장자리에 켜진 빛이 그 빛입니다.
					""")
				: String(localized: """
					Apple Music을 틀면 화면 테두리에 앨범 색 빛이 돌고,
					가사가 노래에 맞춰 움직입니다.

					지금은 테두리 빛이 꺼져 있습니다. 메뉴 막대에서 켭니다.
					""")
			return Page(title: String(localized: "MatchaMusic에 오신 것을 환영합니다"), text: text, main: next)
		case .ask:
			return Page(
				symbol: "music.note", title: String(localized: "음악 앱을 연결합니다"),
				text: String(localized: """
					버튼을 누르면 macOS가 MatchaMusic이 ‘음악’ 앱을
					제어해도 되는지 묻습니다. ‘허용’을 눌러 주세요.

					지금 곡의 이름, 재생 위치, 앨범 아트를 읽고,
					재생 버튼이나 플레이리스트를 누를 때만 음악을 조작합니다.
					소리 권한은 설정에서 켤 때만 따로 묻습니다.
					"""),
				main: (String(localized: "음악 앱 연결"), model.connect))
		case .waiting:
			return Page(
				symbol: "hourglass", title: String(localized: "‘허용’을 눌러 주세요"),
				text: String(localized: "macOS가 띄운 창에서 ‘허용’을 누르면\n이 화면이 저절로 넘어갑니다."), other: next)
		case .musicClosed:
			return Page(
				symbol: "music.note", title: String(localized: "음악 앱이 꺼져 있습니다"),
				text: String(localized: "음악 앱을 열어야 연결할 수 있습니다.\n처음이면 macOS가 권한을 묻습니다. ‘허용’을 눌러 주세요."),
				main: (String(localized: "음악 앱 열기"), openMusic), other: (String(localized: "나중에"), model.next))
		case .refused:
			return Page(
				symbol: "lock.fill", title: String(localized: "음악 앱 권한이 꺼져 있습니다"),
				text: String(localized: "권한이 없으면 곡과 가사를 보여 줄 수 없습니다."),
				steps: [
					String(localized: "아래 버튼으로 시스템 설정을 엽니다."), String(localized: "자동화에서 MatchaMusic의 ‘음악’을 켭니다."),
					String(localized: "켜면 이 화면이 저절로 바뀝니다."),
				],
				main: (String(localized: "시스템 설정 열기"), MusicApp.openAutomationSettings), other: (String(localized: "나중에"), model.next))
		case .connected(let track):
			let song = track.map {
				let title = $0.title.isEmpty ? String(localized: "제목 없는 곡") : $0.title
				return String(localized: "지금 곡\n\(title)\n\($0.artist)")
			}
			return Page(
				symbol: "checkmark.circle.fill", title: String(localized: "연결했습니다"),
				text: song ?? String(localized: "음악 앱에서 노래를 틀면 바로 보입니다."), main: next)
		case .done:
			return Page(
				title: String(localized: "준비가 끝났습니다"),
				text: String(localized: """
					노래를 틀면 무대가 저절로 열립니다.

					메뉴 막대의 음표 아이콘에서 무대를 다시 열고,
					빛을 끄고, 이 안내를 다시 볼 수 있습니다.

					Space 재생·일시정지   F 전체 화면   Esc 무대에서 나가기
					"""),
				main: (String(localized: "시작하기"), finish))
		}
	}

	var body: some View {
		let page = page
		VStack(spacing: 0) {
			Spacer(minLength: 0)
			if let symbol = page.symbol {
				Image(systemName: symbol)
					.font(.system(size: 52, weight: .medium))
					.foregroundStyle(Color.matcha)
					.frame(height: 96)
					.accessibilityHidden(true)
			} else {
				Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96).accessibilityHidden(true)
			}
			Text(page.title).font(.title2.bold()).padding(.top, 18).accessibilityAddTraits(.isHeader)
			// a song's name can be of any length
			Text(page.text).lineLimit(7).multilineTextAlignment(.center).lineSpacing(3).foregroundStyle(.secondary).padding(.top, 10)
			if !page.steps.isEmpty {
				VStack(alignment: .leading, spacing: 6) {
					ForEach(Array(page.steps.enumerated()), id: \.offset) { index, step in Text(verbatim: "\(index + 1). \(step)") }
				}
				.padding(.top, 16)
			}
			Spacer(minLength: 16)
			HStack(spacing: 10) {
				if let other = page.other {
					Button(other.name, action: other.run).buttonStyle(Pill(isMain: false))
				}
				if let main = page.main {
					Button(main.name, action: main.run).buttonStyle(Pill(isMain: true)).keyboardShortcut(.defaultAction)
				}
			}
			.frame(height: 34)
			HStack(spacing: 7) {
				ForEach(WelcomeModel.Step.allCases, id: \.self) { step in
					Circle().fill(step == model.step ? Color.matcha : Color.white.opacity(0.2)).frame(width: 6, height: 6)
				}
			}
			.padding(.top, 18)
			.opacity(model.screen == .move ? 0 : 1)
			.accessibilityHidden(true)
		}
		.padding(.horizontal, 32)
		.padding(.vertical, 24)
		.frame(width: Self.size.width, height: Self.size.height)
		.background(Color(white: 0.07))
		.environment(\.colorScheme, .dark)
		.onChange(of: model.screen, initial: true) { _, screen in changed(screen) }
	}
}

private extension Color {
	static let matcha = Color(cgColor: MatchaMusic.matcha.cgColor)
}

/// The stage's buttons: matcha for the way forward, dark glass for the other.
private struct Pill: ButtonStyle {
	let isMain: Bool

	func makeBody(configuration: Configuration) -> some View {
		configuration.label
			.fontWeight(.semibold)
			.foregroundStyle(isMain ? Color.black : .white)
			.padding(.horizontal, 22)
			.frame(height: 34)
			.background(isMain ? Color.matcha : Color.white.opacity(0.12), in: Capsule())
			.opacity(configuration.isPressed ? 0.75 : 1)
	}
}
