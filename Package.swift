// swift-tools-version: 6.0
//
// Aster — a tiny pixel creature that lives in your MacBook's Touch Bar.
//
// Module layout (each folder under Sources/ is its own module, so the
// boundaries are enforced by the compiler):
//
//   AsterCharacter  – what Aster *is*: expressions, accessories, actions, lines.
//   AsterAnimation  – how Aster *moves*: pixel sprite renderer + animator.
//   AsterStorage    – what Aster *remembers*: notes file, settings, no-repeat picker.
//   AsterAwareness  – what Aster *notices*: frontmost app, idle time, tests, sessions.
//   AsterBehavior   – what Aster *decides*: the brain / behavior scheduler.
//   Aster           – the macOS app: Touch Bar, floating companion, menu, settings.
//
import PackageDescription

let package = Package(
    name: "Aster",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Aster", targets: ["Aster"]),
    ],
    targets: [
        .target(name: "AsterCharacter"),
        .target(name: "AsterAnimation", dependencies: ["AsterCharacter"]),
        .target(name: "AsterStorage"),
        .target(name: "AsterAwareness"),
        .target(
            name: "AsterBehavior",
            dependencies: ["AsterCharacter", "AsterStorage", "AsterAwareness"]
        ),
        .executableTarget(
            name: "Aster",
            dependencies: [
                "AsterCharacter", "AsterAnimation", "AsterStorage",
                "AsterAwareness", "AsterBehavior",
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(
            name: "AsterTests",
            dependencies: [
                "AsterCharacter", "AsterAnimation", "AsterStorage",
                "AsterAwareness", "AsterBehavior",
            ]
        ),
    ],
    swiftLanguageModes: [.v5]
)
