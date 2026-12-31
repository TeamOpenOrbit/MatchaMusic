import MatchaCore
@preconcurrency import Metal  // its types are not marked Sendable before the macOS 26 SDK

/// The one Metal pass that draws what a style placed, for the view and for pictures made off screen.
/// It knows nothing about the style.
struct LyricRenderer: Sendable {
	static let format = MTLPixelFormat.bgra8Unorm

	let device: MTLDevice
	let queue: MTLCommandQueue
	private let pipeline: MTLRenderPipelineState

	static let shared = LyricRenderer()

	init?() {
		guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
		self.device = device
		self.queue = queue
		do {
			let library = try device.makeLibrary(source: Self.shader, options: nil)
			let descriptor = MTLRenderPipelineDescriptor()
			descriptor.vertexFunction = library.makeFunction(name: "bend")
			descriptor.fragmentFunction = library.makeFunction(name: "paint")
			let color = descriptor.colorAttachments[0]!
			color.pixelFormat = Self.format
			color.isBlendingEnabled = true
			color.sourceRGBBlendFactor = .one
			color.sourceAlphaBlendFactor = .one
			color.destinationRGBBlendFactor = .oneMinusSourceAlpha
			color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
			pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
		} catch {
			NSLog("Lyric shader failed: %@", String(describing: error))
			return nil
		}
	}

	/// The same layout as `Quad` in the shader.
	private struct Quad {
		var color: SIMD4<Float>
		var view, origin, size, lens, axis: SIMD2<Float>
		// radius and level: the lens radius and the mip of a word; the radius of a shape and its halo
		var radius, row, bend, level, margin, line: Float
		var columns, rows, kind: UInt32
	}

	/// What the shader makes of a quad.
	private enum Kind: UInt32 {
		case tinted, own, star, ring, link
	}

	/// `target` is the whole view. The lens stands still on `lens`, in screen heights, and the whole
	/// picture is zoomed about it.
	func draw(
		_ placed: [Placed], sprites: [Int: WordSprites], colors: LyricColors, lens: SIMD2<Float>, zoom: Float = 1,
		into target: MTLTexture, with commands: MTLCommandBuffer
	) {
		let pass = MTLRenderPassDescriptor()
		pass.colorAttachments[0].texture = target
		pass.colorAttachments[0].loadAction = .clear
		pass.colorAttachments[0].storeAction = .store
		pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
		guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
		encoder.setRenderPipelineState(pipeline)
		let view = SIMD2(Float(target.width), Float(target.height))
		if zoom != 1 {
			let shift = lens * view.y * (1 - zoom)
			encoder.setViewport(
				MTLViewport(
					originX: Double(shift.x), originY: Double(shift.y), width: Double(view.x * zoom), height: Double(view.y * zoom),
					znear: 0, zfar: 1))
		}

		func put(_ quad: inout Quad, _ texture: MTLTexture? = nil) {
			encoder.setVertexBytes(&quad, length: MemoryLayout<Quad>.stride, index: 0)
			encoder.setFragmentBytes(&quad, length: MemoryLayout<Quad>.stride, index: 0)
			encoder.setFragmentTexture(texture, index: 0)
			encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: Int(quad.columns * quad.rows) * 6)
		}

		/// A shape drawn from its formula, so it is sharp at any size.
		func shape(_ kind: Kind, _ item: Placed, _ color: SIMD3<Float>, _ alpha: Float) {
			var quad = Quad(
				color: SIMD4(color * alpha, alpha), view: view, origin: item.center * view.y, size: .zero, lens: .zero,
				axis: [1, 0], radius: item.height / 2 * view.y, row: 0, bend: 0, level: 0, margin: 0, line: 0.0016 * view.y,
				columns: 1, rows: 1, kind: kind.rawValue)
			if kind == .link {
				let path = (item.end - item.center) * view.y
				let length = (path * path).sum().squareRoot()
				guard length > 0 else { return }
				quad.axis = path / length
				quad.line = item.height * view.y
				let pad = quad.line / 2 + 1
				quad.origin -= quad.axis * pad + SIMD2(-quad.axis.y, quad.axis.x) * pad
				quad.size = [length + 2 * pad, 2 * pad]
			} else {
				// only the star of the sung word shines around itself
				quad.level = item.current
				let reach = quad.radius * (kind == .star ? 1 + 1.4 * item.current : 1) + quad.line + 1
				quad.origin -= SIMD2(repeating: reach)
				quad.size = SIMD2(repeating: 2 * reach)
			}
			put(&quad)
		}

		func draw(_ sprite: Sprite?, _ word: Placed, _ color: SIMD3<Float>, _ alpha: Float, own: Bool = false) {
			guard let sprite, alpha > 0 else { return }
			let height = word.height * view.y
			var origin = word.center * view.y + SIMD2(sprite.rect.x, sprite.rect.y) * height
			let size = SIMD2(sprite.rect.z, sprite.rect.w) * height
			// texels on a pixel: at rest, a picture at its own size lands on whole pixels
			if word.bend == 0, abs(height / sprite.density - 1) < 0.002 { origin = origin.rounded(.toNearestOrEven) }
			let texels = word.blur * view.y * sprite.density / height
			let cells: (UInt32, UInt32) = word.bend > 0 ? (48, 16) : (1, 1)
			// a blur reaches past the picture
			let margin = 2 * word.blur * view.y
			var quad = Quad(
				color: SIMD4(color * alpha, alpha), view: view, origin: origin - SIMD2(repeating: margin),
				size: size + SIMD2(repeating: 2 * margin), lens: lens * view.y, axis: [1, 0],
				radius: 0.48 * view.y, row: word.center.y * view.y, bend: word.bend,
				level: min(max(log2(max(texels, 1)), 0), Float(max(sprite.texture.mipmapLevelCount - 2, 0))), margin: margin,
				line: 0, columns: cells.0, rows: cells.1, kind: (own ? Kind.own : .tinted).rawValue)
			put(&quad, sprite.texture)
		}

		// oldest first: the sung word's shape covers what reaches into it, so no letters are lost on it
		for word in placed {
			// from the past colour to the one of the light around the sung word
			let lit = colors.past + (colors.icon - colors.past) * word.current
			let alpha = word.opacity * (colors.pastOpacity + (colors.currentOpacity - colors.pastOpacity) * word.current)
			switch word.role {
			case .backdrop: draw(sprites[word.id]?.icon, word, SIMD3(repeating: 0.85), word.opacity)
			// in the colour of the light, or of a past word once its word is one
			case .icon: draw(sprites[word.id]?.icon, word, lit, word.opacity * (colors.pastOpacity + (1 - colors.pastOpacity) * word.current))
			case .glow: draw(sprites[word.id]?.letters, word, colors.icon, alpha)
			case .star: shape(.star, word, lit, alpha)
			case .ring: shape(.ring, word, lit, alpha)
			case .link: shape(.link, word, lit, alpha)
			case .word: break
			}
			guard word.role == .word else { continue }
			if let box = colors.box { draw(sprites[word.id]?.box, word, box, word.box * word.opacity * colors.boxOpacity) }
			let plain = colors.past + (colors.current - colors.past) * word.current
			// the letters follow their box, so dark ones are light again before the box has gone
			let color = plain + (colors.onBox - plain) * (colors.box == nil ? 0 : word.box)
			draw(sprites[word.id]?.letters, word, color, alpha)
			draw(sprites[word.id]?.emoji, word, .one, alpha, own: true)
		}
		encoder.endEncoding()
	}

	// The lens bends each word about its own row: that row keeps its width and place, what is above
	// and below it narrows away from the lens, and the ends bow towards the middle.
	private static let shader = """
		#include <metal_stdlib>
		using namespace metal;

		struct Quad {
			float4 color;
			float2 view, origin, size, lens, axis;
			float radius, row, bend, level, margin, line;
			uint columns, rows, kind;
		};
		struct Point {
			float4 position [[position]];
			float2 uv;
		};

		vertex Point bend(uint i [[vertex_id]], constant Quad &q [[buffer(0)]]) {
			const float2 corners[6] = {float2(0, 0), float2(1, 0), float2(0, 1), float2(0, 1), float2(1, 0), float2(1, 1)};
			uint cell = i / 6;
			float2 uv = (float2(cell % q.columns, cell / q.columns) + corners[i % 6]) / float2(q.columns, q.rows);
			float2 local = uv * q.size;
			float2 p = q.origin + q.axis * local.x + float2(-q.axis.y, q.axis.x) * local.y;
			if (q.bend > 0) {
				float2 d = p - q.lens;
				float angle = clamp(d.y / q.radius, -1.3f, 1.3f);
				float row = clamp((q.row - q.lens.y) / q.radius, -1.3f, 1.3f);
				float side = d.x / q.view.y;
				float2 seen = float2(q.lens.x + d.x * cos(angle) / cos(row), p.y - 0.5 * d.y * side * side);
				p = mix(p, seen, q.bend);
			}
			// the picture of a word sits inside its margin
			if (q.margin > 0) uv = (local - q.margin) / (q.size - 2 * q.margin);
			return {float4(p.x / q.view.x * 2 - 1, 1 - p.y / q.view.y * 2, 0, 1), uv};
		}

		// a cubic B-spline of one mip level in four taps: a blur without the blocks of a bilinear one
		static float4 smooth(texture2d<float> picture, float2 uv, float level) {
			constexpr sampler s(filter::linear, mip_filter::nearest, address::clamp_to_edge);
			float2 size = float2(picture.get_width(uint(level)), picture.get_height(uint(level)));
			float2 x = uv * size - 0.5, i = floor(x), f = x - i;
			float2 w0 = (1 - f) * (1 - f) * (1 - f) / 6, w1 = (4 - 6 * f * f + 3 * f * f * f) / 6, w3 = f * f * f / 6;
			float2 w2 = 1 - w0 - w1 - w3, g0 = w0 + w1, g1 = w2 + w3;
			float2 a = (i - 0.5 + w1 / g0) / size, b = (i + 1.5 + w3 / g1) / size;
			return g0.y * (g0.x * picture.sample(s, a, metal::level(level)) + g1.x * picture.sample(s, float2(b.x, a.y), metal::level(level)))
				+ g1.y * (g0.x * picture.sample(s, float2(a.x, b.y), metal::level(level)) + g1.x * picture.sample(s, b, metal::level(level)));
		}

		// coverage of a shape at `uv` of its quad, one pixel soft
		static float shape(constant Quad &q, float2 uv) {
			float2 p = (uv - 0.5) * q.size;
			if (q.kind == 4) {
				// a line with round ends
				float half_ = q.line / 2, pad = half_ + 1;
				float2 at = uv * q.size;
				float d = length(float2(at.x - clamp(at.x, pad, q.size.x - pad), p.y)) - half_;
				return saturate(0.5 - d);
			}
			if (q.kind == 3) return saturate(0.5 - (abs(length(p) - q.radius) - q.line / 2));
			// four points with hollow sides: a diamond less a circle off each corner, and a round heart
			float2 n = abs(p) / q.radius;
			const float out_ = 1.1;
			float side = length(float2(out_ - 1, out_)) - length(n - out_);
			float d = max(side, (n.x + n.y - 1) * 0.7071);
			d = min(d, length(n) - 0.2);
			float star = saturate(0.5 - d * q.radius);
			float halo = q.level * 0.42 * exp(-3.2 * dot(n, n)) * saturate(2.4 - length(n));
			return saturate(star + halo * (1 - star));
		}

		fragment float4 paint(Point in [[stage_in]], constant Quad &q [[buffer(0)]], texture2d<float> picture [[texture(0)]]) {
			if (q.kind >= 2) return q.color * shape(q, in.uv);
			// the bias keeps a word crisp that rests a little under its largest size
			constexpr sampler sharp(filter::linear, mip_filter::linear, address::clamp_to_edge);
			float4 texel = picture.sample(sharp, in.uv, bias(-0.5));
			if (q.level > 0) {
				float low = floor(q.level);
				float4 soft = mix(smooth(picture, in.uv, max(low, 1.0)), smooth(picture, in.uv, max(low, 1.0) + 1), fract(q.level));
				texel = mix(texel, soft, min(q.level, 1.0));
			}
			// an emoji keeps its colours and only fades
			return q.kind == 1 ? texel * q.color.a : q.color * texel.r;
		}
		"""
}
