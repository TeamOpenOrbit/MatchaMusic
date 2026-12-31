import CoreImage
import MatchaCore

/// The app's own colour, also for before any song has given one.
let matcha = SIMD3<Float>(0.66, 0.83, 0.44)

extension SIMD3<Float> {
	/// An sRGB colour of three channels in 0...1.
	var cgColor: CGColor { CGColor(srgbRed: CGFloat(x), green: CGFloat(y), blue: CGFloat(z), alpha: 1) }
}

/// The pictures and colours of one song, made once so that showing them costs nothing.
struct Cover: Sendable {
	let id: String
	let image: CGImage
	/// The cover blurred to large patches of colour, for behind the card.
	let backdrop: CGImage
	let colors: [SIMD3<Float>]
	/// Its edges are nearly black, so it stands on black without a card.
	let fills: Bool

	/// A song without a cover, or with one that is not a picture, gets a gradient from its title.
	static func make(id: String, title: String, data: Data?) async -> Cover? {
		let decoded = data.flatMap(decode)
		let fallback = titleColors(title)
		guard let image = decoded ?? gradient(fallback[0], fallback[1]), let pixels = coverPixels(image),
			let backdrop = blurred(image)
		else { return nil }
		return Cover(
			id: id, image: image, backdrop: backdrop, colors: decoded == nil ? fallback : pickColors(pixels),
			fills: decoded != nil && hasDarkEdge(pixels, size: 32))
	}

	private static func decode(_ data: Data) -> CGImage? {
		guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
		let options: [CFString: Any] = [
			kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
			// as large as a cover gets on a 4K display
			kCGImageSourceThumbnailMaxPixelSize: 2048,
		]
		return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
	}

	private static func gradient(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> CGImage? {
		guard let context = bitmap(600),
			let gradient = CGGradient(colorsSpace: context.colorSpace, colors: [a.cgColor, b.cgColor] as CFArray, locations: nil)
		else { return nil }
		context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 600), end: CGPoint(x: 600, y: 0), options: [])
		return context.makeImage()
	}

	private static func blurred(_ image: CGImage) -> CGImage? {
		// nothing but large patches is left, so a small picture stretched over the screen is enough
		let side: CGFloat = 160
		let small = CIImage(cgImage: image)
			.transformed(by: CGAffineTransform(scaleX: side / CGFloat(image.width), y: side / CGFloat(image.height)))
		let soft = small.clampedToExtent()
			.applyingGaussianBlur(sigma: Double(side) / 9)
			.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.25])
			.applyingFilter(
				"CIColorMatrix",
				parameters: [
					"inputRVector": CIVector(x: 0.55, y: 0, z: 0, w: 0),
					"inputGVector": CIVector(x: 0, y: 0.55, z: 0, w: 0),
					"inputBVector": CIVector(x: 0, y: 0, z: 0.55, w: 0),
				])
		// no working colour space, so that 0.55 is 55 % of what the eye sees and not of the light
		return CIContext(options: [.workingColorSpace: NSNull()]).createCGImage(soft, from: CGRect(x: 0, y: 0, width: side, height: side))
	}
}

/// Asks for the cover of a song until there is one: a streaming song's can arrive late. Every reply is
/// handed on, one without a picture too. Cancel the task when the song is over.
@MainActor func askForCover(of id: String, from player: any Player, reply: @MainActor (Data?) async -> Void) async {
	for wait in [0, 3, 10] {
		try? await Task.sleep(for: .seconds(wait))
		if Task.isCancelled { return }
		let data = try? await player.artwork(of: id)
		await reply(data)
		if data != nil { return }
	}
}

private func bitmap(_ side: Int) -> CGContext? {
	CGColorSpace(name: CGColorSpace.sRGB).flatMap {
		CGContext(
			data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: $0,
			bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
	}
}

/// RGBA pixels of a picture, top row first; 32 × 32 is what the colour rules read.
func coverPixels(_ image: CGImage, side: Int = 32) -> [UInt8]? {
	guard let context = bitmap(side), let pixels = context.data else { return nil }
	context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
	return Array(UnsafeRawBufferPointer(start: pixels, count: side * side * 4))
}
