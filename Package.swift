// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TeXDesk",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "TeXDesk", targets: ["TeXDesk"]),
        .executable(name: "Marginalia", targets: ["Marginalia"]),
        .library(name: "ScholarCore", targets: ["ScholarCore"]),
    ],
    targets: [
        // Shared by both apps: Zotero access, the notes folder and themes.
        .target(
            name: "ScholarCore",
            path: "Sources/ScholarCore"
        ),
        .executableTarget(
            name: "TeXDesk",
            dependencies: ["ScholarCore"],
            path: "Sources/TeXDesk"
        ),
        .executableTarget(
            name: "Marginalia",
            dependencies: ["ScholarCore"],
            path: "Sources/Marginalia"
        ),
    ]
)
