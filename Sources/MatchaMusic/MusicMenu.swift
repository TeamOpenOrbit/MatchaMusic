import MatchaCore
import SwiftUI

@MainActor @Observable final class MusicStatus {
	private(set) var playback: Playback?
	/// The player is being followed. Music is asked nothing before, so macOS asks the person nothing.
	private(set) var isStarted = false
	let player: any Player

	init(player: any Player) {
		self.player = player
		let states = player.playback
		Task { [weak self] in
			for await state in states { self?.playback = state }
		}
	}

	func start() {
		guard !isStarted else { return }
		isStarted = true
		Task { await player.start() }
	}
}

struct MusicMenu: View {
	let status: MusicStatus

	var body: some View {
		switch status.playback {
		case nil: Text(status.isStarted ? "음악 앱 확인 중" : "음악 앱 연결 전")
		case .closed: Text("음악 앱이 꺼져 있음")
		case .stopped: Text("재생 중인 곡 없음")
		case .denied:
			Text("권한 필요")
			Button("자동화 설정 열기") { MusicApp.openAutomationSettings() }
		case .paused(let track, _), .playing(let track, _, _): Text(verbatim: "\(track.title) - \(track.artist)")
		}
		Divider()
	}
}
