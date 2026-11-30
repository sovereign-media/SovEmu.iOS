// The app's VP9 decoder over libvpx (app_vp9.c), decoding real frames: each a single keyframe
// encoded by FFmpeg's libvpx-vp9 and stored without its IVF headers, in `Frames/`:
//
//   ffmpeg -f lavfi -i testsrc2=size=64x48:rate=1 -frames:v 1 -c:v libvpx-vp9 -pix_fmt yuv420p -f ivf profile0-64x48.ivf
//   ffmpeg -f lavfi -i testsrc2=size=64x48:rate=1 -frames:v 1 -c:v libvpx-vp9 -pix_fmt yuv444p -f ivf profile1-64x48.ivf
//   ffmpeg -f lavfi -i color=c=0x3366CC:size=720x480:rate=1 -frames:v 1 -c:v libvpx-vp9 -pix_fmt yuv444p -f ivf profile1-720x480.ivf
//   tail -c +45 <name>.ivf > <name>.vp9
import AppVp9
import Foundation
import Testing

struct AppVp9Tests {
    /// One decoded frame, copied out into I420 planes of the size the decoder gave.
    struct Decoded {
        var frame: app_vp9_frame
        var y: [UInt8], u: [UInt8], v: [UInt8]
        var chromaWidth: Int { (Int(frame.width) + 1) / 2 }

        func luma(_ x: Int, _ y: Int) -> UInt8 { self.y[y * Int(frame.width) + x] }
    }

    private func bytes(_ name: String) throws -> [UInt8] {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "vp9", subdirectory: "Frames"))
        return try [UInt8](Data(contentsOf: url))
    }

    private func decode(_ name: String, threads: Int32 = 4) throws -> Decoded {
        let data = try bytes(name)
        let decoder = try #require(app_vp9_open(threads))
        defer { app_vp9_close(decoder) }
        var frame = app_vp9_frame()
        #expect(app_vp9_decode(decoder, data, data.count, &frame) == 1)
        let w = Int(frame.width), h = Int(frame.height), cw = (w + 1) / 2, ch = (h + 1) / 2
        var y = [UInt8](repeating: 0, count: w * h)
        var u = [UInt8](repeating: 0, count: cw * ch)
        var v = [UInt8](repeating: 0, count: cw * ch)
        #expect(app_vp9_copy(decoder, &y, Int32(w), &u, Int32(cw), &v, Int32(cw)) == 1)
        return Decoded(frame: frame, y: y, u: u, v: v)
    }

    // A 3D game's 4:2:0 stream is handed on at its own size: doubling it would cost four times
    // the copy and the GPU's upload for nothing.
    @Test func profile0ComesOutAtItsOwnSize() throws {
        let out = try decode("profile0-64x48")
        #expect(out.frame.width == 64)
        #expect(out.frame.height == 48)
        #expect(out.frame.full_colour == 0)
    }

    // A 2D game's 4:4:4 frame comes out doubled, each pixel a 2×2 block of luma with its own
    // chroma sample: the picture the server's 2× pre-scale sent, which the renderer and the
    // display filters already draw.
    @Test func profile1ComesOutDoubledWithEveryPixelsColour() throws {
        let out = try decode("profile1-64x48")
        #expect(out.frame.width == 128)
        #expect(out.frame.height == 96)
        #expect(out.frame.full_colour == 1)
        for (x, y) in [(0, 0), (10, 7), (31, 23), (63, 47)] {
            let px = out.luma(2 * x, 2 * y)
            #expect(out.luma(2 * x + 1, 2 * y) == px)
            #expect(out.luma(2 * x, 2 * y + 1) == px)
            #expect(out.luma(2 * x + 1, 2 * y + 1) == px)
        }
        // testsrc2's colour bars: neighbouring source pixels' chroma differs somewhere in a row,
        // which averaging down to 4:2:0 would have blurred together in pairs.
        #expect(Set(out.u).count > 8)
    }

    // A 4:4:4 frame larger than the server ever doubles comes out at its own size, its chroma
    // averaged down to 4:2:0 rather than read past the planes.
    @Test func profile1TooLargeToDoubleIsAveragedTo420() throws {
        let out = try decode("profile1-720x480")
        #expect(out.frame.width == 720)
        #expect(out.frame.height == 480)
        #expect(out.frame.full_colour == 1)
        #expect(out.u.count == 360 * 240)
        // #3366CC in BT.601 limited range: U 180, V 98, give or take the encoder's rounding.
        #expect(out.u.allSatisfy { abs(Int($0) - 180) <= 3 })
        #expect(out.v.allSatisfy { abs(Int($0) - 98) <= 3 })
    }

    // One thread decodes the same picture: threads change how fast, never what.
    @Test func oneThreadDecodesTheSamePicture() throws {
        let many = try decode("profile0-64x48", threads: 4)
        let one = try decode("profile0-64x48", threads: 1)
        #expect(many.y == one.y)
        #expect(many.u == one.u)
    }

    // A corrupt frame is an error WebRTC hears about (it then asks for a keyframe), not a crash
    // or a stale picture.
    @Test func garbageIsAnError() throws {
        let decoder = try #require(app_vp9_open(2))
        defer { app_vp9_close(decoder) }
        var frame = app_vp9_frame()
        let garbage: [UInt8] = [0xFF, 0x00, 0x13, 0x37, 0x42, 0x99, 0x01, 0x02]
        #expect(app_vp9_decode(decoder, garbage, garbage.count, &frame) == -1)
        var (y, u, v) = ([UInt8](repeating: 0, count: 4), [UInt8](repeating: 0, count: 1), [UInt8](repeating: 0, count: 1))
        #expect(app_vp9_copy(decoder, &y, 2, &u, 1, &v, 1) == 0)
    }
}
