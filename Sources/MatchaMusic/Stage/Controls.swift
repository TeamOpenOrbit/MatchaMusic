import AppKit

enum Control: CaseIterable {
	/// The cover on the start screen, which leads back to the stage.
	case cover
	case back, previous, play, next, forward
	case playlists, light, style, settings, clock, fullScreen
	/// The one button of a message.
	case action
}

/// A round or pill-shaped button on translucent dark glass, reachable by Tab whatever the system's
/// keyboard setting says.
final class StageButton: NSButton {
	let control: Control
	/// The cover button shows only the cover under it.
	private let isClear: Bool
	private var symbol = ""
	private var text = ""
	private var fill: NSColor?
	private var isHovered = false { didSet { paint() } }
	/// Corner radius, or nil for a circle or a pill.
	var radius: CGFloat? { didSet { paint() } }

	init(_ control: Control) {
		self.control = control
		isClear = control == .cover
		super.init(frame: .zero)
		isBordered = false
		title = ""
		wantsLayer = true
		setButtonType(.momentaryChange)
		addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
	}

	@available(*, unavailable) required init?(coder: NSCoder) { nil }

	private static func font(in height: CGFloat) -> NSFont { .systemFont(ofSize: height * 0.34, weight: .semibold) }

	/// The width a pill needs for its text, with room for the round ends.
	static func width(for text: String, height: CGFloat) -> CGFloat {
		(text as NSString).size(withAttributes: [.font: font(in: height)]).width + height
	}

	/// `name` is what VoiceOver reads and the help tag says; `text` shows beside the symbol.
	func show(_ symbol: String, name: LocalizedStringResource, text: String = "", fill: NSColor? = nil) {
		let name = String(localized: name)
		self.fill = fill
		toolTip = name
		setAccessibilityLabel(name)
		// VoiceOver meets the cell, which would read the symbol's own English name
		cell?.setAccessibilityLabel(name)
		if symbol != self.symbol || text != self.text {
			(self.symbol, self.text) = (symbol, text)
			dress()
		}
		paint()
	}

	override func setFrameSize(_ size: NSSize) {
		let changed = size != frame.size
		super.setFrameSize(size)
		if changed {
			dress()
			paint()
		}
	}

	private func dress() {
		guard !isClear, frame.height > 0 else { return }
		let color: NSColor = fill == nil ? .white : .black
		let configuration = NSImage.SymbolConfiguration(pointSize: frame.height * 0.36, weight: .semibold)
			.applying(.init(paletteColors: [color]))
		image = symbol.isEmpty ? nil : NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
		imagePosition = text.isEmpty ? .imageOnly : symbol.isEmpty ? .noImage : .imageLeading
		imageHugsTitle = true
		attributedTitle = NSAttributedString(
			string: text.isEmpty || symbol.isEmpty ? text : " " + text,
			attributes: [.font: Self.font(in: frame.height), .foregroundColor: color])
	}

	private func paint() {
		guard let layer else { return }
		layer.cornerRadius = radius ?? bounds.height / 2
		if isClear {
			layer.backgroundColor = isHovered ? CGColor(gray: 1, alpha: 0.08) : nil
			return
		}
		layer.backgroundColor =
			fill?.withAlphaComponent(isHovered ? 0.85 : 1).cgColor ?? CGColor(gray: isHovered ? 0.38 : 0.14, alpha: isHovered ? 0.8 : 0.7)
		layer.borderWidth = fill == nil ? 1 : 0
		layer.borderColor = CGColor(gray: 1, alpha: 0.16)
	}

	override func mouseEntered(with event: NSEvent) { isHovered = true }
	override func mouseExited(with event: NSEvent) { isHovered = false }

	// a clicked button must not keep the keyboard, or Space would press it again
	override var acceptsFirstResponder: Bool { isEnabled && NSApp?.currentEvent?.type != .leftMouseDown }

	// Space and Return press it; AppKit does so only with the system's keyboard navigation turned on
	override func keyDown(with event: NSEvent) {
		guard event.keyCode == 49 || event.keyCode == 36 else { return super.keyDown(with: event) }
		if !event.isARepeat { performClick(nil) }
	}

	override var focusRingMaskBounds: NSRect { bounds }
	override func drawFocusRingMask() {
		let corner = radius ?? bounds.height / 2
		NSBezierPath(roundedRect: bounds, xRadius: corner, yRadius: corner).fill()
	}
}
