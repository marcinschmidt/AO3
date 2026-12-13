// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "AO3Kit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "AO3Kit", targets: ["AO3Kit"]),
        .executable(name: "ao3-cli", targets: ["ao3-cli"]),
    ],
    dependencies: [
        .package(url: "https://github.com/scinfu/SwiftSoup.git", from: "2.7.0"),
    ],
    targets: [
        .target(name: "AO3Kit", dependencies: ["SwiftSoup"]),
        .executableTarget(name: "ao3-cli", dependencies: ["AO3Kit"]),
        .testTarget(
            name: "AO3KitTests",
            dependencies: ["AO3Kit"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
