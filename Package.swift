// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "IORA",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name:"IORA", targets:["IDIA"]),
        .executable(name:"idia-host", targets:["IDIAHost"]),
        .executable(name:"idia-hook", targets:["IDIAHook"]),
        .executable(name:"idia-mcp", targets:["IDIAGateway"]),
        .library(name:"IDIACore", targets:["IDIACore"]),
        .library(name:"IDIAFiles", targets:["IDIAFiles"])
    ],
    targets: [
        .target(name:"IDIACore"),
        .target(name:"IDIAFiles",dependencies:["IDIACore"]),
        .executableTarget(name:"IDIA",dependencies:["IDIACore","IDIAFiles"]),
        .executableTarget(name:"IDIAHost",dependencies:["IDIACore","IDIAFiles"]),
        .executableTarget(name:"IDIAHook",dependencies:["IDIACore"]),
        .executableTarget(name:"IDIAGateway",dependencies:["IDIACore"]),
        .testTarget(name:"IDIACoreTests",dependencies:["IDIACore"]),
        .testTarget(name:"IDIAFilesTests",dependencies:["IDIACore","IDIAFiles"])
    ]
)
