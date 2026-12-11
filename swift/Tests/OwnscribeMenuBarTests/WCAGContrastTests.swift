import XCTest

final class WCAGContrastTests: XCTestCase {
    func testBlackOnWhiteIsTheMaximumRatio() {
        XCTAssertEqual(WCAGContrast.ratio(.black, .white), 21, accuracy: 0.001)
    }

    func testTheRatioIsSymmetricAndIdenticalColoursAreOne() {
        XCTAssertEqual(WCAGContrast.ratio(.white, .black), WCAGContrast.ratio(.black, .white), accuracy: 0.0001)
        XCTAssertEqual(WCAGContrast.ratio(.white, .white), 1, accuracy: 0.0001)
    }

    func testTheWellKnownBoundaryGreyOnWhiteIsJustOverFourPointFive() {
        let grey = WCAGContrast.RGB(hex: 0x767676)

        XCTAssertEqual(WCAGContrast.ratio(grey, .white), 4.54, accuracy: 0.01)
    }

    func testPureGreenIsBrighterThanPureBlueWhichPinsTheChannelCoefficients() {
        let green = WCAGContrast.RGB(hex: 0x00FF00)
        let blue = WCAGContrast.RGB(hex: 0x0000FF)

        XCTAssertEqual(WCAGContrast.ratio(green, .black), 15.3, accuracy: 0.05)
        XCTAssertEqual(WCAGContrast.ratio(blue, .black), 2.44, accuracy: 0.05)
    }

    func testBlendingHalfBlackOverWhiteGivesMidGrey() {
        let blended = WCAGContrast.blend(.black, alpha: 0.5, over: .white)

        XCTAssertEqual(blended.red, 0.5, accuracy: 0.0001)
        XCTAssertEqual(blended.green, 0.5, accuracy: 0.0001)
        XCTAssertEqual(blended.blue, 0.5, accuracy: 0.0001)
    }

    func testHexParsingMatchesTheComponents() {
        let colour = WCAGContrast.RGB(hex: 0x7C3AED)

        XCTAssertEqual(colour.red, 124.0 / 255.0, accuracy: 0.0001)
        XCTAssertEqual(colour.green, 58.0 / 255.0, accuracy: 0.0001)
        XCTAssertEqual(colour.blue, 237.0 / 255.0, accuracy: 0.0001)
    }
}
