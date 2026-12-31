import AppKit
import MatchaCore

/// The pictures behind the controls: the blurred backdrop, the halo and the cover. All of it is
/// Core Animation, so the drift and the moves cost the app nothing per frame.
@MainActor final class ArtworkView: NSView {
	private let backdrop = CALayer()
	private let vignette = CAGradientLayer()
	private let scrim = CAGradientLayer()
	private let halo = CAGradientLayer()
	private let drop = CALayer()
	private let clip = CALayer()
	private let picture = CALayer()
	private var shown: (image: CGImage, backdrop: CGImage)?
	/// Seconds the cover has drifted before it was last held, and when it went on since.
	private var driftedFor = 0.0
	private var driftsSince: CFTimeInterval?
	/// How opaque the card and its shadow are while whole.
	private var card: (clip: Float, drop: Float) = (0, 0)
	/// How much of the card has gone to dust.
	var dissolved: Float = 0 {
		didSet {
			guard dissolved != oldValue else { return }
			CATransaction.begin()
			CATransaction.setDisableActions(true)
			fadeCard()
			CATransaction.commit()
		}
	}

	override var isFlipped: Bool { true }

	init() {
		super.init(frame: .zero)
		wantsLayer = true
		layer?.masksToBounds = true
		backdrop.contentsGravity = .resizeAspectFill
		vignette.type = .radial
		vignette.colors = [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 0.1), CGColor(gray: 0, alpha: 0.7)]
		vignette.locations = [0, 0.5, 1]
		vignette.startPoint = CGPoint(x: 0.5, y: 0.5)
		// past the corners, or the gradient would end in a visible ring
		vignette.endPoint = CGPoint(x: 1.25, y: 1.25)
		scrim.colors = [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 0.45)]
		halo.type = .radial
		halo.startPoint = CGPoint(x: 0.5, y: 0.5)
		halo.endPoint = CGPoint(x: 1, y: 1)
		drop.shadowColor = .black
		drop.shadowOpacity = 0.45
		clip.masksToBounds = true
		picture.backgroundColor = CGColor(gray: 0.08, alpha: 1)
		picture.contentsGravity = .resizeAspectFill
		clip.addSublayer(picture)
		for part in [backdrop, vignette, scrim, halo, drop, clip] { layer?.addSublayer(part) }
	}

	@available(*, unavailable) required init?(coder: NSCoder) { nil }

	override func hitTest(_ point: NSPoint) -> NSView? { nil }

	private func fadeCard() {
		clip.opacity = card.clip * (1 - dissolved)
		drop.opacity = card.drop * (1 - dissolved)
	}

	/// The scale and the shift of the drifting picture as it is seen now, the shift in widths of the card.
	var drifted: (scale: Float, shift: SIMD2<Float>) {
		let seen = (picture.presentation() ?? picture).transform
		let side = max(picture.bounds.width, 1)
		return (Float(seen.m11), SIMD2(Float(seen.m41 / side), Float(seen.m42 / side)))
	}

	/// `duration` is how long the pieces take to move to their new places. With `shrinks`, the card
	/// draws back a little as the clock takes over.
	func show(_ cover: Cover?, layout: StageLayout, screen: StageScreen, over duration: Double, shrinks: Bool = false) {
		CATransaction.begin()
		CATransaction.setAnimationDuration(duration)
		CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.4, 0, 0.15, 1))
		if duration == 0 { CATransaction.setDisableActions(true) }
		defer { CATransaction.commit() }

		if cover == nil {
			(shown, picture.contents, backdrop.contents) = (nil, nil, nil)
		} else if let cover, cover.image !== shown?.image || cover.backdrop !== shown?.backdrop {
			if shown != nil {
				let fade = CATransition()
				fade.duration = 0.35
				picture.add(fade, forKey: "contents")
				backdrop.add(fade, forKey: "contents")
			}
			shown = (cover.image, cover.backdrop)
			picture.contents = cover.image
			backdrop.contents = cover.backdrop
		}

		let carded = screen == .art && cover?.fills == false
		backdrop.frame = bounds
		vignette.frame = bounds
		scrim.frame = CGRect(x: 0, y: bounds.height * 0.72, width: bounds.width, height: bounds.height * 0.28)
		// under the clock it is a wallpaper, dark enough for words in the same colours
		backdrop.opacity = carded ? 1 : screen == .clock ? 0.45 : 0
		vignette.opacity = carded || screen == .clock ? 1 : 0
		scrim.opacity = screen == .art ? 1 : 0

		let hasCover = !layout.cover.isNull
		let border = layout.coverBorder
		let frame = hasCover ? layout.cover.insetBy(dx: -border, dy: -border) : clip.frame
		let radius = layout.coverRadius + border
		let wasHidden = card.clip == 0
		card = (hasCover ? 1 : 0, hasCover && !(screen == .art && cover?.fills == true) ? 1 : 0)
		fadeCard()
		let size = screen == .clock && shrinks ? CATransform3DMakeScale(0.92, 0.92, 1) : CATransform3DIdentity
		(clip.transform, drop.transform) = (size, size)
		if hasCover {
			// a card that was not there appears in its place rather than flying to it
			CATransaction.begin()
			defer { CATransaction.commit() }
			if wasHidden { CATransaction.setDisableActions(true) }
			let path = CGPath(roundedRect: CGRect(origin: .zero, size: frame.size), cornerWidth: radius, cornerHeight: radius, transform: nil)
			if duration > 0, !wasHidden, let old = drop.shadowPath {
				let morph = CABasicAnimation(keyPath: "shadowPath")
				morph.fromValue = old
				morph.duration = duration
				morph.timingFunction = CATransaction.animationTimingFunction()
				drop.add(morph, forKey: "shadowPath")
			}
			drop.shadowPath = path
			drop.frame = frame
			drop.shadowRadius = 0.035 * frame.width
			drop.shadowOffset = CGSize(width: 0, height: 0.018 * frame.width)
			clip.frame = frame
			clip.cornerRadius = radius
			clip.borderWidth = border
			clip.borderColor = CGColor(gray: 0.6, alpha: 0.3)
			// inside the frame on the start screen, and past it never; by size and middle, as `frame` means
			// something else while the drift is held part way
			picture.bounds.size = CGRect(origin: .zero, size: frame.size).insetBy(dx: border, dy: border).size
			picture.position = CGPoint(x: frame.width / 2, y: frame.height / 2)
			picture.cornerRadius = layout.coverRadius
			picture.masksToBounds = true
			// dark is not black: a cover that stands alone melts into the background
			clip.mask = screen == .art && cover?.fills == true ? Self.melting(CGRect(origin: .zero, size: frame.size)) : nil
		}

		halo.opacity = screen == .start ? 1 : 0
		if screen == .start {
			let color = cover?.colors.first ?? SIMD3(0.66, 0.83, 0.44)
			let reach = layout.cover.width / 2 + 0.23 * bounds.height
			halo.frame = CGRect(x: layout.cover.midX - reach, y: layout.cover.midY - reach, width: 2 * reach, height: 2 * reach)
			halo.colors = [0.5, 0.26, 0.07, 0].map {
				CGColor(srgbRed: CGFloat(color.x), green: CGFloat(color.y), blue: CGFloat(color.z), alpha: $0)
			}
			halo.locations = [0, 0.4, 0.72, 1]
		}
	}

	/// Fades the outer 12 % of every side.
	private static func melting(_ bounds: CGRect) -> CALayer {
		func edge(_ end: CGPoint) -> CAGradientLayer {
			let layer = CAGradientLayer()
			layer.frame = bounds
			layer.colors = [0, 1, 1, 0].map { CGColor(gray: 0, alpha: $0) }
			layer.locations = [0, 0.12, 0.88, 1]
			(layer.startPoint, layer.endPoint) =
				end.x > 0 ? (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)) : (CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1))
			return layer
		}
		let across = edge(CGPoint(x: 1, y: 0))
		across.mask = edge(CGPoint(x: 0, y: 1))
		return across
	}

	/// The slow zoom of the cover: 100 to 106 % and back every 20 s. A stop holds it where it is, and
	/// not by stopping the layer's clock, which would hold the next cover and the next layout too.
	func drift(_ on: Bool, allowed: Bool) {
		guard allowed else {
			picture.removeAnimation(forKey: "drift")
			(picture.transform, driftedFor, driftsSince) = (CATransform3DIdentity, 0, nil)
			return
		}
		guard on != (driftsSince != nil) else { return }
		CATransaction.begin()
		CATransaction.setDisableActions(true)
		defer { CATransaction.commit() }
		if on {
			let move = CABasicAnimation(keyPath: "transform")
			let side = picture.bounds.width
			move.fromValue = CATransform3DIdentity
			move.toValue = CATransform3DScale(CATransform3DMakeTranslation(0.012 * side, -0.01 * side, 0), 1.06, 1.06, 1)
			move.duration = 10
			move.autoreverses = true
			move.repeatCount = .infinity
			move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
			move.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
			move.timeOffset = driftedFor
			picture.add(move, forKey: "drift")
			driftsSince = CACurrentMediaTime()
		} else if let since = driftsSince {
			picture.transform = (picture.presentation() ?? picture).transform
			picture.removeAnimation(forKey: "drift")
			(driftedFor, driftsSince) = (driftedFor + CACurrentMediaTime() - since, nil)
		}
	}

	/// Start screen to stage: the pictures arrive from 90 % of their size after a moment of black.
	func arrive(over duration: Double, scaled: Bool) {
		guard let layer else { return }
		for part in [backdrop, vignette, halo, drop, clip] {
			let fade = CAKeyframeAnimation(keyPath: "opacity")
			fade.values = [0, 0, part.opacity]
			fade.keyTimes = [0, 0.33, 1]
			fade.duration = duration
			part.add(fade, forKey: "arrive")
		}
		guard scaled else { return }
		let middle = CGPoint(x: layer.bounds.midX, y: layer.bounds.midY)
		for part in [drop, clip] {
			let grow = CABasicAnimation(keyPath: "transform")
			let off = CGPoint(x: (middle.x - part.position.x) * 0.1, y: (middle.y - part.position.y) * 0.1)
			grow.fromValue = CATransform3DScale(CATransform3DMakeTranslation(off.x, off.y, 0), 0.9, 0.9, 1)
			grow.duration = duration * 0.66
			grow.beginTime = CACurrentMediaTime() + duration * 0.33
			grow.fillMode = .backwards
			grow.timingFunction = CAMediaTimingFunction(name: .easeOut)
			part.add(grow, forKey: "grow")
		}
	}
}
