import CoreAudio
import Foundation
import MatchaCore

struct OutputDevice: Equatable, Sendable {
	let id, name: String
}

/// The one copy of the look: the panel changes it, the light and the stage follow it.
@MainActor @Observable final class LookStore {
	private(set) var look: Look
	/// Where the sound goes now; a time offset can be its own.
	private(set) var output: OutputDevice?

	@ObservationIgnored private let defaults: UserDefaults
	@ObservationIgnored private var listeners: [(Look) -> Void] = []

	init(defaults: UserDefaults = .standard, output: OutputDevice? = nil) {
		self.defaults = defaults
		self.output = output
		look = Look(defaults: defaults)
	}

	func change(_ edit: (inout Look) -> Void) {
		let old = look
		var new = old
		edit(&new)
		new.normalize()
		guard new != old else { return }
		look = new
		new.save(to: defaults, from: old)
		listeners.forEach { $0(old) }
	}

	/// Told at once, with the look as it was before.
	func onChange(_ listener: @escaping (Look) -> Void) { listeners.append(listener) }

	/// Keeps `output` up with the system's choice.
	func followOutput() {
		output = Self.currentOutput()
		var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
		AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
			MainActor.assumeIsolated { self?.output = Self.currentOutput() }
		}
	}

	private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
		AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
	}

	private static func currentOutput() -> OutputDevice? {
		var device = AudioDeviceID(0)
		var size = UInt32(MemoryLayout<AudioDeviceID>.size)
		var wanted = address(kAudioHardwarePropertyDefaultOutputDevice)
		guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &wanted, 0, nil, &size, &device) == noErr, device != 0
		else { return nil }
		func text(_ selector: AudioObjectPropertySelector) -> String? {
			var wanted = address(selector)
			var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
			var value: Unmanaged<CFString>?
			guard AudioObjectGetPropertyData(device, &wanted, 0, nil, &size, &value) == noErr else { return nil }
			return value?.takeRetainedValue() as String?
		}
		guard let id = text(kAudioDevicePropertyDeviceUID) else { return nil }
		return OutputDevice(id: id, name: text(kAudioObjectPropertyName) ?? "출력 장치")
	}
}
