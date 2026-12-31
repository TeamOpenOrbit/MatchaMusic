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
}

extension Placed.Role {
	/// Whether it is drawn from the pictures of a word; the rest are only shapes.
	var needsSprites: Bool {
		switch self {
		case .word, .icon, .glow: true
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

/// One song set up for one size of stage: what the view draws, and what pictures made off screen draw.
struct LyricScene {
	let words: [Word]
	let style: any LyricStyle
	/// `size` is the view in pixels; `area` is in heights of it.
	let size: CGSize
	let textures = WordTextures()
	var colors: LyricColors
	private let lens: SIMD2<Float>
	private let renderer: LyricRenderer
	private let raster: WordRaster
	private let largest: @Sendable (Int) -> WordSprites

	/// How many words are made ready before they are sung.
	private static let ahead = 3

	init(
		_ song: LyricSong, colors album: [SIMD3<Float>], kind: LyricStyleKind, area: CGRect, size: CGSize, shape: BoxShape,
		reduceMotion: Bool, renderer: LyricRenderer
	) {
		let words = song.words
		let stage = Stage(area: area, seed: song.seed, still: reduceMotion, width: wordWidth)
		let style = kind.style(words, on: stage)
		let raster = WordRaster(
			device: renderer.device, queue: renderer.queue, shape: kind == .constellation ? nil : shape,
			roundness: roundnessOf(words, genre: song.genre))
		self.words = words
		self.style = style
		self.size = size
		self.renderer = renderer
		self.raster = raster
		colors = kind.colors(album)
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
			return raster.sprites(words[id].text, icon: iconFor(words[id].text), height: CGFloat(tall) * height)
		}
	}

	/// Draws the words as they are at `time`; false when a word was not ready and is missing.
	@discardableResult
	func draw(_ placed: [Placed], at time: Double, into target: MTLTexture, with commands: MTLCommandBuffer, wait: Bool = false) -> Bool {
		let sprites = prepare(placed, at: time, wait: wait)
		renderer.draw(placed, sprites: sprites, colors: colors, lens: lens, into: target, with: commands)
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
	var area: CGRect { didSet { if area != oldValue { rebuild() } } }
	/// What `pickColors` gives for the cover, the strongest first.
	var colors: [SIMD3<Float>] { didSet { if colors != oldValue { scene?.colors = kind.colors(colors); redraw() } } }
	var shape: BoxShape { didSet { if shape != oldValue { rebuild() } } }
	var reduceMotion: Bool { didSet { if reduceMotion != oldValue { rebuild() } } }

	private let song: LyricSong
	private let songTime: (CFTimeInterval) -> Double
	private let metal = CAMetalLayer()
	private var scene: LyricScene?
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
		song: LyricSong, colors: [SIMD3<Float>], kind: LyricStyleKind, area: CGRect, shape: BoxShape = .plain,
		songTime: @escaping (CFTimeInterval) -> Double
	) {
		self.song = song
		self.colors = colors
		self.kind = kind
		self.area = area
		self.shape = shape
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
		link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
		link?.isPaused = true
		link?.add(to: .main, forMode: .common)
		resize()
		redraw()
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
			song, colors: colors, kind: kind, area: area, size: metal.drawableSize, shape: shape, reduceMotion: reduceMotion,
			renderer: renderer)
		redraw()
	}

	private func redraw() {
		drawn = nil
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
		let placed = scene.style.layout(at: time)
		var presented: CAMetalDrawable?
		var complete = true
		if placed != drawn || isDue {
			if let drawable = metal.nextDrawable(), let commands = scene.commandBuffer() {
				complete = scene.draw(placed, at: time, into: drawable.texture, with: commands)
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

extension LyricScene {
	func commandBuffer() -> MTLCommandBuffer? { renderer.queue.makeCommandBuffer() }
}
