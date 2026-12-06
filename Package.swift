// swift-tools-version: 6.4
import PackageDescription

let strictSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .treatAllWarnings(as: .error),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .enableUpcomingFeature("MemberImportVisibility")
]

let kernelSettings: [SwiftSetting] = strictSettings + [.strictMemorySafety()]

let packageDependencies: [Package.Dependency] = [
    .package(url: "https://github.com/g-cqd/Aemi.git", revision: "d52f0e4b3115c74ce4c442fd11596a2d01fa1c88")
]

let package = Package(
    name: "AemiRegex",
    platforms: [.macOS(.v15), .iOS(.v18), .tvOS(.v18), .watchOS(.v11), .visionOS(.v2)],
    products: [
        .library(name: "AemiRegex", targets: ["AemiRegex"])
    ],
    dependencies: packageDependencies,
    targets: [
        .target(
            name: "AemiRegex",
            dependencies: [
                .product(name: "AemiKernels", package: "Aemi"), .product(name: "AemiKernel", package: "Aemi"),
                .product(name: "AemiUnicode", package: "Aemi"), .product(name: "AemiRuntime", package: "Aemi")
            ],
            swiftSettings: kernelSettings
        ),
        .testTarget(
            name: "AemiRegexTests",
            dependencies: ["AemiRegex", .product(name: "AemiKernel", package: "Aemi")],
            resources: [.copy("Resources")],
            swiftSettings: strictSettings
        )
    ]
)

if Context.environment["AEMIREGEX_DEV"] != nil {
    package.targets.append(
        .executableTarget(
            name: "AemiRegexBench",
            dependencies: ["AemiRegex"],
            path: "Benchmarks/AemiRegexBench",
            swiftSettings: strictSettings
        )
    )
}
