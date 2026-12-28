// swift-tools-version: 5.9
// SPDX-License-Identifier: GPL-3.0-only
import PackageDescription

let package = Package(
    name: "AweCore",
    defaultLocalization: "zh-Hans",
    platforms: [.iOS(.v17)],
    products: [.library(name: "AweCore", targets: ["AweCore"])],
    targets: [
        .target(name: "AweCore", resources: [.process("Resources")]),
        .testTarget(name: "AweCoreTests", dependencies: ["AweCore"]),
    ],
    swiftLanguageVersions: [.v5]
)
