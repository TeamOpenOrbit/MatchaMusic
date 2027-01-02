import AppKit
import MatchaCore
import ServiceManagement

enum LookSection: CaseIterable {
	case light, words, screens, general

	var title: String {
		switch self {
		case .light: String(localized: "빛")
		case .words: String(localized: "가사")
		case .screens: String(localized: "화면")
		case .general: String(localized: "일반")
		}
	}
}

/// What the panel reads from the Mac and changes outside the look.
struct PanelSystem {
	struct Display: Equatable {
		let id, name: String
		let hasNotch: Bool
	}

	var displays: @MainActor () -> [Display]
	var opensAtLogin: @MainActor () -> Bool
	var setOpensAtLogin: @MainActor (Bool) throws -> Void
	var reducesMotion: @MainActor () -> Bool
	/// Asks before everything goes back, and calls `go` for a yes.
	var confirmReset: @MainActor (NSWindow?, @escaping @MainActor () -> Void) -> Void

	static let live = PanelSystem(
		displays: { NSScreen.screens.map { Display(id: $0.id, name: $0.localizedName, hasNotch: $0.safeAreaInsets.top > 0) } },
		opensAtLogin: { SMAppService.mainApp.status == .enabled },
		setOpensAtLogin: { on in
			if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
		},
		reducesMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
		confirmReset: { window, go in
			let alert = NSAlert()
			alert.messageText = String(localized: "모든 설정을 처음으로 되돌릴까요?")
			alert.informativeText = String(localized: "고른 색과 모양, 곡마다 맞춘 가사 시간이 모두 지워집니다.")
			alert.addButton(withTitle: String(localized: "처음으로")).hasDestructiveAction = true
			alert.addButton(withTitle: String(localized: "취소"))
			guard let window else { return }
			alert.beginSheetModal(for: window) { if $0 == .alertFirstButtonReturn { go() } }
		})
}

/// The one place for the settings. It floats beside the stage, and every control changes it at once.
final class LookPanel: NSPanel {
	static let size = NSSize(width: 360, height: 640)
	let content: LookPanelView

	init(looks: LookStore, model: StageModel, updates: UpdateCheck? = nil, light: EdgeLight? = nil, system: PanelSystem = .live) {
		content = LookPanelView(looks: looks, model: model, updates: updates, light: light, system: system)
		super.init(
			contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.titled, .closable, .utilityWindow], backing: .buffered,
			defer: false)
		title = String(localized: "설정")
		appearance = NSAppearance(named: .darkAqua)
		isReleasedWhenClosed = false
		hidesOnDeactivate = false
		collectionBehavior = [.fullScreenAuxiliary]
		contentView = content
	}

	override var canBecomeKey: Bool { true }

	// Tab and the keys that work a control are handled here: AppKit does it only with the system's
	// keyboard navigation turned on
	override func sendEvent(_ event: NSEvent) {
		if event.type == .leftMouseDown { _ = makeFirstResponder(nil) }
		if event.type == .keyDown, event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
			switch event.keyCode {
			case 48: return content.focus(backwards: event.modifierFlags.contains(.shift))
			case 49, 36: if content.press(firstResponder) { return }
			case 123, 125: if content.step(firstResponder, by: -1) { return }
			case 124, 126: if content.step(firstResponder, by: 1) { return }
			case 53: return close()
			default: break
			}
		}
		super.sendEvent(event)
	}

	override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
		let made = super.makeFirstResponder(responder)
		content.ring(firstResponder as? NSControl)
		return made
	}

	override func cancelOperation(_ sender: Any?) { close() }

	override func performKeyEquivalent(with event: NSEvent) -> Bool {
		if super.performKeyEquivalent(with: event) { return true }
		guard event.modifierFlags.contains(.command), event.keyCode == 13 else { return false }
		close()
		return true
	}

	override func close() {
		_ = makeFirstResponder(nil)
		content.closeColors()
		// a child window left in place comes back with its parent
		parent?.removeChildWindow(self)
		orderOut(nil)
	}
}

/// The rows of the panel.
@MainActor final class LookPanelView: NSView {
	private static let width = LookPanel.size.width - 32
	private static let nameWidth: CGFloat = 84

	private let looks: LookStore
	private let model: StageModel
	private let updates: UpdateCheck?
	/// For what it may hear.
	private let light: EdgeLight?
	private let system: PanelSystem

	let sections = NSSegmentedControl(
		labels: LookSection.allCases.map(\.title), trackingMode: .selectOne, target: nil, action: nil)
	let scroll = NSScrollView()
	private(set) var pages: [LookSection: NSStackView] = [:]
	private(set) var reset = NSButton()
	private(set) var cards: [CardButton] = []
	private let focusRing = FocusRing()
	private var actions: [ObjectIdentifier: () -> Void] = [:]
	private var refreshers: [() -> Void] = []
	private var builtFor: [PanelSystem.Display] = []

	var section = LookSection.words {
		didSet { showSection() }
	}

	init(looks: LookStore, model: StageModel, updates: UpdateCheck?, light: EdgeLight?, system: PanelSystem) {
		self.looks = looks
		self.model = model
		self.updates = updates
		self.light = light
		self.system = system
		super.init(frame: NSRect(origin: .zero, size: LookPanel.size))
		build()
		NotificationCenter.default.addObserver(
			self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
		NSWorkspace.shared.notificationCenter.addObserver(
			self, selector: #selector(optionsChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
			object: nil)
		keepShowing { [weak self] in self?.refresh() }
	}

	@available(*, unavailable) required init?(coder: NSCoder) { nil }

	func refresh() {
		for refresher in refreshers { refresher() }
		// rows come and go
		fitPage()
	}

	@objc private func screensChanged(_ notification: Notification) {
		if system.displays() != builtFor { rebuild() }
	}

	// the cards are made moving or still
	@objc private func optionsChanged(_ notification: Notification) { rebuild() }

	private func rebuild() {
		build()
		refresh()
	}

	// MARK: - what the song gives when nothing is chosen

	private var track: Track? { model.state.playback?.track }

	private var album: [SIMD3<Float>] {
		model.cover?.colors ?? titleColors(track?.title ?? "MatchaMusic")
	}

	private var kind: LyricStyleKind { LyricStyleKind(looks.look) }

	private var automatic: LyricColors { kind.colors(album) }

	private var roundness: Double {
		guard case .words(let words) = model.lyrics else { return 0 }
		return roundnessOf(words, genre: track?.genre ?? "")
	}

	// MARK: - building

	private func build() {
		subviews.forEach { $0.removeFromSuperview() }
		NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: nil)
		(pages, cards, actions, refreshers) = ([:], [], [:], [])
		builtFor = system.displays()

		wire(sections) { [unowned self] in section = LookSection.allCases[sections.selectedSegment] }
		sections.segmentDistribution = .fillEqually
		name(sections, "설정 묶음")

		let document = Flipped()
		for part in LookSection.allCases {
			let page = column(spacing: 10)
			page.translatesAutoresizingMaskIntoConstraints = false
			pages[part] = page
			document.addSubview(page)
			NSLayoutConstraint.activate([
				page.topAnchor.constraint(equalTo: document.topAnchor, constant: 4),
				page.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: 16),
				page.widthAnchor.constraint(equalToConstant: Self.width),
			])
		}
		fillLight(pages[.light]!)
		fillWords(pages[.words]!)
		fillScreens(pages[.screens]!)
		fillGeneral(pages[.general]!)

		scroll.documentView = document
		scroll.drawsBackground = false
		scroll.hasVerticalScroller = true
		scroll.autohidesScrollers = true
		scroll.scrollerStyle = .overlay
		scroll.contentView.postsBoundsChangedNotifications = true
		NotificationCenter.default.addObserver(
			self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)

		reset = NSButton(title: String(localized: "모두 처음으로"), target: nil, action: nil)
		wire(reset) { [unowned self] in
			system.confirmReset(window) { [weak self] in self?.resetAll() }
		}
		name(reset, "모두 처음으로")
		refreshers.append { [unowned self] in reset.isEnabled = looks.look != Look() || system.opensAtLogin() || light?.mayListen == true }

		for view in [sections, scroll, reset] {
			view.translatesAutoresizingMaskIntoConstraints = false
			addSubview(view)
		}
		NSLayoutConstraint.activate([
			sections.topAnchor.constraint(equalTo: topAnchor, constant: 10),
			sections.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
			sections.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
			scroll.topAnchor.constraint(equalTo: sections.bottomAnchor, constant: 8),
			scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
			scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
			scroll.bottomAnchor.constraint(equalTo: reset.topAnchor, constant: -8),
			reset.centerXAnchor.constraint(equalTo: centerXAnchor),
			reset.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
		])
		showSection()
	}

	private func showSection() {
		sections.selectedSegment = LookSection.allCases.firstIndex(of: section)!
		for (part, page) in pages { page.isHidden = part != section }
		layoutSubtreeIfNeeded()
		if let document = scroll.documentView {
			document.scroll(.zero)
		}
		fitPage()
	}

	private func fitPage() {
		guard let page = pages[section], let document = scroll.documentView else { return }
		let height = page.fittingSize.height + 16
		if document.frame.height != height { document.setFrameSize(NSSize(width: LookPanel.size.width, height: height)) }
		scrolled(nil)
	}

	/// A card that has scrolled out of the panel draws nothing.
	@objc private func scrolled(_ notification: Notification?) {
		layoutSubtreeIfNeeded()
		for card in cards {
			let seen = card.convert(card.bounds, to: scroll.contentView).intersects(scroll.contentView.bounds)
			if card.preview.isHidden == seen { card.preview.isHidden = !seen }
		}
	}

	private func resetAll() {
		if system.opensAtLogin() { try? system.setOpensAtLogin(false) }
		light?.stopListening()
		looks.change { $0 = Look() }
		refresh()
	}

	private func fillLight(_ page: NSStackView) {
		add(page, toggle("테두리 빛", \.light) { true })
		add(page, segments("움직임", \.motion, [("음악에 맞춤", .music), ("천천히", .slow), ("멈춤", .still)], automatic: .music))
		let stillNote = note("‘동작 줄이기’가 켜져 있어 빛은 움직이지 않습니다.")
		add(page, stillNote)
		refreshers.append { [unowned self] in stillNote.isHidden = !system.reducesMotion() }
		if let light, light.ear?.needsAsking == true { fillListening(page, light) }
		add(page, slider("굵기", \.thickness, Look.thicknesses) { 1 })
		add(page, slider("번짐", \.glow, Look.glows) { 1 })
		add(page, slider("밝기", \.brightness, Look.brightnesses) { 1 })
		add(page, popUp(
			"색", \.lightColors,
			[
				(String(localized: "앨범 색 띠"), .band), (String(localized: "앨범 두 색"), .two),
				(String(localized: "직접 고르기"), .custom),
			], automatic: .band))
		let first = color("첫째 색", \.color1) { [unowned self] in album[0] }
		let second = color("둘째 색", \.color2) { .zero }
		let dark = note("둘째 색이 검정이면 첫째 색 띠만 돕니다.")
		for view in [first, second, dark] { add(page, view) }
		refreshers.append { [unowned self] in
			for view in [first, second, dark] { view.isHidden = looks.look.lightColors != .custom }
		}
		let hasNotch = builtFor.contains { $0.hasNotch }
		add(page, toggle("노치 맞춤", \.notch) { hasNotch })
		if !hasNotch { add(page, note("노치가 있는 화면이 없어 달라지지 않습니다.")) }
		add(page, segments("프레임", \.frameRate, [("초당 30", 30), ("초당 60", 60)], automatic: 30))
		add(page, note("60은 더 부드럽고, 30은 CPU를 덜 씁니다."))
	}

	/// The way to the permission the beat needs, and what to do when nothing comes through.
	private func fillListening(_ page: NSStackView, _ light: EdgeLight) {
		let why = note("박자에 맞추려면 음악 앱의 소리를 들어야 합니다. 아래 버튼을 누르면 노래가 나올 때 macOS가 허용을 묻고, 그전에는 일정한 속도로 돕니다.")
		let ask = NSButton(title: String(localized: "음악 듣기 시작"), target: nil, action: nil)
		wire(ask) { light.startListening() }
		name(ask, "음악 듣기 시작")
		let deaf = note(
			"음악 앱의 소리가 들어오지 않아 일정한 속도로 돕니다. 허용하지 않았다면 시스템 설정 > 개인정보 보호 및 보안 > 화면 및 시스템 오디오 녹음의 ‘시스템 오디오 녹음만’에서 MatchaMusic을 켜 주세요."
		)
		for view in [why, ask, deaf] { add(page, view) }
		refreshers.append { [unowned self] in
			let follows = (looks.look.motion ?? .music) == .music && !system.reducesMotion()
			(why.isHidden, ask.isHidden) = (!follows || light.mayListen, !follows || light.mayListen)
			deaf.isHidden = !follows || !light.mayListen || !light.hearsNothing
		}
	}

	private func fillWords(_ page: NSStackView) {
		add(page, header("스타일", \.style))
		let still = system.reducesMotion()
		let styleSize = NSSize(width: (Self.width - 2 * 8) / 3, height: 96)
		let styleCards = LyricStyleKind.allCases.map { kind in
			let aspect = styleSize.width / (styleSize.height - 18)
			let card = CardButton(
				kind.card.name, song: CardButton.styleSong, kind: kind,
				area: CGRect(x: 0.04 * aspect, y: 0.04, width: 0.92 * aspect, height: 0.92), size: styleSize, still: still)
			wire(card) { [unowned self] in looks.change { $0.style = kind == .stack ? nil : kind.rawValue } }
			refreshers.append { [unowned self] in
				var look = looks.look
				look.size = kind.card.zoom
				card.isChosen = self.kind == kind
				card.show(colors: album, look: look)
			}
			return card
		}
		cards += styleCards
		add(page, grid(styleCards, columns: 3, spacing: 8))

		add(page, popUp(
			"글꼴", \.face,
			[
				("SF Pro", .system), ("SF Rounded", .rounded), ("New York", .serif), ("Helvetica Neue", .helvetica),
				("Avenir Next", .avenir), ("Futura", .futura), ("Didot", .didot),
			], automatic: .system))
		add(page, slider("크기", \.size, Look.sizes) { 1 })
		let fewer = note("100%보다 크면 가사 자리가 오른쪽으로 넓어지고, 스택은 세 줄까지만 쌓습니다.")
		add(page, fewer)
		refreshers.append { [unowned self] in fewer.isHidden = kind != .stack }

		add(page, header("글자색"))
		add(page, color("지금 단어", \.now) { [unowned self] in automatic.current })
		add(page, slider("불투명도", \.nowOpacity, Look.letterOpacities, spoken: "지금 단어 불투명도") { 1 })
		add(page, color("지난 단어", \.past) { [unowned self] in automatic.past })
		add(page, slider("불투명도", \.pastOpacity, Look.letterOpacities, spoken: "지난 단어 불투명도") { 1 })
		let adjusted = note()
		add(page, adjusted)
		refreshers.append { [unowned self] in
			let chosen = kind.chosen(album, looks.look)
			var lines: [String] = []
			if chosen.adjusted.contains(.onBox) {
				lines.append(
					chosen.colors.onBox == .zero
						? String(localized: "상자 위에서 읽히도록 지금 단어를 검정으로 바꿔 씁니다.")
						: String(localized: "상자 위에서 읽히도록 지금 단어를 흰색으로 바꿔 씁니다."))
			}
			if chosen.adjusted.contains(.current) { lines.append(String(localized: "검은 배경에서 읽히도록 지금 단어 색을 밝게 고쳤습니다.")) }
			if chosen.adjusted.contains(.past) { lines.append(String(localized: "검은 배경에서 읽히도록 지난 단어 색을 밝게 고쳤습니다.")) }
			adjusted.stringValue = lines.joined(separator: "\n")
			adjusted.isHidden = lines.isEmpty
		}

		let boxStart = page.arrangedSubviews.count
		add(page, header("상자"))
		add(page, toggle("상자", \.box) { [unowned self] in automatic.box != nil })
		let shapeSize = NSSize(width: (Self.width - 4 * 6) / 5, height: 58)
		let shapeCards = BoxShape.allCases.map { shape in
			let aspect = shapeSize.width / (shapeSize.height - 18)
			// one word gets a quarter of a stack's height: a tall area lets the card's width size it
			let card = CardButton(
				shape.name, song: CardButton.shapeSong, kind: .stack,
				area: CGRect(x: 0.14 * aspect, y: -1, width: 0.72 * aspect, height: 3), size: shapeSize, still: still)
			wire(card) { [unowned self] in looks.change { $0.shape = shape } }
			refreshers.append { [unowned self] in
				var look = looks.look
				(look.shape, look.box, look.size, look.icons) = (shape, true, nil, nil)
				card.isChosen = (looks.look.shape ?? .plain) == shape
				card.show(colors: album, look: look)
			}
			return card
		}
		cards += shapeCards
		add(page, header("모양", \.shape))
		add(page, grid(shapeCards, columns: 5, spacing: 6))
		add(page, color("상자 색", \.boxColor) { [unowned self] in automatic.box ?? automatic.icon })
		add(page, slider("불투명도", \.boxOpacity, Look.boxOpacities, spoken: "상자 불투명도") { 1 })
		let corner = slider("모서리", \.roundness, Look.roundnesses, spoken: "모서리 곡률") { [unowned self] in roundness }
		add(page, corner)
		let cut = note("이 모양은 모서리가 정해져 있습니다.")
		add(page, cut)
		refreshers.append { [unowned self] in
			let uses = (looks.look.shape ?? .plain).usesRoundness
			cut.isHidden = uses
			for case let control as NSSlider in corner.subviews { control.isEnabled = uses }
		}
		// after the rows' own refreshers, which may show one of them
		let boxRows = page.arrangedSubviews[boxStart...]
		refreshers.append { [unowned self] in
			for row in boxRows where row !== cut || !kind.hasBox { row.isHidden = !kind.hasBox }
		}

		add(page, header("아이콘"))
		add(page, segments("아이콘", \.icons, [("켬", .on), ("끔", .off), ("뒤에 크게", .behind)], automatic: .on))

		add(page, header("시간 맞추기"))
		add(page, offset("이 곡", spoken: "이 곡 가사 시간", \.songOffsets) { [unowned self] in track?.key })
		add(page, offset("출력 장치", spoken: "출력 장치 가사 시간", \.outputOffsets) { [unowned self] in looks.output?.id })
		let device = note()
		add(page, device)
		refreshers.append { [unowned self] in
			device.stringValue = looks.output.map { String(localized: "지금 출력: \($0.name)") } ?? String(localized: "출력 장치를 찾지 못했습니다.")
		}
		add(page, note("무대에서 ← → 키로도 0.1초씩 맞춥니다. Shift를 함께 누르면 출력 장치에 맞춥니다."))
	}

	private func fillScreens(_ page: NSStackView) {
		add(page, header("빛을 띄울 화면", \.lightScreens))
		add(page, screens({ "\($0)에 빛 띄우기" }, \.lightScreens) { [unowned self] in builtFor.map(\.id) })
		add(page, note("자동은 모든 화면입니다."))
		add(page, header("가사를 띄울 화면", \.lyricScreens))
		// the automatic one is wherever the stage is, which starts on the main display
		add(page, screens({ "\($0)에 가사 띄우기" }, \.lyricScreens) { [unowned self] in
			(window?.parent?.screen?.id ?? builtFor.first?.id).map { [$0] } ?? []
		})
		add(page, note("자동은 무대가 있는 화면입니다. 다른 화면을 함께 고르면 그 화면에는 가사만 띄웁니다. 무대의 화면을 빼면 무대에는 앨범 아트만 남습니다."))
	}

	private func fillGeneral(_ page: NSStackView) {
		add(page, toggle("화면 켜 두기", \.keepAwake) { true })
		add(page, note("음악이 재생되는 동안과 시계 장면이 보이는 동안 화면이 꺼지지 않습니다."))

		let login = NSSwitch()
		login.controlSize = .small
		let failed = note("로그인 항목을 바꾸지 못했습니다. 응용 프로그램 폴더에 있는 앱에서 켜 주세요.")
		failed.isHidden = true
		let set = { [unowned self] (on: Bool) in
			do {
				try system.setOpensAtLogin(on)
				failed.isHidden = true
			} catch {
				NSLog("Login item: %@", String(describing: error))
				failed.isHidden = false
			}
			refresh()
		}
		wire(login) { set(login.state == .on) }
		name(login, "로그인할 때 열기")
		let back = automaticButton("로그인할 때 열기") { set(false) }
		refreshers.append { [unowned self] in
			let on = system.opensAtLogin()
			login.state = on ? .on : .off
			back.isEnabled = on
		}
		add(page, line("로그인 때 열기", login, back))
		add(page, failed)

		guard let updates else { return }
		add(page, header("업데이트"))
		add(page, toggle("자동 확인", \.checksUpdates, spoken: "업데이트 자동 확인") { true })
		let now = NSButton(title: String(localized: "지금 확인"), target: nil, action: nil)
		wire(now) { Task { await updates.check(asked: true) } }
		name(now, "업데이트 지금 확인")
		add(page, now)
		let found = note()
		add(page, found)
		refreshers.append {
			found.stringValue = updates.note ?? ""
			found.isHidden = found.stringValue.isEmpty
		}
	}

	// MARK: - rows

	private func column(spacing: CGFloat) -> NSStackView {
		let stack = NSStackView()
		stack.orientation = .vertical
		stack.alignment = .leading
		stack.spacing = spacing
		return stack
	}

	private func add(_ page: NSStackView, _ view: NSView) { page.addArrangedSubview(view) }

	private func wire(_ control: NSControl, _ action: @escaping () -> Void) {
		actions[ObjectIdentifier(control)] = action
		control.target = self
		control.action = #selector(fired)
	}

	@objc private func fired(_ control: NSControl) {
		actions[ObjectIdentifier(control)]?()
		refresh()
	}

	/// What VoiceOver reads; some controls answer through their cell.
	private func name(_ control: NSControl, _ text: LocalizedStringResource) {
		let text = String(localized: text)
		control.setAccessibilityLabel(text)
		control.cell?.setAccessibilityLabel(text)
	}

	private func automaticButton(_ setting: LocalizedStringResource, _ action: @escaping () -> Void) -> NSButton {
		let button = NSButton(title: String(localized: "자동"), target: nil, action: nil)
		button.controlSize = .small
		button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
		wire(button, action)
		name(button, "\(String(localized: setting)) 자동으로")
		button.widthAnchor.constraint(equalToConstant: 48).isActive = true
		return button
	}

	/// The button that hands one setting back to the song.
	private func automaticButton<T>(_ setting: LocalizedStringResource, _ path: WritableKeyPath<Look, T?>) -> NSButton {
		let button = automaticButton(setting) { [unowned self] in looks.change { $0[keyPath: path] = nil } }
		refreshers.append { [unowned self] in button.isEnabled = looks.look[keyPath: path] != nil }
		return button
	}

	private func line(_ title: LocalizedStringResource, _ control: NSView, _ back: NSView) -> NSStackView {
		let label = NSTextField(labelWithString: String(localized: title))
		label.widthAnchor.constraint(equalToConstant: Self.nameWidth).isActive = true
		let gap = NSView()
		gap.setContentHuggingPriority(.init(1), for: .horizontal)
		let stretches = control is NSSlider || control is NSSegmentedControl || control is NSPopUpButton
		let row = NSStackView(views: stretches ? [label, control, back] : [label, control, gap, back])
		row.spacing = 8
		row.widthAnchor.constraint(equalToConstant: Self.width).isActive = true
		control.setContentHuggingPriority(.init(100), for: .horizontal)
		return row
	}

	private func header(_ title: LocalizedStringResource) -> NSTextField {
		let label = NSTextField(labelWithString: String(localized: title))
		label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
		label.setAccessibilityRole(.staticText)
		return label
	}

	private func header<T>(_ title: LocalizedStringResource, _ path: WritableKeyPath<Look, T?>) -> NSStackView {
		let gap = NSView()
		gap.setContentHuggingPriority(.init(1), for: .horizontal)
		let row = NSStackView(views: [header(title), gap, automaticButton(title, path)])
		row.widthAnchor.constraint(equalToConstant: Self.width).isActive = true
		return row
	}

	/// Empty when the text comes later.
	private func note(_ text: LocalizedStringResource? = nil) -> NSTextField {
		let label = NSTextField(wrappingLabelWithString: text.map { String(localized: $0) } ?? "")
		label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
		label.textColor = .secondaryLabelColor
		label.isSelectable = false
		label.lineBreakStrategy = .hangulWordPriority
		label.preferredMaxLayoutWidth = Self.width
		label.widthAnchor.constraint(equalToConstant: Self.width).isActive = true
		return label
	}

	private func toggle(
		_ title: LocalizedStringResource, _ path: WritableKeyPath<Look, Bool?>, spoken: LocalizedStringResource? = nil,
		automatic: @escaping () -> Bool
	) -> NSStackView {
		let control = NSSwitch()
		control.controlSize = .small
		wire(control) { [unowned self] in looks.change { $0[keyPath: path] = control.state == .on } }
		name(control, spoken ?? title)
		refreshers.append { [unowned self] in control.state = looks.look[keyPath: path] ?? automatic() ? .on : .off }
		return line(title, control, automaticButton(spoken ?? title, path))
	}

	private func slider(
		_ title: LocalizedStringResource, _ path: WritableKeyPath<Look, Double?>, _ range: ClosedRange<Double>,
		spoken: LocalizedStringResource? = nil,
		automatic: @escaping () -> Double
	) -> NSStackView {
		let control = NSSlider(value: 1, minValue: range.lowerBound, maxValue: range.upperBound, target: nil, action: nil)
		let value = NSTextField(labelWithString: "")
		value.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
		value.alignment = .right
		value.widthAnchor.constraint(equalToConstant: 38).isActive = true
		value.cell?.setAccessibilityElement(false)
		wire(control) { [unowned self] in
			// steps of 5 %
			looks.change { $0[keyPath: path] = (control.doubleValue * 20).rounded() / 20 }
		}
		name(control, spoken ?? title)
		refreshers.append { [unowned self] in
			control.doubleValue = looks.look[keyPath: path] ?? automatic()
			value.stringValue = "\(Int((control.doubleValue * 100).rounded()))%"
			control.setAccessibilityValueDescription(value.stringValue)
		}
		let back = automaticButton(spoken ?? title, path)
		let row = line(title, control, back)
		row.insertArrangedSubview(value, at: 2)
		return row
	}

	private func segments<T: Equatable>(
		_ title: LocalizedStringResource, _ path: WritableKeyPath<Look, T?>, _ options: [(LocalizedStringResource, T)],
		automatic: T
	) -> NSStackView {
		let control = NSSegmentedControl(labels: options.map { String(localized: $0.0) }, trackingMode: .selectOne, target: nil, action: nil)
		control.segmentDistribution = .fillEqually
		wire(control) { [unowned self] in looks.change { $0[keyPath: path] = options[control.selectedSegment].1 } }
		name(control, title)
		refreshers.append { [unowned self] in
			control.selectedSegment = options.firstIndex { $0.1 == looks.look[keyPath: path] ?? automatic } ?? 0
		}
		return line(title, control, automaticButton(title, path))
	}

	private func popUp<T: Equatable>(
		_ title: LocalizedStringResource, _ path: WritableKeyPath<Look, T?>, _ options: [(String, T)], automatic: T
	) -> NSStackView {
		let control = NSPopUpButton()
		control.addItems(withTitles: options.map(\.0))
		wire(control) { [unowned self] in looks.change { $0[keyPath: path] = options[control.indexOfSelectedItem].1 } }
		name(control, title)
		refreshers.append { [unowned self] in
			control.selectItem(at: options.firstIndex { $0.1 == looks.look[keyPath: path] ?? automatic } ?? 0)
		}
		return line(title, control, automaticButton(title, path))
	}

	private func color(_ title: LocalizedStringResource, _ path: WritableKeyPath<Look, RGB?>, automatic: @escaping () -> SIMD3<Float>) -> NSStackView {
		let well = NSColorWell()
		well.supportsAlpha = false
		well.widthAnchor.constraint(equalToConstant: 44).isActive = true
		well.heightAnchor.constraint(equalToConstant: 24).isActive = true
		wire(well) { [unowned self] in
			guard let color = well.color.usingColorSpace(.sRGB) else { return }
			let rgb = SIMD3(Float(color.redComponent), Float(color.greenComponent), Float(color.blueComponent))
			looks.change { $0[keyPath: path] = RGB(rgb) }
		}
		name(well, title)
		refreshers.append { [unowned self] in
			let value = looks.look[keyPath: path]?.simd ?? automatic()
			let shown = NSColor(cgColor: value.cgColor)!
			// setting a well that is being picked from moves the picker under the hand
			let current = well.color.usingColorSpace(.sRGB)
			let same = current.map { RGB(SIMD3(Float($0.redComponent), Float($0.greenComponent), Float($0.blueComponent))) == RGB(value) }
			if same != true { well.color = shown }
		}
		return line(title, well, automaticButton(title, path))
	}

	private func offset(
		_ title: LocalizedStringResource, spoken: LocalizedStringResource, _ path: WritableKeyPath<Look, [String: Int]>,
		key: @escaping () -> String?
	) -> NSStackView {
		let stepper = NSStepper()
		stepper.minValue = Double(Look.offsets.lowerBound)
		stepper.maxValue = Double(Look.offsets.upperBound)
		stepper.valueWraps = false
		let value = NSTextField(labelWithString: "")
		value.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
		value.widthAnchor.constraint(equalToConstant: 64).isActive = true
		wire(stepper) { [unowned self] in
			guard let key = key() else { return }
			looks.change { $0[keyPath: path][key] = stepper.integerValue }
		}
		name(stepper, spoken)
		let back = automaticButton(spoken) { [unowned self] in
			guard let key = key() else { return }
			looks.change { $0[keyPath: path][key] = nil }
		}
		refreshers.append { [unowned self] in
			let tenths = key().flatMap { looks.look[keyPath: path][$0] } ?? 0
			stepper.integerValue = tenths
			stepper.isEnabled = key() != nil
			back.isEnabled = tenths != 0
			value.stringValue =
				tenths == 0 ? String(localized: "0초") : String(localized: "\(Double(tenths) / 10, specifier: "%+.1f")초")
			stepper.setAccessibilityValueDescription(value.stringValue)
		}
		let both = NSStackView(views: [value, stepper])
		return line(title, both, back)
	}

	/// A box for every display; the last one stays ticked.
	private func screens(
		_ spoken: @escaping (String) -> LocalizedStringResource, _ path: WritableKeyPath<Look, [String]?>,
		automatic: @escaping () -> [String]
	) -> NSStackView {
		let list = column(spacing: 6)
		for display in builtFor {
			let box = NSButton(checkboxWithTitle: display.name, target: nil, action: nil)
			wire(box) { [unowned self] in
				let ids = builtFor.map(\.id)
				var chosen = Set(chosenScreens(looks.look[keyPath: path], of: ids, automatic: automatic()))
				if box.state == .on { chosen.insert(display.id) } else { chosen.remove(display.id) }
				// the choice of a display that is away now stands for when it is back
				let away = (looks.look[keyPath: path] ?? []).filter { !ids.contains($0) }
				if !chosen.isEmpty { looks.change { $0[keyPath: path] = ids.filter(chosen.contains) + away } }
			}
			name(box, spoken(display.name))
			refreshers.append { [unowned self] in
				let chosen = chosenScreens(looks.look[keyPath: path], of: builtFor.map(\.id), automatic: automatic())
				box.state = chosen.contains(display.id) ? .on : .off
			}
			list.addArrangedSubview(box)
		}
		return list
	}

	private func grid(_ cards: [CardButton], columns: Int, spacing: CGFloat) -> NSStackView {
		let rows = column(spacing: spacing)
		for start in stride(from: 0, to: cards.count, by: columns) {
			let row = NSStackView(views: Array(cards[start..<min(start + columns, cards.count)]))
			row.spacing = spacing
			rows.addArrangedSubview(row)
		}
		return rows
	}

	// MARK: - keyboard

	/// The controls on screen, top to bottom, that can be used now.
	var stops: [NSControl] {
		func find(_ view: NSView) -> [NSControl] {
			if view.isHidden || view is NSScroller { return [] }
			if let control = view as? NSControl, !(view is NSTextField) { return control.isEnabled ? [control] : [] }
			return view.subviews.flatMap(find)
		}
		return find(self)
	}

	func focus(backwards: Bool) {
		guard let next = stops.tabStop(after: window?.firstResponder, backwards: backwards) else { return }
		window?.makeFirstResponder(next)
		next.scrollToVisible(next.bounds.insetBy(dx: 0, dy: -12))
	}

	/// Space and Return.
	func press(_ responder: NSResponder?) -> Bool {
		switch responder {
		case let well as NSColorWell: well.activate(true)
		case let segments as NSSegmentedControl:
			segments.selectedSegment = (segments.selectedSegment + 1) % segments.segmentCount
			fired(segments)
		case let popUp as NSPopUpButton: popUp.performClick(nil)
		case let control as NSSwitch: control.performClick(nil)
		case let button as NSButton: button.performClick(nil)
		default: return false
		}
		return true
	}

	/// The arrow keys.
	func step(_ responder: NSResponder?, by steps: Int) -> Bool {
		switch responder {
		case let slider as NSSlider:
			slider.doubleValue += Double(steps) * 0.05
			fired(slider)
		case let stepper as NSStepper:
			stepper.integerValue += steps
			fired(stepper)
		case let segments as NSSegmentedControl:
			segments.selectedSegment = min(max(segments.selectedSegment + steps, 0), segments.segmentCount - 1)
			fired(segments)
		case let popUp as NSPopUpButton:
			popUp.selectItem(at: min(max(popUp.indexOfSelectedItem - steps, 0), popUp.numberOfItems - 1))
			fired(popUp)
		default: return false
		}
		return true
	}

	/// The system draws no ring on most controls while its keyboard navigation is off.
	func ring(_ control: NSControl?) {
		focusRing.removeFromSuperview()
		guard let control, control.isDescendant(of: self), let parent = control.superview else { return }
		focusRing.frame = control.frame.insetBy(dx: -3, dy: -3)
		parent.addSubview(focusRing)
	}

	func closeColors() {
		for case let well as NSColorWell in stops { well.deactivate() }
		if NSColorPanel.sharedColorPanelExists { NSColorPanel.shared.orderOut(nil) }
	}
}

private final class FocusRing: NSView {
	override func hitTest(_ point: NSPoint) -> NSView? { nil }
	override func draw(_ dirtyRect: NSRect) {
		NSColor.keyboardFocusIndicatorColor.setStroke()
		let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 6, yRadius: 6)
		path.lineWidth = 3
		path.stroke()
	}
}

private final class Flipped: NSView {
	override var isFlipped: Bool { true }
}
