import AppKit
import MatchaCore
import Metal
import QuartzCore

/// The light around every display. It follows the player, and draws nothing when it is off or
/// nobody can see it.
@MainActor @Observable final class EdgeLight: NSObject {
	static let key = "edgeLight"
	static let rateKey = "edgeLightFrameRate"
	/// Frames a second. 60 is smoother, 30 costs about half the CPU.
	static let frameRates = [30, 60]
	/// Before any song has given a colour.
	private static let matcha = SIMD3<Float>(0.66, 0.83, 0.44)

	enum Unseen { case asleep, locked, switchedAway }

	var isOn: Bool {
		didSet {
			defaults.set(isOn, forKey: Self.key)
			apply()
		}
	}
	var frameRate: Int {
		didSet {
			defaults.set(frameRate, forKey: Self.rateKey)
			windows.forEach { $0.frameRate = frameRate }
		}
	}
	var reduceMotion = false { didSet { apply() } }

	@ObservationIgnored private let player: any Player
	@ObservationIgnored private let defaults: UserDefaults
	@ObservationIgnored private var unseen: Set<Unseen> = []
	@ObservationIgnored private var playback: Playback?
	@ObservationIgnored private var trackID: String?
	@ObservationIgnored private var color = EdgeLight.matcha
	// the band starts out over the top of the screen
	@ObservationIgnored private(set) var motion = LightMotion(laps: 0.85)
	@ObservationIgnored private(set) var fade = Fade(SIMD4(EdgeLight.matcha, 0))
	@ObservationIgnored private var renderer: LightRenderer?
	@ObservationIgnored private var windows: [LightWindow] = []

	init(player: any Player, defaults: UserDefaults = .standard) {
		self.player = player
		self.defaults = defaults
		isOn = defaults.object(forKey: Self.key) == nil || defaults.bool(forKey: Self.key)
		let saved = defaults.integer(forKey: Self.rateKey)
		frameRate = Self.frameRates.contains(saved) ? saved : 30
	}

	var isDrawn: Bool { isOn && unseen.isEmpty }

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
			Task {
				let data = try? await player.artwork(of: track.id)
				// a reply that comes after the song has changed colours nothing
				guard trackID == track.id else { return }
				color = data.flatMap(coverColor) ?? titleColor(track.title)
				apply()
			}
		}
		apply()
	}

	private func apply() {
		let now = CACurrentMediaTime()
		let (mode, lit): (LightMode, Bool) =
			switch playback {
			case nil, .closed, .denied: (.still, false)
			case .stopped: (.idle, true)
			case .paused: (.still, true)
			case .playing: (.playing, true)
			}
		motion.set(reduceMotion ? .still : mode, at: now)
		guard isDrawn else {
			// gone at once, and it fades in when it comes back
			fade = Fade(SIMD4(color, 0))
			windows.forEach { $0.hide() }
			return
		}
		fade.set(SIMD4(color, lit ? 1 : 0), at: now)
		if lit || fade.value(at: now).w > 0 { windows.forEach { $0.run() } }
	}

	/// One frame of one display. Every display reads the same clock, so their lights agree.
	private func draw(_ window: LightWindow, at time: Double) {
		guard let renderer else { return }
		let color = fade.value(at: time)
		let ring = Ring(laps: motion.laps(at: time), breath: motion.breath(at: time), time: time, color: color)
		window.draw(ring, with: renderer)
		if fade.moves(at: time) || motion.moves(at: time) { return }
		if color.w > 0 { window.pause() } else { window.hide() }
	}

	@objc private func rebuild() {
		windows.forEach { $0.close() }
		windows = []
		guard let renderer else { return }
		windows = NSScreen.screens.compactMap { screen in
			LightWindow(screen: screen, renderer: renderer) { [weak self] window, time in self?.draw(window, at: time) }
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

/// The colour the light takes from a cover, or nil when it is not a picture.
func coverColor(_ data: Data) -> SIMD3<Float>? {
	guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
		let space = CGColorSpace(name: CGColorSpace.sRGB),
		let context = CGContext(
			data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 32 * 4, space: space,
			bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
		let pixels = context.data
	else { return nil }
	context.draw(image, in: CGRect(x: 0, y: 0, width: 32, height: 32))
	return pickColors(Array(UnsafeRawBufferPointer(start: pixels, count: 32 * 32 * 4))).first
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
@MainActor private final class LightWindow: NSObject {
	private let panel: LightPanel
	private let layer = CAMetalLayer()
	private let map: MTLTexture
	private var link: CADisplayLink?
	private let frame: (LightWindow, Double) -> Void

	init?(screen: NSScreen, renderer: LightRenderer, frame: @escaping (LightWindow, Double) -> Void) {
		// one pixel a point: the light is soft, and the display's own pixels add nothing to it
		guard let map = renderer.map(of: ScreenShape(screen), scale: 1) else { return nil }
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
