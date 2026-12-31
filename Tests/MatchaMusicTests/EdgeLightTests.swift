import AppKit
import CoreAudio
import MatchaCore
import Metal
import QuartzCore
import Synchronization
import Testing

@testable import MatchaMusic

/// A player whose covers arrive when the test says so.
private final class SlowPlayer: Player {
	let asked = Mutex([String: CheckedContinuation<Data?, Never>]())

	var playback: AsyncStream<Playback> { AsyncStream { _ in } }
	func start() async {}
	func artwork(of id: String) async -> Data? {
		await withCheckedContinuation { reply in asked.withLock { $0[id] = reply } }
	}
	func playlists() async -> [Playlist] { [] }
	func send(_ command: Command) async {}

	/// The song has been asked about.
	func question(_ id: String) async {
		while asked.withLock({ $0[id] == nil }) { await Task.yield() }
	}

	/// Waits for the question, then answers it.
	func answer(_ id: String, _ data: Data?) async {
		while true {
			if let reply = asked.withLock({ $0.removeValue(forKey: id) }) {
				reply.resume(returning: data)
				// lets the asker take the answer
				for _ in 0..<20 { await Task.yield() }
				try? await Task.sleep(for: .milliseconds(20))
				return
			}
			await Task.yield()
		}
	}
}

private func track(_ id: String) -> Track {
	Track(id: id, title: "Song \(id)", artist: "a", album: "b", genre: "g", duration: 100)
}

private func cover(_ color: SIMD3<Float>) -> Data? {
	DemoPlayer.cover(of: .init("0", "t", background: color, shape: color))
}

@MainActor private func scratchDefaults() -> UserDefaults {
	let name = "MatchaMusicTests.edgeLight"
	let defaults = UserDefaults(suiteName: name)!
	defaults.removePersistentDomain(forName: name)
	return defaults
}

@MainActor private func target(of light: EdgeLight) -> SIMD3<Float> {
	let value = light.fade.target
	return [value.x, value.y, value.z]
}

private func close(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Bool { (0..<3).allSatisfy { abs(a[$0] - b[$0]) < 0.03 } }

@MainActor @Test(.timeLimit(.minutes(1))) func aLateCoverOfAnEarlierSongColoursNothing() async throws {
	let player = SlowPlayer()
	let light = EdgeLight(player: player, defaults: scratchDefaults())
	let red = try #require(cover([0.8, 0.2, 0.2]).flatMap(coverColor))
	let blue = try #require(cover([0.2, 0.2, 0.8]).flatMap(coverColor))

	light.update(.playing(track("A"), position: 0, readAt: .now))
	await player.question("A")
	light.update(.playing(track("B"), position: 0, readAt: .now))
	await player.answer("B", cover([0.2, 0.2, 0.8]))
	#expect(close(target(of: light), blue))
	await player.answer("A", cover([0.8, 0.2, 0.2]))
	#expect(close(target(of: light), blue), "the earlier song's cover must be dropped")

	light.update(.playing(track("C"), position: 0, readAt: .now))
	await player.answer("C", nil)
	#expect(close(target(of: light), titleColor("Song C")))
	#expect(!close(red, blue))
}

/// Has no cover the first time it is asked, as a streaming song has none for a moment.
private final class StreamingPlayer: Player {
	let asks = Mutex(0)
	let data: Data?
	init(_ data: Data?) { self.data = data }
	var playback: AsyncStream<Playback> { AsyncStream { _ in } }
	func start() async {}
	func artwork(of id: String) async -> Data? { asks.withLock { $0 += 1; return $0 } == 1 ? nil : data }
	func playlists() async -> [Playlist] { [] }
	func send(_ command: Command) async {}
}

@MainActor @Test(.timeLimit(.minutes(1))) func aCoverThatComesLateStillColoursTheLight() async throws {
	let data = try #require(cover([0.2, 0.2, 0.8]))
	let blue = try #require(coverColor(data))
	let light = EdgeLight(player: StreamingPlayer(data), defaults: scratchSuite("lateCover"))
	light.update(.playing(track("A"), position: 0, readAt: .now))
	// asked again after 3 s; news of the same song in between asks for nothing of its own
	light.update(.paused(track("A"), at: 1))
	for _ in 0..<1500 where !close(target(of: light), blue) { try? await Task.sleep(for: .milliseconds(10)) }
	let seen = target(of: light)
	#expect(close(seen, blue), "light \(seen), cover \(blue), title \(titleColor("Song A"))")
}

@MainActor @Test func theLightFollowsThePlayer() {
	let light = EdgeLight(player: SlowPlayer(), defaults: scratchDefaults())
	var settled: Double { light.motion.speed(at: CACurrentMediaTime() + 10) }
	light.update(.closed)
	#expect(light.fade.target.w == 0 && settled == 0)
	light.update(.denied)
	#expect(light.fade.target.w == 0 && settled == 0)
	light.update(.stopped)
	#expect(light.fade.target.w == 1 && settled == 1 / 55)
	light.update(.playing(track("A"), position: 0, readAt: .now))
	#expect(light.fade.target.w == 1 && settled == 1 / 2.8)
	light.update(.paused(track("A"), at: 1))
	#expect(light.fade.target.w == 1 && settled == 0)
	light.update(.playing(track("A"), position: 1, readAt: .now))
	light.reduceMotion = true
	#expect(light.fade.target.w == 1 && settled == 0)
	light.reduceMotion = false
	#expect(settled == 1 / 2.8)

	for reason in [EdgeLight.Unseen.asleep, .locked, .switchedAway] {
		light.set(reason, true)
		#expect(!light.isDrawn)
		light.set(reason, false)
		#expect(light.isDrawn && light.fade.target.w == 1)
	}
}

@MainActor @Test func theSwitchStaysWhereItWasLeft() {
	let defaults = scratchDefaults()
	let light = EdgeLight(player: SlowPlayer(), defaults: defaults)
	#expect(light.isOn)
	light.isOn = false
	#expect(!EdgeLight(player: SlowPlayer(), defaults: defaults).isOn)
	light.isOn = true
	#expect(EdgeLight(player: SlowPlayer(), defaults: defaults).isOn)

	#expect(light.frameRate == 30)
	light.frameRate = 60
	#expect(EdgeLight(player: SlowPlayer(), defaults: defaults).frameRate == 60)
	defaults.set(0, forKey: Look.rateKey)
	#expect(EdgeLight(player: SlowPlayer(), defaults: defaults).frameRate == 30)
}

@MainActor @Test func thePanelLetsEverythingThrough() {
	let panel = LightPanel(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
	#expect(panel.ignoresMouseEvents && !panel.canBecomeKey && !panel.canBecomeMain)
	#expect(panel.styleMask.contains(.nonactivatingPanel) && !panel.isOpaque && !panel.hasShadow)
	#expect(panel.level.rawValue > NSWindow.Level.popUpMenu.rawValue)
	#expect(panel.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]))
	#expect(!panel.isVisible)
}

@Test func theDemoHasClearColours() throws {
	let colors = try DemoPlayer.songs.map { try #require(DemoPlayer.cover(of: $0).flatMap(coverColor)) }
	#expect(colors[0].x > 0.8 && colors[0].y < 0.5)
	#expect(colors[1].x > 0.8 && colors[1].y > 0.4 && colors[1].z < 0.3)
	#expect(colors[2].max() - colors[2].min() < 0.1)
}

/// The light as the GPU draws it, in premultiplied BGRA.
struct Frame {
	let width, height: Int
	var pixels: [UInt8]

	init(_ ring: Ring, map: MTLTexture, renderer: LightRenderer) throws {
		(width, height) = (map.width, map.height)
		let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: LightRenderer.format, width: width, height: height, mipmapped: false)
		descriptor.usage = .renderTarget
		let texture = try #require(renderer.device.makeTexture(descriptor: descriptor))
		let commands = try #require(renderer.queue.makeCommandBuffer())
		renderer.draw(ring, map: map, into: texture, with: commands)
		commands.commit()
		commands.waitUntilCompleted()
		#expect(commands.status == .completed)
		pixels = [UInt8](repeating: 0, count: width * height * 4)
		texture.getBytes(&pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
	}

	func alpha(_ x: Int, _ y: Int) -> Float { Float(pixels[(y * width + x) * 4 + 3]) / 255 }
}

@Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil)) func theCrossSectionIsSoftAndAsDeepAsAsked() throws {
	let renderer = try #require(LightRenderer())
	let shape = ScreenShape(width: 1728, height: 1117)
	let map = try #require(renderer.map(of: shape, scale: 1))
	var halves: [Float] = []
	// the left side lies in the middle of the band, at two moments of the ripple
	for laps in [shape.place(x: 0, y: 558) - 0.29, shape.place(x: 0, y: 558) - 0.29 + 0.07] {
		let ring = Ring(laps: Double(laps), breath: 0, time: 0, color: [1, 1, 1, 1])
		let frame = try Frame(ring, map: map, renderer: renderer)
		for y in stride(from: 330, through: 780, by: 30) {
			let peak = frame.alpha(0, y)
			func depth(below level: Float) -> Float {
				var x = 0
				while x < 400 && frame.alpha(x, y) > peak * level { x += 1 }
				return Float(x) / shape.height
			}
			let half = depth(below: 0.5)
			halves.append(half)
			// one shape at every thickness
			#expect(abs(depth(below: 0.85) / half - 0.61) < 0.08)
			#expect(abs(depth(below: 0.1) / half - 1.87) < 0.15)
			#expect(depth(below: 0) / half < 3.45)
			// no step anywhere: never more than a few levels from one point to the next
			#expect((1..<200).allSatisfy { frame.alpha($0 - 1, y) - frame.alpha($0, y) < 0.05 })
			#expect((1..<200).allSatisfy { frame.alpha($0, y) <= frame.alpha($0 - 1, y) + 1 / 255 })
		}
	}
	#expect(halves.min()! > 0.015 && halves.max()! < 0.033, "\(halves)")
	#expect(halves.max()! > 0.028 && halves.min()! < 0.021, "the thickness must vary: \(halves)")
}

@MainActor @Test func musicIsHeardOnlyWhileAPushWouldBeSeen() {
	let defaults = scratchDefaults()
	let light = EdgeLight(player: SlowPlayer(), defaults: defaults)
	var listens = false
	light.ear = Ear { listens = $0 }
	light.update(.playing(track("A"), position: 0, readAt: .now))
	#expect(!listens, "nothing before the person asks")
	light.startListening()
	#expect(listens)

	func deafWhile(_ change: () -> Void, _ back: () -> Void, _ comment: Comment) {
		change()
		#expect(!listens, comment)
		back()
		#expect(listens, comment)
	}
	for other in [Playback.paused(track("A"), at: 1), .stopped, .closed, .denied] {
		deafWhile({ light.update(other) }, { light.update(.playing(track("A"), position: 1, readAt: .now)) }, "\(other)")
	}
	deafWhile({ light.isOn = false }, { light.isOn = true }, "light off")
	deafWhile({ light.reduceMotion = true }, { light.reduceMotion = false }, "reduce motion")
	for reason in [EdgeLight.Unseen.asleep, .locked, .switchedAway] {
		deafWhile({ light.set(reason, true) }, { light.set(reason, false) }, "\(reason)")
	}
	for motion in [Look.Motion.slow, .still] {
		deafWhile({ light.looks.change { $0.motion = motion } }, { light.looks.change { $0.motion = nil } }, "\(motion)")
	}
	#expect(EdgeLight(player: SlowPlayer(), defaults: defaults).mayListen)
}

@MainActor @Test func anEarThatNeedsNoPermissionListensAtOnceAndAsksForNone() {
	let defaults = scratchDefaults()
	let light = EdgeLight(player: SlowPlayer(), defaults: defaults)
	var listens = false
	light.ear = Ear(needsAsking: false) { listens = $0 }
	light.update(.playing(track("A"), position: 0, readAt: .now))
	#expect(listens)
	// the demo must not leave the app with leave to open a tap on Music
	#expect(!EdgeLight(player: SlowPlayer(), defaults: defaults).mayListen)
}

/// The panels are made but never ordered in: no player here says that anything plays.
@MainActor @Test func aNoticeThatChangesNothingKeepsTheWindows() {
	_ = NSApplication.shared
	let light = EdgeLight(player: SlowPlayer(), defaults: scratchDefaults())
	light.show()
	let made = light.windows.map(ObjectIdentifier.init)
	#expect(!made.isEmpty)
	// sent for the Dock coming and going, and many times a second while HDR changes its headroom
	NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
	#expect(light.windows.map(ObjectIdentifier.init) == made)

	// macOS moves windows off a display that goes away, which may be back before the notice comes
	light.windows[0].panel.setFrameOrigin(NSPoint(x: 77, y: 33))
	NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
	#expect(light.windows.map(\.panel.frame) == NSScreen.screens.map(\.frame))

	// what does change the windows still does
	light.looks.change { $0.thickness = 1.5 }
	#expect(light.windows.map(ObjectIdentifier.init) == made, "a setting that is only drawn")
	if NSScreen.screens.contains(where: { $0.safeAreaInsets.top > 0 }) {
		light.looks.change { $0.notch = false }
		#expect(light.windows.map(ObjectIdentifier.init) != made, "the light's shape changed")
	}
}

@MainActor @Test(.timeLimit(.minutes(1))) func theDemoBeatPushesTheLight() async {
	let light = EdgeLight(player: SlowPlayer(), defaults: scratchDefaults())
	/// How far the light is past where its steady speed alone would have it, long after it began.
	func ahead() -> Double {
		let later = CACurrentMediaTime() + 10
		return light.motion.laps(at: later) - later / 2.8
	}
	// A kick that lands while the last push is under way cuts it short, and a busy machine hands two
	// beats over that close. So only the kicks that come after it has died are measured.
	var kicks = 0
	var whole = 0
	var last = -Double.infinity
	light.ear = .demo {
		let before = ahead()
		let now = CACurrentMediaTime()
		light.kick()
		kicks += 1
		if now - last > 2 * LightMotion.pushTime {
			#expect(abs(ahead() - before - LightMotion.push) < 0.001)
			whole += 1
		}
		last = now
	}
	light.update(.playing(track("A"), position: 0, readAt: .now))
	while whole < 3 { try? await Task.sleep(for: .milliseconds(20)) }
	light.update(.paused(track("A"), at: 1))
	let after = kicks
	try? await Task.sleep(for: .milliseconds(700))
	#expect(kicks == after)
}

/// The sound arrives as Core Audio hands it over, on a queue of its own, without any tap.
@Test(.timeLimit(.minutes(1))) func kicksInTheTapsBuffersAreHeard() async {
	let kicks = Mutex(0)
	let listener = AudioTap.Listener(sampleRate: 48_000)
	var heard: Bool { listener.heard.load(ordering: .relaxed) }
	let before = heard
	#expect(!before)
	await withCheckedContinuation { done in
		DispatchQueue(label: "test.sound").async {
			let block = AudioTap.block(listener) { kicks.withLock { $0 += 1 } }
			var time = AudioTimeStamp()
			for piece in 0..<400 {
				var samples = (0..<480).map { i -> Float in
					let after = (Double(piece * 480 + i) / 48_000).truncatingRemainder(dividingBy: 0.5)
					return Float(0.5 * exp(-after / 0.08) * sin(2 * .pi * 60 * after))
				}
				samples.withUnsafeMutableBytes { bytes in
					var input = AudioBufferList(
						mNumberBuffers: 1,
						mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress))
					var output = AudioBufferList()
					block(&time, &input, &time, &output, &time)
				}
			}
			done.resume()
		}
	}
	// 4 s of two thumps a second, without the one it starts on
	#expect(kicks.withLock { $0 } == 7)
	let after = heard
	#expect(after)
}
