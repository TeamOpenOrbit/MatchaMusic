import AppKit
import MatchaCore

/// An ordinary window that can take the whole display, with the stage's keys.
class StageWindow: NSWindow {
	let stage: StageView
	/// Closes the settings panel; false when there was none to close.
	var closePanel: () -> Bool = { false }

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
		case 8: if !event.isARepeat { stage.model.toggleClock() }
		case 53: escape()
		case 123, 124: stage.nudge(by: event.keyCode == 124 ? 1 : -1, onDevice: event.modifierFlags.contains(.shift))
		default: super.keyDown(with: event)
		}
	}

	// Esc also arrives this way, and would otherwise end full screen
	override func cancelOperation(_ sender: Any?) { escape() }

	private func escape() {
		if !closePanel() { stage.model.leave() }
	}

	override func performKeyEquivalent(with event: NSEvent) -> Bool {
		if super.performKeyEquivalent(with: event) { return true }
		guard event.modifierFlags.contains(.command) else { return false }
		switch event.keyCode {
		case 13: performClose(nil)
		// comma, as every Mac app opens its settings
		case 43: stage.showPanel(nil)
		default: return false
		}
		return true
	}
}

/// Opens the stage window, keeps the app where it can be found while it is open, and keeps the
/// display awake while music plays on it or it is a clock.
@MainActor final class StageController: NSObject, NSWindowDelegate {
	let model: StageModel
	private let light: EdgeLight
	private(set) var window: StageWindow?
	private(set) var panel: LookPanel?
	/// The words on the other displays that were chosen, by display.
	private var others: [String: WordsWindow] = [:]
	/// How the panel reaches the app's update check, once there is one.
	var updates: LookPanel.Updates?
	/// The person closed the window: it stays closed until the music starts anew, or they ask for it.
	private var isDismissed = false
	private var isStarted = false
	private var awake: (any NSObjectProtocol)?
	/// The Mac's own lock screen covers the stage.
	private var isLocked = false

	init(model: StageModel, light: EdgeLight) {
		self.model = model
		self.light = light
	}

	private var looks: LookStore { light.looks }

	/// Calling it again does nothing.
	func start() {
		guard !isStarted else { return }
		isStarted = true
		looks.followOutput()
		model.follow()
		follow()
		NotificationCenter.default.addObserver(
			self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
		NSWorkspace.shared.notificationCenter.addObserver(
			self, selector: #selector(systemChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
			object: nil)
		for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
			DistributedNotificationCenter.default().addObserver(
				self, selector: #selector(lockChanged), name: .init(name), object: nil, suspensionBehavior: .deliverImmediately)
		}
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

	/// Brings the window forward as it is: a stage left with Esc stays left. False when there is none.
	func comeBack() -> Bool {
		guard let window, window.isVisible || window.isMiniaturized else { return false }
		show(asked: true)
		return true
	}

	/// The settings, beside the stage, which opens for them: what they change is seen on it.
	/// `activating` is off for a look at the app that must not take the keyboard.
	func showLook(_ section: LookSection? = nil, activating: Bool = true) {
		if activating { open() } else { show(asked: false) }
		guard let window else { return }
		let panel = panel ?? LookPanel(looks: looks, model: model, updates: updates, light: light)
		self.panel = panel
		if let section { panel.content.section = section }
		if !panel.isVisible {
			place(panel, beside: window)
			window.addChildWindow(panel, ordered: .above)
		}
		if activating { panel.makeKeyAndOrderFront(nil) } else { panel.orderFrontRegardless() }
	}

	/// False when it was not open.
	@discardableResult
	func closeLook() -> Bool {
		guard let panel, panel.isVisible else { return false }
		panel.close()
		return true
	}

	private func place(_ panel: LookPanel, beside window: StageWindow) {
		guard let screen = window.screen ?? NSScreen.screens.first else { return }
		let stage = window.stage
		var words: CGRect?
		if stage.model.screen.isStage {
			// where the words go when the song is sung, whether or not it is being sung now
			let area = StageLayout(stage.model.screen == .clock ? .clock : .lyrics, size: stage.bounds.size).lyrics
			words = window.convertToScreen(stage.convert(area, to: nil))
		}
		panel.setFrame(StageLayout.panel(panel.frame.size, beside: window.frame, on: screen.visibleFrame, words: words), display: true)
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
		arrangeScreens()
		switch model.state.playback {
		case .closed, .denied, .stopped: isDismissed = false
		default: break
		}
		if model.state.isOpen, !isDismissed, window?.isVisible != true, window?.isMiniaturized != true, !NSApp.isHidden {
			show(asked: false)
		}
		keepAwake()
	}

	/// The stage shows the words when its display is among the chosen ones; the others get a window of
	/// their own while the stage shows a song. Esc there leaves the stage, which takes them away.
	private func arrangeScreens() {
		let screens = NSScreen.screens
		let home = window?.screen?.id ?? screens.first?.id
		let (isOnStage, elsewhere) = model.state.wordDisplays(
			choice: looks.look.lyricScreens, connected: screens.map(\.id), home: home, window: windowState())
		window?.stage.isWordless = !isOnStage
		for (id, other) in others where !elsewhere.contains(id) {
			other.close()
			others[id] = nil
		}
		for screen in screens where elsewhere.contains(screen.id) {
			if let other = others[screen.id] {
				other.setFrame(screen.frame, display: true)
				continue
			}
			// ordered once: doing it at every change would keep covering what is on that display
			let other = WordsWindow(model: model, looks: looks)
			other.stage = window
			others[screen.id] = other
			other.setFrame(screen.frame, display: true)
			if NSApp.isActive || mayComeForward { other.orderFrontRegardless() } else { other.orderBack(nil) }
		}
	}

	private var mayComeForward: Bool {
		Self.comesForward(
			frontmost: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
			secondsSinceKey: CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown))
	}

	private func show(asked: Bool) {
		let window = window ?? makeWindow()
		// a regular app has a Dock icon, takes keys and can go full screen
		NSApp.setActivationPolicy(.regular)
		if asked {
			window.makeKeyAndOrderFront(nil)
			NSApp.activate()
		} else if mayComeForward {
			window.orderFrontRegardless()
		} else {
			window.orderBack(nil)
		}
		model.isShown = true
		arrangeScreens()
		if asked { others.values.forEach { $0.orderFrontRegardless() } }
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
		made.closePanel = { [weak self] in self?.closeLook() ?? false }
		made.stage.showPanel = { [weak self] in self?.showLook($0) }
		window = made
		return made
	}

	/// `closing` is for the moment before AppKit says so itself.
	private func windowState(closing: Bool = false) -> WindowState {
		WindowState(
			isVisible: window?.isVisible == true && !isDismissed && !closing, isMiniaturized: window?.isMiniaturized == true,
			isHidden: NSApp.isHidden, canBeSeen: window?.occlusionState.contains(.visible) == true)
	}

	/// Keeps the display on until the activity is ended. The Mac itself is not held: with the display put
	/// to sleep by hand it may sleep too.
	static func holdDisplay() -> any NSObjectProtocol {
		ProcessInfo.processInfo.beginActivity(
			options: .idleDisplaySleepDisabled, reason: "무대나 시계를 보여 주는 중")
	}

	private func keepAwake(closing: Bool = false) {
		// this holds off the display's idle sleep only: closing the lid still puts the Mac to sleep
		let wanted = model.state.holdsDisplay(
			window: windowState(closing: closing), allowed: looks.look.keepAwake ?? true, isLocked: isLocked)
		if wanted, awake == nil {
			awake = Self.holdDisplay()
		} else if !wanted, let awake {
			ProcessInfo.processInfo.endActivity(awake)
			self.awake = nil
		}
	}

	@objc private func lockChanged(_ notification: Notification) {
		isLocked = notification.name.rawValue == "com.apple.screenIsLocked"
		keepAwake()
	}

	func windowWillClose(_ notification: Notification) {
		isDismissed = true
		model.isShown = false
		closeLook()
		arrangeScreens()
		keepAwake(closing: true)
		NSApp.setActivationPolicy(.accessory)
	}

	// covered, uncovered, or left behind on another Space
	func windowDidChangeOcclusionState(_ notification: Notification) { keepAwake() }
	// the words on other displays go and come back with the stage, which tells nobody else
	func windowDidMiniaturize(_ notification: Notification) {
		arrangeScreens()
		keepAwake(closing: true)
	}

	func windowDidDeminiaturize(_ notification: Notification) {
		arrangeScreens()
		keepAwake()
	}
	func windowDidEnterFullScreen(_ notification: Notification) { window?.stage.render() }
	func windowDidExitFullScreen(_ notification: Notification) { window?.stage.render() }

	func windowDidChangeScreen(_ notification: Notification) { arrangeScreens() }

	@objc private func screensChanged(_ notification: Notification) { arrangeScreens() }

	@objc private func hiddenChanged(_ notification: Notification) {
		arrangeScreens()
		keepAwake()
	}

	@objc private func systemChanged(_ notification: Notification) {
		window?.stage.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
	}
}
