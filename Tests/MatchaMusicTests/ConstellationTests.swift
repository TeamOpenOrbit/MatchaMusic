import AppKit
import CoreText
import MatchaCore
import Testing

@testable import MatchaMusic

// Lyrics written for these tests.
private let english = """
	The porch light hums a yellow tune
	Élodie, Åsa (jÿg) über Éire
	I left my jacket on the chair
	We walked until the pavement cooled
	Your laughter folded into air
	Go
	Stay
	Nobody counts the hours here
	A paper boat, a gutter stream
	Extraordinarily unhurried afternoons
	I am not ready to be found
	Turn it up, turn it up again
	Whatever happened to the summer
	The kettle whispers, then it shouts
	So
	Hold the door and hold your breath
	Incomprehensibilities of a quiet room
	You drew a map across my sleeve
	Every window keeps a different sky
	Run run run run run run
	Oh
	The last bus leaves without a sound
	I kept the ticket in my shoe
	Slowly, slowly, the harbour wakes
	Counting gulls along the rail
	Say it like you mean it tonight
	Misunderstandings, telecommunications, everything
	If the radio forgets my name
	Sing it back to me
	We are smaller than the weather
	And louder than we seem
	One two three
	A lantern swinging on a wire
	My pockets full of river stones
	Don't
	Look up
	There is a garden past the freeway
	Where the sprinklers learn to dance
	Half a moon and half a promise
	I will meet you by the pier
	Antidisestablishmentarianism
	Tell me the colour of your morning
	Blue as the inside of a shell
	Ha ha ha
	The night is long and I am longer
	Small hands of rain upon the glass
	Come home
	Before the streetlights lose their nerve
	I wrote your name in kitchen flour
	Then blew it gently off the board
	Never mind
	The orchard holds its breath in August
	Somebody is tuning a guitar
	Three chords are all we ever needed
	Yes
	Let the engine idle softly
	Till the frost is off the field
	Echo echo echo
	Who will water all the basil
	Supercalifragilisticexpialidocious mornings
	Goodbye to the hallway and the stairs
	I learned your shadow by its corners
	Now
	Bring me the weather in a jar
	Leave the lid a little loose
	Nothing is as far as yesterday
	Or as near as your left hand
	Skip skip skip the rest
	Here we go around the fountain
	Until the pennies start to sing
	Amen
	"""
private let korean = """
	골목 끝에 켜진 작은 등불
	너의 외투를 의자에 걸어
	식어 가는 길을 한참 걸었지
	웃음소리 공기 속에 접혀
	가
	머물러
	아무도 시간을 세지 않아
	종이배 하나 빗물을 따라
	어쩌면우리는처음부터같은노래였을지도몰라
	아직은 들키고 싶지 않아
	더 크게 다시 더 크게
	그 여름은 어디로 갔을까
	주전자가 속삭이다 소리쳐
	응
	문을 잡고 숨을 참아
	조용한 방의 알 수 없는 마음들
	내 소매 위에 지도를 그려
	창문마다 다른 하늘이 살아
	달려 달려 달려 달려
	아
	막차는 소리 없이 떠나고
	신발 속에 표를 숨겼어
	천천히 천천히 항구가 깨어나
	난간 따라 갈매기를 세어
	오늘 밤엔 진심으로 말해 줘
	별빛처럼 쏟아지는 우리의 노래
	라디오가 내 이름을 잊어도
	다시 불러 줘
	우리는 날씨보다 작지만
	보기보다 훨씬 시끄럽지
	하나 둘 셋
	전깃줄에 흔들리는 초롱불
	주머니 가득 강가의 돌멩이
	그만
	올려다봐
	고속도로 너머 정원이 있어
	분수가 춤을 배우는 곳
	반쪽 달과 반쪽 약속
	부두 앞에서 기다릴게
	가장깊은밤의가장작은목소리
	너의 아침은 무슨 색이야
	조개 속처럼 푸른색이야
	하 하 하
	밤은 길고 나는 더 길어
	유리 위에 비의 작은 손
	돌아와
	가로등이 겁을 먹기 전에
	밀가루 위에 네 이름을 쓰고
	살며시 불어 날려 보냈어
	괜찮아
	팔월의 과수원은 숨을 참고
	누군가 기타 줄을 맞춰
	코드 세 개면 충분했었지
	그래
	시동은 그대로 켜 둔 채
	들판의 서리가 걷힐 때까지
	메아리 메아리 메아리
	바질에 물은 누가 줄까
	안녕 복도야 안녕 계단아
	모서리로 네 그림자를 외웠어
	지금
	병 속에 날씨를 담아 줘
	뚜껑은 살짝 열어 두고
	어제만큼 먼 곳은 없고
	너의 왼손만큼 가깝지
	넘겨 넘겨 넘겨 버려
	분수대를 빙글빙글 돌아
	동전들이 노래할 때까지
	안녕
	"""
private let japanese = """
	路地の 奥に 灯る 小さな 明かり
	君の 上着を 椅子に かけて
	冷えた 道を いつまでも 歩いた
	笑い声が 空気に 畳まれる
	行こう
	ここにいて
	誰も 時間を 数えない
	紙の舟が 雨水を 流れてく
	ゆっくりゆっくりと目を覚ます港町の朝
	まだ 見つかりたくない
	もっと大きく もう一度
	あの夏は どこへ行った
	やかんが ささやいて 叫んだ
	うん
	扉を おさえて 息を止めて
	静かな 部屋の わからない 気持ち
	袖の上に 地図を 描いて
	窓ごとに 違う 空がある
	走れ 走れ 走れ
	あ
	最終バスは 音もなく 出て
	靴の中に 切符を しまった
	手すりに沿って かもめを 数える
	今夜は 本気で 言ってよ
	星明かりのように降りそそぐ僕らの歌
	ラジオが 僕の名を 忘れても
	もう一度 歌って
	僕らは 天気より 小さくて
	見た目より ずっと 騒がしい
	いち に さん
	電線に 揺れる ちょうちん
	ポケットいっぱいの 川の石
	やめて
	見上げて
	道路の向こうに 庭がある
	噴水が 踊りを 覚える場所
	半分の月と 半分の約束
	桟橋で 待っているから
	君の朝は 何色なの
	貝の内側みたいな 青
	はは はは
	夜は長くて 僕はもっと長い
	硝子の上の 雨の小さな手
	帰ってきて
	街灯が 怖がる前に
	小麦粉に 君の名を 書いて
	そっと 吹き飛ばした
	いいよ
	八月の 果樹園は 息をひそめ
	誰かが ギターを 合わせてる
	コードは 三つで 足りたね
	そう
	こだま こだま こだま
	バジルの水は 誰がやる
	さよなら廊下 さよなら階段
	君の影を 角で 覚えた
	いま
	瓶に 天気を つめて
	蓋は 少し ゆるくして
	昨日ほど 遠い場所はなく
	君の左手ほど 近い
	噴水を ぐるぐる回る
	銅貨が 歌いだすまで
	さよなら
	"""

private let lyrics = [english, korean, japanese].flatMap { $0.split(separator: "\n").map(String.init) }

/// The lyrics as a song, some lines rushed and some drawn out, with a breath or a long rest between.
private let asSung: [Word] = {
	var time = 2.0
	let stamped = lyrics.enumerated().map { n, text in
		let stamp = String(format: "[%02d:%05.2f]%@", Int(time) / 60, time.truncatingRemainder(dividingBy: 60), text)
		time += [2.8, 1.2, 4.0, 0.6, 2.2, 7.5, 3.1][n % 7] + (n % 41 == 40 ? 9 : 0)
		return stamp
	}
	return sungWords(parseLrc(stamped.joined(separator: "\n")))
}()

/// The same words, each held for a time of its own, from a blink to three seconds: many emphasised.
private let unevenly: [Word] = {
	var time = 1.0
	return asSung.enumerated().map { i, word in
		let length = [0.05, 0.12, 0.3, 0.3, 0.45, 0.7, 1.4, 3][(i * 37 + i / 7) % 8]
		if i % 23 == 22 { time += 0.5 }
		if i % 131 == 130 { time += 6 }
		defer { time += length }
		return Word(text: word.text, start: time, end: time + length)
	}
}()

private let screens: [CGSize] = [
	CGSize(width: 1728, height: 1117),  // 16:10
	CGSize(width: 1920, height: 1080),  // 16:9
	CGSize(width: 2560, height: 1080),  // 21:9
	CGSize(width: 1080, height: 1920),  // on its side
]

private func area(_ screen: CGSize) -> CGRect {
	let points = StageLayout(.lyrics, size: screen).lyrics
	return points.applying(CGAffineTransform(scaleX: 1 / screen.height, y: 1 / screen.height))
}

/// A larger size is set up in a smaller area, which is zoomed to the whole one.
private func stage(_ screen: CGSize, seed: UInt64 = 42, still: Bool = false, size: Float = 1, face: Look.Face = .system) -> Stage {
	let whole = area(screen)
	let cut = CGFloat(1 - 1 / size) / 2
	return Stage(
		area: whole.insetBy(dx: whole.width * cut, dy: whole.height * cut), seed: seed, still: still, size: size,
		width: wordWidth(in: face))
}

/// The ink of a word in the font the renderer sets it in, in ascender heights around the point a
/// `Placed` gives: halfway along the advance, halfway up an h. As tall as in the Japanese font, too,
/// which is the one that comes in on some Macs and reaches higher.
private func ink(_ text: String, _ face: Look.Face) -> CGRect {
	let font = letterFont(face)
	let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
	let japanese = CTFontCreateWithName("HiraginoSans-W6" as CFString, CTFontGetSize(font), nil)
	let isJapanese = text.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) }
	let other = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: isJapanese ? japanese : font]))
	var h: [UniChar] = [UniChar(UInt8(ascii: "h"))]
	var glyph: [CGGlyph] = [0]
	CTFontGetGlyphsForCharacters(font, &h, &glyph, 1)
	let ascender = CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyph, nil, 1).height
	var ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
	let tall = CTLineGetBoundsWithOptions(other, .useGlyphPathBounds)
	ink = ink.union(CGRect(x: ink.minX, y: tall.minY, width: ink.width, height: tall.height))
	let advance = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
	return CGRect(
		x: (ink.minX - advance / 2) / ascender, y: 0.5 - ink.maxY / ascender, width: ink.width / ascender,
		height: ink.height / ascender)
}

private func rect(_ placed: Placed, _ inks: inout [String: CGRect], _ face: Look.Face = .system) -> CGRect {
	let h = CGFloat(placed.height)
	let center = CGPoint(x: CGFloat(placed.center.x), y: CGFloat(placed.center.y))
	guard placed.role == .word else { return CGRect(x: center.x - h / 2, y: center.y - h / 2, width: h, height: h) }
	let unit = inks[placed.text] ?? ink(placed.text, face)
	inks[placed.text] = unit
	return CGRect(x: center.x + unit.minX * h, y: center.y + unit.minY * h, width: unit.width * h, height: unit.height * h)
}

/// Every 1/30 s of the song, and both sides of the moments where something starts.
private func times(_ words: [Word]) -> [Double] {
	var times = Array(stride(from: 0, through: (words.last?.end ?? 0) + 2, by: 1.0 / 30))
	for word in words {
		for after in [-0.2, -0.07, 0.0, 0.06, 0.1, 0.15] { times += [word.start + after - 1e-6, word.start + after + 1e-6] }
	}
	return times.sorted()
}

@Test func theSongIsLongAndMixed() {
	#expect(lyrics.count >= 200, "\(lyrics.count) lines")
	#expect(asSung.contains { $0.end - $0.start < 0.15 } && asSung.contains { $0.end - $0.start > 1.5 })
	#expect(asSung.contains { $0.text.count == 1 } && asSung.contains { $0.text.count > 30 })
}

@Test(arguments: screens) func noWordEverCoversAnother(_ screen: CGSize) {
	let cases: [([Word], UInt64, Float, Look.Face)] = [(asSung, 42, 1, .system), (unevenly, 7, 1, .system), (unevenly, 7, 1.4, .didot)]
	for (words, seed, size, face) in cases {
		var inks: [String: CGRect] = [:]
		let sky = Constellation(words, on: stage(screen, seed: seed, size: size, face: face))
		var met = 0
		for time in times(words) {
			let shown = sky.layout(at: time).filter { $0.role == .word }
			let rects = shown.map { rect($0, &inks, face) }
			for i in shown.indices {
				for j in shown.indices.dropFirst(i + 1) where shown[i].id != shown[j].id && rects[i].intersects(rects[j]) {
					met += 1
					if met < 4 { Issue.record("\(shown[i].text) and \(shown[j].text) meet at \(time)") }
				}
			}
		}
		#expect(met == 0)
	}
}

private func passes(_ a: SIMD2<Float>, _ b: SIMD2<Float>, through rect: CGRect) -> Bool {
	stride(from: 0 as Float, through: 1, by: 0.004).contains { share in
		let point = a + (b - a) * share
		return rect.contains(CGPoint(x: CGFloat(point.x), y: CGFloat(point.y)))
	}
}

@Test(arguments: screens) func noLineStrikesThroughAWord(_ screen: CGSize) {
	var inks: [String: CGRect] = [:]
	let sky = Constellation(unevenly, on: stage(screen))
	var struck = 0
	for word in unevenly {
		let shown = sky.layout(at: word.start + 0.6)
		for line in shown where line.role == .link {
			for placed in shown where placed.role == .word && passes(line.center, line.end, through: rect(placed, &inks)) {
				struck += 1
				if struck < 4 { Issue.record("a line runs through \(placed.text) at \(word.start + 0.6)") }
			}
		}
	}
	#expect(struck == 0)
}

@Test(arguments: screens) func starsAndWordsStayInTheArea(_ screen: CGSize) {
	var inks: [String: CGRect] = [:]
	let inside = area(screen).insetBy(dx: -1e-4, dy: -1e-4)
	let sky = Constellation(unevenly, on: stage(screen))
	var out = 0
	for time in times(unevenly) {
		for placed in sky.layout(at: time) where placed.role == .word || placed.role == .star {
			if inside.contains(rect(placed, &inks)) { continue }
			out += 1
			if out < 4 { Issue.record("\(placed.role) \(placed.text) \(rect(placed, &inks)) out of \(inside) at \(time)") }
		}
	}
	#expect(out == 0)
}

/// How many words each sky holds, in the order sung.
private func skies(_ sky: Constellation, _ words: [Word]) -> [Int] {
	var sizes: [Int] = []
	var last = 0
	for (i, word) in words.enumerated() {
		let ids = Set(sky.layout(at: word.start + 0.01).filter { $0.role == .word }.map(\.id))
		if ids == [i] && i > 0 {
			sizes.append(last)
			last = 0
		}
		last += 1
	}
	return sizes + [last]
}

@Test(arguments: screens) func aSkyHoldsAPhrase(_ screen: CGSize) {
	let sizes = skies(Constellation(asSung, on: stage(screen)), asSung)
	let mean = Double(asSung.count) / Double(sizes.count)
	print("sky \(Int(screen.width))x\(Int(screen.height)): \(sizes.count) skies, \(mean) words on average, most \(sizes.max()!)")
	#expect(sizes.max()! <= 14)
	#expect(mean > 5, "\(mean)")
}

@Test(arguments: screens) func aLargerSizeIsLarger(_ screen: CGSize) {
	func height(_ size: Float) -> Float {
		let words = Array(asSung.prefix(40))
		let sky = Constellation(words, on: stage(screen, size: size))
		let heights = words.compactMap { word in
			sky.layout(at: word.start + 0.04).last { $0.role == .word && $0.text == word.text }?.height
		}
		return heights.sorted()[heights.count / 2] * size
	}
	#expect(height(1.4) > 1.3 * height(1))
}

@Test func theLargeIconLeavesWithoutAJump() throws {
	let words = [Word(text: "moon", start: 1, end: 2), Word(text: "over", start: 2, end: 3)]
	let sky = Constellation(words, on: stage(screens[0]))
	var last: Float?
	for time in stride(from: 1.9, through: 2.12, by: 0.005) {
		let large = backdrop(sky.layout(at: time), words: words, at: time, center: [1, 0.5]).first { $0.id == 0 }?.opacity ?? 0
		if let last { #expect(abs(large - last) < 0.02 && large <= last, "\(last) to \(large) at \(time)") }
		last = large
	}
	#expect(last == 0)
}

@Test func whatIsSetForABoxDoesNotReachTheStars() {
	var look = Look()
	(look.box, look.boxColor) = (true, RGB(SIMD3(0, 1, 0)))
	let album: [SIMD3<Float>] = [[0.8, 0.1, 0.3], [0.9, 0.4, 0.1]]
	#expect(LyricStyleKind.constellation.chosen(album, look).colors == LyricStyleKind.constellation.chosen(album, Look()).colors)
	#expect(LyricStyleKind.constellation.chosen(album, look).adjusted == [])
	#expect(LyricStyleKind.stack.chosen(album, look).colors != LyricStyleKind.stack.chosen(album, Look()).colors)
}

@Test func theSameSeedGivesTheSameSky() {
	let screen = screens[1]
	let played = Constellation(asSung, on: stage(screen))
	let again = Constellation(asSung, on: stage(screen))
	let other = Constellation(asSung, on: stage(screen, seed: 43))
	let moments = stride(from: 0.5, to: asSung.last!.end, by: 1.7).map { $0 }
	for time in moments.reversed() { #expect(again.layout(at: time) == played.layout(at: time)) }
	#expect(moments.contains { other.layout(at: $0) != played.layout(at: $0) })
}

@Test func nothingJumps() {
	let words = Array(asSung.prefix(120))
	let sky = Constellation(words, on: stage(screens[1]))
	var before: [String: Placed] = [:]
	for time in stride(from: 0, through: words.last!.end + 2, by: 1.0 / 240) {
		var copies: [String: Int] = [:]
		var now: [String: Placed] = [:]
		for placed in sky.layout(at: time) {
			// a word has a large and a small self, and the dust is many under one id
			let name = "\(placed.id) \(placed.role) \(placed.current == 1) \(placed.role == .star ? Int(placed.center.x * 1e5) : 0)"
			copies[name, default: 0] += 1
			now["\(name) \(copies[name]!)"] = placed
		}
		for (name, placed) in now where placed.role == .word {
			guard let old = before[name] else {
				#expect(placed.opacity < 0.2, "\(placed.text) popped in at \(time)")
				continue
			}
			#expect(placed.center == old.center && placed.height == old.height, "\(placed.text) moved at \(time)")
			#expect(abs(placed.opacity - old.opacity) < 0.2, "\(placed.text) flashed at \(time)")
		}
		before = now
	}
}

@Test func aStarComesBeforeItsWordAndALineRunsToIt() {
	let words = [(1.0, "sun"), (1.4, "and"), (2.5, "rain")].map { Word(text: $0.1, start: $0.0, end: $0.0 + 0.3) }
	let sky = Constellation(words, on: stage(screens[1]))
	let early = sky.layout(at: 2.35)
	#expect(early.contains { $0.role == .star && $0.id == 2 })
	#expect(early.contains { $0.role == .link && $0.id == 2 })
	#expect(!early.contains { $0.role == .word && $0.id == 2 })
	let landed = sky.layout(at: 3.2)
	let stars = landed.filter { $0.role == .star && $0.height > 0.02 }
	#expect(stars.count == 3)
	let pieces = landed.filter { $0.role == .link && $0.id == 2 }
	let (from, to) = (stars[1].center, stars[2].center)
	// from just off one star to just off the next, broken only where a word is in the way
	let (start, end) = (pieces.first!.center, pieces.last!.end)
	#expect(((start - from) * (start - from)).sum().squareRoot() < 0.6 * stars[1].height)
	#expect(((end - to) * (end - to)).sum().squareRoot() < 0.6 * stars[2].height)
	#expect(landed.filter { $0.role == .word }.map(\.id) == [0, 1, 2])
	#expect(landed.filter { $0.role == .word }.map(\.current) == [0, 0, 1])
}

@Test func theSkySleepsAndWakesInTime() {
	let words = Array(asSung.prefix(60))
	let sky = Constellation(words, on: stage(screens[1]))
	var slept = 0.0
	var time = 0.0
	let end = words.last!.end + 3
	while time < end {
		let still = stillness(sky, words, at: time)
		guard still > 0 else {
			time += 1.0 / 60
			continue
		}
		let until = min(time + still, end)
		let picture = sky.layout(at: time)
		for between in stride(from: time, to: until - 1e-4, by: 0.02) {
			#expect(sky.layout(at: between) == picture, "moved at \(between), asleep from \(time) to \(until)")
		}
		slept += until - time
		time = until + 1e-6
	}
	print("constellation: still \(slept / end * 100)% of \(end) s")
	#expect(slept > 0.2 * end)
	#expect(stillness(sky, words, at: end) == .infinity)
}

@Test func withReduceMotionNothingTravels() {
	let words = Array(asSung.prefix(60))
	let sky = Constellation(words, on: stage(screens[1], still: true))
	var places: [String: Set<SIMD2<Float>>] = [:]
	for time in times(words) {
		let shown = sky.layout(at: time)
		#expect(!shown.contains { $0.role == .ring })
		for placed in shown where placed.role == .word || placed.role == .star {
			// the dust is many under one id
			let dust = placed.role == .star && placed.height < 0.012
			if !dust { places["\(placed.id) \(placed.role) \(placed.current == 1)", default: []].insert(placed.center) }
		}
	}
	#expect(!places.isEmpty && places.values.allSatisfy { $0.count == 1 })
	// and a line is whole as soon as it is there
	let pair = [(1.0, "sun"), (2.0, "rain")].map { Word(text: $0.1, start: $0.0, end: $0.0 + 0.3) }
	let two = Constellation(pair, on: stage(screens[1], still: true))
	#expect(two.layout(at: 2.01).filter { $0.role == .link }.map(\.end) == two.layout(at: 3).filter { $0.role == .link }.map(\.end))
}

@Test func emptyAndTinySkies() {
	#expect(Constellation([], on: stage(screens[0])).layout(at: 3).isEmpty)
	let one = Constellation([Word(text: "안녕", start: 1, end: 1.5)], on: stage(screens[0]))
	#expect(one.layout(at: 0).isEmpty)
	#expect(one.layout(at: 1.3).contains { $0.role == .word })
	#expect(one.layout(at: 60).isEmpty)
	let none = Constellation(asSung, on: Stage(area: .zero, seed: 1, width: wordWidth(in: .system)))
	#expect(none.layout(at: 10).isEmpty)
	// words that start together or take no time
	let together = [(1.0, 1.0), (1.0, 1.0), (1.0, 1.2), (1.01, 1.01)].map { Word(text: "go", start: $0.0, end: $0.1) }
	let sky = Constellation(together, on: stage(screens[0]))
	for time in stride(from: 0.7, to: 3, by: 0.01) {
		let finite = sky.layout(at: time).allSatisfy { $0.center.x.isFinite && $0.opacity.isFinite && $0.end.y.isFinite }
		#expect(finite, "not a number at \(time)")
	}
}
