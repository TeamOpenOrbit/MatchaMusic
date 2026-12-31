import AppKit
import MatchaCore

/// An ordinary window that can take the whole display, with the stage's keys.
class StageWindow: NSWindow {
	let stage: StageView

	init(stage: StageView, frame: NSRect) {
		self.stage = stage
		super.init(
			contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
			backing: .buffered, defer: false)
		title = "MatchaMusic"
		titlebarAppearsTransparent = true
		titleVisibility = .hidden
		appearance = NSAppearance(named: .darkAqua)
		backgroundColor = .black
		isReleasedWhenClosed = false
		collectionBehavior = [.fullScreenPrimary]
		contentMinSize = NSSize(width: 800, height: 560)
		tabbingMode = .disallowed
		contentView = stage
	}

	override func sendEvent(_ event: NSEvent) {
		if event.type == .keyDown || event.type == .leftMouseDown { stage.wake() }
		super.sendEvent(event)
	}

	override func keyDown(with event: NSEvent) {
		guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return super.keyDown(with: event) }
		// by key code: with the Korean layout the F key types a Hangul letter
		switch event.keyCode {
		case 48: stage.focusButton(backwards: event.modifierFlags.contains(.shift))
		case 49: if !event.isARepeat { stage.playOrPause() }
		case 3: if !event.isARepeat { toggleFullScreen(nil) }
		case 53: stage.model.leave()
		default: super.keyDown(with: event)
		}
	}

	// Esc also arrives this way, and would otherwise end full screen
	override func cancelOperation(_ sender: Any?) { stage.model.leave() }

	override func performKeyEquivalent(with event: NSEvent) -> Bool {
		if super.performKeyEquivalent(with: event) { return true }
		guard event.modifierFlags.contains(.command), event.keyCode == 13 else { return false }
		performClose(nil)
		return true
	}
}

/// Opens the stage window, keeps the app where it can be found while it is open, and keeps the
/// display awake while music plays on it.
@MainActor final class StageController: NSObject, NSWindowDelegate {
	let model: StageModel
	private let light: EdgeLight
	private(set) var window: StageWindow?
	/// The person closed the window: it stays closed until the music starts anew, or they ask for it.
	private var isDismissed = false
	private var isStarted = false
	private var awake: (any NSObjectProtocol)?

	init(model: StageModel, light: EdgeLight) {
		self.model = model
		self.light = light
	}

	/// Calling it again does nothing.
	func start() {
		guard !isStarted else { return }
		isStarted = true
		model.follow()
		follow()
		NSWorkspace.shared.notificationCenter.addObserver(
			self, selector: #selector(systemChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
			object: nil)
		for name in [NSApplication.didHideNotification, NSApplication.didUnhideNotification] {
			NotificationCenter.default.addObserver(self, selector: #selector(hiddenChanged), name: name, object: nil)
		}
	}

	/// The menu's way in.
	func open() {
		isDismissed = false
		model.enter()
		show(asked: true)
	}

	/// Music that starts must not take the keyboard from someone who is typing. The stage never takes
	/// the focus by itself; it also stays behind their window unless they are in Music or have stopped typing.
	static func comesForward(frontmost: String?, secondsSinceKey: Double) -> Bool {
		frontmost == MusicApp.bundleID || secondsSinceKey >= 5
	}

	private func follow() {
		withObservationTracking {
			apply()
		} onChange: { [weak self] in
			Task { @MainActor in self?.follow() }
		}
	}

	private func apply() {
		switch model.state.playback {
		case .closed, .denied, .stopped: isDismissed = false
		default: break
		}
		if model.state.isOpen, !isDismissed, window?.isVisible != true, window?.isMiniaturized != true, !NSApp.isHidden {
			show(asked: false)
		}
		keepAwake()
	}

	private func show(asked: Bool) {
		let window = window ?? makeWindow()
		// a regular app has a Dock icon, takes keys and can go full screen
		NSApp.setActivationPolicy(.regular)
		if asked {
			window.makeKeyAndOrderFront(nil)
			NSApp.activate()
		} else if Self.comesForward(
			frontmost: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
			secondsSinceKey: CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown))
		{
			window.orderFrontRegardless()
		} else {
			window.orderBack(nil)
		}
		model.isShown = true
		keepAwake()
	}

	private func makeWindow() -> StageWindow {
		// the main display is the one with the menu bar
		let area = NSScreen.screens.first?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
		let made = StageWindow(stage: StageView(model: model, light: light), frame: area)
		made.setFrame(area, display: false)
		// where the person put it last wins
		made.setFrameAutosaveName("stage")
		made.delegate = self
		window = made
		return made
	}

	private func keepAwake(closing: Bool = false) {
		let playing = if case .playing = model.state.playback { true } else { false }
		let wanted = playing && model.state.isOpen && !closing && !NSApp.isHidden && window?.isVisible == true
		if wanted, awake == nil {
			awake = ProcessInfo.processInfo.beginActivity(
				options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled], reason: "무대에서 음악 재생 중")
		} else if !wanted, let awake {
			ProcessInfo.processInfo.endActivity(awake)
			self.awake = nil
		}
	}

	func windowWillClose(_ notification: Notification) {
		isDismissed = true
		model.isShown = false
		keepAwake(closing: true)
		NSApp.setActivationPolicy(.accessory)
	}

	func windowDidMiniaturize(_ notification: Notification) { keepAwake(closing: true) }
	func windowDidDeminiaturize(_ notification: Notification) { keepAwake() }
	func windowDidEnterFullScreen(_ notification: Notification) { window?.stage.render() }
	func windowDidExitFullScreen(_ notification: Notification) { window?.stage.render() }

	@objc private func hiddenChanged(_ notification: Notification) { keepAwake() }

	@objc private func systemChanged(_ notification: Notification) {
		window?.stage.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
	}
}
