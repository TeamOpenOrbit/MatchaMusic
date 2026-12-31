import Foundation
import MatchaCore
import Testing

// Fixtures/colors.json holds what the web demo answers: node scripts/fixtures.mjs <demo>

private struct Colors: Decodable {
	struct Cover: Decodable {
		let pixels: [[UInt8]]
		let colors: [[Float]]
	}
	struct Edge: Decodable {
		let pixels: [[UInt8]]
		let size: Int
		let dark: Bool
	}
	let covers: [Cover]
	let edges: [Edge]
}

private func picture(_ pixels: [[UInt8]], _ size: Int) -> [UInt8] {
	(0..<size * size).flatMap { pixels[$0 % pixels.count] + [255] }
}

private func fixtures() throws -> Colors {
	let url = try #require(Bundle.module.url(forResource: "colors", withExtension: "json", subdirectory: "Fixtures"))
	return try JSONDecoder().decode(Colors.self, from: Data(contentsOf: url))
}

@Test func coverColorsMatchTheDemo() throws {
	for cover in try fixtures().covers {
		let got = pickColors(picture(cover.pixels, 32))
		#expect(got.count == cover.colors.count)
		for (color, want) in zip(got, cover.colors) {
			#expect((0..<3).allSatisfy { abs(color[$0] - want[$0]) < 0.001 }, "\(cover.pixels.prefix(3)): \(color) want \(want)")
		}
	}
}

@Test func darkEdgesMatchTheDemo() throws {
	for edge in try fixtures().edges {
		#expect(hasDarkEdge(picture(edge.pixels, edge.size), size: edge.size) == edge.dark, "\(edge.pixels.prefix(3))")
	}
}

@Test func aTitleAlwaysGivesTheSameColor() {
	// the saved word offsets are kept under this number, so it must not change from one build to the next
	#expect(textSeed("Paper Lanterns") == 0x8c8330894670c11a)
	#expect(titleColors("Paper Lanterns") != titleColors("Paper Lantern"))
}
