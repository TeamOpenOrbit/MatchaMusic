import Foundation

/// "1.2.3" or "v1.2.3" as numbers; nil for anything else.
public func versionNumbers(_ text: String) -> [Int]? {
	let parts = text.drop { $0 == "v" }.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
	guard parts.count <= 4, parts.allSatisfy({ $0.map { $0 >= 0 } ?? false }) else { return nil }
	return parts.compactMap { $0 }
}

/// Number by number, so 1.10.0 is newer than 1.9.0. False when either cannot be read.
public func isNewer(_ version: String, than current: String) -> Bool {
	guard var a = versionNumbers(version), var b = versionNumbers(current) else { return false }
	let count = max(a.count, b.count)
	a += repeatElement(0, count: count - a.count)
	b += repeatElement(0, count: count - b.count)
	return b.lexicographicallyPrecedes(a)
}

/// Once a day. A time in the future, after the clock was set back, does not hold the next check off.
public func isCheckDue(last: Date?, now: Date) -> Bool {
	guard let last else { return true }
	return !(0..<86_400).contains(now.timeIntervalSince(last))
}

/// The app runs from a disk image, from Downloads, or from the copy macOS makes of either.
public func isMisplaced(bundle: String, home: String) -> Bool {
	bundle.contains("/AppTranslocation/") || bundle.hasPrefix(home + "/Downloads/")
		|| bundle.hasPrefix("/Volumes/") && !bundle.contains("/Applications/")
}
