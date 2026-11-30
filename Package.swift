// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PlanBar",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "PlanBarCore", targets: ["PlanBarCore"]),
        .executable(name: "PlanBar", targets: ["PlanBar"]),
        .executable(name: "planbar-mcp", targets: ["PlanBarMCP"])
    ],
    targets: [
        .target(
            name: "PlanBarCore"
        ),
        .executableTarget(
            name: "PlanBar",
            dependencies: ["PlanBarCore"]
        ),
        .executableTarget(
            name: "PlanBarMCP",
            dependencies: ["PlanBarCore"]
        )
    ]
)
