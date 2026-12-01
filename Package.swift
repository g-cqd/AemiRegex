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
    .package(url: "https://github.com/g-cqd/Aemi.git", revision: "217fd6501e445d61f28d32985a15337b6d23c83e")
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
