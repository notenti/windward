// swift-tools-version:6.0
// Windward's engine for the web: the app's own Engine/*.swift (all but the Metal host, Engine.swift), compiled to
// WebAssembly for windward.day. Build it with web/build.sh.
import PackageDescription

let package = Package(
    name: "WindwardWeb",
    targets: [
        .executableTarget(
            name: "WindwardWeb",
            exclude: ["Engine/Engine.swift", "Engine/Windward.metal"],
            swiftSettings: [.swiftLanguageMode(.v5), .unsafeFlags(["-Osize", "-enforce-exclusivity=unchecked"])],
            // a library the page calls into (the ww_* exports), not a program that runs and exits
            linkerSettings: [.unsafeFlags(["-Xclang-linker", "-mexec-model=reactor"])]
        )
    ]
)
