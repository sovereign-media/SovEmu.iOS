// swift-tools-version: 6.0
// libvpx's VP9 decoder for the Apple TV app's own VP9 decoder (SovEmu.iOS#68), as SovEmu.Android
// decodes VP9 itself: on up to four threads, and in 4:4:4 (profile 1), which LiveKit's libwebrtc
// neither does.
//
// `Libvpx.xcframework` is libvpx 1.17.0, built by scripts/build-libvpx.sh and fetched, pinned by
// SHA-256, by scripts/fetch-libvpx.sh (gitignored, like Packages/WebRTC's framework). `AppVp9` is
// the C over it, a port of SovEmu.Android's app_vp9.c; the app's `AppVp9Decoder` hands it
// WebRTC's frames. It has a macOS slice so its tests run on the host with `swift test`.
import PackageDescription

let package = Package(
    name: "Libvpx",
    platforms: [.tvOS(.v18), .macOS(.v14)],
    products: [.library(name: "AppVp9", targets: ["AppVp9"])],
    targets: [
        .binaryTarget(name: "Libvpx", path: "Libvpx.xcframework"),
        .target(name: "AppVp9", dependencies: ["Libvpx"]),
        .testTarget(name: "AppVp9Tests", dependencies: ["AppVp9"], resources: [.copy("Frames")]),
    ]
)
