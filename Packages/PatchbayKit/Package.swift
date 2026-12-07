// swift-tools-version: 6.2
import PackageDescription

// PatchbayKit holds every PATCHBAY module as a separate target so the
// dependency rules from the architecture doc are enforced by the compiler:
//
//   PBDomain          → nothing (no UI, no rendering)
//   PBInfrastructure  → PBDomain
//   PBFoundation      → nothing (clock, logging, frame metrics)
//   PBMotion          → PBFoundation (no Metal, no Domain)
//   PBHaptics         → PBFoundation (knows cues, not business events)
//   PBRender          → PBFoundation (knows pixels, not business events)
//   PBDesignSystem    → PBFoundation, PBMotion, PBHaptics, PBRender
let package = Package(
    name: "PatchbayKit",
    platforms: [.iOS(.v26)],
    products: [
        .library(name: "PBFoundation", targets: ["PBFoundation"]),
        .library(name: "PBMotion", targets: ["PBMotion"]),
        .library(name: "PBHaptics", targets: ["PBHaptics"]),
        .library(name: "PBRender", targets: ["PBRender"]),
        .library(name: "PBDesignSystem", targets: ["PBDesignSystem"]),
        .library(name: "PBDomain", targets: ["PBDomain"]),
        .library(name: "PBInfrastructure", targets: ["PBInfrastructure"]),
    ],
    targets: [
        .target(name: "PBFoundation"),
        .target(name: "PBMotion", dependencies: ["PBFoundation"]),
        .target(name: "PBHaptics", dependencies: ["PBFoundation"]),
        .target(
            name: "PBRender",
            dependencies: ["PBFoundation"],
            resources: [.process("Shaders")]
        ),
        .target(
            name: "PBDesignSystem",
            dependencies: ["PBFoundation", "PBMotion", "PBHaptics", "PBRender"],
            resources: [.copy("Fonts")]
        ),
        .target(name: "PBDomain"),
        .target(name: "PBInfrastructure", dependencies: ["PBDomain"]),

        .testTarget(name: "PBFoundationTests", dependencies: ["PBFoundation"]),
        .testTarget(name: "PBMotionTests", dependencies: ["PBMotion", "PBFoundation"]),
        .testTarget(name: "PBRenderTests", dependencies: ["PBRender"]),
        .testTarget(name: "PBHapticsTests", dependencies: ["PBHaptics"]),
        .testTarget(name: "PBInfrastructureTests", dependencies: ["PBInfrastructure"]),
        .testTarget(name: "PBDesignSystemTests", dependencies: ["PBDesignSystem", "PBFoundation", "PBHaptics"]),
    ]
)
