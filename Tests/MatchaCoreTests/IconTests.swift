import AppKit
import Testing

@testable import MatchaCore

// CI runs on macOS 15, the oldest system the app supports, so a newer symbol fails there
@Test func everyIconNameExists() {
	for row in iconTable {
		#expect(NSImage(systemSymbolName: row.symbol, accessibilityDescription: nil) != nil, "\(row.symbol)")
	}
}
