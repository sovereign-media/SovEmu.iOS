import Testing

@testable import SovEmuKit

struct AppVp9Tests {
    private func vp9(_ profile: String?) -> CodecFormat {
        CodecFormat(name: "VP9", parameters: profile.map { [AppVp9.profileId: $0] } ?? [:])
    }

    // Every VP9 a 3D game streams goes to the app's decoder, on several threads: WebRTC's own
    // runs on one at every size SovEmu sends.
    @Test func vp9Profile0IsTheApps() {
        #expect(AppVp9.decoder(for: vp9("0")) == .app(fullColour: false))
    }

    // SDP leaves profile-id out for profile 0: that must not fall through to WebRTC's decoder.
    @Test func vp9WithoutAProfileIsProfile0() {
        #expect(AppVp9.decoder(for: vp9(nil)) == .app(fullColour: false))
        #expect(AppVp9.decoder(for: CodecFormat(name: "vp9")) == .app(fullColour: false))
    }

    // 4:4:4 is the app's alone: WebRTC's decoder has no profile 1.
    @Test func vp9Profile1IsTheAppsInFullColour() {
        #expect(AppVp9.decoder(for: vp9("1")) == .app(fullColour: true))
    }

    // 10-bit VP9 and every other codec stay with WebRTC, which the app's 8-bit libvpx can't take.
    @Test func otherProfilesAndCodecsAreWebRtcs() {
        #expect(AppVp9.decoder(for: vp9("2")) == .webRtc)
        #expect(AppVp9.decoder(for: CodecFormat(name: "H264", parameters: ["profile-level-id": "42e01f"])) == .webRtc)
        #expect(AppVp9.decoder(for: CodecFormat(name: "AV1")) == .webRtc)
    }

    // Offering profile 1 is what makes the server send the 2D systems in 4:4:4 at their own size.
    @Test func supportedAddsProfile1AfterTheLibrarys() {
        let library = [vp9("0"), vp9("2"), CodecFormat(name: "AV1")]
        #expect(AppVp9.supported(library) == library + [vp9("1")])
    }

    // Profile 1 is offered once even if a later library lists it: a repeated codec in the offer
    // is ambiguous.
    @Test func supportedDoesNotRepeatProfile1() {
        let library = [vp9("0"), vp9("1")]
        #expect(AppVp9.supported(library) == library)
    }

    // All the device's cores up to four, never WebRTC's 1, and never none.
    @Test func threadsAreTheCoresUpToFour() {
        #expect(AppVp9.threads(cores: 6) == 4)
        #expect(AppVp9.threads(cores: 2) == 2)
        #expect(AppVp9.threads(cores: 0) == 1)
    }

    // The stats and the server's view say which decoder ran and on how many threads, as
    // SovEmu.Android's do.
    @Test func namesAndLogLineMatchAndroid() {
        #expect(AppVp9.name(fullColour: false, threads: 4) == "libvpx (app, 4 threads)")
        #expect(AppVp9.name(fullColour: true, threads: 4) == "libvpx 4:4:4 (app, 4 threads)")
        #expect(AppVp9.startLine(fullColour: false, threads: 4) == "decoding VP9 (4:2:0) on 4 threads")
        #expect(AppVp9.startLine(fullColour: true, threads: 2) == "decoding VP9 (4:4:4) on 2 threads")
    }
}
