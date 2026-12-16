// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "CodexConnector",
    platforms: [
        .iOS(.v26),
        .macOS(.v26),
    ],
    products: [
        .library(name: "Transport", targets: ["Transport"]),
        .library(name: "JSONRPC", targets: ["JSONRPC"]),
        .library(name: "Codex", targets: ["Codex"]),
        .library(name: "Intents", targets: ["Intents"]),
    ],
    targets: [
        .target(name: "Transport"),
        .target(
            name: "JSONRPC",
            dependencies: ["Transport"]
        ),
        .target(
            name: "Codex",
            dependencies: ["Transport", "JSONRPC"]
        ),
        .target(
            name: "Intents",
            dependencies: ["Transport", "JSONRPC", "Codex"]
        ),
        .testTarget(
            name: "TransportTests",
            dependencies: ["Transport"]
        ),
        .testTarget(
            name: "JSONRPCTests",
            dependencies: ["Transport", "JSONRPC"]
        ),
        .testTarget(
            name: "CodexTests",
            dependencies: ["Transport", "JSONRPC", "Codex"]
        ),
        .testTarget(
            name: "IntentsTests",
            dependencies: ["Transport", "JSONRPC", "Codex", "Intents"]
        ),
    ]
)
