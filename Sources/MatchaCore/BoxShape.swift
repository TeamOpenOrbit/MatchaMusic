import CoreGraphics

/// The shapes of the box behind the sung word. Lengths are in em, the font size; y grows upwards
/// from the baseline, as CoreGraphics draws.
public enum BoxShape: String, CaseIterable, Sendable {
	case plain, bolt, burst, crown, teeth, cloud, ticket, slant, bevel, scoop

	/// How far the box reaches past the line it stands on: up, to each side, and down.
	private var reach: (top: CGFloat, side: CGFloat, bottom: CGFloat) {
		switch self {
		case .plain: (-0.06, 0, 0)
		case .bolt: (0.3, 0.55, 0.34)
		case .burst: (0.26, 0.4, 0.3)
		case .crown: (0.34, 0.16, 0)
		case .teeth: (-0.06, 0.14, 0)
		case .cloud: (0.1, 0.2, 0.16)
		case .ticket: (-0.06, 0.2, 0)
		case .slant: (-0.06, 0.2, 0)
		case .bevel: (-0.06, 0.1, 0)
		case .scoop: (-0.06, 0.14, 0)
		}
	}

	/// The box of a word `advance` wide whose letters cover `ink`, both measured from the baseline.
	public func rect(advance: CGFloat, ink: ClosedRange<CGFloat>, em: CGFloat, roundness: CGFloat) -> CGRect {
		// tall scripts and descenders must not stick out: black letters would vanish there
		let top = max(0.865 * em, ink.upperBound + 0.14 * em) + reach.top * em
		let bottom = min(-0.155 * em, ink.lowerBound - 0.02 * em) - reach.bottom * em
		// a corner cut into the box must end before the letters do; a round one only bites the very corner
		let cut = corner(roundness) * (self == .bevel || self == .scoop ? 1 : 0.45)
		let side = max(0.08 + reach.side, cut) * em
		return CGRect(x: -side, y: bottom, width: advance + 2 * side, height: top - bottom)
	}

	/// Whether the corner setting changes anything.
	public var usesRoundness: Bool { corner(1) > corner(0) }

	/// The corner radius in em: the shape's own cut, or the song's roundness where the shape bends.
	private func corner(_ roundness: CGFloat) -> CGFloat {
		switch self {
		case .plain: 0.5 * roundness
		case .ticket: 0.3 * roundness
		case .bevel: max(0.24, 0.5 * roundness)
		case .scoop: max(0.2, 0.5 * roundness)
		default: 0
		}
	}

	/// Paints the box into `rect` of a gray context: white is inside, black what is cut away again.
	/// `roundness` is 0 for sharp corners to 1 for round ones.
	public func fill(_ context: CGContext, in rect: CGRect, em: CGFloat, roundness: CGFloat) {
		let (w, h) = (rect.width, rect.height)
		let radius = min(corner(roundness) * em, h / 2, w / 2)
		/// x from the left and y from the top: a share of the box plus some em.
		func at(_ x: CGFloat, _ xem: CGFloat, _ y: CGFloat, _ yem: CGFloat = 0) -> CGPoint {
			CGPoint(x: rect.minX + x * w + xem * em, y: rect.maxY - y * h - yem * em)
		}
		func polygon(_ points: [CGPoint]) {
			context.addLines(between: points)
			context.closePath()
			context.fillPath()
		}
		context.setFillColor(gray: 1, alpha: 1)
		switch self {
		case .plain:
			context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
			context.fillPath()
		case .ticket:
			context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
			context.fillPath()
			context.setFillColor(gray: 0, alpha: 1)
			for x in [rect.minX, rect.maxX] {
				context.fillEllipse(in: CGRect(x: x - 0.17 * em, y: rect.midY - 0.17 * em, width: 0.34 * em, height: 0.34 * em))
			}
		case .bolt:
			polygon([
				at(0, 0, 1), at(0, 0.46, 0.58), at(0, 0.18, 0.6), at(0, 0.6, 0.16), at(0.5, 0, 0.2), at(0.5, 0.3, 0.02),
				at(0.5, 0.26, 0.13), at(1, -0.65, 0.12), at(1, 0, 0), at(1, -0.46, 0.42), at(1, -0.18, 0.4), at(1, -0.6, 0.84),
				at(0.5, 0, 0.8), at(0.5, -0.3, 0.98), at(0.5, -0.26, 0.87), at(0, 0.65, 0.88),
			])
		case .burst:
			polygon(
				[
					(0, 50), (9, 40), (2, 22), (14, 25), (15, 3), (27, 17), (36, 0), (46, 15), (57, 1), (65, 16), (80, 2),
					(82, 21), (98, 17), (91, 38), (100, 52), (91, 62), (97, 82), (83, 78), (80, 98), (68, 84), (58, 100),
					(49, 85), (38, 99), (30, 84), (16, 97), (15, 77), (2, 80), (9, 61),
				].map { at(CGFloat($0.0) / 100, 0, CGFloat($0.1) / 100) })
		case .crown:
			polygon([
				at(0, 0.1, 1), at(0, 0, 0.06), at(0.17, 0, 0.32), at(0.33, 0, 0.04), at(0.42, 0, 0.32), at(0.5, 0, 0),
				at(0.58, 0, 0.32), at(0.67, 0, 0.04), at(0.83, 0, 0.32), at(1, 0, 0.06), at(1, -0.1, 1),
			])
		case .teeth:
			let right = (0...10).map { at(1, $0 % 2 == 0 ? -0.14 : 0, CGFloat($0) / 10) }
			let left = (0...10).reversed().map { at(0, $0 % 2 == 0 ? 0.14 : 0, CGFloat($0) / 10) }
			polygon(right + left)
		case .slant:
			polygon([at(0, 0.26, 0), at(1, 0, 0), at(1, -0.26, 1), at(0, 0, 1)])
		case .bevel:
			polygon([
				CGPoint(x: rect.minX + radius, y: rect.maxY), CGPoint(x: rect.maxX - radius, y: rect.maxY),
				CGPoint(x: rect.maxX, y: rect.maxY - radius), CGPoint(x: rect.maxX, y: rect.minY + radius),
				CGPoint(x: rect.maxX - radius, y: rect.minY), CGPoint(x: rect.minX + radius, y: rect.minY),
				CGPoint(x: rect.minX, y: rect.minY + radius), CGPoint(x: rect.minX, y: rect.maxY - radius),
			])
		case .scoop:
			context.fill(rect)
			context.setFillColor(gray: 0, alpha: 1)
			for x in [rect.minX, rect.maxX] {
				for y in [rect.minY, rect.maxY] {
					context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
				}
			}
		case .cloud:
			// a row of puffs along every side around a solid middle
			let columns = max((w / (0.4 * em)).rounded(), 1)
			let rows = max((h / (0.4 * em)).rounded(), 1)
			let puff = CGSize(width: w / columns, height: h / rows)
			for column in 0..<Int(columns) {
				for row in 0..<Int(rows) {
					context.fillEllipse(
						in: CGRect(
							origin: CGPoint(x: rect.minX + CGFloat(column) * puff.width, y: rect.minY + CGFloat(row) * puff.height),
							size: puff))
				}
			}
			context.fill(rect.insetBy(dx: 0.19 * em, dy: 0.19 * em))
		}
	}
}
