// Runs the web demo's lyric rules over made-up inputs and saves what they answer,
// so the Swift port can be checked against them.
//   node scripts/fixtures.mjs <path to the demo>
import { mkdirSync, writeFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const demo = resolve(process.argv[2] ?? '.');
const load = (file) => import(pathToFileURL(resolve(demo, file)));
const { parseLrc, parseLyricsfile, pickRecord } = await load('lyrics.mjs');
const { floorAt, hasDarkEdge, heldAt, iconFor, lineIndexAt, paceAt, pickColors, quietAt, roundnessOf, toRows } = await load('public/logic.js');

const lrc = [
  '',
  'no stamp at all',
  '[ar:nobody]\r\n[offset:5]\n[00:09.000] paper boat\n[00:01.50][01:00.500]tin drum\nno stamp\n',
  '  [00:01.00]  [00:02.00]  twice   spaced   out  ',
  '[00:01.00]the strengths beautiful\n[00:30.00]x',
  '[00:01.00]나는 바다로\n[00:30.00]♪ ♪',
  '[00:01.00]abcd\n[00:01.20]efgh\n[00:01.40]\n[00:20.00]  ',
  '[00:01.00]abcd\n[00:01.00]번역\n[00:01.00]\n[00:02.00]\n[00:02.00]efgh\n[00:02.00]번역',
  '[00:01.00]one\r[00:02.00]two\r\r\n[00:03.00]three\u2028[00:04.00]four\u2029[00:05.00]five',
  '[00:01.00]<00:01.00>Hello <00:02.00>world <3',
  '[00:01.00]かみの舟\n[00:10.00]纸船\n[00:20.00]종이배\n[00:30.00]かみ の 舟',
  '[00:01.00]かみの舟🌙✨\n[00:10.00]\u304b\u3099き\n[00:20.00]👨\u200d👩\u200d👧の舟',
  '[00:01.00]cafe\u0301 naïve rhythm hmm 1999 e the queue ÷',
  '[00:01.00]don’t stop-me NOW, İstanbul straße ΟΔΟΣ',
  '[00:01.00]서울 night 東京タワー 2番 𠮷野家 ﾊﾝｶｸ',
  '[00:01.00]a\u00a0b\u3000c\ufeffd\u0085e\u000bf',
  '[1:5]short stamp\n[100:00]long one',
];

const file = `version: '1.0'
metadata:
  title: made up
  duration_ms: 60000
  instrumental: false
lines:
- text: one two
  start_ms: 2000
  end_ms: 5000
  words:
  - text: 'one '
    start_ms: 2000
  - text: two
    start_ms: 3000
- text: 'it''s here'
  start_ms: 6000
  end_ms: 8000
  words:
  - text: 'it''s '
    start_ms: 6000
  - text: "here"
    start_ms: 6500
- text: "say \\"hi\\""
  start_ms: 10000
  end_ms: 30000
- text: ''
  start_ms: 31000
  end_ms: 32000
plain: |-
  one two
  it's here
`;
const sameTime = (text, start) => `- text: ${text}\n  start_ms: ${start}\n  words:\n  - text: ${text}\n    start_ms: ${start}\n`;
const lyricsfile = [
  '',
  'version: 1\nplain: nothing here\n',
  'lines:\n',
  file,
  file.replaceAll('\n', '\r\n'),
  `lines:\n${sameTime('first', 1000)}${sameTime('second', 1000)}${sameTime('third', 3000)}`,
  "lines:\n- text: go now\n  start_ms: 1000\n  words:\n  - text: 'go '\n    start_ms: 1000\n  - text: now\n    start_ms: 9000\n",
  "lines:\n- text: ''\n  start_ms: 500\n- text: left open\n  start_ms: 1000\n\n- text: the next one\n  start_ms: 1500\n",
  'lines:\n- text: 静かな朝\n  start_ms: 1000\n',
  "lines:\n- text: a'b # not a comment\n  start_ms: 1000\n  words:\n",
  // broken ones
  file.replace("'one '", "'one "),
  file.replace('start_ms: 3000', 'start_ms: soon'),
  file.replace('start_ms: 3000', 'start_ms: -1'),
  file.replace('start_ms: 3000', 'start_ms:'),
  file.replace('- text: one two', '- text: >-\n    one two'),
  file.replace("- text: two\n    start_ms", '- start_ms'),
  file.replace('  end_ms: 5000', '  end_ms: '),
  'lines:\n- text: |\n',
  'lines:\n  - text: orphan\n',
  'lines:\n    start_ms: 1\n',
  'lines:\n  text: no line yet\n',
  'lines:\n- text: "bad \\q escape"\n  start_ms: 1\n',
  'lines:\n- text: no time\n',
  'lines:\n- just a row\n',
];

const SONG = { title: 'Paper Boat', artist: 'Tin Drum', duration: 100 };
const record = (over = {}) => ({
  id: 1,
  trackName: 'Paper Boat',
  artistName: 'Tin Drum',
  duration: 100,
  hasWordSync: false,
  syncedLyrics: '[00:01.00]line sync',
  lyricsfile: null,
  ...over,
});
const pick = [];
const add = (records, song = SONG) => pick.push({ song, records, id: pickRecord(records, song)?.id ?? null });
add([]);
add([record({ syncedLyrics: null }), record({ duration: 103.5 })]);
add([record({ syncedLyrics: '' })]);
add([record({ syncedLyrics: null, hasWordSync: true })]);
add([record({ duration: 97 })]);
add([record(), record({ id: 2, duration: 102, hasWordSync: true })]);
add([record({ id: 3, duration: 102 }), record({ id: 4, duration: 101 })]);
add([record({ id: 5, duration: 101 }), record({ id: 6, duration: 99 })]);
add([record()], { ...SONG, duration: 0 });
for (const trackName of ['PAPERBOAT!', 'Paper Boat (Remastered)', 'paper-boat [Live]', 'Paper Boat feat. Someone', 'Paper Boats', '(Intro)', 'Ｐａｐｅｒ　Ｂｏａｔ']) add([record({ trackName })]);
add([record()], { ...SONG, title: 'Paper Boat (Japanese Ver.)' });
add([record(), record({ id: 2, trackName: 'Paper Boat (Japanese Ver.)', hasWordSync: true })]);
add([record(), record({ id: 2, trackName: 'Paper Boat (日本語バージョン)' })], { ...SONG, title: 'Paper Boat (Japanese Ver.)' });
add([record({ trackName: 'Paper Boat (English Version)' })]);
add([record({ trackName: 'Broken English' })], { ...SONG, title: 'Broken English' });
for (const trackName of ['Night Letter (종이배)', 'Night Letter [종이배]', 'Night Letter (종이배 Live)']) add([record({ trackName })], { ...SONG, title: '종이배' });
add([record({ trackName: 'Night Letter (Live)' })], { ...SONG, title: 'Live' });
add([record({ artistName: 'Other Band' })]);
for (const artistName of ['IU', 'IU (아이유)', '다른 가수', '아이유']) add([record({ artistName })], { ...SONG, artist: '아이유' });
for (const duration of [101, 99, 102]) add([record({ artistName: 'IU', duration })], { ...SONG, artist: '아이유' });
add([record({ artistName: 'IU', hasWordSync: true }), record({ id: 2, artistName: '아이유', duration: 103 })], { ...SONG, artist: '아이유' });
add([record({ trackName: 'ΟΔΟΣ' })], { ...SONG, title: 'οδος' });
add([record({ artistName: '(G)I-DLE' })], { ...SONG, artist: '(G)I-DLE' });
add([record({ artistName: '[Unknown]' })], { ...SONG, artist: '(Intro)' });

// lines as [text, start, end] parts, the way a lyricsfile gives them
const sung = (...parts) => ({ start: parts[0][1], end: parts.at(-1)[2], words: parts.map(([text, start, end]) => ({ text, start, end })) });
// one part for each piece, spread over the time
const spread = (pieces, from, to) => sung(...pieces.map((p, i) => [p, from + ((to - from) * i) / pieces.length, from + ((to - from) * (i + 1)) / pieces.length]));
const japanese = '私たちは静かな朝の光の中でゆっくり歩いていく';
const long = [
  japanese,
  'コンピューターのプログラミングを勉強しています',
  'ひかりのなかであなたをまっていたんだ',
  '東京タワーから見える景色はとても綺麗だった',
  'きっと大丈夫だよ、泣かないで笑っていて',
  '人々は様々な色々の時々を少々佐々木さんと',
  '我们在安静的清晨阳光里慢慢地走向远方的大海',
  '天空飘过一朵白色的云彩我想起了你的笑容',
  'ラララララララララララララ',
  '今夜🌙月明かり✨の下で踊りましょう',
  'ดอกไม้บานในตอนเช้าที่สวยงามมาก',
  'がぎぐげご（かき）くけこ「さしす」せそ',
  '夜空の星を100個数えてから眠るTonight',
  '서울의밤하늘아래우리둘이걷던그길',
  'ずっと・ずっと…そばにいてほしい！',
  'Supercalifragilistic',
  'na-na-na-na-na-na',
  '👨\u200d👩\u200d👧👨\u200d👩\u200d👧👨\u200d👩\u200d👧舟舟舟舟舟舟舟舟',
  '\u304b\u3099\u304d\u3099\u304f\u3099\u3051\u3099\u3053\u3099\u3055\u3099\u3057\u3099\u3059\u3099\u305b\u3099\u305d\u3099\u305f\u3099',
];
const words = [
  [],
  [sung(['slow ', 1, 2], ['light ', 2, 3], ['stays', 3, 4])],
  [sung(['beau', 1, 2], ['ti', 2, 4], ['ful ', 4, 5], ['night', 5, 6])],
  [sung(['we ', 1, 1.1], ['go ', 1.1, 1.2], ['now', 2, 3])],
  [sung(['running ', 1, 1.1], ['faster', 1.1, 1.2])],
  [sung(['we ', 1, 1.2], ['go', 1.2, 1.4])],
  [sung(['we', 1, 1.1]), sung(['go', 1.1, 1.2])],
  [sung(['a ', 2, 3], ['b ', 3, 4], ['c', 4, 5]), sung(['x ', 3.5, 4.5], ['y', 4.5, 5.5]), sung(['z', 6, 7])],
  [sung(['— ', 0, 1], ['wait ', 1, 2], ['… ', 2, 3], ['now', 3, 4])],
  [sung(['night', 1, 2]), sung(['…', 20, 30])],
  [sung(['night', 1, 2]), sung(['♪', 3, 4]), sung(['— ', 5, 6], ['stay ', 6, 7], ['…', 7, 8])],
  // the joined length is counted the way the web counts it, so an emoji is two
  [sung(['abcde ', 1, 1.05], ['fghi🌙', 1.05, 1.1])],
  [sung(['abcde ', 1, 1.05], ['fghij', 1.05, 1.1])],
  [sung(['abcde ', 1, 1.05], ['fghijk', 1.05, 1.1])],
  [sung(['가나다라 ', 1, 1.05], ['마바사아자차', 1.05, 1.1])],
  [sung(['  ', 0, 1], ['New York', 1, 2], [' city', 2, 3], ['scape ', 3, 4], ['', 4, 5], ['end', 5, 6])],
  ...long.map((text) => [sung([text, 10, 18])]),
  ...long.map((text) => [spread([...text], 10, 18)]),
  [sung(['ゆっくり', 1, 2], ['歩いていく', 2, 6], ['静かな朝の光の中で', 6, 9])],
  ...lrc.map(parseLrc),
].map((lines) => ({ lines, words: toRows(lines) }));

const rows = (...spans) => spans.map(([start, end, text = 'la']) => ({ text, start, end }));
const evenly = (perSecond) => Array.from({ length: 30 * perSecond }, (_, i) => ({ text: 'la', start: 10 + i / perSecond, end: 10.1 + i / perSecond }));
const timelines = [
  [],
  rows([9, 10], [13, 14], [30, 31]),
  rows([3, 4]),
  rows([9, 10], [11, 12], [30, 31], [32, 33]),
  evenly(1),
  evenly(2),
  evenly(5),
  evenly(1).map((row) => ({ ...row, text: 'la  la' })),
].map((list) => ({
  words: list,
  at: [0, 1, 7.8, 7.9, 8, 8.5, 11.1, 11.2, 12, 14.5, 15.2, 20, 25, 28.7, 28.8, 28.9, 29.5, 32, 40, 60].map((t) => {
    const index = lineIndexAt(list, t);
    return { t, index, quiet: quietAt(list, index, t), floor: floorAt(list, t), pace: paceAt(list, t) };
  }),
}));

const sungAt = (letters) => Array.from({ length: 20 }, (_, i) => ({ text: '가'.repeat(letters), start: i, end: i + 1 }));
const genres = ['', 'Pop', 'Hip-Hop/Rap', 'Korean Rock', 'Dance', '랩/힙합', 'Jazz', 'R&B/Soul', '발라드', 'RAP', 'Trap', 'Rapture', '랩rap'];
const round = [
  ...[1, 2, 3, 5].flatMap((n) => genres.map((genre) => [sungAt(n), genre])),
  [sungAt(5).map((row, i) => (i < 10 ? row : { ...row, start: row.start + 60, end: row.end + 60 })), ''],
  [rows([1, 2, 'paper boat'], [2, 3.5, '종이배 ♪'], [3.5, 3.5, 'かみの舟 42']), 'Pop'],
  [rows([1, 1, 'a']), 'Pop'],
].map(([list, genre]) => ({ words: list, genre, value: roundnessOf(list, genre) }));

const held = [[null, 5], [10, 10.1], [10, 9.8], [10, 9.75], [10, 9.7], [10, 10]].map(([shown, t]) => ({ shown, t, out: heldAt(shown ?? undefined, t) }));

// the demo draws emoji; the app draws the SF Symbol of the same meaning
const SYMBOLS = {
  '❤️': 'heart.fill', '💔': 'heart.slash.fill', '🔥': 'flame.fill', '🌙': 'moon.fill', '☀️': 'sun.max.fill', '⭐': 'star.fill', '✨': 'sparkles',
  '💡': 'lightbulb.fill', '🌧️': 'cloud.rain.fill', '💧': 'drop.fill', '🌊': 'water.waves', '❄️': 'snowflake', '🌸': 'camera.macro', '🌹': 'camera.macro',
  '🍂': 'leaf.fill', '🌱': 'leaf.fill', '🌈': 'rainbow', '☁️': 'cloud.fill', '💨': 'wind', '🌍': 'globe', '⏳': 'hourglass', '🕒': 'clock.fill',
  '👀': 'eye.fill', '👂': 'ear.fill', '👋': 'hand.wave.fill', '🤝': 'hand.raised.fill', '💋': 'mouth.fill', '😊': 'face.smiling', '💤': 'zzz',
  '💭': 'brain.head.profile', '🎵': 'music.note', '💃': 'figure.dance', '📞': 'phone.fill', '💌': 'envelope.fill', '🏠': 'house.fill',
  '🚪': 'door.left.hand.closed', '🪟': 'window.vertical.closed', '🚗': 'car.fill', '✈️': 'airplane', '🏃': 'figure.run', '💰': 'banknote.fill',
  '👑': 'crown.fill', '☕': 'cup.and.saucer.fill', '🍷': 'wineglass.fill', '⚡': 'bolt.fill', '🎭': 'theatermasks.fill', '🔑': 'key.fill',
};
// no symbol says these clearly, so the app shows nothing
const DROPPED = new Set('hold diamond diamonds gold 다이아 perfume scent 향기 온기 bomb boom 폭탄 lie lies 거짓말 ghost 유령 devil hell 악마 angel heaven 천사 천국 karma'.split(' '));
// holding hands reads as "together" better than one raised hand
const TOGETHER = /^(together|손잡[고아은]|함께)/;
const particles = ['', '이', '가', '을', '를', '은', '는', '에', '의', '도', '과', '와', '으로', '에서', '처럼', '속에', '마다', '까지', '로', '만'];
const symbolOf = (text) => {
  const bare = text.toLowerCase().replace(/[^\p{L}\p{N} ]/gu, '');
  if (particles.some((particle) => bare.endsWith(particle) && DROPPED.has(bare.slice(0, bare.length - particle.length)))) return null;
  const emoji = iconFor(text);
  if (!emoji) return null;
  return emoji === '🤝' && TOGETHER.test(bare) ? 'figure.2.left.holdinghands' : (SYMBOLS[emoji] ?? null);
};

const nouns = `love heart lover 사랑 마음 심장 broken heartbreak 이별 fire burn flame hot 불꽃 moon night tonight midnight 달빛 밤 오늘밤 새벽 sun sunny sunshine sunlight morning sunrise dawn
태양 햇살 햇빛 아침 star stars 별 별빛 shine magic glow 빛 light lights bright 불빛 rain raining rainy 비 비가 빗물 빗소리 tear tears cry crying 눈물 sea ocean wave waves water 바다 파도 물결
snow cold ice winter 눈꽃 겨울 flower flowers bloom spring 꽃 꽃잎 봄 봄날 rose roses 장미 autumn leaves 가을 낙엽 rainbow 무지개 cloud clouds sky 하늘 구름 wind breeze breath breathe 바람 숨
world earth 세상 세계 grow green seed 초록 새싹 wait waiting time hour minute minutes clock 시간 순간 eyes eye see look watch 눈빛 hear listen hello bye goodbye 안녕 hand hands hold together 손 함께
kiss kisses lips 입술 키스 smile happy 미소 행복 sleep asleep 잠 dream dreams dreaming think mind 꿈 생각 기억 song music melody sing singing 노래 음악 멜로디 dance dancing 춤 phone call calling 전화
letter message 편지 home house 집 door 문 window 창밖 창문 창가 car drive driving ride 운전 fly flying plane 비행 run running money cash rich 돈 king queen crown 왕 diamond diamonds gold 다이아
perfume scent 향기 coffee tea kettle cup 커피 온기 wine drink drunk 술 lightning electric power 번개 bomb boom 폭탄 mask lie lies 거짓말 key 열쇠 ghost 유령 devil hell 악마 angel heaven 천사 천국 karma`.split(/\s+/);
const stems = `사랑하 사랑해 사랑한 사랑할 사랑했 이별하 이별해 헤어져 헤어지 헤어진 헤어질 헤어졌 불타 뜨거 반짝 빛나 울어 차가운 차가워 차갑 기다려 기다리 기다린 기다릴 기다렸 바라봐 바라보 바라본 바라볼 바라봤 보여 들려 안녕하
손잡고 손잡아 손잡은 함께하 함께해 웃어 행복하 행복한 행복해 행복할 잠들 생각하 생각해 생각나 생각난 기억하 기억해 기억나 기억난 노래하 노래해 춤춰 춤추 날아 달려 뛰어 뛰어가 뛰어와`.split(/\s+/);
const endings = ['', '요', '는', '던 밤'];
const icons = [
  // only Korean takes particles
  ...nouns.flatMap((word) => (/[가-힣]/.test(word) ? particles : ['', '이']).map((particle) => word + particle)),
  ...stems.flatMap((stem) => endings.map((end) => stem + end)),
  ...['들어와', '들어가', '별도', '문의', '문과', '헤어나', 'fall', '차가', '바람직', '숨은', '집는', '잠가', '기다란', '손잡이', '비밀', '별로', '비만', 'road',
    'Rain', '(love!)', 'the morning', '바다처럼,', 'LOVE', 'lovely', 'Sun-shine', '', '  ', '...', 'a b c', 'the paper boat', '작은 별 하나', 'İ sky'],
].map((text) => [text, symbolOf(text)]);

const out = new URL('../Tests/MatchaCoreTests/Fixtures/', import.meta.url);
mkdirSync(out, { recursive: true });
const data = {
  lrc: lrc.map((input) => ({ input, lines: parseLrc(input) })),
  lyricsfile: lyricsfile.map((input) => {
    try {
      return { input, lines: parseLyricsfile(input) };
    } catch {
      return { input, lines: null };
    }
  }),
  pick,
  words,
  timelines,
  round,
  held,
  icons,
};
writeFileSync(new URL('lyrics.json', out), `${JSON.stringify(data)}\n`);
console.log(Object.entries(data).map(([key, value]) => `${key} ${value.length}`).join(', '));

// covers as a list of pixels that repeats over the picture, and what the demo sees in them
let seed = 7;
const random = (below) => (seed = (seed * 48271) % 2147483647) % below;
const rgbOf = (css) => {
  const [h, s, l] = css.match(/\d+/g).map(Number);
  const channel = (n) => {
    const k = (n + h / 30) % 12;
    return l / 100 - (s / 100) * Math.min(l / 100, 1 - l / 100) * Math.max(-1, Math.min(k - 3, 9 - k, 1));
  };
  return [channel(0), channel(8), channel(4)];
};
const expand = (pixels, size) => Uint8ClampedArray.from({ length: size * size * 4 }, (_, i) => (i % 4 === 3 ? 255 : pixels[Math.floor(i / 4) % pixels.length][i % 4]));
const red = [220, 20, 20];
const blue = [20, 30, 210];
const covers = [
  [[0, 0, 0]],
  [[128, 128, 128], [90, 92, 90]],
  [[255, 255, 255]],
  [[70, 0, 0]],
  [red, blue],
  [blue, red],
  [red, [230, 200, 10], [10, 200, 90], blue],
  [[200, 90, 40], [210, 120, 30], [40, 40, 40]],
  // one vivid pixel in two hundred is noise
  [red, ...Array(199).fill([20, 20, 20])],
  [red, ...Array(60).fill([20, 20, 20])],
  ...Array.from({ length: 40 }, () => {
    const palette = Array.from({ length: 1 + random(5) }, () => [random(256), random(256), random(256)]);
    return Array.from({ length: 1 + random(60) }, () => palette[random(palette.length)]);
  }),
].map((pixels) => ({ pixels, colors: pickColors(expand(pixels, 32)).map(rgbOf) }));
const edges = [[[4, 3, 6]], [[200, 90, 40]], [[39, 0, 0]], [[40, 0, 0]], ...Array.from({ length: 20 }, () => Array.from({ length: 1 + random(9) }, () => [random(90), random(90), random(90)]))].map(
  (pixels) => ({ pixels, size: 8, dark: hasDarkEdge(expand(pixels, 8), 8) }),
);
writeFileSync(new URL('colors.json', out), `${JSON.stringify({ covers, edges })}\n`);
console.log(`covers ${covers.length}, edges ${edges.length}`);
