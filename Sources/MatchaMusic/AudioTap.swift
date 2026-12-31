import AppKit
import CoreAudio
import MatchaCore
import Synchronization

/// Where the light gets its beat from.
struct Ear {
	/// macOS has to allow it, so nothing is heard before the person asks for it.
	var needsAsking = true
	/// Listens while `on`; saying the same again changes nothing.
	var listen: @MainActor (_ on: Bool) -> Void

	/// The Music app's own sound. `deaf` says whether nothing at all has come in of late.
	static func music(kick: @escaping @MainActor () -> Void, deaf: @escaping @MainActor (Bool) -> Void) -> Ear {
		let tap = AudioTap(
			kick: { Task { @MainActor in kick() } },
			deaf: { nothing in Task { @MainActor in deaf(nothing) } })
		return Ear { tap.listen($0) }
	}

	/// The demo has no sound to hear, so it makes up its own steady beat and hears that the same way.
	static func demo(kick: @escaping @MainActor () -> Void) -> Ear {
		var drumming: Task<Void, Never>?
		return Ear(needsAsking: false) { on in
			guard on != (drumming != nil) else { return }
			drumming?.cancel()
			drumming = on ? Task { await drum(kick) } : nil
		}
	}

	@MainActor private static func drum(_ kick: () -> Void) async {
		let rate = 8000.0
		var beat = Beat(sampleRate: rate)
		let start = ContinuousClock.now
		var made = 0
		while !Task.isCancelled {
			try? await Task.sleep(for: .milliseconds(20))
			let until = Int((ContinuousClock.now - start) / .seconds(1) * rate)
			// a low thump twice a second
			let samples = (made..<until).map { i -> Float in
				let after = (Double(i) / rate).truncatingRemainder(dividingBy: 0.5)
				return Float(0.5 * exp(-after / 0.08) * sin(2 * .pi * 60 * after))
			}
			made = until
			if !beat.feed(samples).isEmpty, !Task.isCancelled { kick() }
		}
	}
}

/// A tap on the Music app, for as long as it is asked for: no other app's sound and no microphone, and
/// Music sounds as before. The sound is turned into kicks as it arrives; none of it is kept or sent.
final class AudioTap: Sendable {
	/// So long without a sound while a song plays means refused, switched off or silent.
	private static let patience = 5.0

	// Core Audio is asked on this queue only: it may not answer until the person has answered macOS
	private let queue = DispatchQueue(label: "MatchaMusic.tap")
	private let sound = DispatchQueue(label: "MatchaMusic.tap.sound", qos: .userInteractive)
	private let kick: @Sendable () -> Void
	private let deaf: @Sendable (Bool) -> Void
	// all of these belong to `queue`
	private nonisolated(unsafe) var isOn = false
	private nonisolated(unsafe) var tap = AudioObjectID(kAudioObjectUnknown)
	private nonisolated(unsafe) var device = AudioObjectID(kAudioObjectUnknown)
	private nonisolated(unsafe) var proc: AudioDeviceIOProcID?
	private nonisolated(unsafe) var listener: Listener?
	private nonisolated(unsafe) var check: DispatchWorkItem?

	init(kick: @escaping @Sendable () -> Void, deaf: @escaping @Sendable (Bool) -> Void) {
		self.kick = kick
		self.deaf = deaf
		// a new output device, or a sound system that started over, leaves the old tap behind
		for selector in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyServiceRestarted] {
			var address = Self.address(selector)
			AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue) { [weak self] _, _ in
				guard let self, isOn else { return }
				stop()
				start()
			}
		}
	}

	func listen(_ on: Bool) {
		queue.async { [self] in
			guard on != isOn else { return }
			isOn = on
			if on { start() } else { stop() }
		}
	}

	private func start() {
		// whether it works or not, another look later
		defer { checkLater() }
		let music = NSRunningApplication.runningApplications(withBundleIdentifier: MusicApp.bundleID).first { !$0.isTerminated }
		guard var pid = music?.processIdentifier else { return }
		var process = AudioObjectID(kAudioObjectUnknown)
		var size = UInt32(MemoryLayout<AudioObjectID>.size)
		var translate = Self.address(kAudioHardwarePropertyTranslatePIDToProcessObject)
		let found = AudioObjectGetPropertyData(
			AudioObjectID(kAudioObjectSystemObject), &translate, UInt32(MemoryLayout<pid_t>.size), &pid, &size, &process)
		guard found == noErr, process != kAudioObjectUnknown else { return }

		let description = CATapDescription(monoMixdownOfProcesses: [process])
		description.isPrivate = true
		description.muteBehavior = .unmuted
		guard succeeded(AudioHardwareCreateProcessTap(description, &tap), "tap") else { return }

		var format = AudioStreamBasicDescription()
		var formatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
		var wanted = Self.address(kAudioTapPropertyFormat)
		guard succeeded(AudioObjectGetPropertyData(tap, &wanted, 0, nil, &formatSize, &format), "format"),
			format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32, format.mSampleRate > 0
		else { return }

		let aggregate: [String: Any] = [
			kAudioAggregateDeviceNameKey: "MatchaMusic",
			kAudioAggregateDeviceUIDKey: UUID().uuidString,
			kAudioAggregateDeviceIsPrivateKey: true,
			kAudioAggregateDeviceTapAutoStartKey: true,
			kAudioAggregateDeviceTapListKey: [
				[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]
			],
		]
		guard succeeded(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device), "device") else { return }
		let listener = Listener(sampleRate: format.mSampleRate)
		self.listener = listener
		guard succeeded(AudioDeviceCreateIOProcIDWithBlock(&proc, device, sound, Self.block(listener, kick: kick)), "reader") else {
			return
		}
		_ = succeeded(AudioDeviceStart(device, proc), "start")
	}

	/// Frees whatever `start` got as far as making.
	private func stop() {
		check?.cancel()
		check = nil
		if let proc {
			AudioDeviceStop(device, proc)
			AudioDeviceDestroyIOProcID(device, proc)
		}
		if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
		if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
		(proc, device, tap, listener) = (nil, AudioObjectID(kAudioObjectUnknown), AudioObjectID(kAudioObjectUnknown), nil)
	}

	private func checkLater() {
		let item = DispatchWorkItem { [weak self] in
			guard let self, isOn else { return }
			let heard = listener?.heard.exchange(false, ordering: .relaxed) ?? false
			deaf(!heard)
			if heard { return checkLater() }
			// made anew, in case it is the tap that is at fault or the permission has been given since
			stop()
			start()
		}
		check = item
		queue.asyncAfter(deadline: .now() + Self.patience, execute: item)
	}

	private func succeeded(_ status: OSStatus, _ what: String) -> Bool {
		if status != noErr { NSLog("Listening to Music failed at the %@: %d", what, status) }
		return status == noErr
	}

	private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
		AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
	}

	// made outside any actor: Core Audio calls it on the sound's queue
	static func block(_ listener: Listener, kick: @escaping @Sendable () -> Void) -> AudioDeviceIOBlock {
		{ _, input, _, _, _ in
			if listener.take(input) { kick() }
		}
	}

	/// What the sound's queue keeps. Only `heard` is read from outside it.
	final class Listener: @unchecked Sendable {
		let heard = Atomic(false)
		private var beat: Beat
		private var mono: [Float] = []

		init(sampleRate: Double) {
			beat = Beat(sampleRate: sampleRate)
		}

		/// True when a kick landed in these samples of 32-bit floats.
		func take(_ input: UnsafePointer<AudioBufferList>) -> Bool {
			mono.removeAll(keepingCapacity: true)
			let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
			if let buffer = buffers.first, let data = buffer.mData?.assumingMemoryBound(to: Float.self) {
				let channels = max(Int(buffer.mNumberChannels), 1)
				for i in stride(from: 0, to: Int(buffer.mDataByteSize) / MemoryLayout<Float>.size, by: channels) {
					mono.append(data[i])
				}
			}
			if mono.contains(where: { $0 != 0 }) { heard.store(true, ordering: .relaxed) }
			return !beat.feed(mono).isEmpty
		}
	}
}
