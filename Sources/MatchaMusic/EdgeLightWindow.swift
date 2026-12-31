import AppKit
import MatchaCore
import Metal
import QuartzCore

/// The light around every display. It follows the player, and draws nothing when it is off or
/// nobody can see it.
@MainActor @Observable final class EdgeLight: NSObject {
	/// Frames a second. 60 is smoother, 30 costs about half the CPU.
	static let frameRates = Look.frameRates
	/// Before any song has given a colour.
	private static let matcha = SIMD3<Float>(0.66, 0.83, 0.44)

	enum Unseen { case asleep, locked, switchedAway }

	/// The settings the light reads, shared with the stage and the panel.
	let looks: LookStore
	var isOn: Bool {
		get { looks.look.light ?? true }
		set { looks.change { $0.light = newValue } }
	}
	var frameRate: Int {
		get { looks.look.frameRate ?? Self.frameRates[0] }
		set { looks.change { $0.frameRate = newValue } }
	}
	var reduceMotion = false { didSet { apply() } }
	/// What the beat is heard with; nil hears nothing.
	@ObservationIgnored var ear: Ear? { didSet { apply() } }
	/// The person asked for the light to hear Music.
	private(set) var mayListen: Bool
	/// It listens, and nothing comes in.
	var hearsNothing = false
	/// The first-run window shows the light before there is any music to read.
	var isPreviewing = false { didSet { apply() } }

	private static let listenKey = "edgeLightListens"

	@ObservationIgnored private let player: any Player
	@ObservationIgnored private let defaults: UserDefaults
	@ObservationIgnored private var unseen: Set<Unseen> = []
	@ObservationIgnored private var playback: Playback?
	@ObservationIgnored private var trackID: String?
	@ObservationIgnored private var coverTask: Task<Void, Never>?
	/// The colours of the cover, the strongest first.
	@ObservationIgnored private var album = [EdgeLight.matcha]
	// the band starts out over the top of the screen
	@ObservationIgnored private(set) var motion = LightMotion(laps: 0.85)
	@ObservationIgnored private(set) var fade = Fade(SIMD4(EdgeLight.matcha, 0))
	/// The second colour, when the light has two.
	@ObservationIgnored private(set) var secondFade = Fade(.zero)
	@ObservationIgnored private var renderer: LightRenderer?
	@ObservationIgnored private(set) var windows: [LightWindow] = []
	/// The displays the windows were made for, as they were then.
	@ObservationIgnored private var displays: [LitDisplay] = []

	init(player: any Player, defaults: UserDefaults = .standard, looks: LookStore? = nil) {
		self.player = player
		self.defaults = defaults
		mayListen = defaults.bool(forKey: Self.listenKey)
		self.looks = looks ?? LookStore(defaults: defaults)
		super.init()
		self.looks.onChange = { [weak self] in self?.lookChanged() }
	}

	var isDrawn: Bool { isOn && unseen.isEmpty }

	func startListening() {
		mayListen = true
		defaults.set(true, forKey: Self.listenKey)
		apply()
	}

	func stopListening() {
		mayListen = false
		defaults.removeObject(forKey: Self.listenKey)
		apply()
	}

	/// The music's beat pushes a light that moves with it.
	func kick() { motion.kick(at: CACurrentMediaTime()) }

	/// Puts the light on the displays and keeps it up with the player and the system.
	func show() {
		renderer = LightRenderer()
		let system = NotificationCenter.default
		system.addObserver(self, selector: #selector(rebuild), name: NSApplication.didChangeScreenParametersNotification, object: nil)
		let workspace = NSWorkspace.shared.notificationCenter
		for name in [
			NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
			NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification,
			NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
		] {
			workspace.addObserver(self, selector: #selector(systemChanged), name: name, object: nil)
		}
		for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
			DistributedNotificationCenter.default().addObserver(
				self, selector: #selector(systemChanged), name: Notification.Name(name), object: nil, suspensionBehavior: .deliverImmediately)
		}
		reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
		rebuild()
		let states = player.playback
		Task { [weak self] in
			for await state in states { self?.update(state) }
		}
	}

	func set(_ reason: Unseen, _ on: Bool) {
		if on { unseen.insert(reason) } else { unseen.remove(reason) }
		apply()
	}

	func update(_ state: Playback) {
		playback = state
		if let track = state.track, track.id != trackID {
			trackID = track.id
			coverTask?.cancel()
			coverTask = Task { [weak self, player] in
				await askForCover(of: track.id, from: player) { data in
					// a reply that comes after the song has changed colours nothing
					guard let self, self.trackID == track.id else { return }
					self.album = data.flatMap(coverColors) ?? titleColors(track.title)
					self.apply()
				}
			}
		}
		apply()
	}

	private func apply() {
		let now = CACurrentMediaTime()
		let (mode, lit): (LightMode, Bool) =
			switch playback {
			case nil, .closed, .denied: isPreviewing ? (.playing, true) : (.still, false)
			case .stopped: (.idle, true)
			case .paused: (.still, true)
			case .playing: (.playing, true)
			}
		let chosen: LightMode =
			switch looks.look.motion {
			case .slow where mode != .still: .idle
			case .still: .still
			default: mode
			}
		motion.set(reduceMotion ? .still : chosen, at: now)
		if let ear {
			// nothing is listened to unless a push would be seen
			let isPlaying = if case .playing = playback { true } else { false }
			let moves = isDrawn && !reduceMotion && (looks.look.motion ?? .music) == .music
			ear.listen(isPlaying && moves && (mayListen || !ear.needsAsking))
		}
		let (first, second) = colors
		guard isDrawn else {
			// gone at once, and it fades in when it comes back
			(fade, secondFade) = (Fade(SIMD4(first, 0)), Fade(SIMD4(second, 0)))
			windows.forEach { $0.hide() }
			return
		}
		fade.set(SIMD4(first, lit ? 1 : 0), at: now)
		secondFade.set(SIMD4(second, 0), at: now)
		if lit || fade.value(at: now).w > 0 { windows.forEach { $0.run() } }
	}

	private var colors: (first: SIMD3<Float>, second: SIMD3<Float>) {
		let first = album.first ?? Self.matcha
		let second = album.count > 1 ? album[1] : first
		return switch looks.look.lightColors {
		case .two: (first, second)
		// until picked, the first follows the song and the second is dark, which looks like the band
		case .custom: (looks.look.color1?.simd ?? first, looks.look.color2?.simd ?? .zero)
		default: (first, .zero)
		}
	}

	/// The ring as it is to be drawn at `time`.
	func ring(at time: Double) -> Ring {
		let look = looks.look
		var color = fade.value(at: time)
		color.w *= Float(look.brightness ?? 1)
		let second = secondFade.value(at: time)
		let isPair = (look.lightColors ?? .band) != .band
		return Ring(
			laps: motion.laps(at: time), breath: motion.breath(at: time), time: time, color: color,
			second: isPair ? SIMD3(second.x, second.y, second.z) : nil, thickness: Float(look.thickness ?? 1),
			glow: Float(look.glow ?? 1))
	}

	/// The shape the light follows on a display that looks like `screen`.
	func shape(_ screen: ScreenShape) -> ScreenShape {
		var screen = screen
		if looks.look.notch == false { (screen.notch, screen.notchDepth) = (nil, 0) }
		return screen
	}

	private func lookChanged() {
		rebuild()
		windows.forEach { $0.frameRate = frameRate }
		apply()
	}

	/// One frame of one display. Every display reads the same clock, so their lights agree.
	private func draw(_ window: LightWindow, at time: Double) {
		guard let renderer else { return }
		window.draw(ring(at: time), with: renderer)
		if fade.moves(at: time) || secondFade.moves(at: time) || motion.moves(at: time) { return }
		if fade.value(at: time).w > 0 { window.pause() } else { window.hide() }
	}

	/// New windows only when a display or the light's shape on it is not what it was: the notice comes
	/// for the Dock too, and many times a second while HDR changes its headroom.
	@objc private func rebuild() {
		guard let renderer else { return }
		let screens = NSScreen.screens
		let chosen = chosenScreens(looks.look.lightScreens, of: screens.map(\.id), automatic: screens.map(\.id))
		let lit = screens.filter { chosen.contains($0.id) }
		let next = lit.map {
			LitDisplay(id: $0.id, frame: $0.frame, scale: $0.backingScaleFactor, shape: shape(ScreenShape($0)))
		}
		if next == displays, windows.count == next.count {
			// one that was gone for a moment has had its window moved to another
			return zip(windows, next).forEach { $0.panel.setFrame($1.frame, display: false) }
		}
		displays = next
		windows.forEach { $0.close() }
		windows = zip(lit, next).compactMap { screen, display in
			LightWindow(screen: screen, shape: display.shape, renderer: renderer) { [weak self] window, time in
				self?.draw(window, at: time)
			}
		}
		windows.forEach { $0.frameRate = frameRate }
		apply()
	}

	@objc private func systemChanged(_ notification: Notification) {
		switch notification.name.rawValue {
		case NSWorkspace.screensDidSleepNotification.rawValue: set(.asleep, true)
		case NSWorkspace.screensDidWakeNotification.rawValue: set(.asleep, false)
		case NSWorkspace.sessionDidResignActiveNotification.rawValue: set(.switchedAway, true)
		case NSWorkspace.sessionDidBecomeActiveNotification.rawValue: set(.switchedAway, false)
		case "com.apple.screenIsLocked": set(.locked, true)
		case "com.apple.screenIsUnlocked": set(.locked, false)
		default: reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
		}
	}
}

/// The colours the light takes from a cover, or nil when it is not a picture.
func coverColors(_ data: Data) -> [SIMD3<Float>]? {
	guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
		let pixels = coverPixels(image)
	else { return nil }
	return pickColors(pixels)
}

func coverColor(_ data: Data) -> SIMD3<Float>? { coverColors(data)?.first }

extension NSScreen {
	/// Stays the same when the display is unplugged and plugged in again.
	var id: String {
		let number = (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
		guard let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return String(number) }
		return CFUUIDCreateString(nil, uuid) as String
	}
}

extension ScreenShape {
	init(_ screen: NSScreen) {
		let size = screen.frame.size
		self.init(width: Float(size.width), height: Float(size.height))
		let top = screen.safeAreaInsets.top
		if top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
			notch = Float(left.width)...Float(size.width - right.width)
			notchDepth = Float(top)
			// only the built-in displays with a notch have rounded top corners; macOS does not tell the radius
			corner = 10
		}
	}
}

/// What one window of the light was made for.
private struct LitDisplay: Equatable {
	let id: String
	let frame: CGRect
	let scale: CGFloat
	let shape: ScreenShape
}

/// Above the menu bar and every app, on every Space, and never in the way of the mouse or keyboard.
final class LightPanel: NSPanel {
	init(frame: NSRect) {
		super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
		level = .screenSaver
		collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
		isOpaque = false
		backgroundColor = .clear
		hasShadow = false
		ignoresMouseEvents = true
		hidesOnDeactivate = false
		isReleasedWhenClosed = false
		animationBehavior = .none
	}

	override var canBecomeKey: Bool { false }
	override var canBecomeMain: Bool { false }
	// AppKit would push a window out from under the menu bar
	override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// The light of one display: its panel, its picture of the screen's shape and its display link.
@MainActor final class LightWindow: NSObject {
	let panel: LightPanel
	private let layer = CAMetalLayer()
	private let map: MTLTexture
	private var link: CADisplayLink?
	private let frame: (LightWindow, Double) -> Void

	init?(screen: NSScreen, shape: ScreenShape, renderer: LightRenderer, frame: @escaping (LightWindow, Double) -> Void) {
		// one pixel a point: the light is soft, and the display's own pixels add nothing to it
		guard let map = renderer.map(of: shape, scale: 1) else { return nil }
		self.map = map
		self.frame = frame
		panel = LightPanel(frame: screen.frame)
		super.init()
		layer.device = renderer.device
		layer.pixelFormat = LightRenderer.format
		layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
		layer.isOpaque = false
		layer.drawableSize = CGSize(width: map.width, height: map.height)
		let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
		view.layer = layer
		view.wantsLayer = true
		panel.contentView = view
		panel.setFrame(screen.frame, display: false)
		link = view.displayLink(target: self, selector: #selector(tick))
		link?.isPaused = true
		link?.add(to: .main, forMode: .common)
	}

	var frameRate = 30 {
		didSet {
			let rate = Float(frameRate)
			link?.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
		}
	}

	func run() {
		if !panel.isVisible {
			// the layer still holds the frame from before it was hidden
			frame(self, CACurrentMediaTime())
			panel.orderFrontRegardless()
		}
		link?.isPaused = false
	}

	func pause() { link?.isPaused = true }

	func hide() {
		pause()
		panel.orderOut(nil)
	}

	func close() {
		link?.invalidate()
		link = nil
		panel.close()
	}

	func draw(_ ring: Ring, with renderer: LightRenderer) {
		guard let drawable = layer.nextDrawable(), let commands = renderer.queue.makeCommandBuffer() else { return }
		renderer.draw(ring, map: map, into: drawable.texture, with: commands)
		commands.present(drawable)
		commands.commit()
	}

	@objc private func tick(_ link: CADisplayLink) {
		autoreleasepool { frame(self, link.targetTimestamp) }
	}
}
