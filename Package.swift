// swift-tools-version:6.0
import PackageDescription
let package = Package(name: "Akheth", platforms: [.macOS("15.4")],
    targets: [.executableTarget(name: "Akheth", swiftSettings: [.swiftLanguageMode(.v5)])])
