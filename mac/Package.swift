// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DataDrip",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "DataDrip", targets: ["DataDrip"])],
    targets: [
        .target(name: "CDatabase", linkerSettings: [.linkedLibrary("sqlite3")]),
        .target(name: "DataDripCore", dependencies: ["CDatabase"]),
        .executableTarget(name: "DataDrip", dependencies: ["DataDripCore"]),
        .testTarget(name: "DataDripCoreTests", dependencies: ["DataDripCore"]),
        .testTarget(name: "DataDripAppTests", dependencies: ["DataDrip", "DataDripCore"])
    ]
)
