import AppKit
import MatchaCore
import Testing

@testable import MatchaMusic

// Pictures and a film of the light, drawn off screen by the pass the app uses:
//   MATCHA_PICTURES=<folder> swift test -c release --filter Pictures
// The film needs ffmpeg.

private let folder = ProcessInfo.processInfo.environment["MATCHA_PICTURES"]
private let laptop = ScreenShape(width: 1728, height: 1117, notch: 771.5...956.5, notchDepth: 32, corner: 10)

/// Black where a MacBook has no pixels: the camera housing and the rounded top corners.
private func isHidden(_ x: Float, _ y: Float) -> Bool {
	let side = min(x, laptop.width - x)
	if side < 10 && y < 10 && hypot(10 - side, 10 - y) > 10 { return true }
	let dx = max(771.5 + 9 - x, 0, x - (956.5 - 9))
	return x > 771.5 && x < 956.5 && y < 32 && hypot(dx, max(y - 23, 0)) < 9
}

private func write(_ frame: Frame, over ground: UInt8, scale: Float, to name: String) throws {
	var out = frame.pixels
	for y in 0..<frame.height {
		for x in 0..<frame.width {
			let i = (y * frame.width + x) * 4
			let rest = Int(255 - out[i + 3])
			let hidden = isHidden((Float(x) + 0.5) / scale, (Float(y) + 0.5) / scale)
			for c in 0..<3 { out[i + c] = hidden ? 0 : UInt8(min(Int(out[i + c]) + (Int(ground) * rest + 127) / 255, 255)) }
			out[i + 3] = 255
		}
	}
	let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
	let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
	let provider = try #require(CGDataProvider(data: Data(out) as CFData))
	let image = try #require(
		CGImage(
			width: frame.width, height: frame.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: frame.width * 4,
			space: space, bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
	let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
	try png.write(to: URL(fileURLWithPath: folder!).appendingPathComponent(name))
}

private func color(ofSong index: Int) throws -> SIMD4<Float> {
	let rgb = try #require(DemoPlayer.cover(of: DemoPlayer.songs[index]).flatMap(coverColors)?.first)
	return SIMD4(rgb, 1)
}

@Test(.enabled(if: folder != nil)) func pictures() throws {
	try FileManager.default.createDirectory(atPath: folder!, withIntermediateDirectories: true)
	let renderer = try #require(LightRenderer())
	let map = try #require(renderer.map(of: laptop, scale: 2))
	// where the middle of the band sits over the notch
	let overNotch = Double(laptop.place(x: 864, y: 40)) - 0.29
	let berry = try color(ofSong: 0)
	var scenes: [(String, Ring)] = (0..<4).map {
		("playing-\($0 + 1)", Ring(laps: overNotch + Double($0) * 0.23, breath: 0, time: 0, color: berry))
	}
	scenes.append(("idle", Ring(laps: overNotch - 0.12, breath: 1, time: 0.65, color: berry)))
	scenes.append(("paused", Ring(laps: overNotch + 0.11, breath: 0, time: 0, color: berry)))
	scenes.append(("cover-two-hue", Ring(laps: overNotch + 0.05, breath: 0, time: 0, color: try color(ofSong: 1))))
	scenes.append(("cover-grey", Ring(laps: overNotch, breath: 0, time: 0, color: try color(ofSong: 2))))
	for (name, ring) in scenes {
		let frame = try Frame(ring, map: map, renderer: renderer)
		for (ground, value) in [("black", UInt8(0)), ("white", 255), ("grey", 128)] {
			try write(frame, over: value, scale: 2, to: "\(name)-on-\(ground).png")
		}
	}
}

@Test(.enabled(if: folder != nil)) func picturesFilm() throws {
	try FileManager.default.createDirectory(atPath: folder!, withIntermediateDirectories: true)
	let renderer = try #require(LightRenderer())
	let map = try #require(renderer.map(of: laptop, scale: 1))
	let berry = try color(ofSong: 0)
	let ffmpeg = Process()
	let pipe = Pipe()
	ffmpeg.executableURL = URL(fileURLWithPath: "/usr/bin/env")
	ffmpeg.arguments = [
		"ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "\(map.width)x\(map.height)", "-r", "30", "-i", "-",
		// H.264 wants even sides
		"-vf", "crop=trunc(iw/2)*2:trunc(ih/2)*2", "-c:v", "libx264", "-crf", "14", "-preset", "slow", "-pix_fmt", "yuv420p",
		"-movflags", "+faststart", folder! + "/light-on-black.mp4",
	]
	ffmpeg.standardInput = pipe
	try ffmpeg.run()
	let overNotch = Double(laptop.place(x: 864, y: 40)) - 0.29
	// the six seconds at the app's own frame rate
	for i in 0..<180 {
		try autoreleasepool {
			let time = Double(i) / 30
			// over black, premultiplied colour is the picture itself
			var frame = try Frame(Ring(laps: overNotch - 0.5 + time / 2.8, breath: 0, time: time, color: berry), map: map, renderer: renderer)
			for y in 0..<34 {
				for x in 0..<map.width where isHidden(Float(x) + 0.5, Float(y) + 0.5) {
					for c in 0..<3 { frame.pixels[(y * map.width + x) * 4 + c] = 0 }
				}
			}
			try pipe.fileHandleForWriting.write(contentsOf: frame.pixels)
		}
	}
	try pipe.fileHandleForWriting.close()
	ffmpeg.waitUntilExit()
	#expect(ffmpeg.terminationStatus == 0)
}
