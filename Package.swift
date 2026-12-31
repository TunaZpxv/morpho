// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Morpho",
    defaultLocalization: "tr",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "Morpho", targets: ["Morpho"])
    ],
    targets: [
        .executableTarget(
            name: "Morpho",
            path: "Sources/Morpho",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ImageIO"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("PDFKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("WebKit"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
