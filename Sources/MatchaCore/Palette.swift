// The colours a cover or a title gives, as RGB in 0...1.

/// Three colours from RGBA pixels, the strongest first.
public func pickColors(_ rgba: [UInt8]) -> [SIMD3<Float>] {
	var bins = [(weight: Double, r: Double, g: Double, b: Double)](repeating: (0, 0, 0, 0), count: 12)
	var brightness = 0.0
	for i in stride(from: 0, to: rgba.count - 3, by: 4) {
		let r = Double(rgba[i])
		let g = Double(rgba[i + 1])
		let b = Double(rgba[i + 2])
		let high = max(r, g, b)
		let chroma = high - min(r, g, b)
		brightness += high
		// near-black and near-grey pixels carry no usable hue
		if high < 50 || chroma < 40 { continue }
		let bin = Int((toHSL(r, g, b).h + 15).truncatingRemainder(dividingBy: 360) / 30)
		bins[bin].weight += chroma
		bins[bin].r += r * chroma
		bins[bin].g += g * chroma
		bins[bin].b += b * chroma
	}

	let pixels = Double(rgba.count / 4)
	var hues: [(h: Double, s: Double, l: Double)] = []
	// of two that weigh the same, the one earlier on the colour wheel comes first
	for bin in bins.enumerated().sorted(by: { ($0.element.weight, $1.offset) > ($1.element.weight, $0.offset) }).map(\.element) {
		// under 1% of the picture is compression noise
		if hues.count == 3 || bin.weight < pixels * 0.4 { break }
		let hsl = toHSL(bin.r / bin.weight, bin.g / bin.weight, bin.b / bin.weight)
		if hues.allSatisfy({ min(abs(hsl.h - $0.h), 360 - abs(hsl.h - $0.h)) >= 40 }) { hues.append(hsl) }
	}

	guard let first = hues.first else {
		let grey = min(max(brightness / pixels / 255, 0.45), 0.65)
		return [rgb(220, 0.08, grey), rgb(30, 0.06, grey - 0.08), rgb(200, 0.1, grey + 0.12)]
	}
	for turn in [35.0, -35] where hues.count < 3 {
		hues.append(((first.h + turn + 360).truncatingRemainder(dividingBy: 360), first.s, first.l))
	}
	return hues.map { rgb($0.h, max($0.s, 0.7), min(max($0.l, 0.52), 0.68)) }
}

/// A cover whose outer pixels are close to black can fade into the background. `rgba` is `size` × `size`.
public func hasDarkEdge(_ rgba: [UInt8], size: Int) -> Bool {
	var sum = 0
	for i in 0..<size {
		for pixel in [i, (size - 1) * size + i, i * size, i * size + size - 1] {
			sum += Int(max(rgba[pixel * 4], rgba[pixel * 4 + 1], rgba[pixel * 4 + 2]))
		}
	}
	return Double(sum) / Double(size * 4) < 40
}

/// The colour of a song without a cover: the same title always gives the same one.
public func titleColor(_ title: String) -> SIMD3<Float> { titleColors(title)[0] }

/// Three colours for a song without a cover; the first two make its gradient.
public func titleColors(_ title: String) -> [SIMD3<Float>] {
	let hue = Double(textSeed(title) % 360)
	return [rgb(hue, 0.75, 0.6), rgb(hue + 50, 0.7, 0.32), rgb((hue + 325).truncatingRemainder(dividingBy: 360), 0.75, 0.68)]
}

/// The same number for the same text at every launch, which `hashValue` is not (FNV-1a).
public func textSeed(_ text: String) -> UInt64 {
	text.utf8.reduce(UInt64(0xcbf2_9ce4_8422_2325)) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
}

private func toHSL(_ r: Double, _ g: Double, _ b: Double) -> (h: Double, s: Double, l: Double) {
	let (x, y, z) = (r / 255, g / 255, b / 255)
	let high = max(x, y, z)
	let low = min(x, y, z)
	let light = (high + low) / 2
	let span = high - low
	if span == 0 { return (0, 0, light) }
	let sixth = high == x ? (y - z) / span : high == y ? (z - x) / span + 2 : (x - y) / span + 4
	return ((sixth * 60 + 360).truncatingRemainder(dividingBy: 360), span / (1 - abs(2 * light - 1)), light)
}

/// The hue is rounded to whole degrees, saturation and lightness to whole percents.
private func rgb(_ hue: Double, _ saturation: Double, _ lightness: Double) -> SIMD3<Float> {
	let h = hue.rounded().truncatingRemainder(dividingBy: 360)
	let s = (saturation * 100).rounded() / 100
	let l = (lightness * 100).rounded() / 100
	func channel(_ n: Double) -> Float {
		let k = (n + h / 30).truncatingRemainder(dividingBy: 12)
		return Float(l - s * min(l, 1 - l) * max(-1, min(k - 3, 9 - k, 1)))
	}
	return SIMD3(channel(0), channel(8), channel(4))
}
