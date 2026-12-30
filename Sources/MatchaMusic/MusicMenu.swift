import MatchaCore
import SwiftUI

@MainActor @Observable final class MusicStatus {
	private(set) var playback: Playback?
	let player: MusicApp

	init(player: MusicApp = MusicApp()) {
		self.player = player
		let states = player.playback
		Task { await player.start() }
		Task { [weak self] in
			for await state in states { self?.playback = state }
		}
	}
}

struct MusicMenu: View {
	let status: MusicStatus

	var body: some View {
		switch status.playback {
		case nil: Text("음악 앱 확인 중")
		case .closed: Text("음악 앱이 꺼져 있음")
		case .stopped: Text("재생 중인 곡 없음")
		case .denied:
			Text("권한 필요")
			Button("자동화 설정 열기") {
				NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
			}
		case .paused(let track, _), .playing(let track, _, _): Text(verbatim: "\(track.title) - \(track.artist)")
		}
		Divider()
	}
}
