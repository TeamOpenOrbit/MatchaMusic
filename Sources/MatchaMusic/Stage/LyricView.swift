import AppKit
import MatchaCore
import Metal
import QuartzCore

enum LyricStyleKind: String, CaseIterable, Sendable {
	/// 스택
	case stack
	/// 휜 스택
	case bent
	/// 별자리
	case constellation

	/// Anything unknown is the automatic one.
	init(_ look: Look) { self = look.style.flatMap(Self.init(rawValue:)) ?? .stack }

	/// Whether the sung word stands on a box.
	var hasBox: Bool { self != .constellation }

	func style(_ words: [Word], on stage: Stage) -> any LyricStyle {
		switch self {
		case .stack: Stack(words, on: stage)
		case .bent: BentStack(words, on: stage)
		case .constellation: Constellation(words, on: stage)
		}
	}

	func colors(_ album: [SIMD3<Float>]) -> LyricColors {
		self == .constellation ? skyColors(album) : lyricColors(album, bent: self == .bent)
	}

	/// The same with the person's choices on top. Those for a box mean nothing without one.
	func chosen(_ album: [SIMD3<Float>], _ look: Look) -> (colors: LyricColors, adjusted: LyricColors.Adjusted) {
		var look = look
		if !hasBox { look.box = false }
		return colors(album).chosen(look)
	}
}

extension Placed.Role {
	/// Whether it is drawn from the pictures of a word; the rest are only shapes.
	var needsSprites: Bool {
		switch self {
		case .word, .icon, .backdrop, .glow: true
		case .star, .ring, .link: false
		}
	}
}

/// What a song is for the lyrics.
struct LyricSong: Equatable, Sendable {
	let words: [Word]
	let genre: String
	/// From the song: the same song always gets the same offsets and icon sides.
	let seed: UInt64
}

extension LyricSong {
	init(_ words: [Word], of track: Track) {
		self.init(words: words, genre: track.genre, seed: textSeed(track.title + "\n" + track.artist))
	}
}

/// How far a word's box and letters reach, by the numbers `WordRaster` draws them with.
func boxReach(_ shape: BoxShape, roundness: CGFloat, face: Look.Face) -> @Sendable (String) -> Reach {
	{ text in
		let font = letterFont(face)
		func line(_ text: String) -> CTLine {
			CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
		}
		let ascender = CTLineGetBoundsWithOptions(line("h"), .useGlyphPathBounds).height
		let word = line(text)
		let advance = CGFloat(CTLineGetTypographicBounds(word, nil, nil, nil))
		let glyphs = CTLineGetBoundsWithOptions(word, .useGlyphPathBounds)
		let ink = glyphs.isNull || glyphs.isEmpty ? CGRect(x: 0, y: 0, width: advance, height: ascender) : glyphs
		let box = shape.rect(advance: advance, ink: ink.minY...ink.maxY, em: CTFontGetSize(font), roundness: roundness)
		return Reach(
			side: Float(-box.minX / ascender), above: Float(box.maxY / ascender) - 0.5, below: 0.5 - Float(box.minY / ascender),
			under: Float(max(-ink.minY, 0) / ascender))
	}
}

/// One song set up for one size of stage: what the view draws, and what pictures made off screen draw.
struct LyricScene {
	let words: [Word]
	let style: any LyricStyle
	/// `size` is the view in pixels; `area` is in heights of it.
	let size: CGSize
	let textures = WordTextures()
	private(set) var colors: LyricColors
	private let kind: LyricStyleKind
	private let zoom: Float
	private var backdropBehind = false
	private let lens: SIMD2<Float>
	private let renderer: LyricRenderer
	private let raster: WordRaster
	private let largest: @Sendable (Int) -> WordSprites

	/// How many words are made ready before they are sung.
	private static let ahead = 3

	init(
		_ song: LyricSong, colors album: [SIMD3<Float>], kind: LyricStyleKind, area: CGRect, size: CGSize, look: Look = Look(),
		reduceMotion: Bool, renderer: LyricRenderer
	) {
		let words = song.words
		let face = look.face ?? .system
		let zoom = Float(look.size ?? 1)
		// a style that does not fill its area gets larger in the same room: it is set up smaller and zoomed back
		let shrink = CGFloat(1 / max(zoom, 1))
		let inner = area.insetBy(dx: area.width * (1 - shrink) / 2, dy: area.height * (1 - shrink) / 2)
		let shape = kind.hasBox ? look.shape ?? .plain : nil
		let roundness = look.roundness.map { CGFloat($0) } ?? roundnessOf(words, genre: song.genre)
		var reach: @Sendable (String) -> Reach = { _ in Reach() }
		if let shape { reach = boxReach(shape, roundness: roundness, face: face) }
		let stage = Stage(
			area: inner, seed: song.seed, still: reduceMotion, icons: look.icons != .off, size: zoom, width: wordWidth(in: face),
			reach: reach)
		let style = kind.style(words, on: stage)
		let raster = WordRaster(
			device: renderer.device, queue: renderer.queue, shape: shape, roundness: roundness, face: face)
		self.zoom = zoom
		self.kind = kind
		self.words = words
		self.style = style
		self.size = size
		self.renderer = renderer
		self.raster = raster
		colors = kind.chosen(album, look).colors
		backdropBehind = look.icons == .behind
		lens = SIMD2(Float(area.midX), Float(area.midY))
		let height = size.height
		largest = { id in
			// as large as this word is ever shown: the styles rest it at a size for each word that follows
			var tall: Float = 0
			for j in id..<min(id + 8, words.count) {
				let next = j + 1 < words.count ? words[j + 1].start : .infinity
				for placed in style.layout(at: min(words[j].start + 0.3, next - 1e-4)) where placed.id == id && placed.role == .word {
					tall = max(tall, placed.height)
				}
			}
			return raster.sprites(words[id].text, icon: iconFor(words[id].text), height: CGFloat(tall * zoom) * height)
		}
	}

	/// Colours and opacities change without setting anything up again.
	mutating func recolor(_ album: [SIMD3<Float>], look: Look) {
		colors = kind.chosen(album, look).colors
	}

	/// What is on the stage at `time`: what the style places, over the large icon if there is to be one.
	func layout(at time: Double) -> [Placed] {
		let placed = style.layout(at: time)
		return backdropBehind ? backdrop(placed, words: words, at: time, center: lens) + placed : placed
	}

	/// Draws the words as they are at `time`; false when a word was not ready and is missing.
	@discardableResult
	func draw(_ placed: [Placed], at time: Double, into target: MTLTexture, with commands: MTLCommandBuffer, wait: Bool = false) -> Bool {
		let sprites = prepare(placed, at: time, wait: wait)
		renderer.draw(placed, sprites: sprites, colors: colors, lens: lens, zoom: zoom, into: target, with: commands)
		return placed.allSatisfy { !$0.role.needsSprites || sprites[$0.id] != nil }
	}

	/// The newest word first, then what is coming: the textures to keep, ready or on their way.
	func prepare(_ placed: [Placed], at time: Double, wait: Bool = false) -> [Int: WordSprites] {
		var ids: [Int] = []
		for word in placed.reversed() where word.role.needsSprites && ids.last != word.id && !ids.contains(word.id) { ids.append(word.id) }
		let next = (wordIndex(words, at: time) ?? -1) + 1
		ids += (next..<min(next + Self.ahead, words.count)).filter { !ids.contains($0) }
		return textures.keep(ids, wait: wait, make: largest)
	}
}

/// The words of one song over a transparent ground. It draws only while something can move, and
/// takes no clicks. A new song is a new view.
final class LyricView: NSView {
	/// The link restarts this long before the next word, so that its first frame is not late.
	static let early = 0.06
	/// The same after more than a second of rest: the display shows the first new frame after one some
	/// 50 ms late, so the old picture is sent again until then.
	static let earlyAfterRest = 0.25

	var kind: LyricStyleKind { didSet { if kind != oldValue { rebuild() } } }
	/// The rectangle the lyrics may use, in heights of this view, from its top left.
	var area: CGRect {
		didSet {
			guard area != oldValue else { return }
			rebuild()
			// the words move to their new place, and must not blink away on the way
			waits = true
		}
	}
	/// What `pickColors` gives for the cover, the strongest first.
	var colors: [SIMD3<Float>] { didSet { if colors != oldValue { scene?.recolor(colors, look: look); redraw() } } }
	/// The person's settings. The style is `kind`'s to say.
	var look: Look {
		didSet {
			guard look != oldValue else { return }
			if look.setsTheSameWords(as: oldValue) {
				scene?.recolor(colors, look: look)
				redraw()
			} else {
				rebuild()
				// a setting that moves must not blink the words away while they are made again
				waits = true
			}
		}
	}
	var frameRate: Float = 60 { didSet { applyRate() } }
	private var waits = false
	var reduceMotion: Bool { didSet { if reduceMotion != oldValue { rebuild() } } }

	private let song: LyricSong
	private let songTime: (CFTimeInterval) -> Double
	private let metal = CAMetalLayer()
	private(set) var scene: LyricScene?
	private var link: CADisplayLink?
	private var timer: Timer?
	private var playing = false
	private var shown: Double?
	/// What is on the layer now; nil when it has to be drawn again.
	private(set) var drawn: [Placed]?
	/// Whether frames are asked for, and the seconds after which they are again when not.
	private(set) var isAwake = false
	private(set) var sleepsFor: Double?
	/// Woken from a long rest: every frame is drawn until the picture changes.
	private var isDue = false

	/// `songTime` turns a time of `CACurrentMediaTime`'s clock into seconds into the song.
	init(
		song: LyricSong, colors: [SIMD3<Float>], kind: LyricStyleKind, area: CGRect, look: Look = Look(),
		songTime: @escaping (CFTimeInterval) -> Double
	) {
		self.song = song
		self.colors = colors
		self.kind = kind
		self.area = area
		self.look = look
		self.songTime = songTime
		reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
		super.init(frame: .zero)
		metal.device = LyricRenderer.shared?.device
		metal.pixelFormat = LyricRenderer.format
		metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
		metal.isOpaque = false
		layer = metal
		wantsLayer = true
		NSWorkspace.shared.notificationCenter.addObserver(
			self, selector: #selector(motionChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError() }

	/// Call on every news from the player: it plays, it stopped playing, or the position jumped.
	func follow(playing: Bool) {
		self.playing = playing
		redraw()
	}

	override func hitTest(_ point: NSPoint) -> NSView? { nil }

	override func setFrameSize(_ newSize: NSSize) {
		super.setFrameSize(newSize)
		resize()
	}

	override func viewDidChangeBackingProperties() {
		super.viewDidChangeBackingProperties()
		resize()
	}

	override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		let center = NotificationCenter.default
		center.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
		link?.invalidate()
		link = nil
		guard let window else { return sleep(for: nil) }
		center.addObserver(self, selector: #selector(seen), name: NSWindow.didChangeOcclusionStateNotification, object: window)
		link = displayLink(target: self, selector: #selector(frameDue))
		applyRate()
		link?.isPaused = true
		link?.add(to: .main, forMode: .common)
		resize()
		redraw()
	}

	private func applyRate() {
		link?.preferredFrameRateRange = CAFrameRateRange(minimum: frameRate, maximum: frameRate, preferred: frameRate)
	}

	override func viewDidHide() {
		super.viewDidHide()
		sleep(for: nil)
	}

	override func viewDidUnhide() {
		super.viewDidUnhide()
		redraw()
	}

	/// Nobody can see a hidden view or a covered window.
	var isSeen: Bool {
		guard let window else { return false }
		return window.occlusionState.contains(.visible) && !isHiddenOrHasHiddenAncestor
	}

	@objc private func seen() {
		if isSeen { redraw() } else { sleep(for: nil) }
	}

	@objc private func motionChanged() {
		reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
	}

	private func resize() {
		let scale = window?.backingScaleFactor ?? 2
		let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
		metal.contentsScale = scale
		if size.width > 0, size.height > 0, size != scene?.size {
			metal.drawableSize = size
			rebuild()
		}
	}

	private func rebuild() {
		guard let renderer = LyricRenderer.shared, metal.drawableSize.width > 0, !bounds.isEmpty else { return }
		scene = LyricScene(
			song, colors: colors, kind: kind, area: area, size: metal.drawableSize, look: look, reduceMotion: reduceMotion,
			renderer: renderer)
		redraw()
	}

	private func redraw() {
		// a rest that news cut short is not one to wake from: no frame would end it
		(drawn, sleepsFor) = (nil, nil)
		if isSeen { wake() }
	}

	private func wake() {
		timer?.invalidate()
		timer = nil
		isDue = (sleepsFor ?? 0) > 1 - Self.earlyAfterRest
		sleepsFor = nil
		isAwake = true
		link?.isPaused = false
	}

	/// No more frames, until `seconds` have passed when given.
	private func sleep(for seconds: Double?) {
		timer?.invalidate()
		timer = nil
		isAwake = false
		sleepsFor = seconds
		link?.isPaused = true
		guard let seconds else { return }
		let next = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
			MainActor.assumeIsolated { self?.wake() }
		}
		next.tolerance = 0
		RunLoop.main.add(next, forMode: .common)
		timer = next
	}

	// a transparent layer is composited, so it is seen one refresh after the time the link aims at
	@objc private func frameDue(_ link: CADisplayLink) {
		_ = autoreleasepool { tick(at: link.targetTimestamp + link.duration) }
	}

	/// One frame for the clock time it will be seen at: draws if the picture changed, then decides
	/// whether another one is needed. Returns the drawable it presented.
	@discardableResult
	func tick(at clock: CFTimeInterval) -> CAMetalDrawable? {
		guard let scene else {
			sleep(for: nil)
			return nil
		}
		let time = heldAt(shown, songTime(clock) + lyricLead)
		shown = time
		let placed = scene.layout(at: time)
		var presented: CAMetalDrawable?
		var complete = true
		if placed != drawn || isDue {
			if let drawable = metal.nextDrawable(), let commands = scene.commandBuffer() {
				complete = scene.draw(placed, at: time, into: drawable.texture, with: commands, wait: waits)
				waits = false
				commands.present(drawable)
				commands.commit()
				presented = drawable
				if drawn != nil, placed != drawn { isDue = false }
				drawn = complete ? placed : nil
			} else {
				complete = false
			}
		}
		let still = !complete ? 0 : playing ? stillness(scene.style, scene.words, at: time) : .infinity
		// shorter than a frame is not worth a timer
		if still > Self.early + 1.0 / 60, !isDue {
			sleep(for: still.isFinite ? still - (still > 1 ? Self.earlyAfterRest : Self.early) : nil)
		} else {
			(isAwake, sleepsFor) = (true, nil)
		}
		return presented
	}
}

private extension Look {
	/// Whether words made for `other` still fit: only their colours may differ.
	func setsTheSameWords(as other: Look) -> Bool {
		face == other.face && size == other.size && shape == other.shape && roundness == other.roundness && icons == other.icons
	}
}

extension LyricScene {
	func commandBuffer() -> MTLCommandBuffer? { renderer.queue.makeCommandBuffer() }
}
