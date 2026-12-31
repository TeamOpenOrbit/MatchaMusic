import MatchaCore
import Metal

/// The one Metal pass that draws the light, for the windows and for pictures made off screen.
struct LightRenderer {
	static let format = MTLPixelFormat.bgra8Unorm

	let device: MTLDevice
	let queue: MTLCommandQueue
	private let pipeline: MTLRenderPipelineState

	init?() {
		guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
		self.device = device
		self.queue = queue
		do {
			let library = try device.makeLibrary(source: Self.shader, options: nil)
			let descriptor = MTLRenderPipelineDescriptor()
			descriptor.vertexFunction = library.makeFunction(name: "corners")
			descriptor.fragmentFunction = library.makeFunction(name: "light")
			descriptor.colorAttachments[0].pixelFormat = Self.format
			pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
		} catch {
			NSLog("Edge light shader failed: %@", String(describing: error))
			return nil
		}
	}

	/// Where every pixel of a display sits: its place on the ring, its depth, and its share of the
	/// notch's pool. It changes only with the display, so a frame only has to read it.
	func map(of shape: ScreenShape, scale: Float) -> MTLTexture? {
		let width = Int((shape.width * scale).rounded())
		let height = Int((shape.height * scale).rounded())
		let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Unorm, width: width, height: height, mipmapped: false)
		guard width > 0, height > 0, let texture = device.makeTexture(descriptor: descriptor) else { return nil }
		var texels = [SIMD4<UInt16>](repeating: [0, .max, 0, 0], count: width * height)
		texels.withUnsafeMutableBufferPointer { buffer in
			nonisolated(unsafe) let rows = buffer
			DispatchQueue.concurrentPerform(iterations: height) { row in
				let y = (Float(row) + 0.5) / scale
				for column in 0..<width {
					let x = (Float(column) + 0.5) / scale
					let depth = shape.depth(x: x, y: y)
					// deeper than any light reaches
					if depth > 0.2 { continue }
					func unorm(_ value: Float) -> UInt16 { UInt16((min(max(value, 0), 1) * 65535).rounded()) }
					rows[row * width + column] = [unorm(shape.place(x: x, y: y)), unorm(depth), unorm(shape.underNotch(x: x, y: y)), 0]
				}
			}
		}
		texture.replace(
			region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: texels, bytesPerRow: width * MemoryLayout<SIMD4<UInt16>>.stride)
		return texture
	}

	/// `target` has the size of the map.
	func draw(_ ring: Ring, map: MTLTexture, into target: MTLTexture, with commands: MTLCommandBuffer) {
		let pass = MTLRenderPassDescriptor()
		pass.colorAttachments[0].texture = target
		pass.colorAttachments[0].loadAction = .dontCare
		pass.colorAttachments[0].storeAction = .store
		guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
		encoder.setRenderPipelineState(pipeline)
		encoder.setFragmentTexture(map, index: 0)
		encoder.setFragmentBytes(ring.colors, length: ring.colors.count * MemoryLayout<SIMD4<Float>>.stride, index: 0)
		encoder.setFragmentBytes(ring.thickness, length: ring.thickness.count * MemoryLayout<Float>.stride, index: 1)
		var soft = SIMD2(ring.underNotch, ring.glow)
		encoder.setFragmentBytes(&soft, length: MemoryLayout<SIMD2<Float>>.stride, index: 2)
		encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
		encoder.endEncoding()
	}

	// One falloff of depth over local thickness: flat at the edge, half at 1, a tenth near 1.9 and
	// nothing from 3.4, with no step anywhere. `glow` stretches or tightens what lies past the half.
	private static let shader = """
		#include <metal_stdlib>
		using namespace metal;

		vertex float4 corners(uint i [[vertex_id]]) {
			return float4(float2((i << 1) & 2, i & 2) * 2 - 1, 0, 1);
		}

		fragment float4 light(float4 position [[position]], texture2d<float> map [[texture(0)]],
				constant float4 *colors [[buffer(0)]], constant float *thickness [[buffer(1)]], constant float2 &soft [[buffer(2)]]) {
			float3 at = map.read(uint2(position.xy)).xyz;
			float along = at.x * \(Ring.samples);
			uint i = uint(along) % \(Ring.samples), j = (i + 1) % \(Ring.samples);
			float x = at.y / mix(mix(thickness[i], thickness[j], fract(along)), soft.x, at.z);
			float strength = (1 - smoothstep(1 + 1.2 * soft.y, 1 + 2.4 * soft.y, x)) / (1 + pow(x, 3.5 / sqrt(soft.y)));
			// the map stops at 0.2: a thick soft light ends before it, not at it
			strength *= 1 - smoothstep(0.155, 0.198, at.y);
			float4 color = mix(colors[i], colors[j], fract(along)) * strength;
			if (color.a <= 0) return 0;
			// a different rounding at every pixel hides the steps of 8 bits
			float noise = fract(52.9829189 * fract(dot(position.xy, float2(0.06711056, 0.00583715)))) - 0.5;
			return saturate(color + noise / 255);
		}
		"""
}
