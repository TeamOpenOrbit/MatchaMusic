import AppKit
import MatchaCore
import Metal
import QuartzCore
import Testing

@testable import MatchaMusic

/// Defaults of a test of its own, empty.
func scratchSuite(_ name: String) -> UserDefaults {
	let defaults = UserDefaults(suiteName: "MatchaMusicTests." + name)!
	defaults.removePersistentDomain(forName: "MatchaMusicTests." + name)
	return defaults
}

/// A Mac that only remembers what it was asked.
@MainActor final class FakeMac {
	var displays = [PanelSystem.Display(id: "A", name: "내장 디스플레이", hasNotch: true), .init(id: "B", name: "외장 모니터", hasNotch: false)]
	var opensAtLogin = false
	var reducesMotion = false
	var answers = true
	var refusesLogin = false

	var system: PanelSystem {
		PanelSystem(
			displays: { self.displays }, opensAtLogin: { self.opensAtLogin },
			setOpensAtLogin: {
				if self.refusesLogin { throw CocoaError(.featureUnsupported) }
				self.opensAtLogin = $0
			},
			reducesMotion: { self.reducesMotion }, confirmReset: { _, go in if self.answers { go() } })
	}
}

private let berry = DemoPlayer.songs[0].track

/// A panel over a playing demo song, in no window on any display.
@MainActor func lookPanel(
	_ name: String, mac: FakeMac = FakeMac(), updates: UpdateCheck? = nil, light: EdgeLight? = nil
) -> (LookPanel, LookStore, StageModel) {
	_ = NSApplication.shared
	let looks = LookStore(defaults: scratchSuite(name), output: OutputDevice(id: "speaker", name: "MacBook 스피커"))
	let model = StageModel(player: FakePlayer(), lyrics: { DemoPlayer.lines(for: $0) })
	model.update(.playing(berry, position: 10, readAt: .now))
	let panel = LookPanel(looks: looks, model: model, updates: updates, light: light, system: mac.system)
	panel.content.layoutSubtreeIfNeeded()
	return (panel, looks, model)
}

/// An update check that has found a newer version, and asks nobody.
@MainActor var someUpdates: UpdateCheck {
	let defaults = scratchSuite("someUpdates")
	defaults.set("1.2.0", forKey: UpdateCheck.latestKey)
	return UpdateCheck(current: "1.0.0", defaults: defaults, fetch: { _ in throw CancellationError() })
}

@MainActor private func key(_ window: NSWindow, _ code: UInt16, _ characters: String = "", modifiers: NSEvent.ModifierFlags = []) {
	window.sendEvent(
		NSEvent.keyEvent(
			with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber, context: nil,
			characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!)
}

@MainActor private func spoken(_ control: NSControl) -> String {
	control.accessibilityLabel() ?? control.cell?.accessibilityLabel() ?? ""
}

/// The control VoiceOver would call `name`, in the part of the panel that shows it.
@MainActor private func control(_ panel: LookPanel, _ name: String) throws -> NSControl {
	for section in LookSection.allCases {
		panel.content.section = section
		panel.content.layoutSubtreeIfNeeded()
		if let found = panel.content.stops.first(where: { spoken($0) == name }) { return found }
	}
	Issue.record("no usable control called \(name)")
	throw CancellationError()
}

@MainActor private func choose(_ panel: LookPanel, _ name: String, segment: Int) throws {
	let found = try #require(try control(panel, name) as? NSSegmentedControl)
	found.selectedSegment = segment
	found.sendAction(found.action, to: found.target)
}

@MainActor private func slide(_ panel: LookPanel, _ name: String, to value: Double) throws {
	let found = try #require(try control(panel, name) as? NSSlider)
	found.doubleValue = value
	found.sendAction(found.action, to: found.target)
}

@MainActor private func pick(_ panel: LookPanel, _ name: String, _ color: NSColor) throws {
	let found = try #require(try control(panel, name) as? NSColorWell)
	found.color = color
	found.sendAction(found.action, to: found.target)
}

@MainActor private func click(_ panel: LookPanel, _ name: String) throws {
	let found = try #require(try control(panel, name) as? NSButton)
	found.performClick(nil)
}

@MainActor private func toggle(_ panel: LookPanel, _ name: String) throws {
	let found = try #require(try control(panel, name) as? NSSwitch)
	found.performClick(nil)
}

private let red = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)

@MainActor @Test func choosingADisplayKeepsTheChoiceOfOneThatIsAway() throws {
	let (panel, looks, _) = lookPanel("away")
	// chosen while another monitor was connected
	looks.change { $0.lyricScreens = ["C"] }
	try click(panel, "외장 모니터에 가사 띄우기")
	#expect(looks.look.lyricScreens == ["A", "B", "C"])
	try click(panel, "내장 디스플레이에 가사 띄우기")
	#expect(looks.look.lyricScreens == ["B", "C"])
}

/// Every control of the panel, worked once, changes its own setting and no other.
@MainActor @Test func everyControlChangesItsSetting() throws {
	let mac = FakeMac()
	let (panel, looks, _) = lookPanel("controls", mac: mac)
	func expect(_ change: (inout Look) -> Void, _ work: () throws -> Void, _ comment: Comment) throws {
		var wanted = looks.look
		change(&wanted)
		wanted.normalize()
		try work()
		#expect(looks.look == wanted, comment)
	}
	try expect({ $0.light = false }, { try toggle(panel, "테두리 빛") }, "light")
	try expect({ $0.motion = .still }, { try choose(panel, "움직임", segment: 2) }, "motion")
	try expect({ $0.thickness = 1.5 }, { try slide(panel, "굵기", to: 1.49) }, "thickness")
	try expect({ $0.glow = 0.5 }, { try slide(panel, "번짐", to: 0.5) }, "glow")
	try expect({ $0.brightness = 0.6 }, { try slide(panel, "밝기", to: 0.6) }, "brightness")
	try expect({ $0.notch = false }, { try toggle(panel, "노치 맞춤") }, "notch")
	try expect({ $0.frameRate = 60 }, { try choose(panel, "프레임", segment: 1) }, "frames")
	try expect({ $0.lightColors = .custom }, {
		let popUp = try #require(try control(panel, "색") as? NSPopUpButton)
		popUp.selectItem(at: 2)
		popUp.sendAction(popUp.action, to: popUp.target)
	}, "light colours")
	try expect({ $0.color1 = RGB(value: 0xFF0000) }, { try pick(panel, "첫째 색", red) }, "first colour")
	try expect({ $0.color2 = RGB(value: 0xFF0000) }, { try pick(panel, "둘째 색", red) }, "second colour")

	try expect({ $0.style = "bent" }, { try click(panel, "휜 스택") }, "style")
	try expect({ $0.face = .didot }, {
		let popUp = try #require(try control(panel, "글꼴") as? NSPopUpButton)
		popUp.selectItem(at: 6)
		popUp.sendAction(popUp.action, to: popUp.target)
	}, "face")
	try expect({ $0.size = 1.2 }, { try slide(panel, "크기", to: 1.2) }, "size")
	try expect({ $0.now = RGB(value: 0xFF0000) }, { try pick(panel, "지금 단어", red) }, "now")
	try expect({ $0.nowOpacity = 0.7 }, { try slide(panel, "지금 단어 불투명도", to: 0.7) }, "now opacity")
	try expect({ $0.past = RGB(value: 0xFF0000) }, { try pick(panel, "지난 단어", red) }, "past")
	try expect({ $0.pastOpacity = 0.5 }, { try slide(panel, "지난 단어 불투명도", to: 0.5) }, "past opacity")
	try expect({ $0.box = false }, { try toggle(panel, "상자") }, "box")
	try expect({ $0.shape = .crown }, { try click(panel, "왕관") }, "shape")
	try expect({ $0.boxColor = RGB(value: 0xFF0000) }, { try pick(panel, "상자 색", red) }, "box colour")
	try expect({ $0.boxOpacity = 0.4 }, { try slide(panel, "상자 불투명도", to: 0.4) }, "box opacity")
	try expect({ $0.shape = nil }, { try click(panel, "기본") }, "the plain shape is the automatic one")
	try expect({ $0.roundness = 0.8 }, { try slide(panel, "모서리 곡률", to: 0.8) }, "corners")
	try expect({ $0.icons = .behind }, { try choose(panel, "아이콘", segment: 2) }, "icons")

	let key = songKey(title: berry.title, artist: berry.artist)
	func step(_ name: String, by steps: Int) throws {
		let stepper = try #require(try control(panel, name) as? NSStepper)
		stepper.integerValue += steps
		stepper.sendAction(stepper.action, to: stepper.target)
	}
	try expect({ $0.songOffsets = [key: 1] }, { try step("이 곡 가사 시간", by: 1) }, "song offset")
	try expect({ $0.outputOffsets = ["speaker": -2] }, { try step("출력 장치 가사 시간", by: -2) }, "output offset")

	try expect({ $0.lightScreens = ["B"] }, { try click(panel, "내장 디스플레이에 빛 띄우기") }, "light screens")
	try expect({ _ in }, { try click(panel, "외장 모니터에 빛 띄우기") }, "the last screen stays")
	try expect({ $0.lyricScreens = ["A", "B"] }, { try click(panel, "외장 모니터에 가사 띄우기") }, "lyric screens")

	try expect({ $0.keepAwake = false }, { try toggle(panel, "화면 켜 두기") }, "awake")
	try toggle(panel, "로그인할 때 열기")
	#expect(mac.opensAtLogin)

	// each setting goes back on its own
	for (name, check) in [
		("굵기 자동으로", { looks.look.thickness == nil }), ("첫째 색 자동으로", { looks.look.color1 == nil }),
		("상자 색 자동으로", { looks.look.boxColor == nil }), ("이 곡 가사 시간 자동으로", { looks.look.songOffsets.isEmpty }),
		("빛을 띄울 화면 자동으로", { looks.look.lightScreens == nil }), ("상자 자동으로", { looks.look.box == nil }),
		("모서리 곡률 자동으로", { looks.look.roundness == nil }), ("스타일 자동으로", { looks.look.style == nil }),
		("로그인할 때 열기 자동으로", { !mac.opensAtLogin }),
	] {
		try click(panel, name)
		#expect(check(), "\(name)")
		panel.content.refresh()
		#expect(panel.content.stops.allSatisfy { spoken($0) != name }, "\(name) has nothing left to undo")
	}
}

@MainActor @Test func onlyAStyleWithABoxOffersItsSettings() {
	let (panel, looks, _) = lookPanel("boxes")
	panel.content.section = .words
	func offers(_ name: String) -> Bool {
		panel.content.refresh()
		panel.content.layoutSubtreeIfNeeded()
		return panel.content.stops.contains { spoken($0) == name }
	}
	#expect(offers("상자") && offers("아이콘"))
	looks.change { $0.style = "constellation" }
	#expect(!offers("상자") && offers("아이콘"))
	looks.change { $0.style = nil }
	#expect(offers("상자"))
}

@MainActor @Test func everythingGoesBackAfterAYes() throws {
	let mac = FakeMac()
	let (panel, looks, _) = lookPanel("reset", mac: mac)
	#expect(!panel.content.reset.isEnabled, "nothing to undo")
	try slide(panel, "굵기", to: 2)
	try toggle(panel, "로그인할 때 열기")
	mac.answers = false
	panel.content.reset.performClick(nil)
	#expect(looks.look.thickness == 2 && mac.opensAtLogin)
	mac.answers = true
	panel.content.reset.performClick(nil)
	#expect(looks.look == Look() && !mac.opensAtLogin && !panel.content.reset.isEnabled)
}

@MainActor @Test func theChosenSettingsAreThereTheNextTime() throws {
	let (panel, looks, _) = lookPanel("again")
	try slide(panel, "크기", to: 0.8)
	try click(panel, "구름")
	let again = LookStore(defaults: UserDefaults(suiteName: "MatchaMusicTests.again")!)
	#expect(again.look == looks.look && again.look.shape == .cloud && again.look.size == 0.8)
}

@MainActor @Test func theLoginItemSaysWhenItCannotBeChanged() throws {
	let mac = FakeMac()
	mac.refusesLogin = true
	let (panel, _, _) = lookPanel("login", mac: mac)
	try toggle(panel, "로그인할 때 열기")
	#expect(!mac.opensAtLogin)
	#expect((try control(panel, "로그인할 때 열기") as? NSSwitch)?.state == .off)
}

/// Role and name of everything VoiceOver finds, and whether a control has no name.
@MainActor private func unnamed(_ view: NSView) -> [String] {
	if view.isHidden || view is NSScroller { return [] }
	if let control = view as? NSControl, !(view is NSTextField) {
		return spoken(control).isEmpty ? ["\(type(of: control)) \(control.frame)"] : []
	}
	return view.subviews.flatMap(unnamed)
}

@MainActor @Test func everyControlOfThePanelHasAName() throws {
	let (panel, looks, _) = lookPanel("names", updates: someUpdates)
	looks.change { $0.lightColors = .custom }
	for section in LookSection.allCases {
		panel.content.section = section
		panel.content.layoutSubtreeIfNeeded()
		#expect(unnamed(panel.content) == [], "\(section)")
		let names = panel.content.stops.map(spoken)
		#expect(Set(names).count == names.count, "two controls say the same in \(section): \(names)")
	}
}

@MainActor @Test func tabReachesEveryControlOfEverySection() {
	let (panel, looks, _) = lookPanel("tab", updates: someUpdates)
	looks.change {
		$0.lightColors = .custom
		$0.thickness = 1.2
	}
	panel.content.refresh()
	for section in LookSection.allCases {
		panel.content.section = section
		panel.content.layoutSubtreeIfNeeded()
		let stops = panel.content.stops
		#expect(stops.first === panel.content.sections && stops.last === panel.content.reset, "\(section)")
		_ = panel.makeFirstResponder(nil)
		let reached = stops.indices.map { _ -> NSResponder? in
			key(panel, 48, "\t")
			return panel.firstResponder
		}
		#expect(zip(reached, stops).allSatisfy { $0 === $1 }, "\(section)")
		key(panel, 48, "\t")
		#expect(panel.firstResponder === stops.first, "and around")
		key(panel, 48, "\t", modifiers: .shift)
		#expect(panel.firstResponder === stops.last)
	}
}

@MainActor @Test func theKeysWorkTheControlTheyAreOn() throws {
	let (panel, looks, _) = lookPanel("keys")
	func focus(_ name: String) throws {
		let found = try control(panel, name)
		_ = panel.makeFirstResponder(found)
	}
	try focus("테두리 빛")
	key(panel, 49, " ")
	#expect(looks.look.light == false)
	try focus("굵기")
	key(panel, 124)
	key(panel, 124)
	#expect(looks.look.thickness == 1.1)
	try focus("움직임")
	key(panel, 124)
	#expect(looks.look.motion == .slow)
	try focus("색")
	key(panel, 125)
	#expect(looks.look.lightColors == .two)
	try focus("번개")
	key(panel, 49, " ")
	#expect(looks.look.shape == .bolt)
	try focus("이 곡 가사 시간")
	key(panel, 126)
	#expect(looks.look.songOffsets.values.first == 1)
}

// MARK: - the cards

@MainActor @Test func theCardsDrawOnlyWhileTheyCanBeSeen() {
	let (panel, _, _) = lookPanel("cards")
	let cards = panel.content.cards
	#expect(cards.count == LyricStyleKind.allCases.count + BoxShape.allCases.count)
	// a panel that is not on a display asks for no frames
	#expect(cards.allSatisfy { !$0.preview.isAwake && !$0.preview.isSeen })
	panel.content.section = .light
	#expect(cards.allSatisfy { $0.isHiddenOrHasHiddenAncestor })
	panel.content.section = .words
	panel.content.layoutSubtreeIfNeeded()
	#expect(!cards[0].preview.isHidden)
	#expect(cards.contains { $0.preview.isHidden } == false || cards.last!.preview.isHidden, "what is scrolled away is hidden")
}

@MainActor private func drawn(_ view: LyricView, at clock: Double) async -> [Placed] {
	await Task.yield()
	for _ in 0..<2000 {
		view.tick(at: clock)
		if let placed = view.drawn { return placed }
		try? await Task.sleep(for: .milliseconds(1))
	}
	return []
}

@MainActor @Test(.timeLimit(.minutes(1))) func theCardsMoveAndStandStillWithReduceMotion() async {
	for reduces in [false, true] {
		let mac = FakeMac()
		mac.reducesMotion = reduces
		let (panel, _, _) = lookPanel("motion", mac: mac)
		for card in panel.content.cards {
			let view = card.preview
			view.setFrameSize(view.frame.size)
			let early = await drawn(view, at: 0.6)
			let later = await drawn(view, at: 2.6)
			#expect(!early.isEmpty || !reduces, "a still card shows its words")
			if reduces { #expect(early == later) }
			// the loop comes round
			let again = await drawn(view, at: 0.6 + 600 * ((card === panel.content.cards.last!) ? 2.5 : 4.8))
			if !reduces { #expect(!again.isEmpty) }
		}
		let styles = panel.content.cards.prefix(LyricStyleKind.allCases.count)
		for card in styles where !reduces {
			let (first, second) = (await drawn(card.preview, at: 1.6), await drawn(card.preview, at: 3.4))
			#expect(first != second, "it moves")
		}
	}
}

@MainActor @Test func theCardsAreMadeAgainWhenReduceMotionChanges() {
	let mac = FakeMac()
	let (panel, _, _) = lookPanel("options", mac: mac)
	let before = panel.content.cards
	mac.reducesMotion = true
	NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
	#expect(panel.content.cards.count == before.count && panel.content.cards.first !== before.first)
	let allStill = panel.content.cards.allSatisfy { $0.preview.reduceMotion }
	#expect(allStill)
}

@MainActor @Test func commandWClosesThePanel() {
	let (panel, _, _) = lookPanel("close")
	let parent = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: true)
	parent.addChildWindow(panel, ordered: .above)
	let closing = NSEvent.keyEvent(
		with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: panel.windowNumber, context: nil,
		characters: "w", charactersIgnoringModifiers: "w", isARepeat: false, keyCode: 13)!
	#expect(panel.performKeyEquivalent(with: closing))
	#expect(panel.parent == nil && !panel.isVisible)
}

@MainActor @Test func thePanelAsksBeforeItListensAndSaysWhenNothingComesIn() {
	let light = EdgeLight(player: FakePlayer(), defaults: scratchSuite("listeningLight"))
	light.ear = Ear { _ in }
	let (panel, looks, _) = lookPanel("listening", light: light)
	panel.content.section = .light
	func offered() -> Bool { panel.content.stops.contains { spoken($0) == "음악 듣기 시작" } }
	func says(_ words: String) -> Bool {
		func texts(_ view: NSView) -> [String] {
			view.isHidden ? [] : ((view as? NSTextField).map { [$0.stringValue] } ?? []) + view.subviews.flatMap(texts)
		}
		return texts(panel.content.pages[.light]!).contains { $0.contains(words) }
	}
	#expect(offered() && says("음악 앱의 소리를 들어야") && !says("들어오지 않아"))
	looks.change { $0.motion = .slow }
	panel.content.refresh()
	#expect(!offered() && !says("음악 앱의 소리를 들어야"))
	looks.change { $0.motion = nil }
	light.startListening()
	panel.content.refresh()
	#expect(!offered() && !says("음악 앱의 소리를 들어야") && !says("들어오지 않아"))
	light.hearsNothing = true
	panel.content.refresh()
	#expect(says("‘시스템 오디오 녹음만’에서 MatchaMusic을 켜 주세요"))
}

@MainActor @Test func everythingGoingBackStopsTheListeningToo() {
	let defaults = scratchSuite("resetListening")
	let light = EdgeLight(player: FakePlayer(), defaults: defaults)
	var listens = false
	light.ear = Ear { listens = $0 }
	light.update(.playing(berry, position: 0, readAt: .now))
	light.startListening()
	#expect(listens)
	let (panel, _, _) = lookPanel("resetListeningLook", light: light)
	#expect(panel.content.reset.isEnabled, "listening is something to undo")
	panel.content.reset.performClick(nil)
	#expect(!light.mayListen && !listens)
	#expect(!EdgeLight(player: FakePlayer(), defaults: defaults).mayListen, "and stays off after a relaunch")
	#expect(!panel.content.reset.isEnabled)
}
