import Testing
@testable import SovEmuKit

/// The whole-number pre-scale that keeps console pixels sharp under the display layer's linear
/// filter (SovEmu.iOS#47).
struct SharpScaleTests {
    @Test func aSNESFrameOnA1080pTVGrowsPastTheViewSoTheLayerOnlyShrinksIt() {
        // 256×224 shown 1440×1080 (4:3): 5.6× and 4.8×. Rounding up leaves the layer shrinking
        // (≤ 1 blended pixel at an edge); rounding down would leave it enlarging by up to 2×.
        let f = SharpScale.factors(frameWidth: 256, frameHeight: 224, viewWidth: 1440, viewHeight: 1080)
        #expect(f.x == 6 && f.y == 5)
        #expect(256 * f.x >= 1440 && 224 * f.y >= 1080)
    }

    @Test func theServersTwoTimesPreScaleNeedsSmallerFactors() {
        let f = SharpScale.factors(frameWidth: 512, frameHeight: 448, viewWidth: 1440, viewHeight: 1080)
        #expect(f.x == 3 && f.y == 3)
    }

    @Test func anExactMultipleIsNotRoundedUpPastIt() {
        // 320×240 into 1280×960 is exactly 4×: a fifth would only cost memory.
        let f = SharpScale.factors(frameWidth: 320, frameHeight: 240, viewWidth: 1280, viewHeight: 960)
        #expect(f.x == 4 && f.y == 4)
    }

    @Test func aViewNotLaidOutOrNoLargerThanTheFrameLeavesItAlone() {
        let none = SharpScale.factors(frameWidth: 640, frameHeight: 480, viewWidth: 0, viewHeight: 0)
        #expect(none.x == 1 && none.y == 1)
        let smaller = SharpScale.factors(frameWidth: 640, frameHeight: 480, viewWidth: 320, viewHeight: 240)
        #expect(smaller.x == 1 && smaller.y == 1)
    }

    @Test func aTinyFrameOnAHugeViewStopsAtTheCap() {
        // A Game Boy frame on a 4K screen would be 24×; past 8× it only costs memory.
        let f = SharpScale.factors(frameWidth: 160, frameHeight: 144, viewWidth: 3840, viewHeight: 2160)
        #expect(f.x == SharpScale.maxFactor && f.y == SharpScale.maxFactor)
    }

    @Test func lumaPixelsBecomeSolidBlocksWithNoBlending() {
        // A blended value between neighbours is exactly the softness this prevents.
        let source: [UInt8] = [10, 20, 30, 40]  // 2×2
        var out = [UInt8](repeating: 0, count: 6 * 4)  // 3× across, 2× down
        source.withUnsafeBytes { src in
            out.withUnsafeMutableBytes { dst in
                SharpScale.expand(
                    from: src.baseAddress!, width: 2, height: 2, stride: 2,
                    into: dst.baseAddress!, width: 6, height: 4, stride: 6, bytesPerPixel: 1)
            }
        }
        #expect(out == [
            10, 10, 10, 20, 20, 20,
            10, 10, 10, 20, 20, 20,
            30, 30, 30, 40, 40, 40,
            30, 30, 30, 40, 40, 40,
        ])
    }

    @Test func chromaPairsMoveTogetherAndStridesArePadding() {
        // NV12's Cb and Cr are interleaved: splitting a pair would swap colours. Both strides
        // carry padding the copy must skip and leave alone.
        let source: [UInt8] = [1, 2, 3, 4, 99, 99,  // row 0: (1,2) (3,4), then padding
                               5, 6, 7, 8, 99, 99]
        var out = [UInt8](repeating: 0, count: 10 * 2)
        source.withUnsafeBytes { src in
            out.withUnsafeMutableBytes { dst in
                SharpScale.expand(
                    from: src.baseAddress!, width: 2, height: 2, stride: 6,
                    into: dst.baseAddress!, width: 4, height: 2, stride: 10, bytesPerPixel: 2)
            }
        }
        #expect(out == [1, 2, 1, 2, 3, 4, 3, 4, 0, 0,
                        5, 6, 5, 6, 7, 8, 7, 8, 0, 0])
    }

    @Test func aSizeThatIsNotAMultipleStillTakesTheNearestPixel() {
        // The exact-size comparison (nearest straight to the view) goes through the same copy.
        let source: [UInt8] = [1, 2]
        var out = [UInt8](repeating: 0, count: 5)
        source.withUnsafeBytes { src in
            out.withUnsafeMutableBytes { dst in
                SharpScale.expand(
                    from: src.baseAddress!, width: 2, height: 1, stride: 2,
                    into: dst.baseAddress!, width: 5, height: 1, stride: 5, bytesPerPixel: 1)
            }
        }
        #expect(out == [1, 1, 1, 2, 2])
    }
}
