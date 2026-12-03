// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TeXDesk",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "TeXDesk",
            path: "Sources/TeXDesk"
        )
    ]
)
