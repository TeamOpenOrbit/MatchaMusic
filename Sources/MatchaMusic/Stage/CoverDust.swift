import AppKit
import MatchaCore
@preconcurrency import Metal  // its types are not marked Sendable before the macOS 26 SDK
import QuartzCore

/// The one Metal pass that draws a cover as grains of its own colours, for the view and for pictures
/// made off screen. Every grain's place follows from the song time alone.
struct DustRenderer: Sendable {
	static let format = MTLPixelFormat.bgra8Unorm
	/// Grains along one side of the cover.
	private static let grid = 240
	/// The side of the drawing, in sides of the cover: the grains spread past it.
	static let reach = 1.8

	let device: MTLDevice
	let queue: MTLCommandQueue
	private let pipeline: MTLRenderPipelineState

	static let shared = DustRenderer()

	init?() {
		guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
		self.device = device
		self.queue = queue
		do {
			let library = try device.makeLibrary(source: Self.shader, options: nil)
			let descriptor = MTLRenderPipelineDescriptor()
			descriptor.vertexFunction = library.makeFunction(name: "scatter")
			descriptor.fragmentFunction = library.makeFunction(name: "grain")
			let color = descriptor.colorAttachments[0]!
			color.pixelFormat = Self.format
			color.isBlendingEnabled = true
			color.sourceRGBBlendFactor = .one
			color.sourceAlphaBlendFactor = .one
			color.destinationRGBBlendFactor = .oneMinusSourceAlpha
			color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
			pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
		} catch {
			NSLog("Dust shader failed: %@", String(describing: error))
			return nil
		}
	}

	/// The middle square of the cover, as the card shows it.
	func texture(of cover: CGImage) -> MTLTexture? {
		let side = min(cover.width, cover.height)
		let middle = CGRect(x: (cover.width - side) / 2, y: (cover.height - side) / 2, width: side, height: side)
		let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 256, height: 256, mipmapped: false)
		guard let square = cover.cropping(to: middle), let pixels = coverPixels(square, side: 256),
			let texture = device.makeTexture(descriptor: descriptor)
		else { return nil }
		texture.replace(region: MTLRegionMake2D(0, 0, 256, 256), mipmapLevel: 0, withBytes: pixels, bytesPerRow: 256 * 4)
		return texture
	}

	/// The same layout as `Dust` in the shader.
	struct Frame {
		/// Seconds into the song, and how far apart the cover is, 0 to 1.
		var time, apart: Float
		/// Corner radius in half sides of the cover, 1 for a cover that melts into the black, and how far
		/// up the screen ends, in the same half sides from the middle.
		var radius, dark, roof: Float
		/// The drift of the cover as it is seen now.
		var zoom: Float = 1
		var shift = SIMD2<Float>.zero
		fileprivate var size: Float = 0
	}

	func draw(_ frame: Frame, cover: MTLTexture, into target: MTLTexture, with commands: MTLCommandBuffer) {
		let pass = MTLRenderPassDescriptor()
		pass.colorAttachments[0].texture = target
		pass.colorAttachments[0].loadAction = .clear
		pass.colorAttachments[0].storeAction = .store
		pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
		guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
		encoder.setRenderPipelineState(pipeline)
		var frame = frame
		// the pixels between two grains
		frame.size = Float(Double(target.width) / Self.reach / Double(Self.grid))
		var grid = UInt32(Self.grid)
		encoder.setVertexBytes(&frame, length: MemoryLayout<Frame>.stride, index: 0)
		encoder.setVertexBytes(&grid, length: MemoryLayout<UInt32>.stride, index: 1)
		encoder.setVertexTexture(cover, index: 0)
		encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: Self.grid * Self.grid)
		encoder.endEncoding()
	}

	// p is a grain's home on the cover, -1...1 with y up.
	private static let shader = """
		#include <metal_stdlib>
		using namespace metal;

		struct Dust {
			float time, apart, radius, dark, roof, zoom;
			float2 shift;
			float size;
		};
		struct Grain {
			float4 position [[position]];
			float size [[point_size]];
			float4 color;
		};

		static float hash(float2 v) { return fract(sin(dot(v, float2(127.1, 311.7))) * 43758.5453); }

		vertex Grain scatter(uint id [[vertex_id]], constant Dust &d [[buffer(0)]], constant uint &grid [[buffer(1)]],
				texture2d<float> cover [[texture(0)]]) {
			float2 p = (float2(id % grid, id / grid) + 0.5) / float(grid) * 2 - 1;
			float h = hash(p), k = hash(p.yx + 7.0), t = d.time;
			// the cover lets go in slow patches, not all at once
			float wave = 0.5 + 0.25 * (sin(2.3 * p.x + 1.7 * p.y + t * 0.11) + sin(3.1 * p.y - 1.3 * p.x - t * 0.07));
			float gone = smoothstep(0.0, 1.0, d.apart * 1.7 - wave * 0.6 - h * 0.1);
			// most grains close ranks into strands, the rest stay loose dust
			float2 q = p;
			q.y -= step(k, 0.72) * 0.85 * sin(q.y * 17.0 + 2.2 * sin(1.9 * q.x + t * 0.09)) / 17.0;
			// shears in turn keep the area, so the current bends the strands without piling them up
			float far = 0.82 + 0.36 * h;  // each grain travels its own distance, which blurs the outline
			q.x += far * 0.24 * sin(2.1 * q.y + t * 0.23);
			q.y += far * 0.17 * sin(2.6 * q.x - t * 0.19);
			q.x += far * 0.13 * sin(4.3 * q.y - t * 0.31 + 2.0);
			q.y += far * 0.10 * sin(4.9 * q.x + t * 0.27 + 4.0);
			q.x += far * 0.04 * sin(9.0 * q.y + t * 0.41);
			q.y += far * 0.03 * sin(8.0 * q.x - t * 0.37);
			q += (0.02 + 0.11 * k * k * k) * float2(sin(t * (0.2 + 0.3 * h) + k * 40.0), cos(t * (0.17 + 0.3 * k) + h * 40.0));
			// wider than tall: there is room at the sides, not above or below
			q *= float2(1.06, 0.84);
			q = mix(p, q, gone);

			// the colour the drifting picture has at this grain's home; its shift runs down the screen
			float2 seen = (p - float2(d.shift.x, -d.shift.y) * 2) / d.zoom;
			constexpr sampler s(filter::linear, address::clamp_to_edge);
			float3 rgb = cover.sample(s, float2(seen.x, -seen.y) * 0.5 + 0.5, level(0)).rgb;
			// the same rounded corners and dark-edge mask as the card
			float2 corner = max(abs(p) - 1.0 + d.radius, 0.0);
			float a = step(length(corner), d.radius);
			float2 edge = saturate((1.0 - abs(p)) / 0.24);
			a *= mix(1.0, edge.x * edge.y, d.dark);

			// small bright motes over soft grains, and a few wide faint halos
			float mote = step(0.955, h), halo = step(0.994, k);
			float glint = 0.5 + 0.5 * sin(t * (0.5 + k) + h * 400.0);
			float thin = smoothstep(0.55, 1.0, max(abs(p.x), abs(p.y)));  // a feathered rim
			float lit = 0.34 + 0.2 * k + mote * glint * 0.75;
			float loose = gone * gone;  // grains thin out late, so the parting cover does not look like noise
			a *= mix(1.0, mix(lit * (1.0 - 0.6 * thin), 0.07, halo), loose);
			// gone before the edge of the drawing, the top of the screen and the title below
			float top = min(d.roof, 1.6);
			float away = (1.0 - smoothstep(1.25, 1.7, abs(q.x))) * (1.0 - smoothstep(top - 0.28, top, q.y))
				* (1.0 - smoothstep(0.86, 1.09, -q.y));
			a *= mix(1.0, away, smoothstep(0.0, 0.3, d.apart)) * smoothstep(0.0, 0.08, d.apart);

			rgb *= 1.0 + gone * (0.18 + mote * glint * 0.5);
			Grain out;
			// less alpha than colour turns paint into light
			out.color = float4(rgb * a, a * (1.0 - 0.7 * gone));
			out.position = float4(q / 1.8, 0, 1);
			out.size = d.size * mix(1.9, mix(1.5 + 0.9 * k * k + mote * 0.8, 9.0, halo), loose);
			return out;
		}

		fragment float4 grain(Grain in [[stage_in]], float2 at [[point_coord]]) {
			float2 d = at * 2 - 1;
			return in.color * (1.0 - smoothstep(0.15, 1.0, dot(d, d)));
		}
		"""
}

/// The cover of the card turning to dust in a long break, and back before the next word. Outside the
/// breaks it is hidden and asks for no frames.
final class CoverDust: NSView {
	/// The drawing is no larger than this many pixels a side, so that 4K stays cheap.
	private static let largest: CGFloat = 1400

	private let art: ArtworkView
	private let metal = CAMetalLayer()
	private var cover: (image: CGImage, texture: MTLTexture)?
	private var words: [Word] = []
	private var duration = 0.0
	private var frameShape = DustRenderer.Frame(time: 0, apart: 0, radius: 0, dark: 0, roof: 0)
	private var songTime: (CFTimeInterval) -> Double = { _ in 0 }
	private var playing = false
	private var link: CADisplayLink?
	private var timer: Timer?
	private var time = 0.0
	/// How far apart the cover is now.
	private(set) var amount = 0.0
	/// Whether frames are asked for, and the seconds after which they are again when not.
	private(set) var isAwake = false
	private(set) var sleepsFor: Double?

	override var isFlipped: Bool { true }

	init(art: ArtworkView) {
		self.art = art
		super.init(frame: .zero)
		metal.device = DustRenderer.shared?.device
		metal.pixelFormat = DustRenderer.format
		metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
		metal.isOpaque = false
		layer = metal
		wantsLayer = true
		isHidden = true
	}

	@available(*, unavailable) required init?(coder: NSCoder) { nil }

	override func hitTest(_ point: NSPoint) -> NSView? { nil }

	/// `card` is where the cover stands, in the coordinates of the view that holds this one.
	func show(
		_ cover: Cover, card: CGRect, radius: CGFloat, words: [Word], duration: Double, playback: Playback, offset: Double
	) {
		if cover.image !== self.cover?.image {
			self.cover = DustRenderer.shared?.texture(of: cover.image).map { (cover.image, $0) }
		}
		(self.words, self.duration) = (words, duration)
		playing = if case .playing = playback { true } else { false }
		songTime = { playback.position(at: .now + .seconds($0 - CACurrentMediaTime())) + lyricLead + offset }
		let side = card.width * DustRenderer.reach
		frame = CGRect(x: card.midX - side / 2, y: card.midY - side / 2, width: side, height: side)
		let scale = window?.backingScaleFactor ?? 2
		let pixels = min((side * scale).rounded(), Self.largest)
		metal.contentsScale = pixels / max(side, 1)
		metal.drawableSize = CGSize(width: pixels, height: pixels)
		frameShape.radius = Float(2 * radius / max(card.width, 1))
		frameShape.dark = cover.fills ? 1 : 0
		frameShape.roof = Float(2 * card.minY / max(card.width, 1) + 1)
		tick(at: CACurrentMediaTime())
	}

	/// The cover is whole again and no frames are asked for.
	func rest() {
		words = []
		whole()
		sleep(for: nil)
	}

	private func whole() {
		amount = 0
		isHidden = true
		art.dissolved = 0
	}

	/// One frame for the clock time it will be seen at.
	func tick(at clock: CFTimeInterval) {
		let time = songTime(clock)
		let span = dustSpan(words, at: time, duration: duration)
		let apart = span.map { dustAt(time, in: $0) } ?? 0
		guard apart > 0, cover != nil else {
			whole()
			// the next break begins with the stage changing, which calls again
			if playing, let span, time < span.lowerBound { return sleep(for: span.lowerBound - time + 0.01) }
			return sleep(for: nil)
		}
		amount = apart
		isHidden = false
		// the picture fades under its grains early on
		let fade = min(max((apart - 0.04) / 0.4, 0), 1)
		art.dissolved = Float(fade * fade * (3 - 2 * fade))
		self.time = time
		present()
		if playing { wake() } else { sleep(for: nil) }
	}

	private func present() {
		guard isSeen, let renderer = DustRenderer.shared, let drawable = metal.nextDrawable(),
			let commands = renderer.queue.makeCommandBuffer()
		else { return }
		draw(into: drawable.texture, with: commands)
		commands.present(drawable)
		commands.commit()
	}

	/// The grains as they are now, for the view and for pictures made off screen.
	func draw(into target: MTLTexture, with commands: MTLCommandBuffer) {
		guard amount > 0, let cover else { return }
		var frame = frameShape
		(frame.time, frame.apart) = (Float(time), Float(amount))
		(frame.zoom, frame.shift) = art.drifted
		DustRenderer.shared?.draw(frame, cover: cover.texture, into: target, with: commands)
	}

	private var isSeen: Bool { window?.occlusionState.contains(.visible) == true }

	private func wake() {
		timer?.invalidate()
		(timer, sleepsFor, isAwake) = (nil, nil, true)
		link?.isPaused = !isSeen
	}

	private func sleep(for seconds: Double?) {
		timer?.invalidate()
		(timer, sleepsFor, isAwake) = (nil, seconds, false)
		link?.isPaused = true
		guard let seconds else { return }
		let next = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
			MainActor.assumeIsolated { self?.tick(at: CACurrentMediaTime()) }
		}
		RunLoop.main.add(next, forMode: .common)
		timer = next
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
		// half the display's rate is enough for a slow current, and halves the cost
		link?.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 30, preferred: 30)
		link?.isPaused = !(isAwake && isSeen)
		link?.add(to: .main, forMode: .common)
	}

	@objc private func seen() {
		if !words.isEmpty { tick(at: CACurrentMediaTime()) }
	}

	@objc private func frameDue(_ link: CADisplayLink) {
		autoreleasepool { tick(at: link.targetTimestamp) }
	}
}
