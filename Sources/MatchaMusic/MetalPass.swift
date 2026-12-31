import Foundation
@preconcurrency import Metal  // its types are not marked Sendable before the macOS 26 SDK

/// What one of the app's Metal passes needs; nil, with a note in the log, when it cannot be had.
/// `blends` lays premultiplied colours over what is there.
func metalPass(
	_ name: String, shader: String, vertex: String, fragment: String, format: MTLPixelFormat, blends: Bool
) -> (device: MTLDevice, queue: MTLCommandQueue, pipeline: MTLRenderPipelineState)? {
	guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
	do {
		let library = try device.makeLibrary(source: shader, options: nil)
		let descriptor = MTLRenderPipelineDescriptor()
		descriptor.vertexFunction = library.makeFunction(name: vertex)
		descriptor.fragmentFunction = library.makeFunction(name: fragment)
		let color = descriptor.colorAttachments[0]!
		color.pixelFormat = format
		if blends {
			color.isBlendingEnabled = true
			color.sourceRGBBlendFactor = .one
			color.sourceAlphaBlendFactor = .one
			color.destinationRGBBlendFactor = .oneMinusSourceAlpha
			color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
		}
		return (device, queue, try device.makeRenderPipelineState(descriptor: descriptor))
	} catch {
		NSLog("%@ shader failed: %@", name, String(describing: error))
		return nil
	}
}
