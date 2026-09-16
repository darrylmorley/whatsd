// swift-tools-version: 6.0
import PackageDescription

// WhatSD: reads the truth about an inserted SD card.
// A pure Core library, a Darwin backend that does the OS reading, a menu-bar
// app, and a thin CLI executable.
let package = Package(
    name: "WhatSD",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "WhatSDCore", targets: ["WhatSDCore"]),
        .library(name: "WhatSDDarwinBackend", targets: ["WhatSDDarwinBackend"]),
        .library(name: "WhatSDAppKit", targets: ["WhatSDAppKit"]),
        .executable(name: "whatsd", targets: ["whatsd-cli"]),
        .executable(name: "WhatSDApp", targets: ["WhatSDApp"]),
    ],
    targets: [
        .target(name: "WhatSDCore"),
        .target(
            name: "WhatSDDarwinBackend",
            dependencies: ["WhatSDCore"],
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("DiskArbitration")]
        ),
        // Extension-point layer: the ProRegistry seam + shared font scaling.
        .target(name: "WhatSDAppKit", dependencies: ["WhatSDCore"]),
        // Pro extension point. In this public build it is a no-op stub that
        // registers no features (the real implementation is not open source).
        .target(
            name: "WhatSDPro",
            dependencies: ["WhatSDCore", "WhatSDDarwinBackend", "WhatSDAppKit"]
        ),
        .executableTarget(name: "whatsd-cli", dependencies: ["WhatSDCore", "WhatSDDarwinBackend"]),
        .executableTarget(name: "WhatSDApp", dependencies: ["WhatSDCore", "WhatSDDarwinBackend", "WhatSDAppKit", "WhatSDPro"]),
        .testTarget(name: "WhatSDCoreTests", dependencies: ["WhatSDCore"]),
        .testTarget(name: "WhatSDDarwinBackendTests", dependencies: ["WhatSDDarwinBackend", "WhatSDCore"]),
    ]
)
