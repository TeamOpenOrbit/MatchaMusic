import AppKit
import MatchaCore

/// The words alone, over black, on a display other than the stage's.
final class WordsWindow: NSWindow {
	/// Whose keys work here too.
	weak var stage: StageWindow?

	init(model: StageModel, looks: LookStore) {
		super.init(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
		isReleasedWhenClosed = false
		backgroundColor = .black
		title = "MatchaMusic 가사"
		contentView = WordsView(model: model, looks: looks)
	}

	override var canBecomeKey: Bool { true }

	// Space, F, C, Esc and the arrows do here what they do on the stage
	override func keyDown(with event: NSEvent) {
		guard let stage, [49, 3, 8, 53, 123, 124].contains(event.keyCode) else { return super.keyDown(with: event) }
		stage.keyDown(with: event)
	}

	// Esc also arrives this way
	override func cancelOperation(_ sender: Any?) { stage?.cancelOperation(sender) }
}

@MainActor final class WordsView: NSView {
	let model: StageModel
	private let looks: LookStore
	let lyrics = LyricArea()

	override var isFlipped: Bool { true }

	init(model: StageModel, looks: LookStore) {
		self.model = model
		self.looks = looks
		super.init(frame: .zero)
		wantsLayer = true
		layer?.backgroundColor = .black
		lyrics.wantsLayer = true
		addSubview(lyrics)
		follow()
	}

	@available(*, unavailable) required init?(coder: NSCoder) { nil }

	private func follow() {
		withObservationTracking {
			render()
		} onChange: { [weak self] in
			Task { @MainActor in self?.follow() }
		}
	}

	override func layout() {
		super.layout()
		render()
	}

	func render() {
		let look = looks.look
		let playback = model.state.playback
		lyrics.frame = bounds
		lyrics.alphaValue = model.state.isDimmed ? 0.6 : 1
		guard bounds.height > 0, model.isSinging, case .words(let words) = model.lyrics, let playback, let track = playback.track else {
			lyrics.isHidden = true
			return
		}
		lyrics.isHidden = false
		let aspect = bounds.width / bounds.height
		lyrics.show(
			LyricSong(words, of: track), playback: playback, colors: model.cover?.colors ?? titleColors(track.title),
			area: CGRect(x: 0.1 * aspect, y: 0.08, width: 0.8 * aspect, height: 0.84), look: look,
			offset: look.offset(song: songKey(title: track.title, artist: track.artist), output: looks.output?.id))
	}
}
