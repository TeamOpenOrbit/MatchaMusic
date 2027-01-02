import AppKit
import MatchaCore

/// The date and the time of the clock scene. It wakes once a minute, and draws frames only while the
/// digits change.
final class ClockView: NSView {
	var dayBox = CGRect.null { didSet { if dayBox != oldValue { needsDisplay = true } } }
	/// Its height is that of the digits.
	var timeBox = CGRect.null { didSet { if timeBox != oldValue { needsDisplay = true } } }
	var reduceMotion = false
	var now: () -> Date = { .now }
	var locale = Locale.autoupdatingCurrent
	/// The day is in the app's own language, which the region of the Mac may not be.
	var language = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
	var timeZone = TimeZone.autoupdatingCurrent
	private(set) var time = ""
	private(set) var day = ""
	/// The digits on their way out.
	private(set) var old = ""
	/// How far the new digits have taken over from the old ones.
	var progress: CGFloat = 1 { didSet { needsDisplay = true } }
	private var timer: Timer?
	private var link: CADisplayLink?
	private var started: CFTimeInterval?

	var isRunning = false {
		didSet {
			guard isRunning != oldValue else { return }
			setAccessibilityElement(isRunning)
			if isRunning {
				read(animated: false)
			} else {
				timer?.invalidate()
				finish()
			}
		}
	}

	override var isFlipped: Bool { true }

	init() {
		super.init(frame: .zero)
		wantsLayer = true
		setAccessibilityElement(false)
		setAccessibilityRole(.staticText)
		// the clock is set, the Mac wakes, the zone or the 12-hour setting changes
		let system = NotificationCenter.default
		for (center, name) in [
			(system, Notification.Name.NSSystemClockDidChange), (system, .NSSystemTimeZoneDidChange),
			(system, NSLocale.currentLocaleDidChangeNotification), (NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification),
		] {
			center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
				MainActor.assumeIsolated { self?.tick() }
			}
		}
	}

	@available(*, unavailable) required init?(coder: NSCoder) { nil }

	override func hitTest(_ point: NSPoint) -> NSView? { nil }

	func tick() {
		if isRunning { read(animated: true) }
	}

	private func read(animated: Bool) {
		let date = now()
		let next = clockTime(date, locale: locale, timeZone: timeZone)
		let today = clockDay(date, locale: language, timeZone: timeZone)
		if next != time || today != day {
			let changes = animated && next != time && !time.isEmpty
			(old, time, day) = (time, next, today)
			setAccessibilityLabel(today + " " + next)
			finish()
			if changes { wipe() }
			needsDisplay = true
		}
		schedule(after: date)
	}

	private func schedule(after date: Date) {
		timer?.invalidate()
		let next = Timer(fire: nextMinute(after: date), interval: 0, repeats: false) { [weak self] _ in
			MainActor.assumeIsolated { self?.tick() }
		}
		RunLoop.main.add(next, forMode: .common)
		timer = next
	}

	private func wipe() {
		progress = 0
		link = displayLink(target: self, selector: #selector(step))
		link?.add(to: .main, forMode: .common)
	}

	private func finish() {
		link?.invalidate()
		(link, started) = (nil, nil)
		if progress != 1 { progress = 1 }
	}

	@objc private func step(_ link: CADisplayLink) {
		let start = started ?? link.timestamp
		started = start
		let done = (link.targetTimestamp - start) / (reduceMotion ? 0.2 : 0.4)
		if done >= 1 { finish() } else { progress = done }
	}

	override func draw(_ dirtyRect: NSRect) {
		guard !timeBox.isNull else { return }
		let small = NSFont.systemFont(ofSize: dayBox.height / 1.4, weight: .semibold)
		draw(day, font: small, gray: 0.72, middle: CGPoint(x: dayBox.midX, y: dayBox.midY), alpha: 1)
		// as tall as the box, unless a narrow window has no room for five characters of that height
		let large = NSFont.monospacedDigitSystemFont(ofSize: min(timeBox.height / 0.71, timeBox.width / 3.1), weight: .semibold)
		let middle = CGPoint(x: timeBox.midX, y: timeBox.midY)
		if progress >= 1 { return draw(time, font: large, gray: 1, middle: middle, alpha: 1) }
		if reduceMotion {
			draw(old, font: large, gray: 1, middle: middle, alpha: 1 - progress)
			draw(time, font: large, gray: 1, middle: middle, alpha: progress)
			return
		}
		// a line rises through the digits: the new ones are under it, what is left of the old ones above
		let ink = timeBox.insetBy(dx: 0, dy: -0.25 * timeBox.height)
		// on a whole point, or the two halves leave a hairline where they meet
		let line = (ink.maxY - progress * ink.height).rounded()
		for (text, part) in [
			(old, CGRect(x: 0, y: 0, width: bounds.width, height: line)),
			(time, CGRect(x: 0, y: line, width: bounds.width, height: bounds.height - line)),
		] {
			NSGraphicsContext.saveGraphicsState()
			part.clip()
			draw(text, font: large, gray: 1, middle: middle, alpha: 1)
			NSGraphicsContext.restoreGraphicsState()
		}
	}

	/// Centred on the middle of the capitals and digits.
	private func draw(_ text: String, font: NSFont, gray: CGFloat, middle: CGPoint, alpha: CGFloat) {
		let line = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor(white: gray, alpha: alpha)])
		line.draw(at: CGPoint(x: middle.x - line.size().width / 2, y: middle.y + font.capHeight / 2 - font.ascender))
	}
}
