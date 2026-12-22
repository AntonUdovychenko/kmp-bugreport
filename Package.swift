// swift-tools-version: 6.0
//
// BugReportUI: the library's form and image editor in SwiftUI, for iOS and macOS apps that don't
// use Compose. The logic behind it — the draft, sending, the log buffer, the editor's markup and
// crop — is the same Kotlin code the Compose UI runs, linked as the BugReportCore XCFramework
// (built from :bugreport-core).
//
// In a checkout, `./gradlew :bugreport-core:assembleBugReportCoreReleaseXCFramework` builds that
// framework and this manifest uses it. Everyone else gets the copy attached to the GitHub release
// named below; `./gradlew :bugreport-core:prepareSwiftPackageRelease` zips it and writes the version
// and checksum here when cutting a release. All zeros: not released yet.
import Foundation
import PackageDescription

let coreVersion = "0.3.0"
let coreChecksum = "0000000000000000000000000000000000000000000000000000000000000000"
let localCore = "bugreport-core/build/XCFrameworks/release/BugReportCore.xcframework"

let core: Target = FileManager.default.fileExists(atPath: Context.packageDirectory + "/" + localCore)
    ? .binaryTarget(name: "BugReportCore", path: localCore)
    : .binaryTarget(
        name: "BugReportCore",
        url: "https://github.com/AntonUdovychenko/kmp-bugreport/releases/download/v\(coreVersion)/BugReportCore.xcframework.zip",
        checksum: coreChecksum
    )

let package = Package(
    name: "BugReportUI",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "BugReportUI", targets: ["BugReportUI"]),
    ],
    targets: [
        core,
        .target(
            name: "BugReportUI",
            dependencies: ["BugReportCore"],
            path: "bugreport-swiftui/Sources/BugReportUI",
            // Kotlin/Native's runtime is C++; a static Kotlin framework leaves linking it to the app.
            linkerSettings: [.linkedLibrary("c++")]
        ),
        .testTarget(
            name: "BugReportUITests",
            dependencies: ["BugReportUI"],
            path: "bugreport-swiftui/Tests/BugReportUITests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
