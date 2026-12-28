// swift-tools-version:5.9
// Solo sirve para correr las pruebas automáticas en la Mac: swift test
import PackageDescription
let package = Package(name: "KmMusica", platforms: [.macOS(.v14)], targets: [
    .target(name: "Core", path: "Core"),
    .testTarget(name: "CoreTests", dependencies: ["Core"], path: "Tests"),
])
