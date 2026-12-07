// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "RoadwiseCore", platforms: [.macOS(.v13)], products: [.library(name: "RoadwiseCore", targets: ["RoadwiseCore"])], targets: [.target(name: "RoadwiseCore", path: "Core"), .testTarget(name: "RoadwiseCoreTests", dependencies: ["RoadwiseCore"], path: "Tests")])
