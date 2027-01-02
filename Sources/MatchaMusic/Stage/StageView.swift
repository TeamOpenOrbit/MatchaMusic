import AppKit
import MatchaCore

/// Everything in the stage window. It draws what the model says and moves only when that changes.
@MainActor final class StageView: NSView {
	/// Seconds without the mouse before the stage is left to itself.
	static let patience = 3.0

	let model: StageModel
	private let light: EdgeLight
	let art = ArtworkView()
	private(set) lazy var dust = CoverDust(art: art)
	let clock = ClockView()
	let lyrics = LyricArea()
	private let mark = NSImageView()
	let title = NSTextField(wrappingLabelWithString: "")
	let artist = NSTextField(wrappingLabelWithString: "")
	private(set) var buttons: [Control: StageButton] = [:]
	/// Opens the settings panel, at a part of it or where it was.
	var showPanel: (LookSection?) -> Void = { _ in }
	/// The words are on another display only, so this one shows the cover.
	var isWordless = false { didSet { if isWordless != oldValue { render() } } }
	let hint = NSTextField(labelWithString: "")
	var openSettings: () -> Void = MusicApp.openAutomationSettings
	var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { didSet { render() } }

	private var screen: StageScreen?
	private var size = NSSize.zero
	private(set) var isResting = false
	private var rest: Timer?

	override var isFlipped: Bool { true }

	init(model: StageModel, light: EdgeLight) {
		self.model = model
		self.light = light
		super.init(frame: .zero)
		wantsLayer = true
		layer?.backgroundColor = .black
		lyrics.wantsLayer = true
		mark.imageScaling = .scaleProportionallyUpOrDown
		mark.contentTintColor = NSColor(white: 1, alpha: 0.55)
		// decoration: VoiceOver would read the symbol's English name
		mark.cell?.setAccessibilityElement(false)
		for label in [title, artist] {
			label.isSelectable = false
			label.wantsLayer = true
		}
		hint.wantsLayer = true
		hint.alignment = .center
		hint.textColor = .white
		hint.font = .systemFont(ofSize: 15, weight: .semibold)
		hint.alphaValue = 0
		clock.alphaValue = 0
		for view in [art, dust, clock, lyrics, mark, title, artist, hint] { addSubview(view) }
		for control in Control.allCases {
			let button = StageButton(control)
			button.target = self
			button.action = #selector(pressed)
			button.isHidden = true
			buttons[control] = button
			addSubview(button)
		}
		addTrackingArea(
			NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
		keepShowing { [weak self] in self?.render() }
	}

	@available(*, unavailable) required init?(coder: NSCoder) { nil }

	override func layout() {
		super.layout()
		if bounds.size != size { render(resized: true) }
	}

	// MARK: - what is shown

	func render(resized: Bool = false) {
		let playback = model.state.playback
		let track = playback?.track
		let cover = track == nil ? nil : model.cover
		let isLightOn = light.isOn
		let looks = light.looks
		let look = looks.look
		let offset = look.offset(song: track?.key, output: looks.output?.id)
		// before the screen is read, which may change with it: a change made while observing is not told again
		model.lyricOffset = offset
		let next = isWordless && model.screen == .lyrics ? .art : model.screen
		let previous = screen
		guard bounds.width > 0, bounds.height > 0 else { return }
		(screen, size) = (next, bounds.size)

		let layout = StageLayout(next, size: bounds.size, fills: cover?.fills == true)
		let changed = previous != nil && previous != next
		let isClockChange = changed && (previous == .clock) != (next == .clock)
		if changed {
			// the clock starts with nothing but itself
			if next == .clock { hideControls() } else { wake() }
		}
		// the start screen and the stage change through black; the two stage layouts move into each other
		let entersOrLeaves = changed && (previous == .start && next.isStage || next == .start && previous?.isStage == true)
		let isStageMove = changed && previous?.isStage == true && next.isStage && !resized
		// in and out of the clock is quick, and with reduce motion a crossfade without the shrinking
		let move = !isStageMove ? 0 : isClockChange ? 0.2 : reduceMotion ? 0 : 0.6
		let fade = changed && !resized ? (move > 0 ? move : 0.3) : 0

		// not in layout(): this can run first, and the pictures measure themselves by it
		art.frame = bounds
		art.show(cover, layout: layout, screen: next, over: move, shrinks: !reduceMotion)
		if entersOrLeaves { art.arrive(over: 0.3, scaled: !reduceMotion) }
		// the clock holds the cover where it is, so that it does not jump while it fades
		art.drift(next.isStage && next != .clock && isPlaying, allowed: next.isStage && !reduceMotion)
		showDust(next, cover: cover, layout: layout, playback: playback, offset: offset)
		showClock(next, layout: layout, changed: isClockChange && !resized)

		showTexts(next, playback: playback, layout: layout)
		showButtons(next, playback: playback, layout: layout, isLightOn: isLightOn, over: reduceMotion ? 0 : move)
		// the keyboard does not stay on a button that is gone, or one the clock has just put away
		if let button = window?.firstResponder as? StageButton, button.isHidden || changed && isResting {
			window?.makeFirstResponder(nil)
		}

		lyrics.frame = bounds
		let isSung = model.isSinging && !isWordless
		if isSung, case .words(let words) = model.lyrics, let playback, let track {
			let height = bounds.height
			lyrics.show(
				LyricSong(words, of: track),
				playback: playback, colors: cover?.colors ?? titleColors(track.title),
				area: layout.lyrics.applying(CGAffineTransform(scaleX: 1 / height, y: 1 / height)), look: look, offset: offset)
		}
		lyrics.isHidden = !isSung
		dim()

		if fade > 0 {
			// the words go on without a break into and out of the clock
			let faded: [NSView] = (isClockChange ? [] : [lyrics]) + [mark, title, artist] + (entersOrLeaves ? transport : [])
			for view in faded where !view.isHidden {
				let appear = CAKeyframeAnimation(keyPath: "opacity")
				appear.values = [0, 0, view.alphaValue]
				appear.keyTimes = [0, 0.33, 1]
				appear.duration = fade
				view.layer?.add(appear, forKey: "appear")
			}
		}
	}

	private func showDust(_ screen: StageScreen, cover: Cover?, layout: StageLayout, playback: Playback?, offset: Double) {
		guard screen == .art, !reduceMotion, let cover, !layout.cover.isNull, case .words(let words) = model.lyrics, let playback,
			let track = playback.track
		else { return dust.rest() }
		dust.show(cover, card: layout.cover, radius: layout.coverRadius, words: words, duration: track.duration, playback: playback, offset: offset)
	}

	private func showClock(_ screen: StageScreen, layout: StageLayout, changed: Bool) {
		let isShown = screen == .clock
		clock.frame = bounds
		clock.reduceMotion = reduceMotion
		if isShown { (clock.dayBox, clock.timeBox) = (layout.date, layout.clock) }
		clock.isRunning = isShown
		clock.alphaValue = isShown ? 1 : 0
		if changed {
			let fade = CABasicAnimation(keyPath: "opacity")
			fade.fromValue = isShown ? 0 : 1
			fade.toValue = clock.alphaValue
			fade.duration = 0.2
			clock.layer?.add(fade, forKey: "appear")
		}
	}

	private var isPlaying: Bool { model.state.playback?.isPlaying == true }

	private var transport: [StageButton] {
		[.cover, .back, .previous, .play, .next, .forward].compactMap { buttons[$0] }
	}

	private func showTexts(_ screen: StageScreen, playback: Playback?, layout: StageLayout) {
		var (name, detail) = ("", "")
		var symbol: String?
		switch screen {
		case .closed:
			(name, detail, symbol) = (
				String(localized: "음악 앱이 꺼져 있습니다"), String(localized: "음악 앱을 열고 노래를 틀면 무대가 시작됩니다."), "music.note")
		case .denied:
			(name, symbol) = (String(localized: "음악 앱을 읽을 권한이 필요합니다"), "lock.fill")
			detail = String(localized: "1. 아래 버튼으로 시스템 설정을 엽니다.\n2. 자동화에서 MatchaMusic의 ‘음악’을 켭니다.\n3. 켜면 이 화면이 저절로 바뀝니다.")
		default:
			if let track = playback?.track {
				(name, detail) = (track.title.isEmpty ? String(localized: "제목 없는 곡") : track.title, track.artist)
			} else {
				symbol = "music.note"
				(name, detail) =
					playback == nil
					? (String(localized: "음악 앱을 확인하고 있습니다"), "")
					: (String(localized: "재생 중인 곡이 없습니다"), String(localized: "음악 앱에서 노래를 틀면 무대가 열립니다."))
			}
		}
		let isMessage = screen == .closed || screen == .denied
		write(name, in: title, box: layout.title, size: layout.titleSize, weight: .bold, gray: 1, lines: screen == .art ? 1 : 2)
		write(
			detail, in: artist, box: layout.artist, size: layout.artistSize, weight: .regular, gray: isMessage ? 0.66 : 0.72,
			lines: screen == .denied ? 3 : 1, centred: false)
		// numbered steps read as a list: left-aligned, the block in the middle
		if screen == .denied, let cell = artist.cell {
			let fitted = cell.cellSize(forBounds: layout.artist)
			artist.frame = CGRect(x: layout.artist.midX - fitted.width / 2, y: layout.artist.minY, width: fitted.width, height: fitted.height)
		}

		let box = layout.mark.isNull ? layout.cover.insetBy(dx: layout.cover.width * 0.35, dy: layout.cover.height * 0.35) : layout.mark
		mark.isHidden = symbol == nil || box.isNull
		if let symbol, !mark.isHidden {
			mark.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
				.withSymbolConfiguration(.init(pointSize: box.height, weight: .medium))
			mark.frame = box
		}
	}

	/// Puts text in its box; a short title sits in the middle of the room kept for a long one.
	private func write(
		_ text: String, in label: NSTextField, box: CGRect, size: CGFloat, weight: NSFont.Weight, gray: CGFloat, lines: Int,
		centred: Bool = true
	) {
		label.isHidden = text.isEmpty || box.isNull
		if label.isHidden { return label.stringValue = "" }
		let style = NSMutableParagraphStyle()
		style.alignment = lines == 3 ? .left : .center
		if lines == 3 { style.lineSpacing = 0.5 * size }
		style.lineBreakMode = lines == 1 ? .byTruncatingTail : .byWordWrapping
		style.lineBreakStrategy = .hangulWordPriority
		let shade = NSShadow()
		shade.shadowColor = NSColor(white: 0, alpha: 0.5)
		shade.shadowBlurRadius = size * 0.4
		shade.shadowOffset = NSSize(width: 0, height: -size * 0.06)
		label.maximumNumberOfLines = lines
		label.cell?.truncatesLastVisibleLine = true
		label.attributedStringValue = NSAttributedString(
			string: text,
			attributes: [
				.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: NSColor(white: gray, alpha: 1),
				.paragraphStyle: style, .shadow: shade,
			])
		var frame = box
		if centred {
			let fitted = label.cell?.cellSize(forBounds: box).height ?? box.height
			frame.size.height = min(box.height, fitted)
			frame.origin.y += (box.height - frame.height) / 2
		}
		label.frame = frame
	}

	private func showButtons(
		_ screen: StageScreen, playback: Playback?, layout: StageLayout, isLightOn: Bool, over move: Double
	) {
		var frames: [Control: CGRect] = [:]
		let round = CGSize(width: layout.button, height: layout.button)
		let playSize = CGSize(width: layout.playButton, height: layout.playButton)
		let isStopped = playback == .stopped
		let action = screen == .denied ? String(localized: "시스템 설정 열기") : String(localized: "음악 앱 열기")
		let pill = screen == .start && !isPlaying

		// the clock stays without music, and then has nothing to control
		if let middle = layout.transport, playback != nil, playback != .closed, playback != .denied {
			let row: [(Control, CGSize)] =
				[(.back, round), (.previous, round), (.play, pill ? CGSize(width: playSize.height * 2.3, height: playSize.height) : playSize), (.next, round), (.forward, round)]
				.filter { !isStopped || $0.0 == .play }
			for (item, frame) in zip(row, layout.row(row.map(\.1), at: middle)) { frames[item.0] = frame }
		}
		if let middle = layout.tools {
			let row = Control.allCases.filter {
				[.light, .style, .settings, .clock, .fullScreen].contains($0) || $0 == .playlists && (playback?.track != nil || isStopped)
			}
			for (control, frame) in zip(row, layout.row(row.map { _ in round }, at: middle)) { frames[control] = frame }
		}
		if let middle = layout.action {
			let height = layout.playButton * 0.9
			// some languages need more than the usual pill
			let size = CGSize(width: max(layout.playButton * 3.4, StageButton.width(for: action, height: height)), height: height)
			frames[.action] = layout.row([size], at: middle)[0]
		}
		if screen == .start, playback?.track != nil { frames[.cover] = layout.cover }

		let isFull = window?.styleMask.contains(.fullScreen) == true
		buttons[.back]?.show("gobackward.15", name: "15초 뒤로")
		buttons[.previous]?.show("backward.fill", name: "이전 곡")
		buttons[.play]?.show(
			isPlaying ? "pause.fill" : "play.fill", name: isPlaying ? "일시정지" : "재생", text: pill ? String(localized: "재생") : "")
		buttons[.next]?.show("forward.fill", name: "다음 곡")
		buttons[.forward]?.show("goforward.15", name: "15초 앞으로")
		buttons[.playlists]?.show("music.note.list", name: "플레이리스트")
		buttons[.light]?.show(isLightOn ? "lightbulb.fill" : "lightbulb.slash", name: isLightOn ? "테두리 빛 끄기" : "테두리 빛 켜기")
		buttons[.style]?.show("textformat", name: "가사 스타일")
		buttons[.settings]?.show("gearshape.fill", name: "설정")
		buttons[.clock]?.show(screen == .clock ? "clock.fill" : "clock", name: screen == .clock ? "시계 장면 끝내기" : "시계 장면")
		buttons[.fullScreen]?.show(
			isFull ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
			name: isFull ? "전체 화면 끝내기" : "전체 화면")
		buttons[.action]?.show(
			"", name: screen == .denied ? "시스템 설정 열기" : "음악 앱 열기", text: action, fill: NSColor(cgColor: matcha.cgColor))
		buttons[.cover]?.radius = layout.coverRadius
		buttons[.cover]?.show("", name: "무대로 돌아가기")

		for (control, button) in buttons {
			guard let frame = frames[control] else {
				button.isHidden = true
				continue
			}
			if move > 0, !button.isHidden {
				NSAnimationContext.runAnimationGroup { context in
					context.duration = move
					context.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.15, 1)
					button.animator().frame = frame
				}
			} else {
				button.frame = frame
			}
			button.isHidden = false
		}
	}

	// MARK: - dimming and resting

	/// Pause takes the stage to 60 %, and rest takes away everything but the cover and the words.
	private func dim() {
		let level: CGFloat = model.state.isDimmed ? 0.6 : 1
		art.alphaValue = level
		dust.alphaValue = level
		// behind the clock the words are the wallpaper
		lyrics.alphaValue = screen == .clock ? 0.8 * level : level
		let gone = isResting && screen?.isStage == true
		title.alphaValue = gone ? 0 : level
		artist.alphaValue = gone ? 0 : level
		for button in buttons.values { button.alphaValue = gone ? 0 : 1 }
		let chrome: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
		for type in chrome { window?.standardWindowButton(type)?.alphaValue = gone ? 0 : 1 }
	}

	/// The mouse or a key: everything is back at once, and rests again after a while.
	func wake() {
		rest?.invalidate()
		if isResting {
			isResting = false
			dim()
		}
		// the default run loop mode: an open playlist menu holds the rest off
		rest = Timer.scheduledTimer(withTimeInterval: Self.patience, repeats: false) { [weak self] _ in
			MainActor.assumeIsolated { self?.settle() }
		}
	}

	private func hideControls() {
		rest?.invalidate()
		isResting = true
		if window?.isKeyWindow == true { NSCursor.setHiddenUntilMouseMoves(true) }
	}

	func settle(lettingGo: Bool = false) {
		guard screen?.isStage == true else { return }
		// a button that has the keyboard stays visible, but not for hours after the last key
		if window?.firstResponder is StageButton {
			guard lettingGo else {
				rest = Timer.scheduledTimer(withTimeInterval: 60, repeats: false) { [weak self] _ in
					MainActor.assumeIsolated { self?.settle(lettingGo: !NSWorkspace.shared.isVoiceOverEnabled) }
				}
				return
			}
			window?.makeFirstResponder(nil)
		}
		isResting = true
		NSAnimationContext.runAnimationGroup { context in
			context.duration = 0.6
			context.allowsImplicitAnimation = true
			dim()
		}
		if window?.isKeyWindow == true { NSCursor.setHiddenUntilMouseMoves(true) }
	}

	override func mouseMoved(with event: NSEvent) { wake() }

	// a click on the stage lets go of a button the keyboard was on, so the stage can rest
	override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(nil) }

	/// Tab and Shift-Tab go through the buttons in the order of `Control`. AppKit would do it only with
	/// the system's keyboard navigation turned on.
	func focusButton(backwards: Bool) {
		let order = Control.allCases.compactMap { buttons[$0] }.filter { !$0.isHidden }
		guard let next = order.tabStop(after: window?.firstResponder, backwards: backwards) else { return }
		window?.makeFirstResponder(next)
	}

	override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		wake()
	}

	// MARK: - actions

	@objc private func pressed(_ button: StageButton) {
		switch button.control {
		case .cover: model.enter()
		case .back: model.send(.seek(by: -15))
		case .previous: model.send(.previous)
		case .play: model.send(.playPause)
		case .next: model.send(.next)
		case .forward: model.send(.seek(by: 15))
		case .playlists: showPlaylists()
		case .light: light.isOn.toggle()
		case .style: showPanel(.words)
		case .settings: showPanel(nil)
		case .clock: model.toggleClock()
		case .fullScreen: window?.toggleFullScreen(nil)
		case .action:
			if screen == .denied { openSettings() } else { model.send(.open) }
		}
	}

	/// Moves the words a tenth of a second, for this song or for everything on this output device, and says so.
	func nudge(by tenths: Int, onDevice: Bool) {
		guard screen?.isStage == true else { return }
		let looks = light.looks
		let track = model.state.playback?.track
		guard let key = onDevice ? looks.output?.id : track?.key else { return }
		var moved = 0
		looks.change { moved = $0.nudge(onDevice ? \.outputOffsets : \.songOffsets, key, by: tenths) }
		let seconds = Double(abs(moved)) / 10
		// whole sentences, which another language can order as it likes
		let text: LocalizedStringResource =
			switch (moved.signum(), onDevice) {
			case (1, false): "가사 \(seconds, specifier: "%.1f")초 빠르게"
			case (1, true): "모든 곡 가사 \(seconds, specifier: "%.1f")초 빠르게"
			case (-1, false): "가사 \(seconds, specifier: "%.1f")초 늦게"
			case (-1, true): "모든 곡 가사 \(seconds, specifier: "%.1f")초 늦게"
			case (_, false): "가사 시간 원래대로"
			case (_, true): "모든 곡 가사 시간 원래대로"
			}
		say(String(localized: text))
	}

	/// A short note over the foot of the stage, gone after a moment.
	private func say(_ text: String) {
		hint.stringValue = text
		hint.sizeToFit()
		hint.frame = CGRect(x: bounds.midX - 160, y: bounds.height * 0.9 - hint.frame.height, width: 320, height: hint.frame.height)
		if let words = lyrics.view?.area, !lyrics.isHidden {
			hint.frame.origin.x = words.midX * bounds.height - 160
		}
		hint.alphaValue = 1
		NSAccessibility.post(
			element: hint, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
		let fade = CAKeyframeAnimation(keyPath: "opacity")
		fade.values = [1, 1, 0]
		fade.keyTimes = [0, 0.8, 1]
		fade.duration = 2
		fade.fillMode = .forwards
		fade.isRemovedOnCompletion = false
		hint.layer?.add(fade, forKey: "fade")
	}

	/// Space: whatever the play button would do, when there is a Music to tell.
	func playOrPause() {
		switch model.state.playback {
		case .stopped, .paused, .playing: model.send(.playPause)
		case nil, .closed, .denied: break
		}
	}

	private func showPlaylists() {
		let player = model.player
		Task { [weak self] in
			let lists = try? await player.playlists()
			// a menu holds the run loop, and must not hold the main queue with it
			RunLoop.main.perform {
				MainActor.assumeIsolated {
					guard let self, let button = self.buttons[.playlists] else { return }
					self.playlistMenu(lists).popUp(positioning: nil, at: NSPoint(x: 0, y: -8), in: button)
				}
			}
		}
	}

	/// nil is a list that could not be read.
	func playlistMenu(_ lists: [Playlist]?) -> NSMenu {
		let menu = NSMenu(title: String(localized: "플레이리스트"))
		for list in lists ?? [] {
			let item = menu.addItem(withTitle: list.name, action: #selector(picked), keyEquivalent: "")
			item.target = self
			item.representedObject = list.id
			item.badge = NSMenuItemBadge(string: String(localized: "\(list.count)곡"))
		}
		if menu.items.isEmpty {
			menu.addItem(
				withTitle: lists == nil ? String(localized: "플레이리스트를 불러오지 못했습니다") : String(localized: "플레이리스트가 없습니다"),
				action: nil, keyEquivalent: "")
		}
		return menu
	}

	@objc private func picked(_ item: NSMenuItem) {
		guard let id = item.representedObject as? String else { return }
		model.play(playlist: id)
	}
}

extension Array where Element: NSView {
	/// Where Tab goes from `current`, round the ends; nil when there is nowhere to go.
	@MainActor func tabStop(after current: NSResponder?, backwards: Bool) -> Element? {
		guard let now = firstIndex(where: { $0 === current }) else { return backwards ? last : first }
		return self[(now + (backwards ? -1 : 1) + count) % count]
	}
}
