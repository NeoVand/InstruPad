// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "InstruPad",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "InstruPad", targets: ["Instrument"])],
    targets: [
        .target(name: "Resonator", cxxSettings: [.unsafeFlags(["-O3"])]),
        .target(name: "Gesture", cxxSettings: [.unsafeFlags(["-O3"])]),
        .executableTarget(name: "Instrument", dependencies: ["Resonator", "Gesture"]),
        .testTarget(name: "InstrumentTests", dependencies: ["Instrument"])
    ],
    cxxLanguageStandard: .cxx17
)
