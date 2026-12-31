import Foundation

// SF Symbols that exist on macOS 15, each with the words that clearly mean it.
// A trailing - marks a Korean verb or adjective stem, which takes any ending; a noun takes only a particle.
let iconTable: [(symbol: String, words: String)] = [
	("heart.fill", "love heart lover 사랑 사랑하- 사랑해- 사랑한- 사랑할- 사랑했- 마음 심장"),
	("heart.slash.fill", "broken heartbreak 이별 이별하- 이별해- 헤어져- 헤어지- 헤어진- 헤어질- 헤어졌-"),
	("flame.fill", "fire burn flame hot 불꽃 불타- 뜨거-"),
	("moon.fill", "moon night tonight midnight 달빛 밤 오늘밤 새벽"),
	("sun.max.fill", "sun sunny sunshine sunlight morning sunrise dawn 태양 햇살 햇빛 아침"),
	("star.fill", "star stars 별 별빛"),
	("sparkles", "shine magic glow 빛 반짝- 빛나-"),
	("lightbulb.fill", "light lights bright 불빛"),
	("cloud.rain.fill", "rain raining rainy 비 비가 비를 비는 비와 빗물 빗소리"),
	("drop.fill", "tear tears cry crying 눈물 울어-"),
	("water.waves", "sea ocean wave waves water 바다 파도 물결"),
	("snowflake", "snow cold ice winter 눈꽃 겨울 차가운- 차가워- 차갑-"),
	("camera.macro", "flower flowers bloom spring rose roses 꽃 꽃잎 봄 봄날 장미"),
	("leaf.fill", "autumn leaves grow green seed 가을 낙엽 초록 새싹"),
	("rainbow", "rainbow 무지개"),
	("cloud.fill", "cloud clouds sky 하늘 구름"),
	("wind", "wind breeze breath breathe 바람 숨"),
	("globe", "world earth 세상 세계"),
	("hourglass", "wait waiting 기다려- 기다리- 기다린- 기다릴- 기다렸-"),
	("clock.fill", "time hour minute minutes clock 시간 순간"),
	("eye.fill", "eyes eye see look watch 눈빛 바라봐- 바라보- 바라본- 바라볼- 바라봤- 보여-"),
	("ear.fill", "hear listen 들려-"),
	("hand.wave.fill", "hello bye goodbye 안녕 안녕하-"),
	("hand.raised.fill", "hand hands 손"),
	("figure.2.left.holdinghands", "together 손잡고- 손잡아- 손잡은- 함께 함께하- 함께해-"),
	("mouth.fill", "kiss kisses lips 입술 키스"),
	("face.smiling", "smile happy 미소 웃어- 행복 행복하- 행복한- 행복해- 행복할-"),
	("zzz", "sleep asleep 잠 잠들-"),
	("brain.head.profile", "dream dreams dreaming think mind 꿈 생각 생각하- 생각해- 생각나- 생각난- 기억 기억하- 기억해- 기억나- 기억난-"),
	("music.note", "song music melody sing singing 노래 노래하- 노래해- 음악 멜로디"),
	("figure.dance", "dance dancing 춤 춤춰- 춤추-"),
	("phone.fill", "phone call calling 전화"),
	("envelope.fill", "letter message 편지"),
	("house.fill", "home house 집"),
	("door.left.hand.closed", "door 문"),
	("window.vertical.closed", "window 창밖 창문 창가"),
	("car.fill", "car drive driving ride 운전"),
	("airplane", "fly flying plane 날아- 비행"),
	("figure.run", "run running 달려- 뛰어 뛰어가- 뛰어와-"),
	("banknote.fill", "money cash rich 돈"),
	("crown.fill", "king queen crown 왕"),
	("cup.and.saucer.fill", "coffee tea kettle cup 커피"),
	("wineglass.fill", "wine drink drunk 술"),
	("bolt.fill", "lightning electric power 번개"),
	("theatermasks.fill", "mask"),
	("key.fill", "key 열쇠"),
]

private let pairs = iconTable.flatMap { row in row.words.split(separator: " ").map { (word: String($0), symbol: row.symbol) } }
private let exact = Dictionary(uniqueKeysWithValues: pairs.filter { !$0.word.hasSuffix("-") }.map { ($0.word, $0.symbol) })
private let stems = pairs.filter { $0.word.hasSuffix("-") }.map { (stem: String($0.word.dropLast()), symbol: $0.symbol) }
// no 로 or 만: 별로 and 비만 are other words
private let particle = Pattern(#"(이|가|을|를|은|는|에|의|도|과|와|으로|에서|처럼|속에|마다|까지)\z"#)
// after one syllable the others make other words: 별도, 문의, 문과, 잠가, 집는
private let afterOne = Pattern(#"^(이|은|을|에|에서|처럼|속에|마다|까지)\z"#)
private let notWordLetter = Pattern(#"[^\p{L}\p{N}]"#)

private func nounIcon(_ word: String) -> String? {
	let noun = particle.remove(from: word)
	if noun.utf16.count == 1 && (!afterOne.found(in: (word as NSString).substring(from: 1)) || word == "숨은") { return nil }
	return exact[noun]
}

/// The SF Symbols name for the first word of `text` that has a clear picture.
public func iconFor(_ text: String) -> String? {
	for word in text.lowercased(with: nil).unicodeScalars.split(separator: " ") {
		let bare = notWordLetter.remove(from: String(word))
		if let symbol = exact[bare] ?? nounIcon(bare) ?? stems.first(where: { bare.hasPrefix($0.stem) })?.symbol { return symbol }
	}
	return nil
}
