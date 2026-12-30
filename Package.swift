// swift-tools-version: 6.0
import PackageDescription

let package = Package(
	name: "MatchaMusic",
	platforms: [.macOS(.v15)],
	targets: [
		.target(name: "MatchaCore"),
		.executableTarget(name: "MatchaMusic", dependencies: ["MatchaCore"]),
		.testTarget(name: "MatchaCoreTests", dependencies: ["MatchaCore"], resources: [.copy("Fixtures")]),
		.testTarget(name: "MatchaMusicTests", dependencies: ["MatchaMusic"]),
	]
)
